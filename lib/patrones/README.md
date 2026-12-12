# Patrones de diseño de VetLink

Cada carpeta junta los participantes de un patrón. Singleton y Facade están en `lib/logic`, porque cada servicio de la app los usa a la vez.

| Patrón | Carpeta | Problema que resuelve |
| --- | --- | --- |
| Singleton | `lib/logic/*.dart` | Una sola sesión, granja actual y cola de sincronización para toda la app |
| Facade | `lib/logic/*.dart` | Las pantallas piden "guardar ficha" sin conocer Supabase, la API ni SQLite |
| Factory | `factory/` | Centralizar la elección de la pantalla de inicio según la sesión y el rol |
| Builder | `builder/` | Armar el mismo reporte en PDF o en Excel con los mismos pasos |
| Command | `command/` | Guardar operaciones sin conexión y ejecutarlas cuando vuelve la red |
| Observer | `observer/` | Avisar a recordatorios y pantallas cuando cambian los avisos sanitarios |
| Adapter | `adapter/` | Importar ganado de otros sistemas (CSV o JSON) a fichas de VetLink |

## Singleton y Facade

- `Sesion.instance`, `Granjas.instance`, `Fichas.instance`, `Clinica.instance`, `Tratamientos.instance`, `Reportes.instance`, `Sincronizacion.instance` y `Notificaciones.instance` tienen constructor privado y una única instancia.
- Cada una esconde Supabase Auth, la API web y la base local detrás de métodos simples que devuelven el mensaje de error listo para mostrar.

## Factory

- `factory/inicio_por_rol.dart`: `InicioPorRol.entrar(context)` abre el panel global de una sesión administrativa verificada. Los demás usuarios pasan un vínculo mediante `InicioPorRol.entrar(context, vinculo)`. En ambos casos `crear` elige la pantalla.

## Builder

- `builder/constructor_reporte.dart`: interfaz `ConstructorReporte` (encabezado, alerta, sección, fila, tarjeta, tabla, construir) y los constructores concretos `ConstructorPdf` y `ConstructorExcel`.
- `builder/director_reporte.dart`: `DirectorReporte` decide qué lleva el historial por animal y el resumen de la granja, y en qué orden.
- Uso: `lib/logic/reportes.dart` crea el constructor PDF y se lo pasa al director.

## Command

- `command/comando_sanitario.dart`: interfaz `ComandoSanitario.ejecutar(api)`.
- `command/pendiente.dart`: comando concreto; guarda método, ruta, cuerpo, granja, animal y autor en SQLite.
- `command/receptor_api.dart`: receptor que hace el pedido HTTP con el token.
- Invocador: `Sincronizacion` (`lib/logic/sincronizacion.dart`) ejecuta la cola al volver la red, cada 30 segundos y con la app cerrada.
- Clientes: Clínica, Tratamientos y Cuidados crean los comandos al llamar a `Sincronizacion.guardar`.

## Observer

- `observer/observador_avisos.dart`: interfaz `ObservadorAvisos`.
- `observer/avisos.dart`: sujeto `Avisos`, con `suscribir`, `desuscribir` y notificación al cargar.
- Observadores concretos: `Notificaciones` (reprograma los recordatorios) y la pantalla Avisos (se redibuja).
- `Sesion` también avisa a la app cuando se abre desde un enlace del correo (recuperación, confirmación, invitación).

## Adapter

- `adapter/fuente_ganado.dart`: objetivo `FuenteGanado` y `LecturaGanado`.
- `adapter/adaptados.dart`: `PlanillaCsvGanadera` y `ExportacionJsonGanadera`, tal como llegan del otro sistema.
- `adapter/adaptadores.dart`: `AdaptadorCsvGanado` y `AdaptadorJsonGanado` traducen columnas, categorías y fechas.
- `adapter/importacion_ganado.dart`: cliente `ImportacionGanado`; la pantalla Ganado lo usa con el botón "Importar desde otro sistema".

## Pruebas

`test/patrones_test.dart` comprueba los cuatro patrones nuevos.
