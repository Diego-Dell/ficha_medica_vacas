import 'dart:async';

import '../models/animal.dart';
import 'consulta_ganado.dart';
import 'fichas.dart';
import 'tratamientos.dart';

typedef AvisosGranja = ({List<Animal> animales, List<AvisoGanado> prevenciones, List<AvisoTratamiento> tratamientos});

// 1. Observer: cualquiera que necesite enterarse cuando cambian los avisos sanitarios de la granja.
//    Hoy lo usan Notificaciones (reprograma los recordatorios) y la pantalla Avisos (se redibuja).
abstract class ObservadorAvisos {
  void avisosActualizados(AvisosGranja avisos);
}

// 2. Facade de Avisos y sujeto observado: junta prevenciones y tratamientos y avisa a los suscritos.
class Avisos {
  Avisos._();
  static final instance = Avisos._();

  final _observadores = <ObservadorAvisos>[];

  // 3. Últimos avisos cargados, para quien se suscribe después.
  AvisosGranja? ultimos;

  void suscribir(ObservadorAvisos observador) {
    if (!_observadores.contains(observador)) _observadores.add(observador);
  }

  void desuscribir(ObservadorAvisos observador) => _observadores.remove(observador);

  // 4. Copia la lista: un observador puede desuscribirse mientras se le avisa.
  void _notificar(AvisosGranja avisos) {
    for (final observador in List.of(_observadores)) {
      observador.avisosActualizados(avisos);
    }
  }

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
    ultimos = resultado;
    _notificar(resultado);
    return resultado;
  }

  // 5. Al entrar a una granja: actualiza los avisos sin bloquear la pantalla.
  void actualizarEnSegundoPlano() {
    unawaited(cargar().then((_) {}, onError: (_) {}));
  }
}
