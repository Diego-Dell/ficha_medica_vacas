import '../../models/animal.dart';
import 'adaptadores.dart';
import 'adaptados.dart';

// 1. Patrón Adapter: cada sistema ganadero exporta sus animales con otros nombres y formatos.
//    Objetivo: FuenteGanado (este archivo), lo único que VetLink sabe leer.
//    Adaptados: adaptados.dart, los archivos tal como llegan del otro sistema.
//    Adaptadores: adaptadores.dart, traducen cada formato a fichas de VetLink.
//    Cliente: ImportacionGanado (importacion_ganado.dart) y la pantalla Ganado.

// 2. Resultado de leer un archivo: animales listos y filas que no se pudieron traducir.
class LecturaGanado {
  const LecturaGanado(this.animales, this.errores);
  final List<Animal> animales;
  final List<String> errores;
}

// 3. Objetivo: la interfaz que usa la importación, sin importar de qué sistema venga el archivo.
abstract class FuenteGanado {
  String get sistema;
  LecturaGanado leer();

  // 3.1. Elige el adaptador según la extensión del archivo.
  static FuenteGanado desdeArchivo(String nombre, String contenido) {
    final extension = nombre.split('.').last.toLowerCase();
    return switch (extension) {
      'csv' || 'txt' => AdaptadorCsvGanado(PlanillaCsvGanadera(contenido)),
      'json' => AdaptadorJsonGanado(ExportacionJsonGanadera(contenido)),
      _ => throw const FormatException('Elegí un archivo .csv o .json exportado de otro sistema ganadero'),
    };
  }
}
