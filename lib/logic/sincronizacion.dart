import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../patrones/command/pendiente.dart';
import '../patrones/command/receptor_api.dart';

export '../patrones/command/comando_sanitario.dart';
export '../patrones/command/pendiente.dart';
export '../patrones/command/receptor_api.dart';

// Se conserva para reintentar, pero no se confunde con una pérdida de internet.
class ServidorNoDisponible implements Exception {
  const ServidorNoDisponible();
  @override
  String toString() => 'El servidor no está disponible por el momento';
}

class SinDatosDescargados implements Exception {
  const SinDatosDescargados();
  @override
  String toString() => 'Conectate una vez para descargar los datos de tu cuenta';
}

// 1. y 2. Estados del registro y participantes del Command: lib/patrones/command/.

// 3. Dónde se guardan pendientes y copias descargadas (SQLite en la app, memoria en las pruebas).
abstract class AlmacenLocal {
  Future<void> guardar(Pendiente pendiente);
  Future<List<Pendiente>> todos();
  Future<void> borrar(String id);
  Future<void> guardarCopia(String clave, String json);
  Future<String?> leerCopia(String clave);
}

class AlmacenSqlite implements AlmacenLocal {
  AlmacenSqlite._(this._db);
  final Database _db;

  static Future<AlmacenSqlite> abrir() async {
    final db = await openDatabase(
      p.join(await getDatabasesPath(), 'vetlink_local.db'),
      version: 2,
      onCreate: (db, _) async {
        await db.execute('''create table pendientes (
          id text primary key, tipo text not null, ruta text not null, cuerpo text not null,
          granja_id text not null, animal_id text not null, autor_id text not null, descripcion text not null,
          metodo text not null default 'POST', recurso_id text,
          estado text not null, intentos integer not null default 0, error text,
          creado_en text not null, sincronizado_en text)''');
        await db.execute('create table copias (clave text primary key, datos text not null, guardado_en text not null)');
      },
      // 3.1. Versión 2: las correcciones guardan su método y el registro que corrigen.
      onUpgrade: (db, anterior, _) async {
        if (anterior < 2) {
          await db.execute("alter table pendientes add column metodo text not null default 'POST'");
          await db.execute('alter table pendientes add column recurso_id text');
        }
      },
    );
    return AlmacenSqlite._(db);
  }

  @override
  Future<void> guardar(Pendiente pendiente) =>
      _db.insert('pendientes', pendiente.aFila(), conflictAlgorithm: ConflictAlgorithm.replace);

  @override
  Future<List<Pendiente>> todos() async =>
      (await _db.query('pendientes', orderBy: 'creado_en')).map(Pendiente.desdeFila).toList();

  @override
  Future<void> borrar(String id) => _db.delete('pendientes', where: 'id = ?', whereArgs: [id]);

  @override
  Future<void> guardarCopia(String clave, String json) => _db.insert(
        'copias',
        {'clave': clave, 'datos': json, 'guardado_en': DateTime.now().toIso8601String()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  @override
  Future<String?> leerCopia(String clave) async {
    final filas = await _db.query('copias', where: 'clave = ?', whereArgs: [clave]);
    return filas.isEmpty ? null : filas.first['datos'] as String;
  }
}

class AlmacenMemoria implements AlmacenLocal {
  final _pendientes = <String, Pendiente>{};
  final _copias = <String, String>{};

  @override
  Future<void> guardar(Pendiente pendiente) async => _pendientes[pendiente.id] = pendiente;
  @override
  Future<List<Pendiente>> todos() async =>
      _pendientes.values.toList()..sort((a, b) => a.creadoEn.compareTo(b.creadoEn));
  @override
  Future<void> borrar(String id) async => _pendientes.remove(id);
  @override
  Future<void> guardarCopia(String clave, String json) async => _copias[clave] = json;
  @override
  Future<String?> leerCopia(String clave) async => _copias[clave];
}

// 4. RF-07 (Singleton + Facade): guarda primero en el celular y sincroniza con la API al haber conexión.
class Sincronizacion {
  Sincronizacion._();
  static final instance = Sincronizacion._();

  AlmacenLocal? _almacen;
  http.Client _http = http.Client();
  String _api = const String.fromEnvironment('API_URL');
  String? Function() _token = () => null;
  String? Function() _cuenta = () => null;
  StreamSubscription<List<ConnectivityResult>>? _red;
  Timer? _reloj;
  Future<void>? _apertura;
  bool _sincronizando = false;
  // El temporizador no debe reenviar un registro que el formulario está enviando.
  final Set<String> _enviandoDesdeFormulario = {};

  // 5. Avisa a las pantallas cuando cambia algún pendiente.
  final cambios = ValueNotifier<int>(0);
  DateTime? ultimaSincronizacion;
  EstadoRegistro? ultimoEstado;
  String? ultimoMotivoPendiente;

  bool get activa => _almacen != null;

  // 6.2. Con la app cerrada: abre la base local y envía una vez, sin escuchar la red ni programar reintentos.
  Future<void> enviarPendientes(SupabaseClient cliente) async {
    _token = () => cliente.auth.currentSession?.accessToken;
    _cuenta = () => cliente.auth.currentUser?.id;
    _apertura ??= _abrir();
    await _apertura;
    await sincronizar();
  }

  // 6. Al abrir la app: base local, escucha de la red y reintento cada 30 segundos.
  Future<void> iniciar(SupabaseClient cliente) async {
    _token = () => cliente.auth.currentSession?.accessToken;
    _cuenta = () => cliente.auth.currentUser?.id;
    _apertura ??= _abrir();
    await _apertura;
    if (_almacen == null) return; // Sin SQLite (por ejemplo, en escritorio) la app sigue funcionando en línea.
    _red ??= Connectivity().onConnectivityChanged.listen((estado) {
      if (!estado.contains(ConnectivityResult.none)) sincronizar();
    });
    _reloj ??= Timer.periodic(const Duration(seconds: 30), (_) => sincronizar());
    unawaited(sincronizar());
  }

  Future<void> _abrir() async {
    try {
      _almacen ??= await AlmacenSqlite.abrir();
    } on Exception {
      _almacen = null;
    }
  }

  // 6.1. Las lecturas y guardados del arranque esperan a que la base local esté abierta.
  Future<void> _listo() async => await _apertura;

  @visibleForTesting
  void usar({AlmacenLocal? almacen, http.Client? cliente, String? api, String? Function()? token, String? Function()? cuenta}) {
    _almacen = almacen;
    if (cliente != null) _http = cliente;
    if (api != null) _api = api;
    if (token != null) _token = token;
    if (cuenta != null) _cuenta = cuenta;
    ultimoEstado = null;
    ultimoMotivoPendiente = null;
  }

  // 7. Fallos que indican falta de conexión (no un rechazo del servidor).
  static bool sinConexion(Object error) =>
      error is SocketException || error is http.ClientException || error is TimeoutException ||
      error is AuthRetryableFetchException || error is ServidorNoDisponible;

  // 8. Guardar un registro sanitario: queda en el celular y se envía; sin red queda "Guardado en el dispositivo".
  Future<EstadoRegistro> guardar({
    required String tipo,
    required String ruta,
    required Map<String, dynamic> cuerpo,
    required String granjaId,
    required String animalId,
    required String descripcion,
    required Future<void> Function(Map<String, dynamic> cuerpo) enviar,
    String metodo = 'POST',
    String? recursoId,
  }) async {
    // 8.1. Un registro nuevo lleva su id en el cuerpo; una corrección usa un id propio y no lo envía.
    ultimoMotivoPendiente = null;
    final idPendiente = recursoId == null ? (cuerpo['id'] ?? const Uuid().v4()) as String : const Uuid().v4();
    final datos = recursoId == null ? {...cuerpo, 'id': idPendiente} : cuerpo;
    await _listo();
    final almacen = _almacen;
    if (almacen == null) {
      await enviar(datos);
      return ultimoEstado = EstadoRegistro.sincronizado;
    }
    final pendiente = Pendiente(
      id: idPendiente,
      metodo: metodo,
      recursoId: recursoId,
      tipo: tipo,
      ruta: ruta,
      cuerpo: datos,
      granjaId: granjaId,
      animalId: animalId,
      autorId: _cuenta() ?? '',
      descripcion: descripcion,
    );
    final anteriores = (await almacen.todos()).where((p) => p.porEnviar && p.autorId == pendiente.autorId && p.animalId == animalId).toList();
    _enviandoDesdeFormulario.add(pendiente.id);
    try {
      await almacen.guardar(pendiente);
      _avisar();
      // Primero se envía la ficha o indicación de la que dependen los siguientes registros.
      if (anteriores.isNotEmpty) return ultimoEstado = EstadoRegistro.guardadoEnDispositivo;
      try {
        await enviar(datos);
        pendiente
          ..estado = EstadoRegistro.sincronizado
          ..sincronizadoEn = DateTime.now();
        await almacen.guardar(pendiente);
        _avisar();
        return ultimoEstado = EstadoRegistro.sincronizado;
      } catch (error) {
        if (sinConexion(error)) {
          ultimoMotivoPendiente = error is ServidorNoDisponible
              ? 'El servidor no está disponible por el momento.'
              : 'No se pudo confirmar el envío por la conexión.';
          pendiente.error = ultimoMotivoPendiente;
          await almacen.guardar(pendiente);
          return ultimoEstado = EstadoRegistro.guardadoEnDispositivo;
        }
        // 9. Con conexión y datos rechazados: no se guarda nada; la pantalla muestra el error para corregirlo.
        await almacen.borrar(pendiente.id);
        _avisar();
        rethrow;
      }
    } finally {
      _enviandoDesdeFormulario.remove(pendiente.id);
    }
  }

  // 10. Invocador: ejecuta en orden los comandos de la cuenta actual; un mismo id nunca se duplica en el servidor.
  Future<void> sincronizar() async {
    final almacen = _almacen;
    final cuenta = _cuenta();
    final token = _token();
    if (almacen == null || _sincronizando || cuenta == null || token == null || _api.isEmpty) return;
    _sincronizando = true;
    final api = ReceptorApi(_http, _api, token);
    try {
      for (final pendiente in await almacen.todos()) {
        if (!pendiente.porEnviar || pendiente.autorId != cuenta) continue;
        // Se mantiene el orden: los registros posteriores pueden depender de este.
        if (_enviandoDesdeFormulario.contains(pendiente.id)) break;
        final http.Response respuesta;
        try {
          respuesta = await pendiente.ejecutar(api);
        } catch (error) {
          if (!sinConexion(error)) rethrow;
          pendiente
            ..estado = EstadoRegistro.pendiente
            ..intentos += 1;
          await almacen.guardar(pendiente);
          break; // Sin red: se reintenta al volver la conexión.
        }
        final estado = respuesta.statusCode;
        if (estado == 401) break; // Sesión vencida: se reintenta al volver a iniciar sesión.
        pendiente.intentos += 1;
        // 11.1. Un control ya cambiado da 409: solo cuenta como enviado si el servidor tiene este mismo resultado.
        if (estado == 409 && pendiente.tipo == 'Control') {
          final coincide = await _controlRegistrado(api, pendiente);
          pendiente
            ..estado = coincide ? EstadoRegistro.sincronizado : EstadoRegistro.rechazado
            ..sincronizadoEn = coincide ? DateTime.now() : null
            ..error = coincide ? null : 'Otra persona actualizó este control antes de sincronizar. Revisalo en Avisos.';
        } else if (estado == 409 && pendiente.esCorreccion) {
          // Una respuesta perdida se confirma leyendo la versión y los datos;
          // un conflicto real se conserva para revisión y nunca se sobrescribe.
          final coincide = await _mismoCambio(api, pendiente);
          pendiente
            ..estado = coincide ? EstadoRegistro.sincronizado : EstadoRegistro.rechazado
            ..sincronizadoEn = coincide ? DateTime.now() : null
            ..error = coincide ? null : 'El registro cambió en el servidor antes de enviar la corrección. Revisalo y volvé a corregir.';
        } else if (estado >= 200 && estado < 300 || estado == 409 && await _mismoRegistro(api, pendiente)) {
          // 11. 409: el registro ya estaba en el servidor por un envío anterior.
          pendiente
            ..estado = EstadoRegistro.sincronizado
            ..sincronizadoEn = DateTime.now()
            ..error = null;
        } else if (estado == 400 || estado == 403 || estado == 404 || estado == 409) {
          // 12. Sin autorización o datos inválidos: se conserva con aviso y no se reasigna a otra granja.
          pendiente
            ..estado = EstadoRegistro.rechazado
            ..error = _mensaje(respuesta);
        } else {
          pendiente.estado = EstadoRegistro.pendiente;
          pendiente.error = 'El servidor no confirmó el envío. El registro sigue pendiente en este dispositivo.';
        }
        await almacen.guardar(pendiente);
        if (pendiente.estado != EstadoRegistro.sincronizado) break;
      }
      ultimaSincronizacion = DateTime.now();
      await _limpiar(almacen);
    } finally {
      _sincronizando = false;
      _avisar();
    }
  }

  Future<bool> _mismoRegistro(ReceptorApi api, Pendiente p) async {
    // Solo un alta con el mismo UUID y los mismos datos puede reconciliar un 409.
    if (p.esCorreccion || p.metodo != 'POST') return false;
    try {
      final respuesta = await api.consultar('${p.ruta}/${p.id}');
      if (respuesta.statusCode != 200) return false;
      final remoto = jsonDecode(respuesta.body);
      if (remoto is! Map || remoto['id'] != p.id) return false;
      for (final e in p.cuerpo.entries) {
        if (e.key == 'id' || e.key.startsWith('cuenta')) continue;
        final a = remoto[e.key], b = e.value;
        if (a is String && b is String) {
          final da = DateTime.tryParse(a), db = DateTime.tryParse(b);
          if (da != null && db != null && da.isAtSameMomentAs(db)) continue;
          if (a.toLowerCase() == b.toLowerCase()) continue;
        }
        if (a != b) return false;
      }
      return true;
    } catch (_) { return false; }
  }

  Future<bool> _mismoCambio(ReceptorApi api, Pendiente p) async {
    final version = p.cuerpo['version'];
    if (version is! int) return false;
    final ruta = RegExp(r'^(/api/[^/]+/[^/?]+)').firstMatch(p.ruta)?.group(1);
    if (ruta == null) return false;
    try {
      final respuesta = await api.consultar(ruta);
      if (respuesta.statusCode != 200) return false;
      final remoto = jsonDecode(respuesta.body);
      if (remoto is! Map || remoto['version'] != version + 1) return false;
      final esperado = {...p.cuerpo}..remove('version')..remove('motivo');
      if (p.tipo == 'Baja de ficha') {
        final consulta = Uri.parse(p.ruta).queryParameters;
        esperado.addAll({'fechaBaja': consulta['fecha'], 'motivoBaja': consulta['motivo']});
      }
      var comparados = 0;
      for (final campo in esperado.entries) {
        if (campo.key.startsWith('cuenta')) continue;
        final a = remoto[campo.key], b = campo.value;
        if (a is String && b is String) {
          final da = DateTime.tryParse(a), db = DateTime.tryParse(b);
          if (da != null && db != null && da.isAtSameMomentAs(db)) { comparados++; continue; }
          if (a.toLowerCase() == b.toLowerCase()) { comparados++; continue; }
        }
        if (a != b) return false;
        comparados++;
      }
      return comparados > 0;
    } catch (_) { return false; }
  }

  Future<bool> _controlRegistrado(ReceptorApi api, Pendiente pendiente) async {
    final id = RegExp(r'/prevenciones/([^/]+)/').firstMatch(pendiente.ruta)?.group(1);
    if (id == null) return false;
    try {
      final respuesta = await api.consultar('/api/prevenciones/$id');
      if (respuesta.statusCode != 200) return false;
      final datos = jsonDecode(respuesta.body);
      return datos is Map &&
          '${datos['estado']}'.toLowerCase() == 'realizada' &&
          '${datos['resultado'] ?? ''}'.trim() == '${pendiente.cuerpo['resultado'] ?? ''}'.trim();
    } catch (_) {
      return false;
    }
  }

  // 13.1. Controles completados en el celular que todavía no llegaron al servidor, por id de prevención.
  Future<Map<String, Map<String, dynamic>>> controlesSinEnviar() async => {
    for (final p in await registros())
      if (p.porEnviar && p.tipo == 'Control')
        if (RegExp(r'/prevenciones/([^/]+)/').firstMatch(p.ruta)?.group(1) case final String id) id: p.cuerpo,
  };

  // 13.2. Registros nuevos que siguen en el celular, con el formato de la API, para mostrarlos en las listas.
  Future<List<Map<String, dynamic>>> sinEnviar(Set<String> tipos, {String? animalId}) async => [
    for (final p in await registros())
      if (p.porEnviar && !p.esCorreccion && tipos.contains(p.tipo) && (animalId == null || p.animalId == animalId))
        {
          'cuentaVeterinarioId': p.autorId,
          'anulado': false,
          'version': 1,
          ...p.cuerpo,
          'sinSincronizar': true,
        },
  ];

  // 13.4. Correcciones que siguen en el celular, por id del registro corregido.
  Future<Map<String, Pendiente>> correccionesSinEnviar(Set<String> tipos) async => {
    for (final p in await registros())
      if (p.porEnviar && p.esCorreccion && tipos.contains(p.tipo)) p.recursoId!: p,
  };

  // 13.5. Muestra los datos corregidos sobre el registro descargado mientras la corrección espera.
  static List<dynamic> corregir(List<dynamic> remotos, Map<String, Pendiente> correcciones,
      {Map<String, dynamic> Function(Map<String, dynamic> original, Map<String, dynamic> cuerpo)? combinar}) {
    final resultado = <dynamic>[];
    for (final r in remotos) {
      final c = r is Map ? correcciones[r['id']] : null;
      if (c == null) {
        resultado.add(r);
        continue;
      }
      final original = Map<String, dynamic>.from(r as Map);
      final cuerpo = {...c.cuerpo}..remove('motivo')..remove('version');
      resultado.add({...(combinar?.call(original, c.cuerpo) ?? {...original, ...cuerpo}), 'id': r['id'], 'sinSincronizar': true});
    }
    return resultado;
  }

  // 13.3. Une lo descargado con lo pendiente sin repetir un mismo id.
  static List<dynamic> mezclar(List<dynamic> remotos, List<Map<String, dynamic>> locales) {
    final ids = {for (final r in remotos) if (r is Map) r['id']};
    return [...remotos, ...locales.where((l) => !ids.contains(l['id']))];
  }

  // F7: los sincronizados de más de 30 días se borran para que la base local no crezca sin límite.
  Future<void> _limpiar(AlmacenLocal almacen) async {
    final limite = DateTime.now().subtract(const Duration(days: 30));
    for (final p in await almacen.todos()) {
      if (p.estado == EstadoRegistro.sincronizado && (p.sincronizadoEn ?? p.creadoEn).isBefore(limite)) {
        await almacen.borrar(p.id);
      }
    }
  }

  // F8: atenciones del animal que siguen en el celular sin sincronizar.
  Future<int> atencionesSinEnviar(String animalId) async =>
      (await registros()).where((p) => p.porEnviar && p.animalId == animalId && p.tipo == 'Clínica').length;

  // 13. Lista para la pantalla Sincronización (solo los registros de la cuenta actual).
  Future<List<Pendiente>> registros() async {
    await _listo();
    final cuenta = _cuenta();
    final todos = await _almacen?.todos() ?? const <Pendiente>[];
    return todos.where((p) => p.autorId == cuenta).toList().reversed.toList();
  }

  Future<int> porEnviar() async => (await registros()).where((p) => p.porEnviar).length;

  // 14. Descartar un rechazado después de revisarlo.
  Future<void> descartar(Pendiente pendiente) async {
    await _almacen?.borrar(pendiente.id);
    _avisar();
  }

  // 15. Lecturas con copia local: con red guarda lo descargado; sin red devuelve la última copia.
  Future<dynamic> leer(String clave, Future<dynamic> Function() remoto, {bool soloCopia = false}) async {
    await _listo();
    final almacen = _almacen;
    final llave = '${_cuenta() ?? ''}:$clave';
    if (soloCopia) {
      final copia = await almacen?.leerCopia(llave);
      if (copia == null) throw const SinDatosDescargados();
      return jsonDecode(copia);
    }
    try {
      final datos = await remoto();
      if (almacen != null) await almacen.guardarCopia(llave, jsonEncode(datos));
      return datos;
    } catch (error) {
      if (almacen == null || !sinConexion(error)) rethrow;
      final copia = await almacen.leerCopia(llave);
      if (copia == null) {
        if (clave.startsWith('fichas/') && (await registros()).any((p) => p.tipo == 'Ficha' && p.granjaId == clave.substring(7) && p.porEnviar)) return <dynamic>[];
        rethrow;
      }
      return jsonDecode(copia);
    }
  }

  String _mensaje(http.Response respuesta) {
    try {
      final datos = jsonDecode(utf8.decode(respuesta.bodyBytes, allowMalformed: true));
      if (datos is Map && datos['error'] is String) return datos['error'] as String;
      if (datos is String) return datos;
    } on FormatException {
      final texto = utf8.decode(respuesta.bodyBytes, allowMalformed: true);
      if (texto.isNotEmpty) return texto;
    }
    return respuesta.statusCode == 403
        ? 'Tu cuenta ya no tiene permiso en esa granja. El registro se conserva en el celular.'
        : 'El servidor rechazó el registro (${respuesta.statusCode}).';
  }

  void _avisar() => cambios.value++;
}
