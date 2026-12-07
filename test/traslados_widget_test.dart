import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ficha_medica_vacas/logic/granjas.dart';
import 'package:ficha_medica_vacas/logic/traslados.dart';
import 'package:ficha_medica_vacas/models/granja.dart';
import 'package:ficha_medica_vacas/models/miembro.dart';
import 'package:ficha_medica_vacas/widgets/traslados_ganado.dart';

void main() {
  for (final caso in [('Aceptar', 'Aceptado'), ('Rechazar', 'Rechazado'), ('Cancelar solicitud', 'Cancelado')]) {
    testWidgets('${caso.$1} refresca la lista sin mostrar un falso error', (tester) async {
      Granjas.instance.seleccionar((granja: const Granja(id: 'destino', nombre: 'Granja 1', dueno: 'Dueño', superficie: 1, runsa: '1', documento: '', confirmada: true), rol: RolMiembro.dueno));
      var guardado = false, envios = 0, recargas = 0;
      final servicio = Traslados(api: 'https://api.example', token: () => 'sesion', cliente: MockClient((p) async {
        if (p.method == 'POST') {
          expect(jsonDecode(p.body)['accion'], caso.$2);
          envios++;
          guardado = true;
          return http.Response(jsonEncode(caso.$2), 200);
        }
        return http.Response(jsonEncode(guardado ? [] : [{'id': 'solicitud', 'animal': 'Nieve', 'identificacion': '001', 'origen': 'Los Pinos', 'destino': 'Granja 1', 'estado': 'Pendiente', 'creado_en': '2026-12-07T04:12:41Z', 'puede_recibir': true, 'puede_cancelar': true}]), 200);
      }));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TrasladosGanado(servicio: servicio, alCambiar: () { recargas++; })))));
      await tester.pumpAndSettle();
      await tester.tap(find.text(caso.$1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(envios, 1);
      expect(recargas, 1);
      expect(find.textContaining('No se pudo confirmar'), findsNothing);
      expect(find.text('Traslados pendientes'), findsNothing);
      expect(find.text(caso.$2 == 'Aceptado' ? 'Animal recibido con su historial' : 'Solicitud actualizada'), findsOneWidget);
    });
  }
}
