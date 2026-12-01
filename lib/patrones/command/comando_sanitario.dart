import 'package:http/http.dart' as http;

import 'receptor_api.dart';

// 1. Patrón Command: cada operación sanitaria se guarda como un objeto que sabe ejecutarse más tarde.
//    Cliente: las fachadas (Clínica, Tratamientos, Cuidados) crean el comando al llamar a guardar().
//    Comando: Pendiente. Receptor: ReceptorApi, que hace el pedido HTTP.
//    Invocador: Sincronizacion, que guarda la cola en el celular y ejecuta los comandos al haber red.
abstract class ComandoSanitario {
  Future<http.Response> ejecutar(ReceptorApi api);
}
