import 'dart:convert';

import 'package:http/http.dart' as http;

import 'comando_sanitario.dart';
import 'receptor_api.dart';

// 1. RF-07: estados que ve la persona en cada registro sanitario.
enum EstadoRegistro {
  guardadoEnDispositivo('Guardado en el dispositivo'),
  pendiente('Pendiente de envío'),
  sincronizado('Sincronizado'),
  rechazado('Rechazado por el servidor');

  const EstadoRegistro(this.etiqueta);
  final String etiqueta;
}

// 2. Comando concreto: registro guardado en el celular con granja, animal, autor y el cuerpo con su id.
class Pendiente implements ComandoSanitario {
  Pendiente({
    required this.id,
    required this.tipo,
    required this.ruta,
    required this.cuerpo,
    required this.granjaId,
    required this.animalId,
    required this.autorId,
    required this.descripcion,
    this.metodo = 'POST',
    this.recursoId,
    this.estado = EstadoRegistro.guardadoEnDispositivo,
    this.intentos = 0,
    this.error,
    DateTime? creadoEn,
    this.sincronizadoEn,
  }) : creadoEn = creadoEn ?? DateTime.now();

  final String id, tipo, ruta, granjaId, animalId, autorId, descripcion;
  // Las correcciones van por PUT (o POST con versión) sobre un registro que ya existe en el servidor.
  final String metodo;
  final String? recursoId;
  final Map<String, dynamic> cuerpo;
  EstadoRegistro estado;
  int intentos;
  String? error;
  final DateTime creadoEn;
  DateTime? sincronizadoEn;

  bool get porEnviar => estado == EstadoRegistro.guardadoEnDispositivo || estado == EstadoRegistro.pendiente;
  bool get esCorreccion => recursoId != null;

  // 3. Ejecutar el comando: el receptor envía el registro con su método y ruta guardados.
  @override
  Future<http.Response> ejecutar(ReceptorApi api) => api.enviar(metodo, ruta, cuerpo);

  Map<String, Object?> aFila() => {
        'id': id,
        'tipo': tipo,
        'ruta': ruta,
        'cuerpo': jsonEncode(cuerpo),
        'granja_id': granjaId,
        'animal_id': animalId,
        'autor_id': autorId,
        'descripcion': descripcion,
        'metodo': metodo,
        'recurso_id': recursoId,
        'estado': estado.name,
        'intentos': intentos,
        'error': error,
        'creado_en': creadoEn.toIso8601String(),
        'sincronizado_en': sincronizadoEn?.toIso8601String(),
      };

  factory Pendiente.desdeFila(Map<String, Object?> f) => Pendiente(
        id: f['id'] as String,
        tipo: f['tipo'] as String,
        ruta: f['ruta'] as String,
        cuerpo: jsonDecode(f['cuerpo'] as String) as Map<String, dynamic>,
        granjaId: f['granja_id'] as String,
        animalId: f['animal_id'] as String,
        autorId: f['autor_id'] as String,
        descripcion: f['descripcion'] as String,
        metodo: f['metodo'] as String? ?? 'POST',
        recursoId: f['recurso_id'] as String?,
        estado: EstadoRegistro.values.byName(f['estado'] as String),
        intentos: f['intentos'] as int? ?? 0,
        error: f['error'] as String?,
        creadoEn: DateTime.parse(f['creado_en'] as String),
        sincronizadoEn: f['sincronizado_en'] == null ? null : DateTime.parse(f['sincronizado_en'] as String),
      );
}
