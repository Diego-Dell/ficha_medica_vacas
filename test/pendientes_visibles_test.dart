import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ficha_medica_vacas/logic/dosis.dart';
import 'package:ficha_medica_vacas/logic/sincronizacion.dart';
import 'package:ficha_medica_vacas/logic/tratamientos.dart';
import 'package:ficha_medica_vacas/models/animal.dart';
import 'package:ficha_medica_vacas/models/miembro.dart';
import 'package:ficha_medica_vacas/models/registro_clinico.dart';
import 'package:ficha_medica_vacas/models/tratamiento.dart';

import 'apoyo.dart';

// RF-07 y F5: lo guardado sin conexión se ve en las listas y las vacunas antiguas reciben su dosis.
void main() {
  const vaca = Animal(id: 'f1', arete: 'A-42', nombre: 'Luna', etapa: Etapa.vaca);
  final sync = Sincronizacion.instance;
  late AlmacenMemoria almacen;
  late List<http.Request> pedidos;
  var sinRed = false;
  var prevencionesServidor = <Map<String, dynamic>>[];

  setUp(() {
    entrarALosPinos(rol: RolMiembro.veterinario);
    almacen = AlmacenMemoria();
    pedidos = [];
    sinRed = false;
    prevencionesServidor = [];
    final cliente = MockClient((p) async {
      if (sinRed) throw const SocketException('sin red');
      pedidos.add(p);
      if (p.method == 'POST') return http.Response('', 204);
      if (p.url.path == '/api/prevenciones') return http.Response(jsonEncode(prevencionesServidor), 200);
      return http.Response('[]', 200);
    });
    sync.usar(almacen: almacen, cliente: cliente, api: 'https://api.prueba', token: () => 't', cuenta: () => 'vet1');
    Tratamientos.instance.usarApi('https://api.prueba', cliente, token: () => 't');
  });

  tearDown(() {
    sync.usar();
    Tratamientos.instance.usarApi('', http.Client());
  });

  final atencion = RegistroClinico.desdeApi({
    'id': 'a1', 'fichaBovinaId': 'f1', 'cuentaVeterinarioId': 'vet1',
    'fecha': '2026-11-20T10:00:00Z', 'tipo': 'Diagnostico',
  }, reproductivo: false);

  test('Un tratamiento y una vacuna guardados sin conexión aparecen en el historial', () async {
    sinRed = true;
    expect(await Tratamientos.instance.guardar(
      animal: vaca,
      atencion: atencion,
      indicacion: IndicacionTratamiento(
        medicamento: 'Cefalexina', dosis: 5, unidad: 'ml', via: 'Intramuscular',
        frecuencia: '24 h', inicio: DateTime(2026, 11, 21), duracion: '5 días',
      ),
    ), isNull);
    expect(await Tratamientos.instance.programar(
      animal: vaca, tipo: 'Vacuna', nombre: 'Aftosa',
      fecha: DateTime.now().add(const Duration(days: 2)), dosis: 2, unidad: 'ml',
    ), isNull);
    sinRed = false;
    sync.usar(almacen: almacen, api: '');
    final [tratamiento] = await Tratamientos.instance.delAnimal('f1');
    final [vacuna] = await Tratamientos.instance.prevencionesDelAnimal('f1');
    expect((tratamiento.medicamento, tratamiento.sinSincronizar, tratamiento.vigente), ('Cefalexina', true, true));
    expect((vacuna.nombre, vacuna.sinSincronizar, vacuna.pendiente), ('Aftosa', true, true));
  });

  test('Una vacuna antigua sin dosis recibe la dosis con su versión', () async {
    prevencionesServidor = [{
      'id': 'p1', 'fichaBovinaId': 'f1', 'cuentaVeterinarioId': 'vet1', 'tipo': 'Vacuna',
      'nombre': 'Brucelosis', 'fechaProgramada': '2026-12-01', 'estado': 'Pendiente', 'version': 3,
    }];
    final [vieja] = await Tratamientos.instance.prevencionesDelAnimal('f1');
    expect(vieja.faltaDosis, isTrue);
    expect(await Tratamientos.instance.indicarDosis(animal: vaca, prevencion: vieja, dosis: 2, unidad: 'ml'), isNull);
    final envio = pedidos.last;
    expect(envio.url.path, '/api/prevenciones/p1/indicar-dosis');
    expect(jsonDecode(envio.body), {'version': 3, 'dosis': 2.0, 'unidad': 'ml'});
    expect(await Tratamientos.instance.indicarDosis(animal: vaca, prevencion: vieja, dosis: 2, unidad: 'cc'),
        contains('unidad'));
  });

  test('Cada y Duración tienen límite según la unidad', () {
    expect(UnidadIntervalo.meses.maximo, 24);
    expect(dentroDelLimite('24 meses'), isTrue);
    expect(dentroDelLimite('25 meses'), isFalse);
    expect(dentroDelLimite('365 días'), isTrue);
    expect(dentroDelLimite('720 h'), isTrue);
    final larga = IndicacionTratamiento(
      medicamento: 'Ivermectina', dosis: 1, unidad: 'ml', via: 'Subcutánea',
      frecuencia: '1 mes', inicio: DateTime(2026, 11, 21), duracion: '36 meses',
    );
    expect(larga.validar(), 'Hasta 720 horas, 365 días o 24 meses');
  });
}
