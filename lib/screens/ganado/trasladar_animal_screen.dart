import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../logic/documentos.dart';
import '../../logic/granjas.dart';
import '../../logic/traslados.dart';
import '../../models/animal.dart';
import '../../widgets/vetlink.dart';

class TrasladarAnimalScreen extends StatefulWidget {
  const TrasladarAnimalScreen({super.key, required this.animal, this.servicio});
  final Animal animal;
  final Traslados? servicio;
  @override
  State<TrasladarAnimalScreen> createState() => _TrasladarAnimalScreenState();
}

class _TrasladarAnimalScreenState extends State<TrasladarAnimalScreen> {
  final _buscar = TextEditingController();
  String _id = const Uuid().v4();
  List<Map<String, dynamic>> _resultados = [];
  Map<String, dynamic>? _destino;
  Uint8List? _gma;
  String? _archivo, _error;
  bool _ocupado = false, _buscado = false;
  Traslados get _servicio => widget.servicio ?? Traslados.instance;
  @override
  void dispose() { _buscar.dispose(); super.dispose(); }

  Future<void> _accion(Future<void> Function() accion) async {
    if (_ocupado) return;
    setState(() { _ocupado = true; _error = null; });
    try { await accion(); }
    catch (e) { if (mounted) setState(() => _error = e is ErrorTraslado ? e.mensaje : e is FormatException ? e.message : 'No se pudo completar la operación. Intentá nuevamente'); }
    finally { if (mounted) setState(() => _ocupado = false); }
  }

  Future<void> _enviar() async {
    if (_destino == null) { setState(() => _error = 'Elegí la granja de destino'); return; }
    if (_gma == null) { setState(() => _error = 'Es obligatorio adjuntar la GMA en PDF para trasladar el animal'); return; }
    final propia = _destino!['propia'] == true;
    final confirmar = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: Text(propia ? 'Confirmar recepción' : 'Solicitar traslado'),
      content: Text(propia
          ? 'Confirmás que ${widget.animal.titulo} fue recibido en ${_destino!['nombre']}. Se conservará su historial.'
          : 'Se enviará la solicitud a ${_destino!['nombre']}. El animal permanecerá en el origen hasta que su dueño confirme la recepción.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Volver')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Confirmar'))],
    ));
    if (confirmar != true || !mounted) return;
    await _accion(() async {
      final estado = await _servicio.solicitar(id: _id, animal: widget.animal, destino: _destino!['id'], gma: _gma!);
      if (!mounted) return;
      avisar(context, estado == 'Aceptado' ? 'Animal trasladado con su historial' : 'Solicitud enviada. Pendiente de recepción');
      Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_ocupado, child: PantallaVetLink(
    titulo: 'Trasladar animal',
    encabezado: EncabezadoVetLink(granja: Granjas.instance.actual.nombre, alVolver: _ocupado ? null : () => Navigator.pop(context)),
    children: [
      Text(widget.animal.titulo, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      const Text('Elegí la granja de destino y adjuntá la GMA emitida para este movimiento. VetLink conserva el documento; no lo emite ni certifica.'),
      const SizedBox(height: 16),
      TextField(controller: _buscar, enabled: !_ocupado, decoration: decoracionCampo(pista: 'Nombre de la granja de destino')),
      TextButton(onPressed: _ocupado ? null : () => _accion(() async {
        if (_buscar.text.trim().length < 2) throw const ErrorTraslado('Escribí al menos dos letras del nombre');
        final datos = await _servicio.destinos(Granjas.instance.actual.id, _buscar.text);
        if (mounted) setState(() { _resultados = datos; _buscado = true; });
      }), child: const Text('Buscar granja')),
      if (_buscado && _resultados.isEmpty) const Text('No se encontraron granjas confirmadas con ese nombre.'),
      for (final g in _resultados) Card(child: ListTile(
        title: Text(g['nombre']), subtitle: Text('${g['dueno']} · RUNSA ${g['runsa']}'),
        trailing: Icon(_destino?['id'] == g['id'] ? Icons.check_circle : Icons.circle_outlined, color: colorVerde),
        onTap: _ocupado ? null : () => setState(() { _destino = g; _id = const Uuid().v4(); }),
      )),
      if (_destino != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Destino: ${_destino!['nombre']} · ${_destino!['dueno']}')),
      OutlinedButton.icon(icon: const Icon(Icons.attach_file), label: Text(_archivo ?? 'Adjuntar GMA en PDF *'),
        onPressed: _ocupado ? null : () => _accion(() async {
          final ruta = await Documentos.elegir();
          if (ruta == null) return;
          final datos = await (await Documentos.local(ruta)).readAsBytes();
          if (mounted) setState(() { _gma = datos; _archivo = Documentos.nombre(ruta); _id = const Uuid().v4(); });
        })),
      const Text('GMA obligatoria en PDF, hasta 10 MB. Esta operación requiere conexión.'),
      if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_error!, style: const TextStyle(color: colorRojo))),
      const SizedBox(height: 16),
      FilledButton(onPressed: _ocupado ? null : _enviar, child: Text(_ocupado ? 'Procesando…' : _destino?['propia'] == true ? 'Confirmar traslado' : 'Enviar solicitud')),
    ],
  ));
}
