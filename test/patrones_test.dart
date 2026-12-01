import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart' as xls;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:ficha_medica_vacas/logic/avisos.dart';
import 'package:ficha_medica_vacas/logic/constructor_reporte.dart';
import 'package:ficha_medica_vacas/logic/fichas.dart';
import 'package:ficha_medica_vacas/logic/importacion_ganado.dart';
import 'package:ficha_medica_vacas/logic/reportes.dart';
import 'package:ficha_medica_vacas/logic/sincronizacion.dart';
import 'package:ficha_medica_vacas/logic/tratamientos.dart';
import 'package:ficha_medica_vacas/models/animal.dart';
import 'package:ficha_medica_vacas/models/miembro.dart';

import 'apoyo.dart';

// 1. Constructor falso que anota los pasos, para comprobar lo que decide el director.
class ConstructorAnotador implements ConstructorReporte {
  final pasos = <String>[];
  @override
  void encabezado(String titulo, String subtitulo) => pasos.add('encabezado:$titulo');
  @override
  void pie(DateTime generadoEn) => pasos.add('pie');
  @override
  void alerta(String texto, {bool peligro = true}) => pasos.add('alerta:$texto');
  @override
  void seccion(String titulo, {bool alerta = false}) => pasos.add('seccion:$titulo');
  @override
  void fila(String etiqueta, String valor, {Tono tono = Tono.normal}) => pasos.add('fila:$etiqueta=$valor');
  @override
  void nota(String texto) => pasos.add('nota:$texto');
  @override
  void tarjeta(String titulo, {String? estado, Tono tonoEstado = Tono.neutro, bool marcada = false, List<Linea> lineas = const []}) =>
      pasos.add('tarjeta:$titulo');
  @override
  void tabla(List<String> encabezados, List<List<String>> filas) => pasos.add('tabla:${filas.length}');
  @override
  Future<Uint8List> construir() async => Uint8List(0);
}

class ObservadorPrueba implements ObservadorAvisos {
  final recibidos = <AvisosGranja>[];
  @override
  void avisosActualizados(AvisosGranja avisos) => recibidos.add(avisos);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const vaca = Animal(id: 'a1', arete: '0842', nombre: 'Lucera', etapa: Etapa.vaca);
  const baja = Animal(id: 'a2', arete: '0900', etapa: Etapa.vaquilla);

  ReporteGranjaDatos datosGranja() => ReporteGranjaDatos(
        granja: losPinos,
        animales: const [vaca, baja],
        activos: const [vaca, baja],
        bajas: const [],
        valoraciones: const {},
        atenciones: const [],
        reproductivos: const [],
        tratamientos: const [],
        prevenciones: const [],
        avisos: const [],
        generadoEn: DateTime(2026, 11, 15),
      );

  group('Builder', () {
    test('El director arma el resumen de la granja con los mismos pasos para cualquier formato', () async {
      final anotador = ConstructorAnotador();
      DirectorReporte.resumenGranja(anotador, datosGranja());
      expect(anotador.pasos.first, 'encabezado:Resumen sanitario de la granja');
      expect(anotador.pasos, containsAllInOrder([
        'seccion:Datos de la granja',
        'seccion:Resumen del ganado',
        'fila:Total de animales=2',
        'seccion:Resumen preventivo',
        'seccion:Detalle del ganado (2)',
        'tabla:2',
      ]));
    });

    test('El mismo director genera un PDF y un Excel', () async {
      final pdf = await ConstructorPdf.crear();
      DirectorReporte.resumenGranja(pdf, datosGranja());
      expect(utf8.decode((await pdf.construir()).take(5).toList()), '%PDF-');

      final excel = ConstructorExcel();
      DirectorReporte.resumenGranja(excel, datosGranja());
      final libro = xls.Excel.decodeBytes(await excel.construir());
      final textos = libro['Reporte'].rows.expand((f) => f).map((c) => c?.value.toString()).toList();
      expect(textos, containsAll(['Resumen sanitario de la granja', 'Total de animales', '0842']));
    });
  });

  group('Command', () {
    test('El comando guardado se ejecuta contra el receptor con su método, ruta y cuerpo', () async {
      late http.Request recibido;
      final api = ReceptorApi(MockClient((pedido) async {
        recibido = pedido;
        return http.Response('{}', 201);
      }), 'https://ejemplo.test/', 'token-prueba');
      final comando = Pendiente(
        id: 'r1',
        tipo: 'Clínica',
        ruta: '/api/registrosclinicos',
        cuerpo: {'id': 'r1', 'detalle': 'Fiebre'},
        granjaId: 'g1',
        animalId: 'a1',
        autorId: 'vet1',
        descripcion: 'Atención clínica de Lucera',
      );

      final ComandoSanitario generico = comando;
      final respuesta = await generico.ejecutar(api);

      expect(respuesta.statusCode, 201);
      expect(recibido.method, 'POST');
      expect(recibido.url.toString(), 'https://ejemplo.test/api/registrosclinicos');
      expect(recibido.headers['Authorization'], 'Bearer token-prueba');
      expect(jsonDecode(recibido.body), {'id': 'r1', 'detalle': 'Fiebre'});
    });
  });

  group('Observer', () {
    setUp(() {
      entrarALosPinos(rol: RolMiembro.dueno);
      final cliente = MockClient((_) async => http.Response('[]', 200));
      Fichas.instance.usarApi('https://ejemplo.test', cliente);
      Tratamientos.instance.usarApi('https://ejemplo.test', cliente, token: () => 'token-prueba');
    });

    tearDown(() {
      Fichas.instance.usarApi('', http.Client());
      Tratamientos.instance.usarApi('', http.Client());
    });

    test('Al cargar los avisos se avisa a cada observador suscrito, y no a los que se fueron', () async {
      final pantalla = ObservadorPrueba();
      final otro = ObservadorPrueba();
      Avisos.instance
        ..suscribir(pantalla)
        ..suscribir(otro)
        ..suscribir(pantalla);
      Avisos.instance.desuscribir(otro);

      final avisos = await Avisos.instance.cargar();

      expect(pantalla.recibidos, [avisos]);
      expect(otro.recibidos, isEmpty);
      expect(Avisos.instance.ultimos, avisos);
      Avisos.instance.desuscribir(pantalla);
    });
  });

  group('Adapter', () {
    test('Una planilla CSV de otro sistema se traduce a fichas de VetLink', () {
      const csv = 'N° Caravana;Nombre;Raza;Categoría;Fecha Nac.\n'
          'AR-001;Manchita;Holstein;Vaquillona;03/02/2025\n'
          'AR-002;;Jersey;Ternero;\n'
          ';Sin arete;;Vaca;\n'
          'AR-003;Toro;;Toro;\n'
          'AR-001;Repetida;;Vaca;\n';
      final lectura = FuenteGanado.desdeArchivo('rodeo.csv', csv).leer();

      expect(lectura.animales.map((a) => a.arete), ['AR-001', 'AR-002']);
      expect(lectura.animales.first.etapa, Etapa.vaquilla);
      expect(lectura.animales.first.nacimiento, DateTime(2025, 2, 3));
      expect(lectura.animales[1].etapa, Etapa.ternera);
      expect(lectura.animales[1].nombre, isNull);
      expect(lectura.errores, hasLength(3));
      expect(lectura.errores.join(' '), allOf(contains('falta la identificación'), contains('"Toro"'), contains('repetida')));
    });

    test('Una exportación JSON en inglés usa la misma interfaz', () {
      const json = '{"animals": [{"tag": "US-9", "name": "Daisy", "breed": "Holstein", "category": "cow", "birthDate": "2022-05-10"}]}';
      final FuenteGanado fuente = FuenteGanado.desdeArchivo('export.json', json);
      final lectura = fuente.leer();

      expect(fuente, isA<AdaptadorJsonGanado>());
      expect(lectura.errores, isEmpty);
      expect(lectura.animales.single.titulo, 'Daisy · US-9');
      expect(lectura.animales.single.etapa, Etapa.vaca);
    });

    test('La importación crea solo los animales nuevos', () async {
      final creados = <String>[];
      final importacion = ImportacionGanado(
        existentes: () async => [const Animal(id: 'x', arete: 'ar-001', etapa: Etapa.vaca)],
        crear: (a) async {
          creados.add(a.arete);
          return null;
        },
      );
      final lectura = FuenteGanado.desdeArchivo('rodeo.csv', 'caravana,categoria\nAR-001,vaca\nAR-002,vaca\n').leer();

      final resultado = await importacion.importar(lectura);

      expect(creados, ['AR-002']);
      expect(resultado.creados, 1);
      expect(resultado.omitidos, 1);
    });

    test('Un formato desconocido se rechaza con un mensaje claro', () {
      expect(() => FuenteGanado.desdeArchivo('rodeo.xls', ''), throwsA(isA<FormatException>()));
    });
  });
}
