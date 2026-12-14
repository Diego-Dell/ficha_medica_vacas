import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/animal.dart';
import '../models/miembro.dart';
import '../models/prevencion.dart';
import '../models/registro_clinico.dart';
import '../models/tratamiento.dart';
import 'dosis.dart';
import 'granjas.dart';
import 'sincronizacion.dart';
import 'validaciones.dart';

// Singleton + Facade. Supabase provee la sesión; los datos viajan únicamente
// por la API HTTP, que es quien aplica las reglas en PostgreSQL.
class Tratamientos {
  Tratamientos._();
  static final instance = Tratamientos._();

  String _apiUrl = const String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://vetlink-api.onrender.com',
  );
  http.Client _clienteHttp = http.Client();
  String? Function()? _token;

  void conectar(SupabaseClient cliente) {
    _token = () => cliente.auth.currentSession?.accessToken;
  }

  // Inyección usada por la vista previa local y por las pruebas HTTP.
  void usarApi(String url, http.Client cliente, {String? Function()? token}) {
    _apiUrl = url.replaceFirst(RegExp(r'/$'), '');
    _clienteHttp = cliente;
    _token = token;
  }

  Future<List<Tratamiento>> delAnimal(String animalId) async {
    final respuesta = await _leer('tratamientos/$animalId', () => _pedir(
      'GET',
      '/api/tratamientos',
      consulta: {'fichaBovinaId': animalId},
      crudo: true,
    ));
    return _conPendientes(respuesta as List, animalId: animalId);
  }

  /// Tratamientos de los animales de la granja en una sola consulta (para Avisos).
  Future<List<Tratamiento>> deAnimales(List<Animal> animales) async {
    if (animales.isEmpty) return [];
    final ids = animales.map((a) => a.id).toSet();
    final respuesta = await _leer('tratamientos', () => _pedir('GET', '/api/tratamientos', crudo: true));
    return (await _conPendientes(respuesta as List)).where((t) => ids.contains(t.animalId)).toList();
  }

  // RF-07: suma las indicaciones guardadas en el celular y muestra los cierres y reemplazos pendientes.
  Future<List<Tratamiento>> _conPendientes(List filas, {String? animalId}) async {
    final locales = await Sincronizacion.instance.sinEnviar({'Tratamiento'}, animalId: animalId);
    final remotos = Sincronizacion.mezclar(filas, locales);
    final cambios = await Sincronizacion.instance.correccionesSinEnviar({'Finalización de tratamiento', 'Reemplazo de tratamiento'});
    final nuevas = [
      for (final c in cambios.values)
        if (c.tipo == 'Reemplazo de tratamiento')
          if (remotos.whereType<Map>().where((r) => r['id'] == c.recursoId).firstOrNull case final Map anterior)
            {
              ...({...c.cuerpo}..remove('version')..remove('fechaFinAnterior')..remove('motivoFinAnterior')),
              'id': c.id,
              'fichaBovinaId': anterior['fichaBovinaId'] ?? anterior['ficha_id'],
              'atencionClinicaId': anterior['atencionClinicaId'] ?? anterior['atencion_id'],
              'cuentaVeterinarioId': c.autorId,
              'anteriorId': c.recursoId,
              'sinSincronizar': true,
            },
    ];
    final corregidos = Sincronizacion.corregir(remotos, cambios, combinar: (o, c) => {
      ...o,
      'fechaFin': c['fechaFin'] ?? c['fechaFinAnterior'],
      'motivoFin': c['motivoFin'] ?? c['motivoFinAnterior'],
    });
    return [...corregidos, ...nuevas]
        .cast<Map>()
        .map((fila) => Tratamiento.fromMap(Map<String, dynamic>.from(fila)))
        .toList();
  }

  Future<List<Prevencion>> prevencionesDelAnimal(String animalId) async {
    final respuesta = await _leer('prevenciones/$animalId', () => _pedir(
      'GET',
      '/api/prevenciones',
      consulta: {'fichaBovinaId': animalId},
      crudo: true,
    ));
    return _prevenciones(respuesta as List, animalId: animalId);
  }

  /// Lee una vez la API y conserva solo las prevenciones de la granja activa.
  Future<List<Prevencion>> prevencionesDeAnimales(List<Animal> animales) async {
    if (animales.isEmpty) return [];
    final ids = animales.map((a) => a.id).toSet();
    final respuesta = await _leer('prevenciones', () => _pedir('GET', '/api/prevenciones', crudo: true));
    return (await _prevenciones(respuesta as List)).where((p) => ids.contains(p.animalId)).toList();
  }

  // RF-07: un control completado sin conexión se muestra Realizado mientras espera sincronizar.
  Future<List<Prevencion>> _prevenciones(List filas, {String? animalId}) async {
    final locales = await Sincronizacion.instance.controlesSinEnviar();
    final nuevas = [
      for (final p in await Sincronizacion.instance.sinEnviar({'Prevención'}, animalId: animalId))
        {'estado': 'Pendiente', ...p},
    ];
    return [
      for (final fila in Sincronizacion.mezclar(filas, nuevas).cast<Map>())
        Prevencion.fromMap({
          ...Map<String, dynamic>.from(fila),
          if (locales[fila['id']] case final Map<String, dynamic> control) ...{
            'estado': 'realizada',
            'resultado': control['resultado'],
            'fechaRealizacion': control['fechaRealizacion'],
            if (fila.containsKey('fecha_realizacion')) 'fecha_realizacion': control['fechaRealizacion'],
          },
        }),
    ];
  }

  // RF-07: con red guarda lo descargado; sin red usa la última copia del celular.
  Future<dynamic> _leer(String clave, Future<dynamic> Function() remoto) async {
    try {
      return await Sincronizacion.instance.leer('tratamientos/$clave', remoto);
    } on FalloTratamientos {
      rethrow;
    } catch (_) {
      throw const FalloTratamientos('Sin conexión y sin datos guardados en el celular para esta consulta.');
    }
  }

  String? _permiso(Animal animal) => animal.deBaja
      ? 'La ficha está dada de baja y no admite nuevos registros'
      : !Granjas.instance.sesionAdministradora && Granjas.instance.rol != RolMiembro.veterinario
      ? 'Solo el veterinario puede indicar tratamientos y prevención'
      : null;

  // Si hay una anterior, la API cierra esa versión y crea otra en una única
  // transacción. Nunca se sobrescribe la prescripción original.
  Future<String?> guardar({
    required Animal animal,
    required RegistroClinico atencion,
    required IndicacionTratamiento indicacion,
    Tratamiento? anterior,
    DateTime? fechaFin,
    String? motivoFin,
  }) async {
    final error = _permiso(animal) ?? indicacion.validar();
    if (error != null) return error;
    if (atencion.reproductivo ||
        atencion.anulado ||
        atencion.animalId != animal.id) {
      return 'Elegí una atención clínica vigente del mismo animal';
    }
    if (indicacion.inicio.isBefore(_dia(atencion.fecha))) {
      return 'El inicio no puede ser anterior a la atención';
    }
    if (anterior != null) {
      if (!anterior.vigente ||
          anterior.animalId != animal.id ||
          anterior.atencionId != atencion.id) {
        return 'La indicación ya no está vigente o pertenece a otra atención';
      }
      final cierre = _validarCierre(anterior, fechaFin, motivoFin, finalizar: false);
      if (cierre != null) return cierre;
      if (indicacion.inicio.isBefore(fechaFin!)) {
        return 'La nueva indicación no puede comenzar antes de la fecha de modificación';
      }
    }

    final datos = {
      ...indicacion.toMap(),
      if (anterior == null) ...{
        'fichaBovinaId': animal.id,
        'atencionClinicaId': atencion.id,
      } else ...{
        'id': const Uuid().v4(),
        'version': anterior.version,
        'fechaFinAnterior': fechaApi(fechaFin!),
        'motivoFinAnterior': motivoFin!.trim(),
      },
    };
    try {
      if (anterior == null) {
        // RF-07: una indicación nueva se guarda en el celular y se envía al haber conexión.
        await _guardarLocal('Tratamiento', '/api/tratamientos', animal, datos);
      } else {
        // El reemplazo usa la versión vista; si cambió, la API lo rechaza para revisarlo.
        await _guardarLocal('Reemplazo de tratamiento', '/api/tratamientos/${anterior.id}/reemplazar', animal, datos,
            recursoId: anterior.id);
      }
      return null;
    } on FalloTratamientos catch (e) {
      return e.mensaje;
    }
  }

  Future<void> _guardarLocal(String tipo, String ruta, Animal animal, Map<String, dynamic> datos, {String? recursoId}) async {
    try {
      await Sincronizacion.instance.guardar(
        recursoId: recursoId,
        tipo: tipo,
        ruta: ruta,
        cuerpo: datos,
        granjaId: Granjas.instance.seleccionada?.id ?? '',
        animalId: animal.id,
        descripcion: '$tipo · ${animal.arete}',
        enviar: (cuerpo) => _pedir('POST', ruta, cuerpo: cuerpo, crudo: true),
      );
    } on FalloTratamientos {
      rethrow;
    } catch (_) {
      throw const FalloTratamientos('No se pudo conectar con la API. Revisá la URL y tu conexión.');
    }
  }

  String? _validarCierre(
    Tratamiento anterior,
    DateTime? fecha,
    String? motivo, {
    required bool finalizar,
  }) {
    final operacion = finalizar ? 'finalización' : 'modificación';
    if (fecha == null || (motivo?.trim().isEmpty ?? true)) {
      return 'Ingresá la fecha y el motivo de $operacion';
    }
    final hoy = _dia(DateTime.now());
    if (fecha.isBefore(anterior.inicio) || fecha.isAfter(hoy)) {
      return 'La fecha de $operacion debe estar entre el inicio del tratamiento y hoy';
    }
    if (motivo!.trim().length > 500) {
      return 'El motivo admite hasta 500 caracteres';
    }
    return null;
  }

  Future<String?> finalizar({
    required Animal animal,
    required Tratamiento tratamiento,
    required DateTime fecha,
    required String motivo,
  }) async {
    final error =
        _permiso(animal) ?? _validarCierre(tratamiento, fecha, motivo, finalizar: true);
    if (error != null) return error;
    if (!tratamiento.vigente || tratamiento.animalId != animal.id) {
      return 'La indicación ya no está vigente';
    }
    try {
      // RF-07: el cierre también se guarda en el celular y se envía con la versión vista.
      await _guardarLocal('Finalización de tratamiento', '/api/tratamientos/${tratamiento.id}/finalizar', animal, {
        'version': tratamiento.version,
        'fechaFin': fechaApi(fecha),
        'motivoFin': motivo.trim(),
      }, recursoId: tratamiento.id);
      return null;
    } on FalloTratamientos catch (e) {
      return e.mensaje;
    }
  }

  Future<String?> programar({
    required Animal animal,
    required String tipo,
    required String nombre,
    required DateTime fecha,
    double? dosis,
    String? unidad,
  }) async {
    final error = _permiso(animal);
    if (error != null) return error;
    // F5: vacuna y desparasitación exigen dosis y unidad de la lista.
    final conDosis = tipo != 'Control';
    if (conDosis && (dosis == null || !dosis.isFinite || dosis <= 0 || unidadValida(unidad) == null)) {
      return 'Indicá la dosis y la unidad de la prevención';
    }
    if (!tiposPrevencion.containsKey(tipo) ||
        nombre.trim().isEmpty ||
        nombre.trim().length > 200) {
      return 'Elegí el tipo e ingresá un nombre de hasta 200 caracteres';
    }
    if (fecha.isBefore(_dia(DateTime.now()))) {
      return 'La fecha programada no puede ser anterior a hoy';
    }
    try {
      await _guardarLocal('Prevención', '/api/prevenciones', animal, {
        'fichaBovinaId': animal.id,
        'tipo': tipo,
        'nombre': nombre.trim(),
        'fechaProgramada': fechaApi(fecha),
        if (conDosis) 'dosis': dosis,
        if (conDosis) 'unidad': unidadValida(unidad),
      });
      return null;
    } on FalloTratamientos catch (e) {
      return e.mensaje;
    }
  }

  // F5: dosis de una prevención anterior; usa la versión vista, por eso requiere conexión.
  Future<String?> indicarDosis({
    required Animal animal,
    required Prevencion prevencion,
    required double dosis,
    required String unidad,
  }) async {
    final error = _permiso(animal);
    if (error != null) return error;
    if (prevencion.animalId != animal.id || !prevencion.faltaDosis) {
      return 'Elegí una vacuna o desparasitación pendiente sin dosis';
    }
    final medida = unidadValida(unidad);
    if (!dosis.isFinite || dosis <= 0 || dosis > 9999999.999 || medida == null) {
      return 'Indicá una dosis positiva y una unidad de la lista';
    }
    try {
      await _pedir('POST', '/api/prevenciones/${prevencion.id}/indicar-dosis', cuerpo: {
        'version': prevencion.version,
        'dosis': dosis,
        'unidad': medida,
      });
      return null;
    } on FalloTratamientos catch (e) {
      return e.mensaje;
    }
  }

  Future<String?> completarControl({
    required Animal animal,
    required Prevencion prevencion,
    required String resultado,
    required DateTime fecha,
  }) async {
    final error = _permiso(animal);
    if (error != null) return error;
    if (prevencion.animalId != animal.id ||
        !prevencion.pendiente ||
        !prevencion.esControl) {
      return 'Elegí un control pendiente del mismo animal';
    }
    if (resultado.trim().isEmpty || resultado.trim().length > 1000) return 'Ingresá un resultado de hasta 1000 caracteres';
    final fechaInvalida = validarFechaDelAnimal(animal, fecha, que: 'La fecha de realización');
    if (fechaInvalida != null) return fechaInvalida;
    if (fecha.isAfter(DateTime.now())) {
      return 'La realización no puede estar en el futuro';
    }
    try {
      // RF-07: el resultado queda en el celular y se envía al volver la conexión.
      await _guardarLocal('Control', '/api/prevenciones/${prevencion.id}/completar-con-resultado', animal, {
        'version': prevencion.version,
        'resultado': resultado.trim(),
        'fechaRealizacion': fecha.toUtc().toIso8601String(),
      });
      return null;
    } on FalloTratamientos catch (e) {
      return e.mensaje;
    }
  }

  Future<dynamic> _pedir(
    String metodo,
    String ruta, {
    Map<String, String>? consulta,
    Map<String, dynamic>? cuerpo,
    bool crudo = false,
  }) async {
    final token = _token?.call();
    if (token == null || token.isEmpty) {
      throw const FalloTratamientos(
        'Iniciá sesión antes de usar Tratamientos y prevención',
      );
    }
    final url = Uri.parse('$_apiUrl$ruta').replace(queryParameters: consulta);
    final pedido = http.Request(metodo, url)
      ..headers.addAll({
        'authorization': 'Bearer $token',
        'accept': 'application/json',
        if (cuerpo != null) 'content-type': 'application/json',
      });
    if (cuerpo != null) pedido.body = jsonEncode(cuerpo);
    try {
      final respuesta = await http.Response.fromStream(
        await _clienteHttp.send(pedido).timeout(const Duration(seconds: 60)),
      );
      if (respuesta.statusCode >= 500) throw const ServidorNoDisponible();
      if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
        throw FalloTratamientos(_mensajeRespuesta(respuesta));
      }
      if (respuesta.body.trim().isEmpty) return null;
      return jsonDecode(respuesta.body);
    } on FalloTratamientos {
      rethrow;
    } catch (error) {
      // RF-07: sin red el fallo sigue tal cual para guardar en el celular o leer la copia local.
      if (crudo && Sincronizacion.sinConexion(error)) rethrow;
      throw const FalloTratamientos(
        'No se pudo conectar con la API. Revisá la URL y tu conexión.',
      );
    }
  }

  String _mensajeRespuesta(http.Response respuesta) {
    try {
      final datos = jsonDecode(respuesta.body);
      if (datos is Map && datos['error'] is String) {
        return datos['error'] as String;
      }
    } catch (_) {}
    return switch (respuesta.statusCode) {
      401 => 'Tu sesión venció. Volvé a iniciar sesión.',
      403 => 'Tu sesión o rol no permite esta operación.',
      409 => 'La indicación cambió. Actualizá el historial antes de reintentar',
      503 => 'El módulo todavía no está habilitado en la API.',
      _ => 'No se confirmó la operación. Actualizá el historial antes de reintentar',
    };
  }

  DateTime _dia(DateTime fecha) => DateTime(fecha.year, fecha.month, fecha.day);
}

class FalloTratamientos implements Exception {
  const FalloTratamientos(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}
