import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/animal.dart';
import 'documentos.dart';
import 'sincronizacion.dart';

class ErrorTraslado implements Exception {
  const ErrorTraslado(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

// El traslado requiere respuesta del servidor; nunca se agrega a la cola sin conexión.
class Traslados {
  Traslados({http.Client? cliente, String? api, String? Function()? token})
      : _http = cliente ?? http.Client(),
        _api = api ?? const String.fromEnvironment('API_URL'),
        _token = token ?? (() => Supabase.instance.client.auth.currentSession?.accessToken);
  static final instance = Traslados();
  final http.Client _http;
  final String _api;
  final String? Function() _token;

  Future<http.Response> _enviar(http.BaseRequest pedido) async {
    if (_api.isEmpty) throw const ErrorTraslado('No se pudo conectar con la API compartida');
    String? token;
    try { token = _token(); } catch (_) { /* Sin sesión inicializada. */ }
    if (token == null || token.isEmpty) throw const ErrorTraslado('Iniciá sesión para gestionar el traslado');
    pedido.headers['Authorization'] = 'Bearer $token';
    try {
      final r = await http.Response.fromStream(await _http.send(pedido)).timeout(const Duration(seconds: 65));
      if (r.statusCode >= 400) {
        var mensaje = r.statusCode == 401 ? 'Tu sesión venció. Volvé a iniciar sesión' :
            'No se pudo confirmar la operación. Actualizá los traslados antes de reintentar';
        if (r.statusCode < 500) {
          try { final d = jsonDecode(utf8.decode(r.bodyBytes)); if (d is Map && d['error'] is String) mensaje = d['error']; }
          on FormatException { /* Respuesta sin mensaje de la API. */ }
        }
        throw ErrorTraslado(mensaje);
      }
      return r;
    } on ErrorTraslado { rethrow; }
    catch (_) { throw const ErrorTraslado('Se necesita conexión. Actualizá los traslados para comprobar si se guardó antes de reintentar'); }
  }

  Uri _uri(String ruta, [Map<String, String>? consulta]) => Uri.parse('$_api/api/traslados$ruta').replace(queryParameters: consulta);
  Future<List<Map<String, dynamic>>> _lista(String ruta, Map<String, String> consulta) async {
    final r = await _enviar(http.Request('GET', _uri(ruta, consulta)));
    return (jsonDecode(utf8.decode(r.bodyBytes)) as List).cast<Map<String, dynamic>>();
  }
  Future<List<Map<String, dynamic>>> destinos(String origen, String busqueda) =>
      _lista('/destinos', {'origenId': origen, 'busqueda': busqueda.trim()});
  Future<List<Map<String, dynamic>>> listar(String granja, {String? ficha}) =>
      _lista('', {'granjaId': granja, 'fichaId': ?ficha});

  Future<String> solicitar({required String id, required Animal animal, required String destino, required Uint8List gma}) async {
    Documentos.tipo('GMA.pdf', gma);
    if (animal.sinSincronizar || (await Sincronizacion.instance.registros()).any((p) => p.porEnviar && p.animalId == animal.id)) {
      throw const ErrorTraslado('Sincronizá los registros pendientes de este animal antes de trasladarlo');
    }
    final p = http.MultipartRequest('POST', _uri(''))
      ..fields.addAll({'id': id, 'fichaId': animal.id, 'destinoId': destino, 'version': '${animal.version}'})
      ..files.add(http.MultipartFile.fromBytes('gma', gma, filename: 'GMA.pdf'));
    return jsonDecode((await _enviar(p)).body) as String;
  }
  Future<String> responder(String id, String accion) async {
    final p = http.Request('POST', _uri('/$id/responder'))
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({'accion': accion});
    return jsonDecode((await _enviar(p)).body) as String;
  }
  Future<Uint8List> documento(String id) async => (await _enviar(http.Request('GET', _uri('/$id/gma')))).bodyBytes;
}
