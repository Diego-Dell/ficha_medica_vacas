import 'dart:convert';

// 1. Adaptado 1: planilla CSV de un software ganadero (separada por ; o ,), con sus propios encabezados.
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

  // 1.1. Encabezados sin tildes ni mayúsculas para reconocer "Caravana", "N° caravana", "FECHA NAC.", etc.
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

// 2. Adaptado 2: exportación JSON de otro sistema, en inglés: {"animals": [{"tag", "name", "breed", "category", "birthDate"}]}.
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
