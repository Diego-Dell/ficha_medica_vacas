import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ficha_medica_vacas/logic/consulta_ganado.dart';
import 'package:ficha_medica_vacas/logic/sincronizacion.dart';
import 'package:ficha_medica_vacas/logic/tratamientos.dart';
import 'package:ficha_medica_vacas/models/animal.dart';
import 'package:ficha_medica_vacas/models/miembro.dart';

import 'apoyo.dart';

// RF-07: completar un control sin conexión y sincronizarlo sin perder conflictos.
void main() {
  const vaca = Animal(id: 'f1', arete: 'A-42', nombre: 'Luna', etapa: Etapa.vaca);
  final sync = Sincronizacion.instance;
  late AlmacenMemoria almacen;
  var sinRed = false;
  var estadoServidor = 'Pendiente';
  String? resultadoServidor;
  var respuestaPost = 409;

  Map<String, dynamic> control() => {
        'id': 'control1', 'fichaBovinaId': 'f1', 'cuentaVeterinarioId': 'vet1',
        'tipo': 'Control', 'nombre': 'Control de preñez', 'fechaProgramada': '2026-11-24',
        'estado': estadoServidor, 'resultado': resultadoServidor, 'version': 1,
      };

  setUp(() {
    entrarALosPinos(rol: RolMiembro.veterinario);
    almacen = AlmacenMemoria();
    sinRed = false;
    estadoServidor = 'Pendiente';
    resultadoServidor = null;
    respuestaPost = 409;
    final cliente = MockClient((p) async {
      if (sinRed) throw const SocketException('sin red');
      if (p.method == 'POST') return http.Response('{"error":"El control cambió"}', respuestaPost);
      if (p.url.path == '/api/prevenciones/control1') return http.Response(jsonEncode(control()), 200);
      return http.Response(jsonEncode([control()]), 200);
    });
    sync.usar(almacen: almacen, cliente: cliente, api: 'https://api.prueba', token: () => 't', cuenta: () => 'vet1');
    Tratamientos.instance.usarApi('https://api.prueba', cliente, token: () => 't');
  });

  tearDown(() {
    sync.usar();
    Tratamientos.instance.usarApi('', http.Client());
  });

  Future<void> completarSinRed() async {
    final [pendiente] = await Tratamientos.instance.prevencionesDeAnimales([vaca]);
    sinRed = true;
    expect(await Tratamientos.instance.completarControl(
      animal: vaca, prevencion: pendiente, resultado: 'Preñada 60 días', fecha: DateTime(2026, 11, 24),
    ), isNull);
    expect(sync.ultimoEstado, EstadoRegistro.guardadoEnDispositivo);
  }

  test('Sin conexión el control queda Realizado en el celular y sale de Avisos', () async {
    await completarSinRed();
    final [local] = await Tratamientos.instance.prevencionesDeAnimales([vaca]);
    expect((local.estado, local.resultado), ('realizada', 'Preñada 60 días'));
    expect(avisosDeGranja([vaca], [local], hoy: DateTime(2026, 11, 25)), isEmpty);
    expect(await sync.porEnviar(), 1);
  });

  test('Al reconectar se envía; si ya llegó con el mismo resultado queda sincronizado', () async {
    await completarSinRed();
    sinRed = false;
    estadoServidor = 'Realizada';
    resultadoServidor = 'Preñada 60 días';
    await sync.sincronizar();
    expect((await almacen.todos()).single.estado, EstadoRegistro.sincronizado);
  });

  test('Si otra persona cambió el control, queda rechazado con aviso', () async {
    await completarSinRed();
    sinRed = false;
    estadoServidor = 'Cancelada';
    await sync.sincronizar();
    final pendiente = (await almacen.todos()).single;
    expect(pendiente.estado, EstadoRegistro.rechazado);
    expect(pendiente.error, contains('Otra persona'));
  });

  test('Con conexión se envía directo y queda sincronizado', () async {
    respuestaPost = 204;
    final [pendiente] = await Tratamientos.instance.prevencionesDeAnimales([vaca]);
    expect(await Tratamientos.instance.completarControl(
      animal: vaca, prevencion: pendiente, resultado: 'Sin novedades', fecha: DateTime(2026, 11, 24),
    ), isNull);
    expect(sync.ultimoEstado, EstadoRegistro.sincronizado);
    expect(await sync.porEnviar(), 0);
  });
}
