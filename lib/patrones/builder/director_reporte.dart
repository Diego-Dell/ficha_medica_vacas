import '../../logic/reportes.dart' show ReporteAnimalDatos, ReporteGranjaDatos;
import '../../models/animal.dart';
import '../../models/prevencion.dart';
import '../../models/registro_clinico.dart';
import '../../models/tratamiento.dart';
import 'constructor_reporte.dart';

// 1. Director del Builder: decide qué lleva cada reporte y en qué orden, sin saber si sale en PDF o en Excel.
abstract final class DirectorReporte {
  static const _f = fechaReporte;

  // 2. Historial sanitario por animal.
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

  // 3. Resumen sanitario de la granja en el período elegido.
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
