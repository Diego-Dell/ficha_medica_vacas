import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ficha_medica_vacas/logic/fichas.dart';
import 'package:ficha_medica_vacas/logic/sincronizacion.dart';
import 'package:ficha_medica_vacas/logic/granjas.dart';
import 'package:ficha_medica_vacas/models/animal.dart';
import 'package:ficha_medica_vacas/models/granja.dart';
import 'package:ficha_medica_vacas/models/miembro.dart';
import 'apoyo.dart';

void main() {
  final sync = Sincronizacion.instance;
  late AlmacenMemoria almacen;
  late List<http.Request> pedidos;
  late List<Map<String, dynamic>> servidor;
  var sinRed = false;
  var perderRespuesta = false;
  late http.Client cliente;
  setUp(() {
    entrarALosPinos(rol: RolMiembro.dueno);
    almacen = AlmacenMemoria(); pedidos = []; servidor = []; sinRed = false; perderRespuesta = false;
    cliente = MockClient((p) async {
      if (sinRed) throw const SocketException('Sin conexión');
      pedidos.add(p);
      if (p.method == 'GET') return http.Response(jsonEncode(p.url.path == '/api/fichasbovinas' ? servidor : servidor.single), 200);
      final datos = jsonDecode(p.body) as Map<String, dynamic>;
      if (p.method == 'POST') {
        servidor.add({...datos, 'version': 1});
        return http.Response(jsonEncode(servidor.last), 201);
      }
      final ficha = servidor.single;
      if (datos['version'] != ficha['version']) return http.Response('{"error":"Cambió la ficha"}', 409);
      ficha.addAll({...datos, 'version': (datos['version'] as int) + 1});
      if (perderRespuesta) { perderRespuesta = false; throw const SocketException('Se perdió la respuesta'); }
      return http.Response('', 204);
    });
    sync.usar(almacen: almacen, cliente: cliente, api: 'https://api.prueba', cuenta: () => 'dueno1', token: () => 'token');
    Fichas.instance.usarApi('https://api.prueba', cliente);
  });
  tearDown(() { sync.usar(); Fichas.instance.usarApi('', http.Client()); });

  test('Ficha local y cambio de etapa sobreviven al reinicio y se envían en orden', () async {
    await Fichas.instance.deLaGranja(); // Copia autorizada de esta granja.
    sinRed = true;
    expect(await Fichas.instance.crear(const Animal(arete: 'A-1', etapa: Etapa.ternera)), isNull);
    var animal = (await Fichas.instance.deLaGranja()).single;
    final id = animal.id;
    expect(id, isNotEmpty);
    expect(animal.sinSincronizar, isTrue);
    expect(await Fichas.instance.actualizarEtapa(animal, Etapa.vaquilla), isNull);
    animal = (await Fichas.instance.porId(id));
    expect(animal.etapa, Etapa.vaquilla);
    expect(animal.version, 2);
    final guardados = await almacen.todos();
    final reinicio = AlmacenMemoria();
    for (final p in guardados) { await reinicio.guardar(Pendiente.desdeFila(p.aFila())); }
    sync.usar(almacen: reinicio);
    expect((await Fichas.instance.porId(id)).etapa, Etapa.vaquilla);
    sinRed = false;
    await sync.sincronizar();
    expect(servidor.single['id'], id);
    expect(servidor.single['etapa'], 'Vaquilla');
    expect((await reinicio.todos()).every((p) => p.estado == EstadoRegistro.sincronizado), isTrue);
    expect(pedidos.where((p) => p.method != 'GET').map((p) => p.method), ['POST', 'PATCH']);
  });

  test('Cambio de granja no muestra ni reasigna una ficha pendiente de otra granja', () async {
    await Fichas.instance.deLaGranja(); sinRed = true;
    await Fichas.instance.crear(const Animal(arete: 'A-1', etapa: Etapa.vaca));
    final original = (await almacen.todos()).single.granjaId;
    Granjas.instance.seleccionar((granja: const Granja(id: 'otra', nombre: 'Otra', dueno: 'Ana', superficie: 1, runsa: 'R2', documento: '', confirmada: true), rol: RolMiembro.dueno));
    await expectLater(Fichas.instance.deLaGranja(), throwsA(isA<SocketException>()));
    expect((await almacen.todos()).single.granjaId, original);
  });

  test('Una respuesta perdida se reconcilia sin repetir el cambio de etapa', () async {
    await Fichas.instance.crear(const Animal(arete: 'A-2', etapa: Etapa.ternera));
    final animal = (await Fichas.instance.deLaGranja()).single;
    perderRespuesta = true;
    expect(await Fichas.instance.actualizarEtapa(animal, Etapa.vaquilla), isNull);
    expect(sync.ultimoEstado, EstadoRegistro.guardadoEnDispositivo);
    await sync.sincronizar();
    expect((await almacen.todos()).last.estado, EstadoRegistro.sincronizado);
    expect(servidor.single['version'], 2);
  });

  test('Una edición ajena se conserva y el cambio local queda rechazado para revisión', () async {
    await Fichas.instance.crear(const Animal(arete: 'A-3', etapa: Etapa.ternera));
    final animal = (await Fichas.instance.deLaGranja()).single;
    sinRed = true;
    await Fichas.instance.actualizarEtapa(animal, Etapa.vaquilla);
    servidor.single.addAll({'etapa': 'Vaca', 'version': 2});
    sinRed = false;
    await sync.sincronizar();
    expect((await almacen.todos()).last.estado, EstadoRegistro.rechazado);
    expect(servidor.single['etapa'], 'Vaca');
  });
}
