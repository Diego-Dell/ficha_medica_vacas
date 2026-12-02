import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

import 'sincronizacion.dart';

// 1. RF-07: tarea de Android que envía los pendientes aunque la app esté cerrada.
const tareaSincronizar = 'vetlink-sincronizar';

// 2. Punto de entrada que Android ejecuta en segundo plano.
@pragma('vm:entry-point')
void despacharTareas() {
  Workmanager().executeTask((tarea, datos) async {
    try {
      return await sincronizarEnSegundoPlano();
    } catch (_) {
      return false; // Android reintenta más tarde.
    }
  });
}

// 3. Recupera la sesión guardada, renueva el token si venció y envía lo pendiente.
Future<bool> sincronizarEnSegundoPlano() async {
  const url = String.fromEnvironment('SUPABASE_URL');
  const clave = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  if (url.isEmpty || clave.isEmpty) return true;
  await Supabase.initialize(url: url, publishableKey: clave);
  final cliente = Supabase.instance.client;
  final sesion = cliente.auth.currentSession;
  if (sesion == null) return true;
  if (sesion.isExpired) await cliente.auth.refreshSession();
  await Sincronizacion.instance.enviarPendientes(cliente);
  return true;
}

// 4. Se registra al abrir la app: cada 15 minutos (el mínimo de Android) y solo con conexión.
Future<void> programarSincronizacion() async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    await Workmanager().initialize(despacharTareas);
    await Workmanager().registerPeriodicTask(
      tareaSincronizar,
      tareaSincronizar,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } on Exception {
    // Sin el servicio de tareas la app sigue sincronizando mientras está abierta.
  }
}
