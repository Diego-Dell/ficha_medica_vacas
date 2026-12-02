import '../../logic/validaciones.dart';
import '../../models/animal.dart';
import 'adaptados.dart';
import 'fuente_ganado.dart';

// 1. Traducciones comunes a los dos adaptadores.
Etapa? _etapa(String? texto) => switch (texto?.trim().toLowerCase()) {
      'vaca' || 'vacas' || 'cow' || 'adulta' => Etapa.vaca,
      'vaquilla' || 'vaquillona' || 'vaquillas' || 'heifer' || 'novilla' => Etapa.vaquilla,
      'ternera' || 'ternero' || 'terneras' || 'calf' || 'becerra' => Etapa.ternera,
      _ => null,
    };

// 1.0. Solo fechas de calendario reales: 31/02/2025 se rechaza en vez de convertirse en 03/03/2025.
DateTime? _fecha(String? texto) {
  final t = texto?.trim() ?? '';
  if (t.isEmpty) return null;
  final dma = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$').firstMatch(t);
  if (dma != null) return fechaExacta(int.parse(dma[3]!), int.parse(dma[2]!), int.parse(dma[1]!));
  final amd = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(t);
  if (amd != null) return fechaExacta(int.parse(amd[1]!), int.parse(amd[2]!), int.parse(amd[3]!));
  return null;
}

String? _texto(Object? valor) {
  final t = valor?.toString().trim() ?? '';
  return t.isEmpty ? null : t;
}

// 1.1. Arma la ficha o explica por qué la fila no sirve.
(Animal?, String?) _animal(int fila, {String? arete, String? nombre, String? raza, String? etapa, String? nacimiento}) {
  if (arete == null) return (null, 'Fila $fila: falta la identificación (arete o caravana)');
  final e = _etapa(etapa);
  if (e == null) return (null, 'Fila $fila ($arete): la categoría "${etapa ?? ''}" no es Vaca, Vaquilla ni Ternera');
  final fecha = _fecha(nacimiento);
  if (nacimiento != null && fecha == null) return (null, 'Fila $fila ($arete): la fecha "$nacimiento" no es válida');
  if (fecha != null && fecha.isAfter(DateTime.now())) return (null, 'Fila $fila ($arete): la fecha de nacimiento es futura');
  return (Animal(arete: arete, nombre: nombre, raza: raza, etapa: e, nacimiento: fecha), null);
}

// 1.2. Junta las filas válidas y descarta aretes repetidos en el mismo archivo.
LecturaGanado _juntar(Iterable<(Animal?, String?)> resultados) {
  final animales = <Animal>[];
  final errores = <String>[];
  final vistos = <String>{};
  for (final (animal, error) in resultados) {
    if (error != null) errores.add(error);
    if (animal == null) continue;
    if (!vistos.add(animal.arete.toLowerCase())) {
      errores.add('La identificación ${animal.arete} está repetida en el archivo');
      continue;
    }
    animales.add(animal);
  }
  return LecturaGanado(animales, errores);
}

// 2. Adaptador CSV: reconoce los nombres de columna más comunes de las planillas ganaderas.
class AdaptadorCsvGanado implements FuenteGanado {
  AdaptadorCsvGanado(this._planilla);
  final PlanillaCsvGanadera _planilla;

  @override
  String get sistema => 'Planilla CSV';

  static String? _columna(Map<String, String> fila, List<String> nombres) {
    for (final n in nombres) {
      if (_texto(fila[n]) case final String valor) return valor;
    }
    return null;
  }

  @override
  LecturaGanado leer() => _juntar([
        for (final (i, f) in _planilla.filas().indexed)
          _animal(
            i + 2,
            arete: _columna(f, ['caravana', 'n_caravana', 'nro_caravana', 'arete', 'identificacion', 'rp', 'id']),
            nombre: _columna(f, ['nombre', 'apodo']),
            raza: _columna(f, ['raza']),
            etapa: _columna(f, ['categoria', 'etapa', 'tipo']),
            nacimiento: _columna(f, ['fecha_nac', 'fecha_de_nacimiento', 'nacimiento', 'f_nac']),
          ),
      ]);
}

// 3. Adaptador JSON: traduce los campos en inglés del otro sistema a la ficha de VetLink.
class AdaptadorJsonGanado implements FuenteGanado {
  AdaptadorJsonGanado(this._exportacion);
  final ExportacionJsonGanadera _exportacion;

  @override
  String get sistema => 'Exportación JSON';

  @override
  LecturaGanado leer() => _juntar([
        for (final (i, a) in _exportacion.animals().indexed)
          _animal(
            i + 1,
            arete: _texto(a['tag'] ?? a['eid']),
            nombre: _texto(a['name']),
            raza: _texto(a['breed']),
            etapa: _texto(a['category'] ?? a['stage']),
            nacimiento: _texto(a['birthDate'] ?? a['birth_date']),
          ),
      ]);
}
