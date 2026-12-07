import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import '../logic/granjas.dart';
import '../logic/traslados.dart';
import 'vetlink.dart';

// Se reutiliza en Gestionar ganado (pendientes) y en la ficha (antecedentes).
class TrasladosGanado extends StatefulWidget {
  const TrasladosGanado({super.key, this.fichaId, this.alCambiar, this.servicio});
  final String? fichaId;
  final VoidCallback? alCambiar;
  final Traslados? servicio;
  @override
  State<TrasladosGanado> createState() => _TrasladosGanadoState();
}
class _TrasladosGanadoState extends State<TrasladosGanado> {
  late Future<List<Map<String, dynamic>>> _datos = _cargar();
  bool _ocupado = false;
  Traslados get _servicio => widget.servicio ?? Traslados.instance;
  Future<List<Map<String, dynamic>>> _cargar() => _servicio.listar(Granjas.instance.actual.id, ficha: widget.fichaId);
  void _recargar() {
    // setState debe ser síncrono: FutureBuilder espera la consulta nueva.
    setState(() { _datos = _cargar(); });
  }

  Future<void> _documento(String id) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      final bytes = await _servicio.documento(id);
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('GMA adjunta')),
        body: PdfPreview(build: (_) async => bytes, canChangePageFormat: false, canChangeOrientation: false),
      )));
    } catch (e) { if (mounted) avisar(context, e is ErrorTraslado ? e.mensaje : 'No se pudo abrir la GMA'); }
    finally { if (mounted) setState(() => _ocupado = false); }
  }
  Future<void> _resolver(Map<String, dynamic> t, String accion) async {
    final aceptar = accion == 'Aceptado';
    final confirmar = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: Text(aceptar ? 'Confirmar recepción' : accion == 'Cancelado' ? 'Cancelar solicitud' : 'Rechazar solicitud'),
      content: Text(aceptar ? 'Confirmás que recibiste ${t['animal'] ?? t['identificacion']} en ${t['destino']} y revisaste la GMA. Su ficha e historial pasarán a esta granja.' : 'El animal permanecerá en su granja de origen.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Volver')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Confirmar'))],
    ));
    if (confirmar != true || !mounted) return;
    setState(() => _ocupado = true);
    try {
      await _servicio.responder(t['id'], accion);
      if (!mounted) return;
      avisar(context, aceptar ? 'Animal recibido con su historial' : 'Solicitud actualizada');
      _recargar();
      widget.alCambiar?.call();
    } catch (e) { if (mounted) { avisar(context, e is ErrorTraslado ? e.mensaje : 'No se pudo confirmar la operación'); _recargar(); } }
    finally { if (mounted) setState(() => _ocupado = false); }
  }
  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _datos,
    builder: (context, s) {
      if (s.hasError) return TextButton(onPressed: _recargar, child: const Text('Consultar traslados · Reintentar con conexión'));
      if (!s.hasData) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
      if (s.data!.isEmpty) return const SizedBox.shrink();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.fichaId == null ? 'Traslados pendientes' : 'Traslados del animal', style: Theme.of(context).textTheme.titleMedium),
        for (final t in s.data!) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Tarjeta(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${t['animal'] ?? 'Animal'} · ${t['identificacion']}', style: Theme.of(context).textTheme.titleSmall),
            Text('${t['origen']} → ${t['destino']}'),
            Text('${t['estado']} · ${fechaCorta(DateTime.parse(t['resuelto_en'] ?? t['creado_en']).toLocal())}'),
            Text('Solicitó: ${t['solicitante'] ?? 'Dueño'}'),
            if (t['receptor'] != null) Text('Respondió: ${t['receptor']}'),
            Wrap(spacing: 8, children: [
              if (t['puede_cancelar'] == true || t['puede_recibir'] == true || Granjas.instance.rol.name == 'dueno')
                TextButton(onPressed: _ocupado ? null : () => _documento(t['id']), child: const Text('Ver GMA')),
              if (t['estado'] == 'Pendiente' && t['puede_recibir'] == true) ...[
                TextButton(onPressed: _ocupado ? null : () => _resolver(t, 'Aceptado'), child: const Text('Aceptar')),
                TextButton(onPressed: _ocupado ? null : () => _resolver(t, 'Rechazado'), child: const Text('Rechazar')),
              ],
              if (t['estado'] == 'Pendiente' && t['puede_cancelar'] == true)
                TextButton(onPressed: _ocupado ? null : () => _resolver(t, 'Cancelado'), child: const Text('Cancelar solicitud')),
            ]),
          ],
        ))),
      ]);
    },
  );
}
