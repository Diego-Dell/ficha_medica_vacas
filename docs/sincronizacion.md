# Fichas y registros sin conexión

- SQLite conserva la granja, el animal, la cuenta, el UUID de la operación y la versión editada.
- Altas, edición, etapa y baja de fichas usan la misma cola que clínica, tratamientos y cuidados.
- Los cambios de una ficha se envían en orden. Una atención o aplicación espera al alta de su ficha o indicación.
- Un reintento de creación conserva el UUID; la API devuelve el mismo registro, sin crear otro.
- Un conflicto no se marca como sincronizado por su código HTTP. Se comprueban los datos guardados; si difieren, se conserva para revisión en Sincronización.
- La API exige la versión vista al editar una ficha. La actualización también comprueba esa versión en PostgreSQL para proteger escrituras simultáneas.
- Los errores temporales del servidor conservan el registro en el dispositivo.

## Base compartida

Aplicar una vez `supabase/migrations/202612010001_identidad_registros.sql` en Supabase antes de desplegar la API actualizada. La migración ya está aplicada en el entorno compartido del equipo.

## Comprobaciones

```text
flutter analyze
flutter test
```

`test/fichas_sin_conexion_test.dart` comprueba reinicio, orden, cambio de granja, pérdida de respuesta y conflictos reales. La prueba transaccional del backend comprueba el rechazo de una edición simultánea sobre Supabase y revierte sus datos al finalizar.
