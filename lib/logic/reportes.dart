import 'package:flutter/foundation.dart';

import '../models/animal.dart';
import '../models/granja.dart';
import '../models/miembro.dart';
import '../models/prevencion.dart';
import '../models/registro_clinico.dart';
import '../models/tratamiento.dart';
import 'clinica.dart';
import 'constructor_reporte.dart';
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

/// 10. Director del Builder: decide qué lleva cada reporte y en qué orden, sin saber si sale en PDF o en Excel.
abstract final class DirectorReporte {
  static const _f = fechaReporte;

  // 10.1. Historial sanitario por animal.
  static void historialAnimal(ConstructorReporte c, ReporteAnimalDatos datos) {
    final animal = datos.animal;
    final granja = datos.granja;
    final hoy = DateTime(datos.generadoEn.year, datos.generadoEn.month, datos.generadoEn.day);
    c
      ..encabezado('Historial sanitario por animal', '${animal.titulo} · ${granja.nombre} (RUNSA ${granja.runsa})')
      ..pie(datos.generadoEn);
    if (animal.deBaja) {
      c.alerta(
        'Animal dado de baja el ${animal.fechaBaja != null ? _f(animal.fechaBaja!) : '-'}: ${animal.motivoBaja ?? 'Sin motivo registrado'}',
      );
    }
    for (final aviso in datos.advertencias) {
      c.alerta(aviso, peligro: false);
    }

    c
      ..seccion('Datos del animal y granja')
      ..fila('Granja', '${granja.nombre} (RUNSA ${granja.runsa})')
      ..fila('Identificación', animal.arete);
    if (animal.nombre != null) c.fila('Nombre', animal.nombre!);
    c.fila('Etapa', animal.etapa.etiqueta);
    if (animal.raza != null) c.fila('Raza', animal.raza!);
    c
      ..fila(
        'Nacimiento',
        animal.nacimiento == null
            ? 'Sin registrar'
            : '${_f(animal.nacimiento!)}${animal.nacimientoEstimado ? ' (estimado)' : ''}',
      )
      ..fila('Estado', animal.deBaja ? 'De baja' : 'Activo', tono: animal.deBaja ? Tono.malo : Tono.bueno)
      ..fila('Aptitud reproductiva', datos.valoracion.aptitudTexto)
      ..fila('Estado de preñez', datos.valoracion.prenezTexto);

    c.seccion('Atenciones clínicas (${datos.atenciones.length})');
    if (datos.atenciones.isEmpty) c.nota('Sin atenciones clínicas registradas.');
    for (final r in datos.atenciones) {
      _registroClinico(c, r);
    }

    c.seccion('Eventos reproductivos (${datos.reproductivos.length})');
    if (datos.reproductivos.isEmpty) c.nota('Sin eventos reproductivos registrados.');
    for (final r in datos.reproductivos) {
      _registroClinico(c, r);
    }

    c.seccion('Tratamientos (${datos.tratamientos.length})');
    if (datos.tratamientos.isEmpty) c.nota('Sin tratamientos registrados.');
    for (final t in datos.tratamientos) {
      _tratamiento(c, t);
    }

    c.seccion('Prevención (${datos.prevenciones.length})');
    if (datos.prevenciones.isEmpty) c.nota('Sin prevenciones registradas.');
    for (final p in datos.prevenciones) {
      _prevencion(c, p, hoy);
    }

    if (datos.aplicaciones.isNotEmpty || datos.observaciones.isNotEmpty) {
      c.seccion('Cuidados y aplicaciones (${datos.aplicaciones.length + datos.observaciones.length})');
      for (final a in datos.aplicaciones) {
        c.fila(
          'Aplicación · ${_f(a.fecha.toLocal())}',
          '${a.dosis} ${a.unidad}${a.observacion?.isNotEmpty == true ? ' · ${a.observacion}' : ''}',
        );
      }
      for (final o in datos.observaciones) {
        c.fila('Observación · ${_f(o.fecha.toLocal())}', '${o.observado} -> Cuidado: ${o.cuidado}');
      }
    }
  }

  static void _registroClinico(ConstructorReporte c, RegistroClinico r) => c.tarjeta(
        '${_f(r.fecha)} · ${r.titulo}',
        estado: r.anulado ? 'Anulado' : null,
        tonoEstado: Tono.malo,
        marcada: r.anulado,
        lineas: [
          if (r.detalle.isNotEmpty) Linea(r.detalle),
          if (r.reproductivo) ...[
            Linea.suave('Aptitud: ${r.aptitudTexto} · Preñez: ${r.prenezTexto}'),
            if (r.proximoControl != null) Linea.suave('Próximo control: ${_f(DateTime.parse(r.proximoControl!))}'),
            if (r.partoProbable != null) Linea.suave('Parto probable: ${_f(DateTime.parse(r.partoProbable!))}'),
          ],
        ],
      );

  static void _tratamiento(ConstructorReporte c, Tratamiento t) => c.tarjeta(
        t.medicamento,
        estado: t.estado,
        tonoEstado: t.vigente ? Tono.bueno : (t.anulado ? Tono.malo : Tono.neutro),
        marcada: t.anulado,
        lineas: [
          Linea('Dosis: ${t.dosis} ${t.unidad} · Vía: ${t.via}'),
          Linea('Frecuencia: ${t.frecuencia} · Duración: ${t.duracion}'),
          Linea.suave('Inicio: ${_f(t.inicio)}'),
          if (t.fechaFin != null) Linea.suave('Cierre: ${_f(t.fechaFin!)} · ${t.motivoFin ?? ''}'),
          if (t.retiro?.isNotEmpty == true) Linea.alerta('Retiro: ${t.retiro}'),
        ],
      );

  static void _prevencion(ConstructorReporte c, Prevencion p, DateTime hoy) {
    final vencida = p.pendiente && DateTime(p.fecha.year, p.fecha.month, p.fecha.day).isBefore(hoy);
    c.tarjeta(
      '${p.tipoTexto} · ${p.nombre}',
      estado: vencida ? 'Vencido' : p.estadoTexto,
      tonoEstado: vencida ? Tono.malo : (p.pendiente ? Tono.aviso : Tono.bueno),
      marcada: vencida,
      lineas: [
        Linea.suave('Programada: ${_f(p.fecha)}'),
        if (p.realizada != null) Linea.suave('Realizada: ${_f(p.realizada!)}'),
      ],
    );
  }

  // 10.2. Resumen sanitario de la granja en el período elegido.
  static void resumenGranja(ConstructorReporte c, ReporteGranjaDatos datos) {
    final granja = datos.granja;
    final vencidos = datos.vencidos;
    final prevPendientes = datos.prevenciones.where((p) => p.pendiente).length;

    c
      ..encabezado('Resumen sanitario de la granja', '${granja.nombre} · ${datos.etiquetaPeriodo} · RUNSA ${granja.runsa}')
      ..pie(datos.generadoEn);
    if (vencidos > 0) c.alerta('Alerta sanitaria: hay $vencidos avisos preventivos vencidos en la granja.');
    for (final aviso in datos.advertencias) {
      c.alerta(aviso, peligro: false);
    }

    c
      ..seccion('Datos de la granja')
      ..fila('Nombre', granja.nombre)
      ..fila('RUNSA', granja.runsa)
      ..fila('Superficie', '${granja.superficie} hectáreas')
      ..fila('Periodo', '${datos.periodo.etiqueta} (${_f(datos.desde)} – ${_f(datos.hasta)})');

    c
      ..seccion('Resumen del ganado')
      ..fila('Total de animales', '${datos.animales.length}')
      ..fila('Activos', '${datos.activos.length}', tono: Tono.bueno)
      ..fila(datos.periodo.etiquetaBajas, '${datos.bajasPeriodo}', tono: datos.bajasPeriodo > 0 ? Tono.malo : Tono.normal);
    for (final etapa in Etapa.values) {
      c.fila('  ${etapa.etiqueta}', '${datos.activos.where((a) => a.etapa == etapa).length}');
    }

    c
      ..seccion('Resumen clínico y tratamientos')
      ..fila('Atenciones clínicas (${datos.periodo.etiqueta})', '${datos.atencionesPeriodo}')
      ..fila('Eventos reproductivos vigentes', '${datos.reproductivos.where((r) => !r.anulado).length}')
      ..fila('Tratamientos activos', '${datos.tratamientosActivos}')
      ..fila('Tratamientos finalizados', '${datos.tratamientos.where((t) => !t.vigente && !t.anulado).length}');

    c
      ..seccion('Resumen preventivo')
      ..fila('Vacunas aplicadas (${datos.periodo.etiqueta})', '${datos.vacunasAplicadasPeriodo}')
      ..fila('Prevenciones pendientes', '$prevPendientes')
      ..fila('Controles vencidos', '$vencidos', tono: vencidos > 0 ? Tono.malo : Tono.bueno);

    if (datos.avisos.isNotEmpty) {
      c.seccion('Avisos sanitarios (${datos.avisos.length})', alerta: vencidos > 0);
      for (final a in datos.avisos) {
        c.fila(
          '${a.animal.titulo} · ${a.prevencion.tipoTexto}',
          '${a.prevencion.nombre} (${_f(a.prevencion.fecha)}) - ${a.vencido ? 'VENCIDO' : 'Pendiente'}',
          tono: a.vencido ? Tono.malo : Tono.aviso,
        );
      }
    }

    c
      ..seccion('Detalle del ganado (${datos.animales.length})')
      ..tabla(
        ['Arete', 'Nombre', 'Etapa', 'Aptitud', 'Preñez', 'Estado'],
        [
          for (final a in datos.animales)
            [
              a.arete,
              a.nombre ?? '-',
              a.etapa.etiqueta,
              datos.valoraciones[a.id]?.aptitudTexto ?? 'Sin evaluar',
              datos.valoraciones[a.id]?.prenezTexto ?? 'No determinada',
              a.deBaja ? 'De baja' : 'Activo',
            ],
        ],
      );
  }
}
