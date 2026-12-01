import '../../logic/consulta_ganado.dart';
import '../../models/animal.dart';

// 1. Lo que se avisa: animales activos, vacunas y controles pendientes y tratamientos por terminar.
typedef AvisosGranja = ({List<Animal> animales, List<AvisoGanado> prevenciones, List<AvisoTratamiento> tratamientos});

// 2. Observer: cualquiera que necesite enterarse cuando cambian los avisos sanitarios de la granja.
//    Observadores concretos: Notificaciones (reprograma los recordatorios) y la pantalla Avisos (se redibuja).
abstract class ObservadorAvisos {
  void avisosActualizados(AvisosGranja avisos);
}
