import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// 1. Archivo ya guardado: dónde quedó y si está en la carpeta Descargas del celular.
class ArchivoGuardado {
  const ArchivoGuardado(this.uri, this.mime, {required this.enDescargas});
  final String uri;
  final String mime;
  final bool enDescargas;
}

// 2. Guarda reportes en el dispositivo.
//    Android 10 o superior: directo en Descargas/VetLink, sin diálogo (MainActivity.kt).
//    Android anterior, iOS y escritorio: el diálogo "Guardar como" del sistema.
abstract final class Descargas {
  static const _canal = MethodChannel('vetlink/descargas');
  static const carpeta = 'Descargas › VetLink';

  static bool get _android => !kIsWeb && Platform.isAndroid;

  // 2.1. Devuelve dónde quedó, o null si la persona canceló el diálogo.
  static Future<ArchivoGuardado?> guardar(String nombre, Uint8List bytes, String mime, String titulo) async {
    if (bytes.isEmpty) throw const FormatException('El archivo quedó vacío');
    if (_android) {
      final uri = await _canal.invokeMethod<String>('guardar', {'nombre': nombre, 'mime': mime, 'bytes': bytes});
      if (uri != null) return ArchivoGuardado(uri, mime, enDescargas: true);
    }
    final uri = await FilePicker.saveFile(dialogTitle: titulo, fileName: nombre, bytes: bytes, mimeType: mime);
    return uri == null ? null : ArchivoGuardado(uri.toString(), mime, enDescargas: false);
  }

  // 2.2. Abre el archivo guardado con la app del celular; false si no hay ninguna que lo abra.
  static Future<bool> abrir(ArchivoGuardado archivo) async {
    if (!_android || !archivo.enDescargas) return false;
    try {
      return await _canal.invokeMethod<bool>('abrir', {'uri': archivo.uri, 'mime': archivo.mime}) ?? false;
    } on PlatformException {
      return false;
    }
  }
}
