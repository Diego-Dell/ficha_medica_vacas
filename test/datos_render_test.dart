import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ficha_medica_vacas/logic/datos_render.dart';
import 'package:ficha_medica_vacas/logic/granjas.dart';
import 'package:ficha_medica_vacas/logic/sincronizacion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response json(http.Request request, Object dato, [int estado = 200]) =>
    http.Response(
      jsonEncode(dato),
      estado,
      request: request,
      headers: {'content-type': 'application/json'},
    );

void main() {
  test('Perfil, roles, invitaciones, funciones y PDF usan Render con el JWT vigente', () async {
    final rutas = <String>[];
    var token = 'sesion';
    final datos = DatosRender.cliente(
      'sb_publishable_prueba',
      () async => token,
      transporte: MockClient((p) async {
        expect(p.url.origin, 'https://vetlink-api.onrender.com');
        expect(p.headers['Authorization'], 'Bearer $token');
        expect(p.headers['apikey'], 'sb_publishable_prueba');
        rutas.add(p.url.path);
        if (p.url.path.contains('/sign/')) {
          return json(p, {
            'signedURL':
                '/object/sign/documentos-granjas/u/g/a.pdf?token=firma',
          });
        }
        if (p.url.path.contains('/object/')) {
          return json(p, {'Key': 'documentos-granjas/u/g/a.pdf'});
        }
        if (p.url.path.endsWith('es_administrador')) return json(p, false);
        if (p.url.path.endsWith('invitaciones')) return json(p, {'id': 'i'});
        return json(p, []);
      }),
    );
    addTearDown(datos.dispose);
    await datos.from('cuentas').select('nombre').eq('id', 'u');
    token = 'renovado';
    await datos.rpc('es_administrador');
    await datos
        .from('invitaciones')
        .insert({'rol': 'trabajador', 'correo': 'a@b.bo', 'granja_id': 'g'})
        .select('id')
        .single();
    await datos.functions.invoke(
      'dynamic-action',
      body: {'invitacion_id': 'i'},
    );
    final pdf = datos.storage.from('documentos-granjas');
    await pdf.uploadBinary(
      'u/g/a.pdf',
      Uint8List.fromList([37, 80, 68, 70]),
      fileOptions: const FileOptions(
        contentType: 'application/pdf',
        upsert: true,
      ),
    );
    final url = await pdf.createSignedUrl('u/g/a.pdf', 300);
    expect(
      url,
      'https://vetlink-api.onrender.com/api/datos/storage/v1/object/sign/documentos-granjas/u/g/a.pdf?token=firma',
    );
    expect(rutas, [
      '/api/datos/rest/v1/cuentas',
      '/api/datos/rest/v1/rpc/es_administrador',
      '/api/datos/rest/v1/invitaciones',
      '/api/datos/functions/v1/dynamic-action',
      '/api/datos/storage/v1/object/documentos-granjas/u/g/a.pdf',
      '/api/datos/storage/v1/object/sign/documentos-granjas/u/g/a.pdf',
    ]);
  });

  test(
    'Reutiliza la copia por cuenta sin red o con 503, nunca ante un 403',
    () async {
      final sync = Sincronizacion.instance;
      sync.usar(almacen: AlmacenMemoria(), cuenta: () => 'prueba');
      addTearDown(() => sync.usar());
      var estado = 200;
      final datos = DatosRender.cliente(
        'sb_publishable_prueba',
        () async => 'sesion',
        transporte: MockClient((p) async {
          if (estado == 0) throw const SocketException('sin red');
          if (estado == 200) return json(p, true);
          return json(p, {'message': 'rechazado', 'code': '42501'}, estado);
        }),
      );
      addTearDown(datos.dispose);
      Granjas.instance.conectar(datos);
      for (final codigo in [200, 0, 503]) {
        estado = codigo;
        expect(await Granjas.instance.esAdministrador(), isTrue);
      }
      estado = 403;
      await expectLater(
        Granjas.instance.esAdministrador(),
        throwsA(isA<PostgrestException>()),
      );
    },
  );
}
