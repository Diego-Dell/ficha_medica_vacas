import 'package:flutter_test/flutter_test.dart';

import 'package:ficha_medica_vacas/logic/validaciones.dart';
import 'package:ficha_medica_vacas/models/animal.dart';
import 'package:ficha_medica_vacas/patrones/adapter/importacion_ganado.dart';

void main() {
  group('Contraseña', () {
    test('Acepta 8 caracteres o más con letras y números', () {
      for (final clave in ['Lucera2026', 'vaca9leche', 'Ñandú 7 corrales', 'R4nch0Sur']) {
        expect(validarContrasena(clave), isNull, reason: clave);
      }
    });

    test('Rechaza cortas, sin letra, sin número, con espacios o solo espacios', () {
      expect(validarContrasena('Ab1'), contains('8 caracteres'));
      expect(validarContrasena('Abc1234'), contains('8 caracteres'));
      expect(validarContrasena('82736451'), contains('letra'));
      expect(validarContrasena('solamenteletras'), contains('número'));
      expect(validarContrasena('        '), 'Ingresá una contraseña');
      expect(validarContrasena(' Lucera2026'), contains('espacios'));
      expect(validarContrasena(null), 'Ingresá una contraseña');
    });

    test('Rechaza claves comunes y secuencias', () {
      expect(validarContrasena('Password1'), contains('común'));
      expect(validarContrasena('vetlink2026'), contains('común'));
      expect(validarContrasena('Vaca12345'), contains('secuencias'));
      expect(validarContrasena('abcd9xyz'), contains('secuencias'));
      expect(validarContrasena('Lucer4321x'), contains('secuencias'));
      expect(validarContrasena('Vacaaaa7'), contains('secuencias'));
    });
  });

  group('Nombre de persona', () {
    test('Acepta tildes, espacios, apóstrofes y guiones', () {
      for (final n in ['Sofía Rojas', 'María-José Peña', "D'Angelo Ruiz", 'Ana  Pérez', 'Iñaki']) {
        expect(validarNombrePersona(n), isNull, reason: n);
      }
    });

    test('Rechaza entradas sin letras o con símbolos', () {
      for (final n in ['123', '!!!', 'Ana2', 'Juan_Perez', '-Ana', "Ana''", 'A']) {
        expect(validarNombrePersona(n), isNotNull, reason: n);
      }
      expect(validarNombrePersona('   '), 'Campo obligatorio');
    });
  });

  test('Correo con formato válido', () {
    expect(validarCorreo('ana@ejemplo.com'), isNull);
    expect(validarCorreo('ana@ejemplo'), isNotNull);
    expect(validarCorreo('ana ejemplo.com'), isNotNull);
    expect(validarCorreo(''), 'Campo obligatorio');
  });

  test('Superficie finita, positiva y con hasta 2 decimales', () {
    expect(validarSuperficie('12,5'), isNull);
    expect(validarSuperficie('300'), isNull);
    for (final v in ['Infinity', '1e309', 'NaN', '0', '-3', '12,555', 'abc', '99999999']) {
      expect(validarSuperficie(v), isNotNull, reason: v);
    }
  });

  test('RUNSA con la misma regla al registrar y al editar', () {
    expect(validarRunsa('BO-123'), isNull);
    expect(validarRunsa('AB'), isNotNull);
    expect(validarRunsa('X' * 31), isNotNull);
    expect(validarRunsa(' '), 'Campo obligatorio');
  });

  test('Ningún registro es anterior al nacimiento del animal', () {
    final vaca = Animal(id: 'a1', arete: '0842', etapa: Etapa.vaca, nacimiento: DateTime(2024, 3, 10));
    expect(validarFechaDelAnimal(vaca, DateTime(2024, 3, 10)), isNull);
    expect(validarFechaDelAnimal(vaca, DateTime(2024, 3, 9), que: 'La fecha de baja'), contains('10/03/2024'));
    expect(validarFechaDelAnimal(const Animal(arete: 'x', etapa: Etapa.vaca), DateTime(1990)), isNull);
    expect(primerDiaDelAnimal(vaca, DateTime(2020)), DateTime(2024, 3, 10));
    expect(primerDiaDelAnimal(vaca, DateTime(2025)), DateTime(2025));
  });

  test('Textos con largo máximo', () {
    expect(validarLargo('a' * 500, 500), isNull);
    expect(validarLargo('a' * 501, 500, campo: 'El motivo'), contains('500'));
    expect(validarLargo('ab', 500, minimo: 3), isNotNull);
  });

  test('La importación rechaza fechas que no existen', () {
    expect(fechaExacta(2025, 2, 31), isNull);
    expect(fechaExacta(2024, 2, 29), DateTime(2024, 2, 29));
    final lectura = FuenteGanado.desdeArchivo('rodeo.csv',
        'caravana;categoria;fecha nac\nAR-1;vaca;31/02/2025\nAR-2;vaca;2025-13-01\nAR-3;vaca;28/02/2025\n').leer();
    expect(lectura.animales.map((a) => a.arete), ['AR-3']);
    expect(lectura.errores, hasLength(2));
    expect(lectura.errores.first, contains('31/02/2025'));
  });
}
