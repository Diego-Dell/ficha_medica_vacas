import 'dart:async';

import '../models/animal.dart';
import 'consulta_ganado.dart';
import 'fichas.dart';
import 'notificaciones.dart';
import 'tratamientos.dart';

typedef AvisosGranja = ({List<Animal> animales, List<AvisoGanado> prevenciones, List<AvisoTratamiento> tratamientos});

// 1. Facade de Avisos: junta prevenciones y tratamientos y actualiza los recordatorios del celular.
class Avisos {
  Avisos._();
  static final instance = Avisos._();

  Future<AvisosGranja> cargar() async {
    final animales = await Fichas.instance.activos();
    final (prevenciones, tratamientos) = await (
      Tratamientos.instance.prevencionesDeAnimales(animales),
      Tratamientos.instance.deAnimales(animales),
    ).wait;
    final resultado = (
      animales: animales,
      prevenciones: avisosDeGranja(animales, prevenciones),
      tratamientos: avisosDeTratamientos(animales, tratamientos),
    );
    // 2. Los recordatorios usan todas las prevenciones pendientes y los tratamientos en curso.
    unawaited(Notificaciones.instance.programar(recordatoriosDe(resultado.prevenciones, resultado.tratamientos)));
    return resultado;
  }

  // 3. Al entrar a una granja: programa los recordatorios sin bloquear la pantalla.
  void actualizarEnSegundoPlano() {
    unawaited(cargar().then((_) {}, onError: (_) {}));
  }
}
