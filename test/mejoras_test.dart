import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ficha_medica_vacas/logic/consulta_ganado.dart';
import 'package:ficha_medica_vacas/logic/dosis.dart';
import 'package:ficha_medica_vacas/logic/notificaciones.dart';
import 'package:ficha_medica_vacas/logic/reportes.dart';
import 'package:ficha_medica_vacas/logic/sincronizacion.dart';
import 'package:ficha_medica_vacas/logic/tratamientos.dart';
import 'package:ficha_medica_vacas/models/animal.dart';
import 'package:ficha_medica_vacas/models/miembro.dart';
import 'package:ficha_medica_vacas/models/tratamiento.dart';

import 'apoyo.dart';

// Mejoras: correcciones sin conexión, avisos de tratamientos, recordatorios y comparación de reportes.
void main() {
  const vaca = Animal(id: 'f1', arete: 'A-42', nombre: 'Luna', etapa: Etapa.vaca);

  Tratamiento tratamiento({String inicio = '2026-11-20', String duracion = '5 días', String? retiro = '4 días', String? fin}) =>
      Tratamiento.fromMap({
        'id': 't1', 'fichaBovinaId': 'f1', 'atencionClinicaId': 'a1', 'cuentaVeterinarioId': 'vet1',
        'medicamento': 'Cefalexina', 'dosis': 5, 'unidad': 'ml', 'via': 'Intramuscular', 'frecuencia': '24 h',
        'inicio': inicio, 'duracion': duracion, 'retiro': retiro, 'fechaFin': fin, 'version': 2,
      });

  group('Fechas de tratamiento', () {
    test('último día y retiro', () {
      expect(ultimoDia(DateTime(2026, 11, 20), '5 días'), DateTime(2026, 11, 24));
      expect(ultimoDia(DateTime(2026, 1, 31), '1 mes'), DateTime(2026, 2, 27));
      expect(diasDeRetiro('4 días'), 4);
      expect(diasDeRetiro('72 h'), 3);
      expect(diasDeRetiro('sin retiro'), isNull);
    });
  });

  group('Avisos de tratamientos', () {
    test('avisa el último día y el retiro de leche vigente', () {
      final avisos = avisosDeTratamientos([vaca], [tratamiento()], hoy: DateTime(2026, 11, 23));
      expect(avisos.map((a) => a.tipo), [TipoAvisoTratamiento.termina, TipoAvisoTratamiento.retiro]);
      expect(avisos.first.fecha, DateTime(2026, 11, 24));
      expect(avisos.last.fecha, DateTime(2026, 11, 28));
    });

    test('después del retiro ya no avisa y sin retiro solo avisa el fin', () {
      expect(avisosDeTratamientos([vaca], [tratamiento()], hoy: DateTime(2026, 11, 29)), isEmpty);
      final sinRetiro = avisosDeTratamientos([vaca], [tratamiento(retiro: null)], hoy: DateTime(2026, 11, 24));
      expect(sinRetiro.single.tipo, TipoAvisoTratamiento.termina);
    });

    test('un tratamiento finalizado no avisa el fin pero sí el retiro desde su cierre', () {
      final avisos = avisosDeTratamientos([vaca], [tratamiento(fin: '2026-11-22')], hoy: DateTime(2026, 11, 23));
      expect(avisos.single.tipo, TipoAvisoTratamiento.retiro);
      expect(avisos.single.fecha, DateTime(2026, 11, 26));
    });

    test('los recordatorios quedan a las 8:00 y solo hacia adelante', () {
      final avisos = avisosDeTratamientos([vaca], [tratamiento()], hoy: DateTime(2026, 11, 23));
      final recordatorios = recordatoriosDe(const [], avisos, ahora: DateTime(2026, 11, 23, 9));
      expect(recordatorios.map((r) => r.fecha), [DateTime(2026, 11, 24, 8), DateTime(2026, 11, 29, 8)]);
      expect(recordatorios.first.titulo, 'Último día de Cefalexina');
      expect(recordatorios.last.titulo, 'Terminó el retiro de leche');
    });
  });

  group('Correcciones sin conexión', () {
    final sync = Sincronizacion.instance;
    late AlmacenMemoria almacen;
    var sinRed = false;
    var respuesta = 204;
    late List<http.Request> pedidos;

    setUp(() {
      entrarALosPinos(rol: RolMiembro.veterinario);
      almacen = AlmacenMemoria();
      sinRed = false;
      respuesta = 204;
      pedidos = [];
      final cliente = MockClient((p) async {
        if (sinRed) throw const SocketException('sin red');
        pedidos.add(p);
        if (p.method == 'GET') {
          return http.Response(jsonEncode([{
          'id': 't1', 'fichaBovinaId': 'f1', 'atencionClinicaId': 'a1', 'cuentaVeterinarioId': 'vet1',
          'medicamento': 'Cefalexina', 'dosis': 5, 'unidad': 'ml', 'via': 'Intramuscular', 'frecuencia': '24 h',
          'inicio': '2026-11-20', 'duracion': '5 días', 'version': 2,
          }]), 200);
        }
        return http.Response(respuesta == 409 ? '{"error":"cambió"}' : '', respuesta);
      });
      sync.usar(almacen: almacen, cliente: cliente, api: 'https://api.prueba', token: () => 't', cuenta: () => 'vet1');
      Tratamientos.instance.usarApi('https://api.prueba', cliente, token: () => 't');
    });

    tearDown(() {
      sync.usar();
      Tratamientos.instance.usarApi('', http.Client());
    });

    test('finalizar sin red se ve finalizado y se envía con su versión al volver', () async {
      final [vigente] = await Tratamientos.instance.delAnimal('f1');
      sinRed = true;
      expect(await Tratamientos.instance.finalizar(animal: vaca, tratamiento: vigente, fecha: DateTime(2026, 11, 22), motivo: 'Mejoró'), isNull);
      expect(sync.ultimoEstado, EstadoRegistro.guardadoEnDispositivo);
      sync.usar(almacen: almacen, api: 'https://api.prueba');
      sinRed = false;
      final [local] = await Tratamientos.instance.delAnimal('f1');
      expect((local.vigente, local.sinSincronizar, local.motivoFin), (false, true, 'Mejoró'));
      await sync.sincronizar();
      final envio = pedidos.last;
      expect((envio.method, envio.url.path), ('POST', '/api/tratamientos/t1/finalizar'));
      expect(jsonDecode(envio.body)['version'], 2);
      expect((await almacen.todos()).single.estado, EstadoRegistro.sincronizado);
    });

    test('si el registro cambió en el servidor, la corrección queda rechazada', () async {
      final [vigente] = await Tratamientos.instance.delAnimal('f1');
      sinRed = true;
      await Tratamientos.instance.finalizar(animal: vaca, tratamiento: vigente, fecha: DateTime(2026, 11, 22), motivo: 'Mejoró');
      sinRed = false;
      respuesta = 409;
      await sync.sincronizar();
      final pendiente = (await almacen.todos()).single;
      expect(pendiente.estado, EstadoRegistro.rechazado);
      expect(pendiente.error, contains('cambió en el servidor'));
    });
  });

  group('Comparación de reportes', () {
    test('el período anterior es la semana, el mes o el año previos', () {
      final base = DateTime(2026, 11, 30);
      expect(PeriodoReporte.semana.referenciaAnterior(base), DateTime(2026, 11, 23));
      expect(PeriodoReporte.mes.referenciaAnterior(base), DateTime(2026, 10, 1));
      expect(PeriodoReporte.anio.referenciaAnterior(base), DateTime(2025, 11, 1));
      expect(PeriodoReporte.mes.rango(referencia: DateTime(2026, 10, 1)), (DateTime(2026, 10, 1), DateTime(2026, 10, 31)));
    });
  });
}
