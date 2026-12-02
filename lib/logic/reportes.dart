import 'package:flutter/foundation.dart';

import '../models/animal.dart';
import '../models/granja.dart';
import '../models/miembro.dart';
import '../models/prevencion.dart';
import '../models/registro_clinico.dart';
import '../models/tratamiento.dart';
import 'clinica.dart';
import '../patrones/builder/constructor_reporte.dart';
import '../patrones/builder/director_reporte.dart';

export '../patrones/builder/constructor_reporte.dart';
export '../patrones/builder/director_reporte.dart';
import 'consulta_ganado.dart';
import 'cuidados.dart';
import 'fichas.dart';
import 'granjas.dart';
import 'tratamientos.dart';

/// 1. Tipos y periodos de reporte disponibles en RF-08.
enum TipoReporte {
  historialAnimal('Historial sanitario por animal'),
  resumenGranja('Resumen sanitario de la granja');

  const TipoReporte(this.etiqueta);
  final String etiqueta;
}

/// Periodo seleccionable en Generar reportes (Semana, Mes, Año).
enum PeriodoReporte {
  semana('Semana', 'Bajas de la semana'),
  mes('Mes', 'Bajas del mes'),
  anio('Año', 'Bajas del año');

  const PeriodoReporte(this.etiqueta, this.etiquetaBajas);
  final String etiqueta;
  final String etiquetaBajas;

  static const _meses = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];

  /// Rango calendario inclusivo [desde, hasta] del periodo elegido.
  (DateTime, DateTime) rango({DateTime? referencia}) {
    final base = referencia ?? DateTime.now();
    final hoy = DateTime(base.year, base.month, base.day);
    return switch (this) {
      PeriodoReporte.semana => (
        DateTime(hoy.year, hoy.month, hoy.day - 6),
        hoy,
      ),
      PeriodoReporte.mes => (
        DateTime(hoy.year, hoy.month, 1),
        DateTime(hoy.year, hoy.month + 1, 0),
      ),
      PeriodoReporte.anio => (
        DateTime(hoy.year, 1, 1),
        DateTime(hoy.year, 12, 31),
      ),
    };
  }

  /// Fecha dentro del período anterior (semana, mes o año previos), para comparar.
  DateTime referenciaAnterior(DateTime base) => switch (this) {
    PeriodoReporte.semana => base.subtract(const Duration(days: 7)),
    PeriodoReporte.mes => DateTime(base.year, base.month - 1, 1),
    PeriodoReporte.anio => DateTime(base.year - 1, base.month, 1),
  };

  String get anteriorTexto => switch (this) {
    PeriodoReporte.semana => 'la semana anterior',
    PeriodoReporte.mes => 'el mes anterior',
    PeriodoReporte.anio => 'el año anterior',
  };

  /// Subtítulo corto del periodo (por ejemplo "noviembre 2026").
  String subtitulo({DateTime? referencia}) {
    final base = referencia ?? DateTime.now();
    final (desde, hasta) = rango(referencia: base);
    String f(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    return switch (this) {
      PeriodoReporte.semana => '${f(desde)} – ${f(hasta)}',
      PeriodoReporte.mes => '${_meses[base.month - 1]} ${base.year}',
      PeriodoReporte.anio => '${base.year}',
    };
  }
}

/// 2. Datos reunidos para el reporte individual de un animal.
class ReporteAnimalDatos {
  const ReporteAnimalDatos({
    required this.granja,
    required this.animal,
    required this.valoracion,
    required this.atenciones,
    required this.reproductivos,
    required this.tratamientos,
    required this.prevenciones,
    required this.aplicaciones,
    required this.observaciones,
    required this.generadoEn,
    this.advertencias = const [],
  });

  final Granja granja;
  final Animal animal;
  final ValoracionAnimal valoracion;
  final List<RegistroClinico> atenciones;
  final List<RegistroClinico> reproductivos;
  final List<Tratamiento> tratamientos;
  final List<Prevencion> prevenciones;
  final List<AplicacionCuidado> aplicaciones;
  final List<ObservacionCuidado> observaciones;
  final DateTime generadoEn;
  final List<String> advertencias;

  bool get sinRegistrosSanitarios =>
      atenciones.isEmpty &&
      reproductivos.isEmpty &&
      tratamientos.isEmpty &&
      prevenciones.isEmpty &&
      aplicaciones.isEmpty &&
      observaciones.isEmpty;
}

/// 3. Datos reunidos para el resumen sanitario de toda la granja.
class ReporteGranjaDatos {
  const ReporteGranjaDatos({
    required this.granja,
    required this.animales,
    required this.activos,
    required this.bajas,
    required this.valoraciones,
    required this.atenciones,
    required this.reproductivos,
    required this.tratamientos,
    required this.prevenciones,
    required this.avisos,
    required this.generadoEn,
    this.periodo = PeriodoReporte.mes,
    this.advertencias = const [],
  });

  final Granja granja;
  final List<Animal> animales;
  final List<Animal> activos;
  final List<Animal> bajas;
  final Map<String, ValoracionAnimal> valoraciones;
  final List<RegistroClinico> atenciones;
  final List<RegistroClinico> reproductivos;
  final List<Tratamiento> tratamientos;
  final List<Prevencion> prevenciones;
  final List<AvisoGanado> avisos;
  final DateTime generadoEn;
  final PeriodoReporte periodo;
  final List<String> advertencias;

  int get vencidos => avisos.where((a) => a.vencido).length;
  DateTime get desde => periodo.rango(referencia: generadoEn).$1;
  DateTime get hasta => periodo.rango(referencia: generadoEn).$2;
  String get etiquetaPeriodo => periodo.subtitulo(referencia: generadoEn);

  bool _enPeriodo(DateTime fecha) {
    final soloDia = DateTime(fecha.year, fecha.month, fecha.day);
    return !soloDia.isBefore(desde) && !soloDia.isAfter(hasta);
  }

  int get atencionesPeriodo =>
      atenciones.where((r) => !r.anulado && _enPeriodo(r.fecha.toLocal())).length;

  int get tratamientosActivos => tratamientos.where((t) => t.vigente).length;

  int get vacunasAplicadasPeriodo => prevenciones
      .where(
        (p) =>
            !p.pendiente &&
            p.tipo.toLowerCase() == 'vacuna' &&
            _enPeriodo((p.realizada ?? p.fecha).toLocal()),
      )
      .length;

  int get bajasPeriodo => bajas
      .where((a) => a.fechaBaja != null && _enPeriodo(a.fechaBaja!.toLocal()))
      .length;

  /// Los mismos datos medidos en el período anterior (semana, mes o año previos).
  ReporteGranjaDatos get anterior => _con(periodo, periodo.referenciaAnterior(generadoEn));

  ReporteGranjaDatos conPeriodo(PeriodoReporte nuevoPeriodo) => _con(nuevoPeriodo, generadoEn);

  ReporteGranjaDatos _con(PeriodoReporte nuevoPeriodo, DateTime referencia) => ReporteGranjaDatos(
    granja: granja,
    animales: animales,
    activos: activos,
    bajas: bajas,
    valoraciones: valoraciones,
    atenciones: atenciones,
    reproductivos: reproductivos,
    tratamientos: tratamientos,
    prevenciones: prevenciones,
    avisos: avisos,
    generadoEn: referencia,
    periodo: nuevoPeriodo,
    advertencias: advertencias,
  );
}

/// 4. Resultado completo de un reporte: datos estructurados + archivo PDF generado.
class ReporteGenerado {
  const ReporteGenerado({
    required this.tipo,
    required this.titulo,
    required this.nombreArchivo,
    required this.pdf,
    this.datosAnimal,
    this.datosGranja,
  });

  final TipoReporte tipo;
  final String titulo;
  final String nombreArchivo;
  final Uint8List pdf;
  final ReporteAnimalDatos? datosAnimal;
  final ReporteGranjaDatos? datosGranja;
}

/// 5. Genera los reportes sanitarios de RF-08 (Singleton + Facade).
///    Solo dueño, administrador y veterinario pueden generar reportes.
class Reportes {
  Reportes._();
  static final instance = Reportes._();

  Cuidados? _cuidadosPrueba;
  bool _probarSinCuidados = false;

  @visibleForTesting
  void usarCuidados(Cuidados? cuidados, {bool omitir = false}) {
    _cuidadosPrueba = cuidados;
    _probarSinCuidados = omitir;
  }

  /// 6. Roles autorizados: dueño, administrador técnico y veterinario.
  bool get puedeGenerar {
    final rol = Granjas.instance.rol;
    return Granjas.instance.sesionAdministradora ||
        rol == RolMiembro.dueno ||
        rol == RolMiembro.veterinario;
  }

  void _validarPermisoYGranja() {
    if (!puedeGenerar) {
      throw const FalloReporte(
        'Solo el dueño, administrador o veterinario pueden generar reportes sanitarios.',
      );
    }
    if (Granjas.instance.seleccionada == null) {
      throw const FalloReporte('Elegí una granja antes de generar el reporte.');
    }
  }

  static String _archivoSeguro(String base) =>
      '${base.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '')}.pdf';

  // ─── HISTORIAL SANITARIO POR ANIMAL ───────────────────────────────

  /// 7. Reúne todos los datos del animal, genera su PDF y devuelve datos + bytes.
  Future<ReporteGenerado> generarHistorialAnimal(Animal animal) async {
    _validarPermisoYGranja();
    final granja = Granjas.instance.actual;
    final advertencias = <String>[];
    var fallos = 0;

    Future<List<T>> intentar<T>(String nombre, Future<List<T>> Function() pedido) async {
      try {
        return await pedido();
      } on FalloClinica catch (e) {
        fallos++;
        advertencias.add('$nombre: ${e.mensaje}');
        return const [];
      } on FalloTratamientos catch (e) {
        fallos++;
        advertencias.add('$nombre: ${e.mensaje}');
        return const [];
      } on Exception {
        fallos++;
        advertencias.add('No se pudo cargar $nombre.');
        return const [];
      }
    }

    final (atenciones, reproductivos, tratamientosList, prevencionesList) = await (
      intentar('atenciones clínicas', () => Clinica.instance.antecedentes(animal.id, reproductivos: false)),
      intentar('eventos reproductivos', () => Clinica.instance.antecedentes(animal.id, reproductivos: true)),
      intentar('tratamientos', () => Tratamientos.instance.delAnimal(animal.id)),
      intentar('prevenciones', () => Tratamientos.instance.prevencionesDelAnimal(animal.id)),
    ).wait;

    if (fallos == 4) {
      throw FalloReporte(
        advertencias.firstOrNull ??
            'No se pudieron cargar los datos sanitarios del animal. Revisá tu conexión e intentá nuevamente.',
      );
    }

    var aplicaciones = <AplicacionCuidado>[];
    var observaciones = <ObservacionCuidado>[];
    if (!_probarSinCuidados) {
      final cuidados = _cuidadosPrueba ?? Cuidados.instance;
      aplicaciones = await intentar('Aplicaciones', () => cuidados.aplicacionesDe(animal));
      observaciones = await intentar('Observaciones', () => cuidados.observacionesDe(animal));
    }

    final valoracion = valoracionesPorAnimal([animal], reproductivos)[animal.id] ??
        const ValoracionAnimal();
    final generadoEn = DateTime.now();

    final datos = ReporteAnimalDatos(
      granja: granja,
      animal: animal,
      valoracion: valoracion,
      atenciones: atenciones,
      reproductivos: reproductivos,
      tratamientos: tratamientosList,
      prevenciones: prevencionesList,
      aplicaciones: aplicaciones,
      observaciones: observaciones,
      generadoEn: generadoEn,
      advertencias: advertencias,
    );

    if (datos.sinRegistrosSanitarios && advertencias.isEmpty) {
      advertencias.add('Este animal todavía no tiene registros clínicos, tratamientos ni prevenciones.');
    }

    final pdf = await _construirPdfAnimal(datos);
    return ReporteGenerado(
      tipo: TipoReporte.historialAnimal,
      titulo: 'Historial sanitario · ${animal.titulo}',
      nombreArchivo: _archivoSeguro('historial_${animal.arete}_${granja.nombre}'),
      pdf: pdf,
      datosAnimal: datos,
    );
  }

  /// Método directo para obtener únicamente los bytes del PDF individual.
  Future<Uint8List> historialAnimal(Animal animal) async =>
      (await generarHistorialAnimal(animal)).pdf;

  // 7.1. El director arma el historial; el constructor PDF le da el formato.
  Future<Uint8List> _construirPdfAnimal(ReporteAnimalDatos datos) async {
    final constructor = await ConstructorPdf.crear();
    DirectorReporte.historialAnimal(constructor, datos);
    return constructor.construir();
  }

  // ─── RESUMEN SANITARIO DE LA GRANJA ───────────────────────────────

  Future<ReporteGranjaDatos?> _recolectarDatosGranja({
    required PeriodoReporte periodo,
    required bool exigirAnimales,
  }) async {
    _validarPermisoYGranja();
    final granja = Granjas.instance.actual;

    final List<Animal> animales;
    try {
      animales = await Fichas.instance.deLaGranja(conBajas: true);
    } on Exception {
      throw const FalloReporte(
        'No se pudieron cargar las fichas del ganado. Revisá tu conexión e intentá nuevamente.',
      );
    }

    if (animales.isEmpty) {
      if (exigirAnimales) {
        throw FalloReporte(
          'La granja ${granja.nombre} no tiene animales registrados para generar el resumen.',
        );
      }
      return ReporteGranjaDatos(
        granja: granja,
        animales: const [],
        activos: const [],
        bajas: const [],
        valoraciones: const {},
        atenciones: const [],
        reproductivos: const [],
        tratamientos: const [],
        prevenciones: const [],
        avisos: const [],
        generadoEn: DateTime.now(),
        periodo: periodo,
        advertencias: const ['Registrá al menos un animal en la granja para generar reportes.'],
      );
    }

    final activos = animales.where((a) => !a.deBaja).toList();
    final bajas = animales.where((a) => a.deBaja).toList();
    final advertencias = <String>[];
    var fallosClinica = 0;
    var fallosPrevencion = 0;

    List<RegistroClinico> reproductivos = const [];
    try {
      reproductivos = await Clinica.instance.valoracionesDeAnimales(animales);
    } on Exception {
      fallosClinica++;
      advertencias.add('No se pudieron cargar las valoraciones reproductivas.');
    }

    List<Prevencion> prevenciones = const [];
    try {
      prevenciones = await Tratamientos.instance.prevencionesDeAnimales(animales);
    } on Exception {
      fallosPrevencion++;
      advertencias.add('No se pudieron cargar las prevenciones de la granja.');
    }

    final todasAtenciones = <RegistroClinico>[];
    final todosTratamientos = <Tratamiento>[];
    var animalesFallidos = 0;

    await Future.wait([
      for (final animal in animales)
        () async {
          var falloEste = false;
          try {
            todasAtenciones.addAll(
              await Clinica.instance.antecedentes(animal.id, reproductivos: false),
            );
          } on Exception {
            falloEste = true;
          }
          try {
            todosTratamientos.addAll(
              await Tratamientos.instance.delAnimal(animal.id),
            );
          } on Exception {
            falloEste = true;
          }
          if (falloEste) animalesFallidos++;
        }(),
    ]);

    if (animalesFallidos == animales.length && fallosClinica > 0 && fallosPrevencion > 0) {
      throw const FalloReporte(
        'No se pudo obtener la información sanitaria de la granja. Revisá tu conexión e intentá nuevamente.',
      );
    }
    if (animalesFallidos > 0) {
      advertencias.add(
        'No se pudo completar el detalle clínico/tratamientos de $animalesFallidos de ${animales.length} animales.',
      );
    }

    final valoraciones = valoracionesPorAnimal(animales, reproductivos);
    final generadoEn = DateTime.now();
    final avisos = avisosDeGranja(animales, prevenciones, hoy: generadoEn);

    return ReporteGranjaDatos(
      granja: granja,
      animales: animales,
      activos: activos,
      bajas: bajas,
      valoraciones: valoraciones,
      atenciones: todasAtenciones,
      reproductivos: reproductivos,
      tratamientos: todosTratamientos,
      prevenciones: prevenciones,
      avisos: avisos,
      generadoEn: generadoEn,
      periodo: periodo,
      advertencias: advertencias,
    );
  }

  /// Carga las cifras reales y animales de la granja para la pantalla Generar reportes.
  Future<ReporteGranjaDatos> cargarVistaGranja({
    PeriodoReporte periodo = PeriodoReporte.mes,
  }) async =>
      (await _recolectarDatosGranja(periodo: periodo, exigirAnimales: false))!;

  /// 8. Reúne los datos sanitarios de la granja, genera el PDF y devuelve datos + bytes.
  Future<ReporteGenerado> generarResumenGranja({
    PeriodoReporte periodo = PeriodoReporte.mes,
    ReporteGranjaDatos? datosPrevios,
  }) async {
    _validarPermisoYGranja();
    final ReporteGranjaDatos datos;
    if (datosPrevios != null && datosPrevios.animales.isNotEmpty) {
      datos = datosPrevios.conPeriodo(periodo);
    } else {
      datos = (await _recolectarDatosGranja(periodo: periodo, exigirAnimales: true))!;
    }

    final pdf = await _construirPdfGranja(datos);
    return ReporteGenerado(
      tipo: TipoReporte.resumenGranja,
      titulo: 'Resumen sanitario · ${datos.granja.nombre}',
      nombreArchivo: _archivoSeguro('resumen_${datos.granja.nombre}'),
      pdf: pdf,
      datosGranja: datos,
    );
  }

  /// Método directo para obtener únicamente los bytes del PDF de la granja.
  Future<Uint8List> resumenGranja({PeriodoReporte periodo = PeriodoReporte.mes}) async =>
      (await generarResumenGranja(periodo: periodo)).pdf;

  // 8.1. El director arma el resumen; el constructor PDF le da el formato.
  Future<Uint8List> _construirPdfGranja(ReporteGranjaDatos datos) async {
    final constructor = await ConstructorPdf.crear();
    DirectorReporte.resumenGranja(constructor, datos);
    return constructor.construir();
  }
}

/// 9. Error claro cuando faltan datos, permisos o conexión para generar el reporte.
class FalloReporte implements Exception {
  const FalloReporte(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}
