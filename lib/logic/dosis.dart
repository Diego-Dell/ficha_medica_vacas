// 1. Reglas de dosis compartidas por Tratamiento, Prevención y Aplicación (iguales a las de la API).
const unidadesDosis = ['ml', 'L', 'mg', 'g', 'UI', 'mg/kg', 'ml/kg', 'comprimido', 'bolo', 'pomo'];

String? unidadValida(String? unidad) {
  final buscada = unidad?.trim().toLowerCase();
  for (final u in unidadesDosis) {
    if (u.toLowerCase() == buscada) return u;
  }
  return null;
}

enum UnidadIntervalo {
  horas, dias, meses;

  String get etiqueta => this == dias ? 'días' : name;
  // Límite razonable por unidad: hasta 30 días en horas, un año en días y dos años en meses.
  int get maximo => switch (this) { horas => 720, dias => 365, meses => 24 };

  static UnidadIntervalo de(String frecuencia) {
    final texto = frecuencia.toLowerCase();
    if (texto.contains('mes')) return meses;
    if (RegExp(r'd[ií]a').hasMatch(texto)) return dias;
    return horas;
  }
}

String textoCada(int cantidad, [UnidadIntervalo unidad = UnidadIntervalo.horas]) => switch (unidad) {
  UnidadIntervalo.horas => '$cantidad h',
  UnidadIntervalo.dias => textoDuracion(cantidad),
  UnidadIntervalo.meses => '$cantidad ${cantidad == 1 ? 'mes' : 'meses'}',
};
String textoDuracion(int dias) => '$dias ${dias == 1 ? 'día' : 'días'}';

int? numeroDe(String? texto) {
  final m = RegExp(r'(\d+)').firstMatch(texto ?? '');
  return m == null ? null : int.tryParse(m.group(1)!);
}

bool formatoCada(String texto) => RegExp(r'^([1-9]\d{0,2})\s*(?:h|d[ií]as?|mes(?:es)?)$', caseSensitive: false).hasMatch(texto.trim());
bool dentroDelLimite(String texto) => (numeroDe(texto) ?? 0) <= UnidadIntervalo.de(texto).maximo;
bool formatoDuracion(String texto) => RegExp(r'^[1-9]\d{0,2}\s*(?:d[ií]as?|mes(?:es)?)$', caseSensitive: false).hasMatch(texto.trim());

// 3. Total de dosis: duración en horas dividida por cada cuántas horas.
int? totalDosis(String? frecuencia, String? duracion, {DateTime? inicio}) {
  if (frecuencia != null && frecuencia.toLowerCase().contains('única')) return 1;
  double? horasDuracion = _horas(duracion, 24);
  if (UnidadIntervalo.de(duracion ?? '') == UnidadIntervalo.meses) {
    final meses = numeroDe(duracion);
    if (inicio == null || meses == null || meses < 1 || meses > 999) return null;
    final desde = DateTime.utc(inicio.year, inicio.month, inicio.day);
    horasDuracion = _sumarMeses(desde, meses).difference(desde).inHours.toDouble();
  }
  if (UnidadIntervalo.de(frecuencia ?? '') == UnidadIntervalo.meses) {
    final paso = numeroDe(frecuencia);
    final dias = horasDuracion == null ? null : (horasDuracion / 24).toInt();
    if (inicio == null || paso == null || paso < 1 || dias == null || dias < 1) return null;
    final fin = DateTime.utc(inicio.year, inicio.month, inicio.day + dias);
    var total = 1;
    while (true) {
      final siguiente = _sumarMeses(inicio, paso * total);
      if (!siguiente.isBefore(fin)) return total;
      total++;
    }
  }
  final horas = _horas(frecuencia, 1);
  final total = horasDuracion;
  if (horas == null || total == null || horas <= 0 || total <= 0) return null;
  final n = (total / horas).ceil();
  return n < 1 ? 1 : n;
}

DateTime _sumarMeses(DateTime inicio, int meses) {
  final mes = inicio.month + meses;
  final ultimoDia = DateTime.utc(inicio.year, mes + 1, 0).day;
  return DateTime.utc(inicio.year, mes, inicio.day.clamp(1, ultimoDia));
}

double? _horas(String? texto, double porDefecto) {
  final m = RegExp(r'(\d+(?:[.,]\d+)?)\s*([a-záéíóú]*)', caseSensitive: false).firstMatch(texto ?? '');
  if (m == null) return null;
  final n = double.parse(m.group(1)!.replaceAll(',', '.'));
  final u = m.group(2)!.toLowerCase();
  if (u.startsWith('h')) return n;
  if (u.startsWith('d')) return n * 24;
  if (u.startsWith('s')) return n * 24 * 7;
  return n * porDefecto;
}

String numeroCorto(double valor) =>
    valor == valor.roundToDouble() ? valor.toStringAsFixed(0) : valor.toString().replaceAll('.', ',');

// 4. Último día de una indicación: inicio más la duración en días o meses.
DateTime? ultimoDia(DateTime inicio, String? duracion) {
  final n = numeroDe(duracion);
  if (n == null || n < 1) return null;
  final dia = DateTime(inicio.year, inicio.month, inicio.day);
  if (UnidadIntervalo.de(duracion!) != UnidadIntervalo.meses) return dia.add(Duration(days: n - 1));
  final fin = _sumarMeses(DateTime.utc(dia.year, dia.month, dia.day), n);
  return DateTime(fin.year, fin.month, fin.day).subtract(const Duration(days: 1));
}

// 5. Días de retiro de leche a partir de un texto como "4 días" o "72 h".
int? diasDeRetiro(String? retiro) {
  final horas = _horas(retiro, 24);
  if (horas == null || horas <= 0) return null;
  return (horas / 24).ceil();
}
