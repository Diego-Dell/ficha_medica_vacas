import 'package:flutter/material.dart';

import '../logic/cuidados.dart';
import 'vetlink.dart';

/// 1. Tarjeta de una indicación con su avance: "Número de aplicaciones: 2/5" y la barra.
class TarjetaAvance extends StatelessWidget {
  const TarjetaAvance({super.key, required this.indicacion, required this.detalle, this.alPresionar});

  final Indicacion indicacion;
  final String detalle;
  final VoidCallback? alPresionar;

  @override
  Widget build(BuildContext context) {
    final i = indicacion;
    final tema = Theme.of(context).textTheme;
    final total = i.total;
    final faltan = total == null ? null : (total - i.aplicadas).clamp(0, total);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Tarjeta(
        alPresionar: alPresionar,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              BurbujaIcono(i.esTratamiento ? 'medicamento' : 'vacuna'),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.nombre, style: tema.titleMedium),
                    Text(detalle, style: tema.bodySmall),
                  ],
                ),
              ),
              if (alPresionar != null) const Icono('flecha', color: colorTextoSuave, tam: 20),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Text(i.contador, style: tema.labelMedium)),
              if (faltan != null) Text('Faltan $faltan', style: tema.bodySmall),
            ]),
            if (total != null) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (i.aplicadas / total).clamp(0, 1).toDouble(),
                  minHeight: 6,
                  backgroundColor: colorVerdeSuave,
                  color: colorVerde,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
