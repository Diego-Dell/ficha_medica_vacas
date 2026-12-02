import 'dart:convert';

import 'package:http/http.dart' as http;

// 1. Receptor: sabe cómo hablar con la API web; los comandos no conocen la dirección ni el token.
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
