# Fichas y registros sin conexión

- SQLite conserva la granja, el animal, la cuenta, el UUID de la operación y la versión editada.
- Altas, edición, etapa y baja de fichas usan la misma cola que clínica, tratamientos y cuidados.
- Los cambios de una ficha se envían en orden. Una atención o aplicación espera al alta de su ficha o indicación.
- Un reintento de creación conserva el UUID; la API devuelve el mismo registro, sin crear otro.
- Un conflicto no se marca como sincronizado por su código HTTP. Se comprueban los datos guardados; si difieren, se conserva para revisión en Sincronización.
- La API exige la versión vista al editar una ficha. La actualización también comprueba esa versión en PostgreSQL para proteger escrituras simultáneas.
- Los errores temporales del servidor conservan el registro en el dispositivo.
- Al reabrir la app, «Continuar con mi sesión» recupera las granjas y roles ya descargados sin repetir la autenticación. Requiere una sesión conservada y datos de esa misma cuenta. Un inicio de sesión nuevo sigue necesitando internet.
- «Guardado en el dispositivo» indica expresamente que el registro aún no está confirmado en Supabase. Si la API devuelve un error temporal, se informa que el servidor no está disponible y el pendiente se conserva para reintentar.
- El nombre visible se consulta en `cuentas.nombre`, igual que en Administración, con copia por cuenta para su uso sin conexión.

## Base compartida

Aplicar una vez `supabase/migrations/202612010001_identidad_registros.sql` en Supabase antes de desplegar la API actualizada. La migración ya está aplicada en el entorno compartido del equipo.

`supabase/migrations/202612020001_cronologia_controles.sql` también está aplicada en el Supabase compartido. Impide completar controles antes del nacimiento y modificar el nacimiento de forma que contradiga antecedentes existentes. La API de Render utiliza las funciones actuales de la misma base; no requiere otra URL ni un servicio local.

## Comprobaciones

```text
flutter analyze
flutter test
```

`test/fichas_sin_conexion_test.dart` comprueba reinicio, orden, cambio de granja, pérdida de respuesta y conflictos reales. La prueba transaccional del backend comprueba el rechazo de una edición simultánea sobre Supabase y revierte sus datos al finalizar.

`test/correcciones_demo_test.dart` comprueba la reanudación con datos descargados, el calendario al cambiar de animal, la actualización del resumen del dueño, el nombre corregido, la cronología de controles y los avisos de guardado pendiente cuando falla el servidor. Las contraseñas nuevas requieren entre 8 y 72 caracteres con letras y números; no hay prohibiciones ocultas por palabras del proyecto ni secuencias.
