import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ficha_medica_vacas/logic/traslados.dart';
import 'package:ficha_medica_vacas/models/animal.dart';

void main() {
  const animal = Animal(id: 'animal', arete: '001', etapa: Etapa.vaca, version: 4);
  final pdf = Uint8List.fromList(utf8.encode('%PDF-1.4 prueba'));
  test('Busca destino con sesión y devuelve nombre y dueño, sin credenciales en URL', () async {
    final servicio = Traslados(api: 'https://api.example', token: () => 'sesion', cliente: MockClient((p) async {
      expect(p.url.path, '/api/traslados/destinos');
      expect(p.url.queryParameters, {'origenId': 'origen', 'busqueda': 'Pinos'});
      expect(p.headers['Authorization'], 'Bearer sesion');
      return http.Response('[{"id":"destino","nombre":"Los Pinos","dueno":"Ana","propia":false}]', 200);
    }));
    expect((await servicio.destinos('origen', ' Pinos ')).single['dueno'], 'Ana');
  });
  test('Envía GMA y versión a la API conservando el identificador para reintentar', () async {
    final servicio = Traslados(api: 'https://api.example', token: () => 'sesion', cliente: MockClient((p) async {
      expect(p.method, 'POST');
      expect(p.headers['content-type'], contains('multipart/form-data'));
      expect(p.body, contains('name="version"\r\n\r\n4'));
      expect(p.body, contains('%PDF-1.4 prueba'));
      expect(p.body, contains('name="id"\r\n\r\nsolicitud'));
      return http.Response('"Pendiente"', 200);
    }));
    expect(await servicio.solicitar(id: 'solicitud', animal: animal, destino: 'destino', gma: pdf), 'Pendiente');
  });
  test('No muestra un traslado como confirmado si se pierde conexión', () async {
    final servicio = Traslados(api: 'https://api.example', token: () => 'sesion', cliente: MockClient((_) async => throw http.ClientException('sin red')));
    expect(servicio.responder('solicitud', 'Aceptado'), throwsA(isA<ErrorTraslado>().having((e) => e.mensaje, 'mensaje', contains('comprobar si se guardó'))));
  });
  test('Muestra el rechazo de identificación duplicada y conserva la acción enviada', () async {
    final servicio = Traslados(api: 'https://api.example', token: () => 'sesion', cliente: MockClient((p) async {
      expect(jsonDecode(p.body)['accion'], 'Aceptado');
      return http.Response(jsonEncode({'error':'Ya existe un animal con esa identificación en la granja de destino'}),409, headers: {'content-type':'application/json; charset=utf-8'});
    }));
    expect(servicio.responder('solicitud','Aceptado'), throwsA(isA<ErrorTraslado>().having((e)=>e.mensaje,'mensaje',contains('identificación'))));
  });
  test('Exige PDF y sesión antes de enviar', () async {
    final servicio = Traslados(api: 'https://api.example', token: () => null, cliente: MockClient((_) async => throw StateError('No debe enviar')));
    expect(servicio.solicitar(id:'id',animal:animal,destino:'destino',gma:Uint8List(0)),throwsFormatException);
    expect(servicio.listar('granja'),throwsA(isA<ErrorTraslado>()));
  });
}
