const tiposPrevencion = {
  'Vacuna': 'Vacuna',
  'Desparasitacion': 'Desparasitación',
  'Control': 'Control',
};

class Prevencion {
  Prevencion.fromMap(Map<String, dynamic> fila)
    : id = fila['id'] as String,
      animalId = _valor(fila, 'ficha_id', 'fichaBovinaId') as String,
      autorId = _valor(fila, 'programado_por', 'cuentaVeterinarioId') as String,
      tipo = fila['tipo'] as String,
      nombre = fila['nombre'] as String,
      resultado = fila['resultado'] as String?,
      fecha = DateTime.parse(
        _valor(fila, 'fecha_programada', 'fechaProgramada') as String,
      ),
      estado = fila['estado'] as String,
      realizada = _valor(fila, 'fecha_realizacion', 'fechaRealizacion') == null
          ? null
          : DateTime.parse(
              _valor(fila, 'fecha_realizacion', 'fechaRealizacion') as String,
            ).toLocal(),
      dosis = (fila['dosis'] as num?)?.toDouble(),
      unidad = fila['unidad'] as String?,
      version = fila['version'] as int? ?? 1,
      sinSincronizar = fila['sinSincronizar'] == true;

  static dynamic _valor(Map<String, dynamic> fila, String base, String api) =>
      fila.containsKey(base) ? fila[base] : fila[api];

  final String id, animalId, autorId, tipo, nombre, estado;
  final String? resultado;
  final DateTime fecha;
  final DateTime? realizada;
  final double? dosis;
  final String? unidad;
  final int version;
  final bool sinSincronizar;
  // Vacunas y desparasitaciones anteriores a la dosis obligatoria.
  bool get faltaDosis => pendiente && !esControl && (dosis == null || (unidad?.trim().isEmpty ?? true));
  bool get pendiente => estado.toLowerCase() == 'pendiente';
  bool get esControl => tipo.toLowerCase() == 'control';
  String get tipoTexto =>
      tiposPrevencion.entries
          .where((e) => e.key.toLowerCase() == tipo.toLowerCase())
          .firstOrNull
          ?.value ??
      tipo;
  String get estadoTexto => switch (estado.toLowerCase()) {
    'pendiente' => 'Pendiente',
    'realizada' => 'Realizado',
    'cancelada' => 'Cancelado',
    _ => estado,
  };
}
