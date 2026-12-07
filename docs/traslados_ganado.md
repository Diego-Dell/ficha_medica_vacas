# Traslado dentro de Gestionar ganado

El dueño abre una ficha activa y selecciona **Trasladar animal**. Busca una granja
confirmada por nombre (resultados: granja, dueño y RUNSA), adjunta la GMA en PDF
de hasta 10 MB y confirma. VetLink conserva el respaldo, no emite ni certifica
la guía ni reemplaza los trámites oficiales.

Si ambas granjas son del dueño, confirma que recibió el animal y se completa
en esa operación. Si hay otro dueño, este ve la tarjeta pendiente en
**Gestionar ganado**, puede consultar la GMA y aceptar la recepción o rechazarla.
El origen puede cancelar mientras esté pendiente. Rechazar/cancelar no mueve
el animal. No se registra una baja.

Aceptar cambia la granja de la misma ficha en una transacción. Los seis tipos
de antecedentes conservan sus IDs, fechas, autores y vínculos. Los permisos
sanitarios existentes siguen la granja actual: el equipo del destino accede
después de aceptar y el anterior deja de gestionar al animal, salvo que también
pertenezca al destino. La ficha muestra el antecedente del traslado.

La operación requiere conexión. Antes de solicitar, se exige sincronizar los
registros pendientes del animal en este dispositivo. Los otros dispositivos
pueden conservar copias previamente descargadas; su próxima conexión vuelve
a aplicar los permisos del servidor. No se promete borrar remotamente copias
de dispositivos que siguen sin conexión.

## Componentes

- App: `logic/traslados.dart`, formulario `trasladar_animal_screen.dart`,
  tarjetas reutilizables `widgets/traslados_ganado.dart`.
- API compartida: `Controllers/TrasladosController.cs`; usa el JWT de la sesión,
  sin credenciales nuevas ni URL alternativa.
- Supabase: `migrations/202612070001_traslados_ganado.sql`. GMA privada almacenada
  en la tabla de solicitudes, consultable mediante la operación autorizada.
- Pruebas: `test/traslados_test.dart` y `supabase/tests/traslados_ganado.sql`.
  El script SQL se revierte por completo; no deja datos de prueba.

Se controlan permisos de dueño, granja confirmada, animal activo, duplicidad
de identificación, única solicitud pendiente y versión de la ficha. La GMA
se valida por tamaño y firma PDF; eso no verifica su autenticidad o vigencia.
Los reintentos de una misma solicitud o aceptación no duplican el movimiento.
