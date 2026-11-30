import 'dart:typed_data';

import 'package:excel/excel.dart' as xls;

import '../models/animal.dart';
import 'dosis.dart';
import 'reportes.dart';

// 1. Resumen sanitario de la granja en Excel: una hoja por tema, con el período anterior para comparar.
Uint8List excelGranja(ReporteGranjaDatos datos) {
  final libro = xls.Excel.createExcel();
  final porId = {for (final a in datos.animales) a.id: a};
  String animal(String id) => porId[id]?.titulo ?? id;
  String fecha(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  xls.CellValue t(String? v) => xls.TextCellValue(v ?? '');
  xls.CellValue n(num v) => v is int ? xls.IntCellValue(v) : xls.DoubleCellValue(v.toDouble());

  // 2. Resumen: indicador, período actual, período anterior y diferencia.
  final anterior = datos.anterior;
  final resumen = libro['Resumen'];
  resumen.appendRow([t('Granja'), t(datos.granja.nombre)]);
  resumen.appendRow([t('Período'), t(datos.etiquetaPeriodo)]);
  resumen.appendRow([t('Comparado con'), t(anterior.etiquetaPeriodo)]);
  resumen.appendRow([]);
  resumen.appendRow([t('Indicador'), t('Período'), t('Período anterior'), t('Diferencia')]);
  for (final (nombre, actual, previo) in [
    ('Atenciones clínicas', datos.atencionesPeriodo, anterior.atencionesPeriodo),
    ('Vacunas aplicadas', datos.vacunasAplicadasPeriodo, anterior.vacunasAplicadasPeriodo),
    ('Bajas', datos.bajasPeriodo, anterior.bajasPeriodo),
  ]) {
    resumen.appendRow([t(nombre), n(actual), n(previo), n(actual - previo)]);
  }
  resumen.appendRow([t('Animales activos'), n(datos.activos.length)]);
  resumen.appendRow([t('Tratamientos activos'), n(datos.tratamientosActivos)]);

  // 3. Detalle para filtrar y ordenar en Excel.
  final tratamientos = libro['Tratamientos'];
  tratamientos.appendRow([t('Animal'), t('Medicamento'), t('Dosis'), t('Unidad'), t('Vía'), t('Cada'), t('Duración'), t('Inicio'), t('Retiro'), t('Estado')]);
  for (final x in datos.tratamientos) {
    tratamientos.appendRow([t(animal(x.animalId)), t(x.medicamento), t(numeroCorto(x.dosis)), t(x.unidad), t(x.via),
      t(x.frecuencia), t(x.duracion), t(fecha(x.inicio)), t(x.retiro), t(x.estado)]);
  }
  final prevenciones = libro['Prevenciones'];
  prevenciones.appendRow([t('Animal'), t('Tipo'), t('Nombre'), t('Fecha programada'), t('Estado'), t('Resultado')]);
  for (final p in datos.prevenciones) {
    prevenciones.appendRow([t(animal(p.animalId)), t(p.tipoTexto), t(p.nombre), t(fecha(p.fecha)), t(p.estadoTexto), t(p.resultado)]);
  }
  final atenciones = libro['Atenciones'];
  atenciones.appendRow([t('Fecha'), t('Animal'), t('Tipo'), t('Detalle')]);
  for (final r in datos.atenciones.where((r) => !r.anulado)) {
    atenciones.appendRow([t(fecha(r.fecha)), t(animal(r.animalId)), t(r.titulo), t(r.detalle)]);
  }
  final ganado = libro['Ganado'];
  ganado.appendRow([t('Identificación'), t('Nombre'), t('Etapa'), t('Estado')]);
  for (final Animal a in datos.animales) {
    ganado.appendRow([t(a.arete), t(a.nombre), t(a.etapa.name), t(a.deBaja ? 'De baja' : 'Activa')]);
  }
  libro.setDefaultSheet('Resumen');
  libro.delete('Sheet1');
  return Uint8List.fromList(libro.encode()!);
}
