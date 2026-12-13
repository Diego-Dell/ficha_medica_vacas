import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ficha_medica_vacas/logic/sesion.dart';

// 1. Sin cuenta con ese correo no se envía ningún correo de recuperación ni de confirmación.
void main() {
  late List<String> enviados;

  void preparar(String estado) {
    enviados = [];
    Sesion.instance.urlPrueba = 'https://api.prueba/api/datos';
    Sesion.instance.consultaCliente = MockClient((pedido) async {
      expect(pedido.url.path, '/api/datos/rest/v1/rpc/estado_cuenta');
      expect(jsonDecode(pedido.body), {'p_correo': 'ana@ejemplo.com'});
      return http.Response(jsonEncode(estado), 200);
    });
    Sesion.instance.auth = GoTrueClient(
      url: 'https://prueba.supabase.co/auth/v1',
      autoRefreshToken: false,
      flowType: AuthFlowType.implicit,
      httpClient: MockClient((pedido) async {
        enviados.add(pedido.url.path);
        return http.Response('{}', 200);
      }),
    );
  }

  tearDown(() {
    Sesion.instance.urlPrueba = null;
    Sesion.instance.consultaCliente = null;
  });

  test('Recuperar: sin cuenta no se envía nada', () async {
    preparar('no_existe');
    expect(await Sesion.instance.recuperar(' ana@ejemplo.com '), Sesion.correoSinCuenta);
    expect(enviados, isEmpty);
  });

  test('Recuperar: cuenta sin confirmar o desactivada tampoco recibe el enlace', () async {
    preparar('sin_confirmar');
    expect(await Sesion.instance.recuperar('ana@ejemplo.com'), contains('no está confirmada'));
    preparar('desactivada');
    expect(await Sesion.instance.recuperar('ana@ejemplo.com'), contains('desactivada'));
    expect(enviados, isEmpty);
  });

  test('Recuperar: con cuenta activa se envía el enlace una vez', () async {
    preparar('activa');
    expect(await Sesion.instance.recuperar('ana@ejemplo.com'), isNull);
    expect(enviados, ['/auth/v1/recover']);
  });

  test('Reenviar confirmación: sin cuenta o ya confirmada no se envía nada', () async {
    preparar('no_existe');
    expect(await Sesion.instance.reenviarConfirmacion('ana@ejemplo.com'), Sesion.correoSinCuenta);
    preparar('activa');
    expect(await Sesion.instance.reenviarConfirmacion('ana@ejemplo.com'), contains('ya está confirmada'));
    expect(enviados, isEmpty);
  });

  test('Reenviar confirmación: una cuenta sin confirmar sí recibe el correo', () async {
    preparar('sin_confirmar');
    expect(await Sesion.instance.reenviarConfirmacion('ana@ejemplo.com'), isNull);
    expect(enviados, ['/auth/v1/resend']);
  });

  test('Un correo mal escrito no consulta ni envía nada', () async {
    preparar('activa');
    expect(await Sesion.instance.recuperar('ana@ejemplo'), 'Ingresá un correo válido');
    expect(enviados, isEmpty);
  });

  test('Si la base no responde, se mantiene el envío normal', () async {
    enviados = [];
    Sesion.instance.urlPrueba = 'https://api.prueba/api/datos';
    Sesion.instance.consultaCliente = MockClient((_) async => http.Response('{"code":"PGRST202"}', 404));
    Sesion.instance.auth = GoTrueClient(
      url: 'https://prueba.supabase.co/auth/v1',
      autoRefreshToken: false,
      flowType: AuthFlowType.implicit,
      httpClient: MockClient((pedido) async {
        enviados.add(pedido.url.path);
        return http.Response('{}', 200);
      }),
    );
    expect(await Sesion.instance.recuperar('ana@ejemplo.com'), isNull);
    expect(enviados, ['/auth/v1/recover']);
  });
}
