import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sincronizacion.dart';

/// Adaptador de datos. Auth sigue en Supabase, el resto del SDK apunta a Render.
abstract final class DatosRender {
  static const api = String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://vetlink-api.onrender.com',
  );
  static String get base {
    final uri = Uri.parse(api);
    if (uri.scheme != 'https' ||
        uri.host != 'vetlink-api.onrender.com' ||
        uri.userInfo.isNotEmpty) {
      throw StateError('Configurá la URL HTTPS de VetLink en Render');
    }
    return '${uri.origin}/api/datos';
  }

  static SupabaseClient cliente(
    String clave,
    Future<String?> Function() token, {
    http.Client? transporte,
  }) => SupabaseClient(
    base,
    clave,
    accessToken: token,
    httpClient: _Transporte(transporte ?? http.Client()),
    postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
  );
}

class _Transporte extends http.BaseClient {
  _Transporte(this.interno);
  final http.Client interno;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.followRedirects = false;
    final respuesta = await interno
        .send(request)
        .timeout(const Duration(seconds: 75));
    // Solo una caída del servicio activa el respaldo local. No ocultar un 401/403.
    if (respuesta.statusCode >= 500) {
      await respuesta.stream.drain<void>();
      throw const ServidorNoDisponible();
    }
    return respuesta;
  }

  @override
  void close() => interno.close();
}
