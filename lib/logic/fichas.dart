import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/animal.dart';
import '../models/miembro.dart';
import 'sincronizacion.dart';
import 'granjas.dart';
import 'validaciones.dart';

// 1. Acceso único a las fichas del ganado (Singleton + Facade).
//    Con API_URL configurada usa la API web (ASP.NET Core en Render); si no, Supabase directo.
class Fichas {
  Fichas._();
  static final instance = Fichas._();

  SupabaseClient? _cliente;
  http.Client _http = http.Client();
  String _api = const String.fromEnvironment('API_URL');

  @visibleForTesting
  set cliente(SupabaseClient valor) => _cliente = valor;

  // 2. Para las pruebas: dirección y cliente HTTP de la API.
  @visibleForTesting
  void usarApi(String direccion, http.Client cliente) {
    _api = direccion;
    _http = cliente;
  }

  void conectar(SupabaseClient valor) => _cliente = valor;

  bool get _conApi => _api.isNotEmpty;

  SupabaseClient get _db {
    final cliente = _cliente;
    if (cliente == null) throw Exception('La app no está configurada');
    return cliente;
  }

  // 3. Fichas de la granja actual, con o sin las dadas de baja.
  Future<List<Animal>> deLaGranja({bool conBajas = false}) async {
    if (_conApi) {
      // RF-07: con red guarda la lista en el celular; sin red usa la última copia.
      final granja = Granjas.instance.actual.id;
      final filas = await Sincronizacion.instance.leer('fichas/$granja',
          () async => jsonDecode((await _pedir('GET', '', consulta: {'granjaId': granja})).body)) as List;
      final visibles = await _conPendientes(filas);
      final animales = [for (final fila in visibles) Animal.desdeApi(fila)];
      return conBajas ? animales : animales.where((a) => !a.deBaja).toList();
    }
    var consulta = _db.from('fichas_bovinas').select().eq('granja_id', Granjas.instance.actual.id);
    if (!conBajas) consulta = consulta.isFilter('fecha_baja', null);
    final filas = await consulta.order('identificacion');
    return filas.map(Animal.fromMap).toList();
  }

  // 4. Animales activos: los que admiten nuevos registros.
  Future<List<Animal>> activos() => deLaGranja();

  Future<Animal> porId(String id) async {
    if (_conApi) {
      final filas = await deLaGranja(conBajas: true);
      return filas.firstWhere((a) => a.id == id);
    }
    return Animal.fromMap(await _db.from('fichas_bovinas').select().eq('id', id).single());
  }

  // RF-07: altas, cambios de etapa, edición y baja usan la misma cola durable.
  Future<String?> crear(Animal animal) => _guardar(
    api: () => _escribir('Ficha', 'POST', '', animal, {...animal.paraApi(), 'granjaId': Granjas.instance.actual.id}, nueva: true),
    supabase: () => _db.from('fichas_bovinas').insert({...animal.datosGenerales(), 'granja_id': Granjas.instance.actual.id}),
  );

  Future<String?> actualizar(Animal animal) async {
    if (!Granjas.instance.sesionAdministradora && Granjas.instance.rol == RolMiembro.veterinario) return 'El veterinario solo puede editar la etapa';
    if (!Granjas.instance.sesionAdministradora && Granjas.instance.rol == RolMiembro.trabajador) {
      try {
        if ((await porId(animal.id)).etapa != animal.etapa) return 'El trabajador no puede cambiar la etapa';
      } on Exception { return 'No se pudo comprobar la etapa actual'; }
    }
    return _guardar(
      api: () => _escribir('Edición de ficha', 'PUT', '/${animal.id}', animal, {...animal.paraApi(), 'version': animal.version}),
      supabase: () => _db.from('fichas_bovinas').update(animal.datosGenerales()).eq('id', animal.id),
    );
  }

  Future<String?> actualizarEtapa(Animal animal, Etapa etapa) {
    if (animal.deBaja || (!Granjas.instance.sesionAdministradora && Granjas.instance.rol == RolMiembro.trabajador)) {
      return Future.value('Solo el dueño o veterinario pueden cambiar la etapa de una ficha activa');
    }
    return _guardar(
      api: () => _escribir('Etapa de ficha', 'PATCH', '/${animal.id}/etapa', animal, {'etapa': etapa.etiqueta, 'version': animal.version}),
      supabase: () => _db.from('fichas_bovinas').update({'etapa': etapa.name}).eq('id', animal.id),
    );
  }

  Future<String?> darDeBaja(Animal animal, DateTime fecha, String motivo) {
    // 5.1. La baja no puede ser anterior al nacimiento ni tener un motivo fuera de 3 a 500 caracteres.
    final invalido = validarFechaDelAnimal(animal, fecha, que: 'La fecha de baja') ??
        validarLargo(motivo, 500, minimo: 3, campo: 'El motivo');
    if (invalido != null) return Future.value(invalido);
    final dia = fecha.toIso8601String().substring(0, 10);
    return _guardar(
      api: () => _escribir('Baja de ficha', 'DELETE', '/${animal.id}', animal,
        {'version': animal.version}, consulta: {'motivo': motivo.trim(), 'fecha': dia, 'version': '${animal.version}'}),
      supabase: () => _db.from('fichas_bovinas').update({'fecha_baja': dia, 'motivo_baja': motivo.trim()}).eq('id', animal.id),
    );
  }

  Future<void> _escribir(String tipo, String metodo, String ruta, Animal animal, Map<String, dynamic> datos,
      {bool nueva = false, Map<String, String>? consulta}) async {
    final id = nueva ? (animal.id.isEmpty ? const Uuid().v4() : animal.id) : animal.id;
    final direccion = Uri(path: '/api/fichasbovinas$ruta', queryParameters: consulta).toString();
    await Sincronizacion.instance.guardar(
      tipo: tipo, metodo: metodo, ruta: direccion,
      recursoId: nueva ? null : id,
      cuerpo: {...datos, if (nueva) 'id': id},
      granjaId: Granjas.instance.actual.id, animalId: id, descripcion: '$tipo · ${animal.arete}',
      enviar: (cuerpo) => _pedir(metodo, ruta, cuerpo: cuerpo, consulta: consulta),
    );
  }

  // Los datos pendientes se muestran incluso al reiniciar; nunca se mezclan granjas.
  Future<List<Map<String, dynamic>>> _conPendientes(List filas) async {
    final resultado = {for (final fila in filas) '${fila['id']}': Map<String, dynamic>.from(fila as Map)};
    final registros = (await Sincronizacion.instance.registros()).reversed;
    for (final p in registros) {
      if (p.granjaId != Granjas.instance.actual.id || !p.tipo.endsWith('ficha') && p.tipo != 'Ficha' || p.estado == EstadoRegistro.rechazado) continue;
      final actual = resultado[p.animalId];
      if (p.tipo == 'Ficha') {
        resultado.putIfAbsent(p.animalId, () => {...p.cuerpo, 'version': 1, 'fechaBaja': null, 'sinSincronizar': p.porEnviar});
      } else if (actual != null) {
        final version = (p.cuerpo['version'] as int? ?? 1) + 1;
        if ((actual['version'] as int? ?? 1) >= version) continue;
        final cambios = {...p.cuerpo}..remove('version');
        if (p.tipo == 'Baja de ficha') {
          final q = Uri.parse(p.ruta).queryParameters;
          cambios.addAll({'fechaBaja': q['fecha'], 'motivoBaja': q['motivo']});
        }
        resultado[p.animalId] = {...actual, ...cambios, 'version': version, 'sinSincronizar': p.porEnviar};
      }
    }
    return resultado.values.toList();
  }

  // 6. Pide a la API con el token de la sesión; un rechazo se lanza como ErrorApi.
  Future<http.Response> _pedir(String metodo, String ruta,
      {Map<String, String>? consulta, Map<String, dynamic>? cuerpo}) async {
    final direccion = Uri.parse('$_api/api/fichasbovinas$ruta').replace(queryParameters: consulta);
    final pedido = http.Request(metodo, direccion)
      ..headers['Authorization'] = 'Bearer ${_cliente?.auth.currentSession?.accessToken ?? ''}'
      ..headers['Content-Type'] = 'application/json';
    if (cuerpo != null) pedido.body = jsonEncode(cuerpo);
    // 7. El plan gratuito de Render tarda en despertar; se le da hasta un minuto.
    final respuesta = await http.Response.fromStream(await _http.send(pedido).timeout(const Duration(seconds: 60)));
    if (respuesta.statusCode >= 500) throw const ServidorNoDisponible();
    if (respuesta.statusCode >= 400) throw ErrorApi(respuesta.statusCode, utf8.decode(respuesta.bodyBytes));
    return respuesta;
  }

  // 8. Devuelve null o el mensaje de error.
  Future<String?> _guardar({required Future<Object?> Function() api, required Future<void> Function() supabase}) async {
    try {
      await (_conApi ? api() : supabase());
      return null;
    } on ErrorApi catch (e) {
      return switch (e.estado) {
        401 => 'Tu sesión venció. Volvé a iniciar sesión',
        403 => 'Tu rol no permite este cambio',
        409 => 'La ficha cambió. Actualizá sus datos antes de volver a guardar',
        400 when e.cuerpo.contains('ya existe') => 'Ya existe un animal con esa identificación en esta granja',
        400 => _mensajeValidacion(e.cuerpo),
        _ => 'No se pudo guardar la ficha',
      };
    } on PostgrestException catch (e) {
      return switch (e.code) {
        '23505' => 'Ya existe un animal con esa identificación en esta granja',
        '42501' => 'Tu rol no permite este cambio',
        _ => 'No se pudo guardar la ficha',
      };
    } on Exception {
      return 'No se pudo conectar. Revisa tu internet';
    }
  }

  String _mensajeValidacion(String cuerpo) {
    try {
      final datos = jsonDecode(cuerpo);
      if (datos is Map && datos['error'] is String) return datos['error'] as String;
      if (datos is String) return datos;
    } on FormatException { /* Respuesta sin JSON. */ }
    return 'Revisá los datos de la ficha antes de guardar';
  }
}

// 9. Respuesta de error de la API.
class ErrorApi implements Exception {
  const ErrorApi(this.estado, this.cuerpo);
  final int estado;
  final String cuerpo;
}
