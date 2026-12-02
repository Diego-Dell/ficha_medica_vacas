import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/registro_clinico.dart';
import '../models/animal.dart';
import 'granjas.dart';
import 'sincronizacion.dart';

// 1. Una sola entrada para Clínica y Reproducción, siguiendo Fichas.
class Clinica {
  Clinica._();
  static final instance = Clinica._();
  SupabaseClient? _cliente;
  http.Client _http = http.Client();
  String _api = const String.fromEnvironment('API_URL');
  String? Function()? _tokenPrueba, _autorPrueba;

  void conectar(SupabaseClient cliente) => _cliente = cliente;

  @visibleForTesting
  void usarApi(String direccion, http.Client cliente, {String? Function()? token, String? Function()? autor}) {
    _api = direccion;
    _http = cliente;
    _tokenPrueba = token;
    _autorPrueba = autor;
  }

  // 2. El autor viene de la sesión, nunca de un campo editable.
  Future<dynamic> _pedir(String metodo, String ruta, [Map<String, dynamic>? datos]) async {
    if (_api.isEmpty) throw const FalloClinica('Falta configurar API_URL en config.json');
    final token = _tokenPrueba?.call() ?? _cliente?.auth.currentSession?.accessToken;
    final autor = _autorPrueba?.call() ?? _cliente?.auth.currentUser?.id;
    if (token == null || token.isEmpty || autor == null) {
      throw const FalloClinica('Tu sesión venció. Volvé a iniciar sesión');
    }
    final pedido = http.Request(metodo, Uri.parse('${_api.replaceFirst(RegExp(r'/+$'), '')}/api$ruta'));
    pedido.headers.addAll({'Authorization': 'Bearer $token', 'Content-Type': 'application/json'});
    if (datos != null) pedido.body = jsonEncode({...datos, 'cuentaVeterinarioId': autor});
    final respuesta = await _http.send(pedido).then(http.Response.fromStream).timeout(const Duration(seconds: 60));
    if (respuesta.statusCode >= 500) throw http.ClientException('El servidor no está disponible. El registro se conserva para reintentar.');
    if (respuesta.statusCode >= 400) {
      final estado = respuesta.statusCode;
      throw FalloClinica(estado == 401 ? 'Tu sesión venció. Volvé a iniciar sesión'
          : estado == 403 ? 'Tu rol no permite esta operación'
          : estado == 409 ? 'El registro cambió mientras lo corregías. Actualizá los antecedentes y revisá la versión actual antes de volver a guardar'
          : estado == 400 ? 'La API rechazó los datos. Revisá los campos y que tu cuenta sea veterinaria de esta granja. Si elegiste Evolución, verificá que el backend esté actualizado.'
          : 'No se pudo completar la operación. Consultá los antecedentes antes de volver a guardar');
    }
    return respuesta.body.isEmpty ? null : jsonDecode(utf8.decode(respuesta.bodyBytes));
  }

  // 3. La API actual lista todos los eventos autorizados: filtramos por ficha.
  Future<List<RegistroClinico>> antecedentes(String animalId, {required bool reproductivos}) async {
    try {
      final ruta = reproductivos ? '/eventosreproductivos' : '/fichasbovinas/${Uri.encodeComponent(animalId)}/atenciones';
      // RF-07: también se muestran los registros guardados en el celular que aún no se enviaron.
      final datos = Sincronizacion.corregir(
        Sincronizacion.mezclar(
          await Sincronizacion.instance.leer('clinica$ruta', () => _pedir('GET', ruta)) as List<dynamic>,
          await Sincronizacion.instance.sinEnviar({reproductivos ? 'Reproducción' : 'Clínica'}, animalId: animalId),
        ),
        await Sincronizacion.instance.correccionesSinEnviar({reproductivos ? 'Corrección reproductiva' : 'Corrección clínica'}),
      );
      final registros = datos.map((d) => RegistroClinico.desdeApi(d as Map<String, dynamic>, reproductivo: reproductivos))
          .where((r) => r.animalId == animalId).toList();
      registros.sort((a, b) => b.fecha.compareTo(a.fecha));
      return registros;
    } on FalloClinica { rethrow; }
    on Exception { throw const FalloClinica('No se pudieron cargar los antecedentes. Reintentá'); }
  }

  Future<List<RegistroClinico>> atencionesDelAnimal(String animalId) =>
      antecedentes(animalId, reproductivos: false);

  /// Una consulta para todas las valoraciones de la granja seleccionada.
  Future<List<RegistroClinico>> valoracionesDeAnimales(List<Animal> animales) async {
    if (animales.isEmpty) return [];
    final ids = animales.map((a) => a.id).toSet();
    final datos = Sincronizacion.corregir(
      Sincronizacion.mezclar(
        await Sincronizacion.instance.leer('clinica/eventosreproductivos', () => _pedir('GET', '/eventosreproductivos')) as List<dynamic>,
        await Sincronizacion.instance.sinEnviar({'Reproducción'}),
      ),
      await Sincronizacion.instance.correccionesSinEnviar({'Corrección reproductiva'}),
    );
    return datos
        .map((d) => RegistroClinico.desdeApi(
              d as Map<String, dynamic>, reproductivo: true))
        .where((r) => ids.contains(r.animalId) && !r.anulado)
        .toList();
  }

  // 4. RF-07: se guarda primero en el celular; sin conexión queda pendiente con su granja, animal y autor.
  Future<String?> registrar({required bool reproductivo, required Map<String, dynamic> datos, String? animal}) async {
    final ruta = reproductivo ? '/eventosreproductivos' : '/atencionesclinicas';
    final autor = _autorPrueba?.call() ?? _cliente?.auth.currentUser?.id;
    try {
      await Sincronizacion.instance.guardar(
        tipo: reproductivo ? 'Reproducción' : 'Clínica',
        ruta: '/api$ruta',
        cuerpo: {...datos, 'cuentaVeterinarioId': autor},
        granjaId: Granjas.instance.seleccionada?.id ?? '',
        animalId: '${datos['fichaBovinaId'] ?? ''}',
        descripcion: '${reproductivo ? 'Evento reproductivo' : 'Atención clínica'}${animal == null ? '' : ' · $animal'}',
        enviar: (cuerpo) => _pedir('POST', ruta, cuerpo),
      );
      return null;
    } on FalloClinica catch (e) { return e.mensaje; }
    on TimeoutException { return 'La respuesta tardó demasiado. Revisá los antecedentes antes de volver a guardar'; }
    on Exception { return 'No se confirmó el guardado. Revisá tu conexión y los antecedentes antes de reintentar'; }
  }

  // 5. RF-07: la corrección también se guarda en el celular; al enviarla, la versión evita pisar cambios ajenos.
  Future<String?> corregir(RegistroClinico registro, Map<String, dynamic> datos) async {
    final ruta = '${registro.reproductivo ? '/eventosreproductivos' : '/atencionesclinicas'}/${registro.id}';
    final autor = _autorPrueba?.call() ?? _cliente?.auth.currentUser?.id;
    try {
      await Sincronizacion.instance.guardar(
        tipo: registro.reproductivo ? 'Corrección reproductiva' : 'Corrección clínica',
        ruta: '/api$ruta',
        metodo: 'PUT',
        recursoId: registro.id,
        cuerpo: {...datos, 'cuentaVeterinarioId': autor, if (registro.version != null) 'version': registro.version},
        granjaId: Granjas.instance.seleccionada?.id ?? '',
        animalId: registro.animalId,
        descripcion: 'Corrección · ${registro.titulo}',
        enviar: (cuerpo) => _pedir('PUT', ruta, cuerpo),
      );
      return null;
    } on FalloClinica catch (e) { return e.mensaje; }
    on Exception { return 'No se confirmó la corrección. Actualizá los antecedentes antes de reintentar'; }
  }
}

class FalloClinica implements Exception {
  const FalloClinica(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}
