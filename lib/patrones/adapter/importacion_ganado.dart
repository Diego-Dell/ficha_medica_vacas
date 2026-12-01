import '../../logic/fichas.dart';
import '../../models/animal.dart';
import 'fuente_ganado.dart';

export 'adaptadores.dart';
export 'adaptados.dart';
export 'fuente_ganado.dart';

// 1. Cliente del Adapter: importa en la granja actual lo que entrega cualquier FuenteGanado.
//    No sabe si el archivo vino en CSV o en JSON; no repite aretes que ya existen.
class ResultadoImportacion {
  const ResultadoImportacion({required this.creados, required this.omitidos, required this.errores});
  final int creados;
  final int omitidos;
  final List<String> errores;
}

class ImportacionGanado {
  ImportacionGanado({Future<List<Animal>> Function()? existentes, Future<String?> Function(Animal)? crear})
      : _existentes = existentes ?? (() => Fichas.instance.deLaGranja(conBajas: true)),
        _crear = crear ?? Fichas.instance.crear;

  final Future<List<Animal>> Function() _existentes;
  final Future<String?> Function(Animal) _crear;

  Future<ResultadoImportacion> importar(LecturaGanado lectura) async {
    final ya = {for (final a in await _existentes()) a.arete.toLowerCase()};
    final errores = [...lectura.errores];
    var creados = 0, omitidos = 0;
    for (final animal in lectura.animales) {
      if (ya.contains(animal.arete.toLowerCase())) {
        omitidos++;
        continue;
      }
      final error = await _crear(animal);
      if (error == null) {
        creados++;
      } else {
        errores.add('${animal.arete}: $error');
      }
    }
    return ResultadoImportacion(creados: creados, omitidos: omitidos, errores: errores);
  }
}
