import 'dart:async';

import '../../logic/consulta_ganado.dart';
import '../../logic/fichas.dart';
import '../../logic/tratamientos.dart';
import 'observador_avisos.dart';

export 'observador_avisos.dart';

// 1. Sujeto observado (y Facade de Avisos): junta prevenciones y tratamientos y avisa a los suscritos.
class Avisos {
  Avisos._();
  static final instance = Avisos._();

  final _observadores = <ObservadorAvisos>[];

  // 2. Últimos avisos cargados, para quien se suscribe después.
  AvisosGranja? ultimos;

  void suscribir(ObservadorAvisos observador) {
    if (!_observadores.contains(observador)) _observadores.add(observador);
  }

  void desuscribir(ObservadorAvisos observador) => _observadores.remove(observador);

  // 3. Copia la lista: un observador puede desuscribirse mientras se le avisa.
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

  // 4. Al entrar a una granja: actualiza los avisos sin bloquear la pantalla.
  void actualizarEnSegundoPlano() {
    unawaited(cargar().then((_) {}, onError: (_) {}));
  }
}
