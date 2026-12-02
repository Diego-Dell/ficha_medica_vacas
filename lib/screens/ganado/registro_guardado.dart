import 'package:flutter/material.dart';

import '../../logic/granjas.dart';
import '../../logic/sincronizacion.dart';
import '../../widgets/vetlink.dart';

// 1. Ventana "Registro guardado"; sin conexión avisa que quedó en el dispositivo (RF-07).
Future<void> mostrarRegistroGuardado(BuildContext context, {EstadoRegistro? estado}) {
  final enDispositivo = estado == EstadoRegistro.guardadoEnDispositivo;
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => VentanaVetLink(
      icono: enDispositivo ? 'sincronizado' : 'check',
      titulo: enDispositivo ? EstadoRegistro.guardadoEnDispositivo.etiqueta : 'Registro guardado',
      texto: enDispositivo
          ? '${Sincronizacion.instance.ultimoMotivoPendiente ?? 'El envío todavía está pendiente.'} El registro está guardado solo en este dispositivo; aún no se confirmó en Supabase. Se reintentará automáticamente cuando haya conexión y el servidor esté disponible. Podés revisarlo en Perfil › Sincronización.'
          : 'La información de ${Granjas.instance.actual.nombre} se guardó correctamente.',
      acciones: [BotonPrincipal(texto: 'Continuar', alPresionar: () => Navigator.pop(context))],
    ),
  );
}
