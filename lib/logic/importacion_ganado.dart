import 'dart:convert';

import '../models/animal.dart';
import 'fichas.dart';

// 1. Patrón Adapter: cada sistema ganadero exporta sus animales con otros nombres y formatos.
//    Objetivo: FuenteGanado, lo único que VetLink sabe leer.
//    Adaptados: PlanillaCsvGanadera y ExportacionJsonGanadera, tal como llegan del otro sistema.
//    Adaptadores: AdaptadorCsvGanado y AdaptadorJsonGanado traducen cada uno a fichas de VetLink.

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

// 4. Adaptado 1: planilla CSV de un software ganadero (separada por ; o ,), con sus propios encabezados.
class PlanillaCsvGanadera {
  PlanillaCsvGanadera(this.texto);
  final String texto;

  List<Map<String, String>> filas() {
    final lineas = const LineSplitter().convert(texto.replaceFirst('﻿', '')).where((l) => l.trim().isNotEmpty).toList();
    if (lineas.isEmpty) return const [];
    final separador = lineas.first.contains(';') ? ';' : ',';
    final encabezados = [for (final e in lineas.first.split(separador)) _clave(e)];
    return [
      for (final linea in lineas.skip(1))
        {
          for (final (i, valor) in linea.split(separador).indexed)
            if (i < encabezados.length) encabezados[i]: valor.trim(),
        },
    ];
  }

  // 4.1. Encabezados sin tildes ni mayúsculas para reconocer "Caravana", "N° caravana", "FECHA NAC.", etc.
  static String _clave(String texto) => texto
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[áä]'), 'a')
      .replaceAll(RegExp('[éë]'), 'e')
      .replaceAll(RegExp('[íï]'), 'i')
      .replaceAll(RegExp('[óö]'), 'o')
      .replaceAll(RegExp('[úü]'), 'u')
      .replaceAll('ñ', 'n')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
}

// 5. Adaptado 2: exportación JSON de otro sistema, en inglés: {"animals": [{"tag", "name", "breed", "category", "birthDate"}]}.
class ExportacionJsonGanadera {
  ExportacionJsonGanadera(this.texto);
  final String texto;

  List<Map<String, dynamic>> animals() {
    final datos = jsonDecode(texto);
    final lista = datos is Map ? datos['animals'] : datos;
    if (lista is! List) throw const FormatException('El JSON no trae la lista "animals"');
    return [for (final a in lista) if (a is Map) Map<String, dynamic>.from(a)];
  }
}

// 6. Traducciones comunes a los dos adaptadores.
Etapa? _etapa(String? texto) => switch (texto?.trim().toLowerCase()) {
      'vaca' || 'vacas' || 'cow' || 'adulta' => Etapa.vaca,
      'vaquilla' || 'vaquillona' || 'vaquillas' || 'heifer' || 'novilla' => Etapa.vaquilla,
      'ternera' || 'ternero' || 'terneras' || 'calf' || 'becerra' => Etapa.ternera,
      _ => null,
    };

DateTime? _fecha(String? texto) {
  final t = texto?.trim() ?? '';
  if (t.isEmpty) return null;
  final dma = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$').firstMatch(t);
  if (dma != null) {
    return DateTime(int.parse(dma[3]!), int.parse(dma[2]!), int.parse(dma[1]!));
  }
  return DateTime.tryParse(t);
}

String? _texto(Object? valor) {
  final t = valor?.toString().trim() ?? '';
  return t.isEmpty ? null : t;
}

// 6.1. Arma la ficha o explica por qué la fila no sirve.
(Animal?, String?) _animal(int fila, {String? arete, String? nombre, String? raza, String? etapa, String? nacimiento}) {
  if (arete == null) return (null, 'Fila $fila: falta la identificación (arete o caravana)');
  final e = _etapa(etapa);
  if (e == null) return (null, 'Fila $fila ($arete): la categoría "${etapa ?? ''}" no es Vaca, Vaquilla ni Ternera');
  final fecha = _fecha(nacimiento);
  if (nacimiento != null && fecha == null) return (null, 'Fila $fila ($arete): la fecha "$nacimiento" no es válida');
  if (fecha != null && fecha.isAfter(DateTime.now())) return (null, 'Fila $fila ($arete): la fecha de nacimiento es futura');
  return (Animal(arete: arete, nombre: nombre, raza: raza, etapa: e, nacimiento: fecha), null);
}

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

// 7. Adaptador CSV: reconoce los nombres de columna más comunes de las planillas ganaderas.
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

// 8. Adaptador JSON: traduce los campos en inglés del otro sistema a la ficha de VetLink.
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

// 9. Importa en la granja actual lo que entrega cualquier FuenteGanado; no repite aretes que ya existen.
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
