import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as zonas;
import 'package:timezone/timezone.dart' as tz;

import '../patrones/observer/observador_avisos.dart';
import 'consulta_ganado.dart';

// 1. Recordatorio local: no necesita internet ni servidor, lo programa el propio celular.
class Recordatorio {
  const Recordatorio({required this.clave, required this.titulo, required this.texto, required this.fecha});

  final String clave, titulo, texto;
  final DateTime fecha;

  // Id estable para no duplicar el mismo recordatorio al reprogramar.
  int get id => clave.hashCode & 0x7fffffff;
}

// 2. Avisos de la granja convertidos en recordatorios a las 8:00 del día que corresponde.
List<Recordatorio> recordatoriosDe(
  List<AvisoGanado> prevenciones,
  List<AvisoTratamiento> tratamientos, {
  DateTime? ahora,
}) {
  final momento = ahora ?? DateTime.now();
  DateTime a8(DateTime d) => DateTime(d.year, d.month, d.day, 8);
  final lista = <Recordatorio>[
    for (final a in prevenciones)
      Recordatorio(
        clave: 'prevencion:${a.prevencion.id}',
        titulo: a.prevencion.esControl ? 'Control hoy: ${a.prevencion.nombre}' : 'Vacuna hoy: ${a.prevencion.nombre}',
        texto: a.animal.titulo,
        fecha: a8(a.prevencion.fecha),
      ),
    for (final a in tratamientos)
      a.tipo == TipoAvisoTratamiento.termina
          ? Recordatorio(
              clave: 'termina:${a.tratamiento.id}',
              titulo: 'Último día de ${a.tratamiento.medicamento}',
              texto: a.animal.titulo,
              fecha: a8(a.fecha),
            )
          : Recordatorio(
              clave: 'retiro:${a.tratamiento.id}',
              titulo: 'Terminó el retiro de leche',
              texto: '${a.animal.titulo} · ${a.tratamiento.medicamento}',
              fecha: a8(a.fecha.add(const Duration(days: 1))),
            ),
  ];
  return lista.where((r) => r.fecha.isAfter(momento)).toList()..sort((a, b) => a.fecha.compareTo(b.fecha));
}

// 3. Singleton que programa los recordatorios en Android; observa los avisos de la granja.
class Notificaciones implements ObservadorAvisos {
  Notificaciones._();
  static final instance = Notificaciones._();

  // 3.1. Cada vez que cambian los avisos, reemplaza los recordatorios del celular.
  @override
  void avisosActualizados(AvisosGranja avisos) =>
      unawaited(programar(recordatoriosDe(avisos.prevenciones, avisos.tratamientos)));

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _listo = false;

  static const _detalles = NotificationDetails(
    android: AndroidNotificationDetails(
      'avisos',
      'Avisos de la granja',
      channelDescription: 'Vacunas, controles, fin de tratamientos y retiro de leche',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  // 4. Zona horaria del celular, canal y permiso (Android 13 o superior lo pide una vez).
  Future<void> iniciar() async {
    if (kIsWeb || !Platform.isAndroid || _listo) return;
    try {
      zonas.initializeTimeZones();
      final zona = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zona.identifier));
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      );
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      _listo = true;
    } on Exception {
      _listo = false; // Sin notificaciones la app sigue mostrando los avisos en pantalla.
    }
  }

  // 5. Reemplaza los recordatorios programados por los de la granja actual (máximo 50).
  Future<void> programar(List<Recordatorio> recordatorios) async {
    if (!_listo) return;
    try {
      await _plugin.cancelAll();
      for (final r in recordatorios.take(50)) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.titulo,
          body: r.texto,
          scheduledDate: tz.TZDateTime.from(r.fecha, tz.local),
          notificationDetails: _detalles,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } on Exception {
      // Un fallo al programar no impide usar la app.
    }
  }
}
