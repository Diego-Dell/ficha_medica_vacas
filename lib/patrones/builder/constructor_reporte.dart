import 'package:excel/excel.dart' as xls;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

// 1. Builder: separa los pasos para armar un reporte del formato final (PDF, Excel).
//    El director (DirectorReporte en reportes.dart) decide qué pasos y en qué orden;
//    cada constructor concreto decide cómo se ve cada paso.

// 2. Tono con el que se resalta un valor o el estado de una tarjeta.
enum Tono { normal, bueno, malo, aviso, neutro }

// 3. Línea de una tarjeta: texto común, dato secundario o advertencia.
enum EstiloLinea { normal, suave, alerta }

class Linea {
  const Linea(this.texto, [this.estilo = EstiloLinea.normal]);
  const Linea.suave(this.texto) : estilo = EstiloLinea.suave;
  const Linea.alerta(this.texto) : estilo = EstiloLinea.alerta;

  final String texto;
  final EstiloLinea estilo;
}

// 4. Interfaz Builder: los mismos pasos sirven para cualquier formato.
abstract class ConstructorReporte {
  void encabezado(String titulo, String subtitulo);
  void pie(DateTime generadoEn);
  void alerta(String texto, {bool peligro = true});
  void seccion(String titulo, {bool alerta = false});
  void fila(String etiqueta, String valor, {Tono tono = Tono.normal});
  void nota(String texto);
  void tarjeta(String titulo, {String? estado, Tono tonoEstado = Tono.neutro, bool marcada = false, List<Linea> lineas = const []});
  void tabla(List<String> encabezados, List<List<String>> filas);
  Future<Uint8List> construir();
}

String fechaReporte(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

// 5. Constructor concreto PDF: paleta institucional verde, blanco y rojo de alerta.
class ConstructorPdf implements ConstructorReporte {
  ConstructorPdf(this._tema);

  // 5.1. Carga la fuente Figtree una sola vez; sin ella usa la fuente base del PDF.
  static Future<ConstructorPdf> crear() async => ConstructorPdf(await _cargarTema());

  static final _verde = PdfColor.fromHex('#2F5D46');
  static final _verdeOscuro = PdfColor.fromHex('#24402F');
  static final _verdeSuave = PdfColor.fromHex('#E6EBDF');
  static final _rojo = PdfColor.fromHex('#A2453D');
  static final _rojoFondo = PdfColor.fromHex('#F6E4E1');
  static final _ambarFondo = PdfColor.fromHex('#FCEFD9');
  static final _ambarTexto = PdfColor.fromHex('#9A5B13');
  static const _blanco = PdfColors.white;
  static final _gris = PdfColor.fromHex('#5F6B60');
  static final _borde = PdfColor.fromHex('#DDE1D6');

  static pw.ThemeData? _temaPdf;

  static Future<pw.ThemeData> _cargarTema() async {
    if (_temaPdf != null) return _temaPdf!;
    try {
      final normal = pw.Font.ttf(await rootBundle.load('assets/fonts/Figtree-Regular.ttf'));
      final negrita = pw.Font.ttf(await rootBundle.load('assets/fonts/Figtree-SemiBold.ttf'));
      return _temaPdf = pw.ThemeData.withFont(base: normal, bold: negrita);
    } on Object {
      return _temaPdf = pw.ThemeData.base();
    }
  }

  final pw.ThemeData _tema;
  pw.Widget _encabezado = pw.SizedBox.shrink();
  pw.Widget _pie = pw.SizedBox.shrink();
  final _contenido = <pw.Widget>[];
  ({String titulo, bool alerta, List<pw.Widget> hijos})? _seccion;

  static pw.TextStyle _estilo({double tam = 10, pw.FontWeight peso = pw.FontWeight.normal, PdfColor? color}) =>
      pw.TextStyle(fontSize: tam, fontWeight: peso, color: color);

  static PdfColor _color(Tono tono) => switch (tono) {
        Tono.normal => _verdeOscuro,
        Tono.bueno => _verde,
        Tono.malo => _rojo,
        Tono.aviso => _ambarTexto,
        Tono.neutro => _gris,
      };

  // 5.2. Lo que llega después de abrir una sección queda dentro de ella.
  void _agregar(pw.Widget w) => (_seccion?.hijos ?? _contenido).add(w);

  void _cerrarSeccion() {
    final s = _seccion;
    if (s == null) return;
    _seccion = null;
    _contenido.add(pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: pw.BoxDecoration(color: s.alerta ? _rojo : _verde, borderRadius: pw.BorderRadius.circular(4)),
            child: pw.Text(s.titulo, style: _estilo(tam: 11, peso: pw.FontWeight.bold, color: _blanco)),
          ),
          pw.SizedBox(height: 6),
          ...s.hijos,
        ],
      ),
    ));
  }

  @override
  void encabezado(String titulo, String subtitulo) => _encabezado = pw.Container(
        padding: const pw.EdgeInsets.all(16),
        decoration: pw.BoxDecoration(color: _verde, borderRadius: pw.BorderRadius.circular(8)),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('VetLink · Reporte sanitario', style: _estilo(peso: pw.FontWeight.bold, color: _verdeSuave)),
                  pw.SizedBox(height: 4),
                  pw.Text(titulo, style: _estilo(tam: 16, peso: pw.FontWeight.bold, color: _blanco)),
                  pw.SizedBox(height: 2),
                  pw.Text(subtitulo, style: _estilo(color: _verdeSuave)),
                ],
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: pw.BoxDecoration(color: _blanco, borderRadius: pw.BorderRadius.circular(4)),
              child: pw.Text('PDF', style: _estilo(tam: 9, peso: pw.FontWeight.bold, color: _verde)),
            ),
          ],
        ),
      );

  @override
  void pie(DateTime generadoEn) => _pie = pw.Container(
        alignment: pw.Alignment.centerRight,
        padding: const pw.EdgeInsets.only(top: 8),
        decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _borde, width: 0.5))),
        child: pw.Text('VetLink · Generado el ${fechaReporte(generadoEn)}', style: _estilo(tam: 8, color: _gris)),
      );

  @override
  void alerta(String texto, {bool peligro = true}) => _agregar(pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(bottom: 8),
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: peligro ? _rojoFondo : _ambarFondo,
          border: pw.Border.all(color: peligro ? _rojo : _ambarTexto, width: 0.6),
          borderRadius: pw.BorderRadius.circular(4),
        ),
        child: pw.Text(texto, style: _estilo(tam: 9, peso: pw.FontWeight.bold, color: peligro ? _rojo : _ambarTexto)),
      ));

  @override
  void seccion(String titulo, {bool alerta = false}) {
    _cerrarSeccion();
    _seccion = (titulo: titulo, alerta: alerta, hijos: <pw.Widget>[]);
  }

  @override
  void fila(String etiqueta, String valor, {Tono tono = Tono.normal}) => _agregar(pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(width: 175, child: pw.Text(etiqueta, style: _estilo(peso: pw.FontWeight.bold, color: _verdeOscuro))),
            pw.SizedBox(width: 8),
            pw.Expanded(child: pw.Text(valor, style: _estilo(color: _color(tono)))),
          ],
        ),
      ));

  @override
  void nota(String texto) => _agregar(pw.Text(texto, style: _estilo(color: _gris)));

  @override
  void tarjeta(String titulo, {String? estado, Tono tonoEstado = Tono.neutro, bool marcada = false, List<Linea> lineas = const []}) =>
      _agregar(pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 8),
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: marcada ? _rojo : _verde, width: 0.6),
          borderRadius: pw.BorderRadius.circular(4),
          color: marcada ? _rojoFondo : _blanco,
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(titulo, style: _estilo(peso: pw.FontWeight.bold, color: marcada ? _rojo : _verdeOscuro)),
                ),
                if (estado != null)
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: pw.BoxDecoration(color: _color(tonoEstado), borderRadius: pw.BorderRadius.circular(4)),
                    child: pw.Text(estado, style: _estilo(tam: 8, color: _blanco)),
                  ),
              ],
            ),
            for (final l in lineas)
              pw.Text(
                l.texto,
                style: switch (l.estilo) {
                  EstiloLinea.normal => _estilo(color: _verdeOscuro),
                  EstiloLinea.suave => _estilo(tam: 9, color: _gris),
                  EstiloLinea.alerta => _estilo(tam: 9, peso: pw.FontWeight.bold, color: _rojo),
                },
              ),
          ],
        ),
      ));

  @override
  void tabla(List<String> encabezados, List<List<String>> filas) {
    if (filas.isEmpty) return;
    _agregar(pw.TableHelper.fromTextArray(
      border: pw.TableBorder.all(color: _verde, width: 0.5),
      headerStyle: _estilo(tam: 9, peso: pw.FontWeight.bold, color: _blanco),
      cellStyle: _estilo(tam: 8.5, color: _verdeOscuro),
      headerDecoration: pw.BoxDecoration(color: _verde),
      cellPadding: const pw.EdgeInsets.all(4),
      headers: encabezados,
      data: filas,
    ));
  }

  // 5.3. Arma el documento A4 con encabezado y pie en cada página.
  @override
  Future<Uint8List> construir() {
    _cerrarSeccion();
    final encabezado = _encabezado, pie = _pie;
    final contenido = [pw.SizedBox(height: 10), ..._contenido];
    final pdf = pw.Document(theme: _tema)
      ..addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => encabezado,
        footer: (_) => pie,
        build: (_) => contenido,
      ));
    return pdf.save();
  }
}

// 6. Constructor concreto Excel: los mismos pasos en una hoja, una fila por dato.
class ConstructorExcel implements ConstructorReporte {
  ConstructorExcel() {
    _libro.rename('Sheet1', 'Reporte');
  }

  final _libro = xls.Excel.createExcel();
  xls.Sheet get _hoja => _libro['Reporte'];

  void _fila(List<String> celdas) => _hoja.appendRow([for (final c in celdas) xls.TextCellValue(c)]);

  static String _tono(Tono tono) => switch (tono) {
        Tono.malo => 'Atención',
        Tono.aviso => 'Pendiente',
        _ => '',
      };

  @override
  void encabezado(String titulo, String subtitulo) {
    _fila(['VetLink · Reporte sanitario']);
    _fila([titulo]);
    _fila([subtitulo]);
  }

  @override
  void pie(DateTime generadoEn) => _fila(['Generado el', fechaReporte(generadoEn)]);

  @override
  void alerta(String texto, {bool peligro = true}) => _fila([peligro ? 'Alerta' : 'Aviso', texto]);

  @override
  void seccion(String titulo, {bool alerta = false}) {
    _hoja.appendRow([]);
    _fila([titulo]);
  }

  @override
  void fila(String etiqueta, String valor, {Tono tono = Tono.normal}) =>
      _fila([etiqueta.trim(), valor, if (_tono(tono).isNotEmpty) _tono(tono)]);

  @override
  void nota(String texto) => _fila([texto]);

  @override
  void tarjeta(String titulo, {String? estado, Tono tonoEstado = Tono.neutro, bool marcada = false, List<Linea> lineas = const []}) =>
      _fila([titulo, estado ?? '', lineas.map((l) => l.texto).join(' · ')]);

  @override
  void tabla(List<String> encabezados, List<List<String>> filas) {
    if (filas.isEmpty) return;
    _fila(encabezados);
    filas.forEach(_fila);
  }

  @override
  Future<Uint8List> construir() async => Uint8List.fromList(_libro.encode()!);
}
