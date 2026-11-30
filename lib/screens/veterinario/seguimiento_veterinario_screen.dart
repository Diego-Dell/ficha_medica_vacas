import 'package:flutter/material.dart';

import '../../logic/cuidados.dart';
import '../../logic/dosis.dart';
import '../../logic/fichas.dart';
import '../../models/animal.dart';
import '../../widgets/avance_dosis.dart';
import '../../widgets/panel_rol.dart';
import '../ganado/ficha_animal_screen.dart';
import 'registro_clinico_screen.dart';
import 'tratamiento_screen.dart';
import 'prevencion_screen.dart';

// 1. Inicio del veterinario: tratamientos en curso con su avance y los cuatro módulos.
class SeguimientoVeterinarioScreen extends StatefulWidget {
  const SeguimientoVeterinarioScreen({
    super.key,
    required this.granja,
    this.alCerrarSesion,
  });
  final String granja;
  final VoidCallback? alCerrarSesion;

  @override
  State<SeguimientoVeterinarioScreen> createState() => _SeguimientoVeterinarioScreenState();
}

class _SeguimientoVeterinarioScreenState extends State<SeguimientoVeterinarioScreen> {
  late Future<({List<Animal> animales, List<Indicacion> tratamientos})> _enCurso = _cargar();

  // 2. Solo tratamientos (no prevenciones), con las aplicaciones registradas hasta ahora.
  Future<({List<Animal> animales, List<Indicacion> tratamientos})> _cargar() async {
    final animales = await Fichas.instance.activos();
    final indicaciones = await Cuidados.instance.indicacionesDeAnimales(animales);
    return (animales: animales, tratamientos: indicaciones.where((i) => i.esTratamiento).toList());
  }

  void _recargar() {
    setState(() {
      _enCurso = _cargar();
    });
  }

  Future<void> _abrir(Widget pantalla) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => pantalla));
    if (mounted) _recargar();
  }

  @override
  Widget build(BuildContext context) => PanelRol(
    rol: 'Veterinario',
    granja: widget.granja,
    alCerrarSesion: widget.alCerrarSesion,
    alVolverAlInicio: _recargar,
    children: [
      // 3. Avance de dosis de cada tratamiento en curso.
      FutureBuilder<({List<Animal> animales, List<Indicacion> tratamientos})>(
        future: _enCurso,
        builder: (context, estado) {
          final datos = estado.data;
          if (datos == null || datos.tratamientos.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TituloGrupo('Tratamientos en curso'),
              for (final t in datos.tratamientos.take(5))
                if (datos.animales.where((a) => a.id == t.animalId).firstOrNull case final Animal animal)
                  TarjetaAvance(
                    indicacion: t,
                    detalle: '${animal.titulo} · ${t.dosis == null ? '' : '${numeroCorto(t.dosis!)} ${t.unidad ?? ''} · '}cada ${t.frecuencia ?? '—'}',
                    alPresionar: () => _abrir(FichaAnimalScreen(animal: animal)),
                  ),
            ],
          );
        },
      ),
      const TituloGrupo('Gestionar seguimiento veterinario'),
      // 4. Módulos clínicos y preventivos en grilla 2x2 como en el diseño.
      Accesos(children: [
        Acceso(titulo: 'Clínica', icono: 'clinica', alPresionar: () => _abrir(const RegistroClinicoScreen())),
        Acceso(titulo: 'Reproducción', icono: 'reproduccion', alPresionar: () => _abrir(const RegistroClinicoScreen(reproductivo: true))),
        Acceso(titulo: 'Tratamiento', icono: 'tratamiento', alPresionar: () => _abrir(const TratamientoScreen())),
        Acceso(titulo: 'Prevención', icono: 'vacuna', alPresionar: () => _abrir(const PrevencionScreen())),
      ]),
    ],
  );
}
