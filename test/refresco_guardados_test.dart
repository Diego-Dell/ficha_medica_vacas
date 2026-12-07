import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ficha_medica_vacas/logic/clinica.dart';
import 'package:ficha_medica_vacas/logic/sincronizacion.dart';
import 'package:ficha_medica_vacas/logic/traslados.dart';
import 'package:ficha_medica_vacas/models/animal.dart';
import 'package:ficha_medica_vacas/widgets/historial_clinico.dart';
import 'package:ficha_medica_vacas/widgets/menu_granjas.dart';
import 'package:ficha_medica_vacas/screens/sincronizacion_screen.dart';
import 'package:ficha_medica_vacas/screens/ganado/trasladar_animal_screen.dart';
import 'apoyo.dart';

void main() {
  setUp(() { entrarALosPinos(); simularDatos({}); Sincronizacion.instance.usar(almacen: AlmacenMemoria(), cuenta: () => 'dueno'); });
  tearDown(() { Sincronizacion.instance.usar(); Clinica.instance.usarApi('', http.Client()); });
  testWidgets('Actualizar antecedentes consulta otra vez sin error de setState', (t) async {
    var lecturas = 0;
    Clinica.instance.usarApi('https://api.example', MockClient((_) async { lecturas++; return http.Response('[]', 200); }), token: () => 'sesion', autor: () => 'dueno');
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: HistorialClinico(animalId: 'f1'))));
    await t.pumpAndSettle();
    final antes = lecturas;
    await t.tap(find.text('Actualizar antecedentes'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(lecturas, greaterThan(antes));
  });
  testWidgets('La pantalla de sincronización se actualiza después de guardar', (t) async {
    await t.pumpWidget(const MaterialApp(home: SincronizacionScreen()));
    await t.pumpAndSettle();
    final estado = await Sincronizacion.instance.guardar(tipo: 'Clínica', ruta: '/api/atencionesclinicas', cuerpo: {'id':'registro'}, granjaId:'g1', animalId:'f1', descripcion:'Registro guardado', enviar: (_) async {});
    await t.pumpAndSettle();
    expect(estado, EstadoRegistro.sincronizado);
    expect(t.takeException(), isNull);
    expect(find.textContaining('Registro guardado'), findsWidgets);
  });
  testWidgets('Reintentar granjas recupera la lista sin error de refresco', (t) async {
    simularDatos({}, sinRed: true);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: MenuGranjas(alRegistrar: () {}))));
    await t.pumpAndSettle();
    simularDatos({});
    await t.tap(find.text('No se pudieron cargar tus granjas. Reintentar'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('No tenés granjas vinculadas.'), findsOneWidget);
  });
  testWidgets('Con destino elegido pero sin GMA no confirma ni envía traslado', (t) async {
    var escrituras = 0;
    final servicio = Traslados(api:'https://api.example', token: () => 'sesion', cliente: MockClient((p) async {
      if(p.method != 'GET') escrituras++;
      return http.Response(jsonEncode([{'id':'g2','nombre':'Granja 1','dueno':'Ana','runsa':'1','propia':false}]),200);
    }));
    await t.pumpWidget(MaterialApp(home: TrasladarAnimalScreen(animal: const Animal(id:'f1',arete:'001',etapa:Etapa.vaca), servicio: servicio)));
    await t.enterText(find.byType(TextField), 'Granja');
    await t.tap(find.text('Buscar granja'));
    await t.pumpAndSettle();
    await t.tap(find.text('Granja 1'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Enviar solicitud'));
    await t.tap(find.text('Enviar solicitud'));
    await t.pumpAndSettle();
    expect(find.text('Es obligatorio adjuntar la GMA en PDF para trasladar el animal'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(escrituras, 0);
    expect(t.takeException(), isNull);
  });
}
