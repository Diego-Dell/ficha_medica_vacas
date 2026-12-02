# workmanager_android para VetLink

Código de `workmanager_android` 0.10.9, de Flutter Community:
https://pub.dev/packages/workmanager_android/versions/0.10.9
https://github.com/fluttercommunity/flutter_workmanager

Se conserva la licencia MIT en `LICENSE` y el código Dart y Kotlin original.
La única adaptación funcional está en `android/build.gradle`: utiliza Kotlin
integrado en AGP 9 y elimina la aplicación condicional del plugin Kotlin antiguo.
Flutter 3.47 detecta esa declaración antigua incluso dentro de una condición y
muestra la advertencia de futura incompatibilidad.

La aplicación usa `android.builtInKotlin=true` y selecciona este paquete mediante
`dependency_overrides` en su `pubspec.yaml`. Se requiere Flutter 3.47+ y AGP 9+.
No hace falta modificar la caché de Flutter ni instalar nada a mano en otras PCs.

Cuando una versión oficial elimine la declaración del plugin antiguo, se podrá
retirar este override y volver al paquete publicado después de comprobar la
compilación y la sincronización en segundo plano.
