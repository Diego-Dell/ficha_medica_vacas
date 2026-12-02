import '../models/animal.dart';

// 1. Reglas de entrada comunes a toda la app: devuelven null si el dato es válido o el mensaje para mostrar.

// 2. Contraseña: 8 a 72 caracteres, con letras y números, sin espacios al borde, sin claves comunes ni secuencias.
const largoMinimoContrasena = 8;
const reglaContrasena = 'Al menos 8 caracteres, con letras y números. Evitá secuencias como 1234 o abcd.';

const _clavesComunes = [
  'password', 'passw0rd', 'contrasena', 'contraseña', 'qwerty', 'asdfgh', 'zxcvbn',
  'vetlink', 'admin', 'iloveyou', 'welcome', 'letmein', 'monkey', 'dragon',
];

String? validarContrasena(String? valor) {
  final clave = valor ?? '';
  if (clave.trim().isEmpty) return 'Ingresá una contraseña';
  if (clave != clave.trim()) return 'No empieces ni termines la contraseña con espacios';
  if (clave.length < largoMinimoContrasena) return 'Usá al menos $largoMinimoContrasena caracteres';
  if (clave.length > 72) return 'Máximo 72 caracteres';
  if (!RegExp(r'\p{L}', unicode: true).hasMatch(clave)) return 'Incluí al menos una letra';
  if (!RegExp(r'\d').hasMatch(clave)) return 'Incluí al menos un número';
  final minuscula = clave.toLowerCase();
  if (_clavesComunes.any(minuscula.contains)) return 'Es una contraseña muy común; elegí otra';
  if (tieneSecuencia(minuscula)) return 'Evitá secuencias como 1234, abcd o caracteres repetidos';
  return null;
}

// 2.1. Cuatro caracteres seguidos iguales, ascendentes o descendentes (aaaa, 1234, dcba).
bool tieneSecuencia(String texto) {
  final c = texto.codeUnits;
  for (var i = 0; i + 3 < c.length; i++) {
    final a = c[i], b = c[i + 1], d = c[i + 2], e = c[i + 3];
    if (a == b && b == d && d == e) return true;
    if (!_alfanumerico(a) || !_alfanumerico(b) || !_alfanumerico(d) || !_alfanumerico(e)) continue;
    if (b - a == 1 && d - b == 1 && e - d == 1) return true;
    if (a - b == 1 && b - d == 1 && d - e == 1) return true;
  }
  return false;
}

bool _alfanumerico(int c) => (c >= 48 && c <= 57) || (c >= 97 && c <= 122);

// 3. Nombre de una persona: letras con tildes, espacios, apóstrofes y guiones; nada sin letras.
final _nombrePersona = RegExp(r"^[\p{L}\p{M}]+(?:[ '’\-][\p{L}\p{M}]+)*$", unicode: true);

String? validarNombrePersona(String? valor) {
  final nombre = (valor ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
  if (nombre.isEmpty) return 'Campo obligatorio';
  if (nombre.length < 2) return 'Escribí al menos 2 letras';
  if (nombre.length > 120) return 'Máximo 120 caracteres';
  if (!_nombrePersona.hasMatch(nombre)) return 'Usá solo letras, espacios, apóstrofes y guiones';
  return null;
}

// 4. Correo con formato nombre@dominio.ext.
final _correo = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

String? validarCorreo(String? valor) {
  final correo = (valor ?? '').trim();
  if (correo.isEmpty) return 'Campo obligatorio';
  if (correo.length > 254 || !_correo.hasMatch(correo)) return 'Ingresá un correo válido';
  return null;
}

// 5. Superficie en hectáreas: número finito y positivo, hasta 2 decimales (acepta coma).
final _superficie = RegExp(r'^\d{1,7}(?:\.\d{1,2})?$');

String? validarSuperficie(String? valor) {
  final texto = (valor ?? '').trim().replaceAll(',', '.');
  if (texto.isEmpty) return 'Campo obligatorio';
  if (!_superficie.hasMatch(texto)) return 'Ingresá las hectáreas, por ejemplo 12,5';
  final numero = double.parse(texto);
  if (!numero.isFinite || numero <= 0) return 'Debe ser mayor a 0';
  if (numero > 1000000) return 'Máximo 1.000.000 hectáreas';
  return null;
}

// 6. RUNSA: la misma regla al registrar y al editar.
String? validarRunsa(String? valor) {
  final runsa = (valor ?? '').trim();
  if (runsa.isEmpty) return 'Campo obligatorio';
  if (runsa.length < 3) return 'Escribí al menos 3 caracteres';
  if (runsa.length > 30) return 'Máximo 30 caracteres';
  return null;
}

// 7. Texto con largo máximo (los mismos límites que la API, para no guardar algo que luego rechace).
String? validarLargo(String? valor, int maximo, {int minimo = 0, String campo = 'El texto'}) {
  final texto = (valor ?? '').trim();
  if (minimo > 0 && texto.length < minimo) return '$campo debe tener al menos $minimo caracteres';
  if (texto.length > maximo) return '$campo admite hasta $maximo caracteres';
  return null;
}

// 8. Ningún registro del animal puede ser anterior a su nacimiento.
String? validarFechaDelAnimal(Animal animal, DateTime fecha, {String que = 'La fecha'}) {
  final nacimiento = animal.nacimiento;
  if (nacimiento == null) return null;
  final dia = DateTime(fecha.year, fecha.month, fecha.day);
  final nacio = DateTime(nacimiento.year, nacimiento.month, nacimiento.day);
  if (dia.isBefore(nacio)) {
    return '$que no puede ser anterior al nacimiento del animal '
        '(${nacio.day.toString().padLeft(2, '0')}/${nacio.month.toString().padLeft(2, '0')}/${nacio.year})';
  }
  return null;
}

// 8.1. Primer día que se puede elegir en un calendario para ese animal.
DateTime primerDiaDelAnimal(Animal? animal, DateTime porDefecto) {
  final nacimiento = animal?.nacimiento;
  if (nacimiento == null) return porDefecto;
  final nacio = DateTime(nacimiento.year, nacimiento.month, nacimiento.day);
  return nacio.isAfter(porDefecto) ? nacio : porDefecto;
}

// 9. Fecha de calendario real: rechaza 31/02/2025 en vez de convertirla en 03/03/2025.
DateTime? fechaExacta(int anio, int mes, int dia) {
  if (mes < 1 || mes > 12 || dia < 1) return null;
  final fecha = DateTime(anio, mes, dia);
  return fecha.year == anio && fecha.month == mes && fecha.day == dia ? fecha : null;
}
