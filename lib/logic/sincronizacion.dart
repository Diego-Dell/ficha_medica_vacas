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

// 1. RF-07: estados que ve la persona en cada registro sanitario.
enum EstadoRegistro {
  guardadoEnDispositivo('Guardado en el dispositivo'),
  pendiente('Pendiente de envío'),
  sincronizado('Sincronizado'),
  rechazado('Rechazado por el servidor');

  const EstadoRegistro(this.etiqueta);
  final String etiqueta;
}

// 2. Patrón Command: cada operación sanitaria se guarda como un objeto que sabe ejecutarse más tarde.
//    Cliente: las fachadas (Clínica, Tratamientos, Cuidados) crean el comando al llamar a guardar().
//    Comando: Pendiente. Receptor: ReceptorApi, que hace el pedido HTTP.
//    Invocador: Sincronizacion, que guarda la cola en el celular y ejecuta los comandos al haber red.
abstract class ComandoSanitario {
  Future<http.Response> ejecutar(ReceptorApi api);
}

// 2.1. Receptor: sabe cómo hablar con la API web; los comandos no conocen la dirección ni el token.
class ReceptorApi {
  ReceptorApi(this._http, String api, this._token) : _base = api.replaceFirst(RegExp(r'/+$'), '');

  final http.Client _http;
  final String _base;
  final String _token;

  Future<http.Response> enviar(String metodo, String ruta, Map<String, dynamic> cuerpo) async {
    final pedido = http.Request(metodo, Uri.parse('$_base$ruta'))
      ..headers.addAll({'Authorization': 'Bearer $_token', 'Content-Type': 'application/json'})
      ..body = jsonEncode(cuerpo);
    return http.Response.fromStream(await _http.send(pedido).timeout(const Duration(seconds: 60)));
  }

  Future<http.Response> consultar(String ruta) =>
      _http.get(Uri.parse('$_base$ruta'), headers: {'Authorization': 'Bearer $_token'}).timeout(const Duration(seconds: 60));
}

// 2.2. Comando concreto: registro guardado en el celular con granja, animal, autor y el cuerpo con su id.
class Pendiente implements ComandoSanitario {
  Pendiente({
    required this.id,
    required this.tipo,
    required this.ruta,
    required this.cuerpo,
    required this.granjaId,
    required this.animalId,
    required this.autorId,
    required this.descripcion,
    this.metodo = 'POST',
    this.recursoId,
    this.estado = EstadoRegistro.guardadoEnDispositivo,
    this.intentos = 0,
    this.error,
    DateTime? creadoEn,
    this.sincronizadoEn,
  }) : creadoEn = creadoEn ?? DateTime.now();

  final String id, tipo, ruta, granjaId, animalId, autorId, descripcion;
  // Las correcciones van por PUT (o POST con versión) sobre un registro que ya existe en el servidor.
  final String metodo;
  final String? recursoId;
  final Map<String, dynamic> cuerpo;
  EstadoRegistro estado;
  int intentos;
  String? error;
  final DateTime creadoEn;
  DateTime? sincronizadoEn;

  bool get porEnviar => estado == EstadoRegistro.guardadoEnDispositivo || estado == EstadoRegistro.pendiente;
  bool get esCorreccion => recursoId != null;

  // 2.3. Ejecutar el comando: el receptor envía el registro con su método y ruta guardados.
  @override
  Future<http.Response> ejecutar(ReceptorApi api) => api.enviar(metodo, ruta, cuerpo);

  Map<String, Object?> aFila() => {
        'id': id,
        'tipo': tipo,
        'ruta': ruta,
        'cuerpo': jsonEncode(cuerpo),
        'granja_id': granjaId,
        'animal_id': animalId,
        'autor_id': autorId,
        'descripcion': descripcion,
        'metodo': metodo,
        'recurso_id': recursoId,
        'estado': estado.name,
        'intentos': intentos,
        'error': error,
        'creado_en': creadoEn.toIso8601String(),
        'sincronizado_en': sincronizadoEn?.toIso8601String(),
      };

  factory Pendiente.desdeFila(Map<String, Object?> f) => Pendiente(
        id: f['id'] as String,
        tipo: f['tipo'] as String,
        ruta: f['ruta'] as String,
        cuerpo: jsonDecode(f['cuerpo'] as String) as Map<String, dynamic>,
        granjaId: f['granja_id'] as String,
        animalId: f['animal_id'] as String,
        autorId: f['autor_id'] as String,
        descripcion: f['descripcion'] as String,
        metodo: f['metodo'] as String? ?? 'POST',
        recursoId: f['recurso_id'] as String?,
        estado: EstadoRegistro.values.byName(f['estado'] as String),
        intentos: f['intentos'] as int? ?? 0,
        error: f['error'] as String?,
        creadoEn: DateTime.parse(f['creado_en'] as String),
        sincronizadoEn: f['sincronizado_en'] == null ? null : DateTime.parse(f['sincronizado_en'] as String),
      );
}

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

  // 5. Avisa a las pantallas cuando cambia algún pendiente.
  final cambios = ValueNotifier<int>(0);
  DateTime? ultimaSincronizacion;
  EstadoRegistro? ultimoEstado;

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
  }

  // 7. Fallos que indican falta de conexión (no un rechazo del servidor).
  static bool sinConexion(Object error) =>
      error is SocketException || error is http.ClientException || error is TimeoutException ||
      error is AuthRetryableFetchException;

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
    await almacen.guardar(pendiente);
    _avisar();
    try {
      await enviar(datos);
      pendiente
        ..estado = EstadoRegistro.sincronizado
        ..sincronizadoEn = DateTime.now();
      await almacen.guardar(pendiente);
      _avisar();
      return ultimoEstado = EstadoRegistro.sincronizado;
    } catch (error) {
      if (sinConexion(error)) return ultimoEstado = EstadoRegistro.guardadoEnDispositivo;
      // 9. Con conexión y datos rechazados: no se guarda nada; la pantalla muestra el error para corregirlo.
      await almacen.borrar(pendiente.id);
      _avisar();
      rethrow;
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
        if (estado == 409 && pendiente.tipo == 'Control' &&
            !await _controlRegistrado(api, pendiente)) {
          pendiente
            ..estado = EstadoRegistro.rechazado
            ..error = 'Otra persona actualizó este control antes de sincronizar. Revisalo en Avisos.';
        } else if (estado == 409 && pendiente.esCorreccion) {
          // 11.2. En una corrección, 409 significa que el registro cambió en el servidor: no se pisa.
          pendiente
            ..estado = EstadoRegistro.rechazado
            ..error = 'El registro cambió en el servidor antes de enviar la corrección. Revisalo y volvé a corregir.';
        } else if (estado < 300 || estado == 409) {
          // 11. 409: el registro ya estaba en el servidor por un envío anterior.
          pendiente
            ..estado = EstadoRegistro.sincronizado
            ..sincronizadoEn = DateTime.now()
            ..error = null;
        } else if (estado == 400 || estado == 403 || estado == 404) {
          // 12. Sin autorización o datos inválidos: se conserva con aviso y no se reasigna a otra granja.
          pendiente
            ..estado = EstadoRegistro.rechazado
            ..error = _mensaje(respuesta);
        } else {
          pendiente.estado = EstadoRegistro.pendiente;
        }
        await almacen.guardar(pendiente);
      }
      ultimaSincronizacion = DateTime.now();
      await _limpiar(almacen);
    } finally {
      _sincronizando = false;
      _avisar();
    }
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
  Future<dynamic> leer(String clave, Future<dynamic> Function() remoto) async {
    await _listo();
    final almacen = _almacen;
    final llave = '${_cuenta() ?? ''}:$clave';
    try {
      final datos = await remoto();
      if (almacen != null) await almacen.guardarCopia(llave, jsonEncode(datos));
      return datos;
    } catch (error) {
      if (almacen == null || !sinConexion(error)) rethrow;
      final copia = await almacen.leerCopia(llave);
      if (copia == null) rethrow;
      return jsonDecode(copia);
    }
  }

  String _mensaje(http.Response respuesta) {
    try {
      final datos = jsonDecode(utf8.decode(respuesta.bodyBytes));
      if (datos is Map && datos['error'] is String) return datos['error'] as String;
      if (datos is String) return datos;
    } on FormatException {
      final texto = utf8.decode(respuesta.bodyBytes);
      if (texto.isNotEmpty) return texto;
    }
    return respuesta.statusCode == 403
        ? 'Tu cuenta ya no tiene permiso en esa granja. El registro se conserva en el celular.'
        : 'El servidor rechazó el registro (${respuesta.statusCode}).';
  }

  void _avisar() => cambios.value++;
}
