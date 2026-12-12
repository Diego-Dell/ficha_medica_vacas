import 'package:flutter/material.dart';

import '../../logic/granjas.dart';
import '../../models/miembro.dart';
import '../../screens/administrador/administracion_screen.dart';
import '../../screens/dueno_granja/granja_revision_screen.dart';
import '../../screens/dueno_granja/mi_granja_screen.dart';
import '../../screens/trabajador/cuidados_hoy_screen.dart';
import '../../screens/veterinario/seguimiento_veterinario_screen.dart';
import '../observer/avisos.dart';

// 1. Patrón Factory: crea la pantalla de inicio según el rol, sin que el login tenga que construir los paneles.
abstract final class InicioPorRol {
  // 2. Nombre de la ruta de inicio, para volver a ella.
  static const ruta = 'inicio';

  // 3. El administrador va a su panel; sin confirmar, a la revisión.
  static Widget crear([Vinculo? vinculo]) {
    if (Granjas.instance.sesionAdministradora) {
      return AdministracionScreen(granja: vinculo?.granja);
    }
    if (vinculo == null) {
      throw StateError('Se requiere un vínculo para ingresar a una granja.');
    }
    if (!vinculo.granja.confirmada) return GranjaRevisionScreen(granja: vinculo.granja);
    return switch (vinculo.rol) {
      RolMiembro.dueno => const MiGranjaScreen(),
      RolMiembro.veterinario => SeguimientoVeterinarioScreen(granja: vinculo.granja.nombre),
      RolMiembro.trabajador => CuidadosHoyScreen(granja: vinculo.granja.nombre),
    };
  }

  // 4. Guarda granja y rol y abre el inicio sobre el login.
  static void entrar(BuildContext context, [Vinculo? vinculo]) {
    final pantalla = crear(vinculo);
    if (vinculo != null && vinculo.granja.confirmada && !Granjas.instance.sesionAdministradora) {
      Granjas.instance.seleccionar(vinculo);
      // 4.1. Recordatorios de vacunas, controles, fin de tratamientos y retiro de leche.
      Avisos.instance.actualizarEnSegundoPlano();
    }
    Navigator.pushAndRemoveUntil(
      context,
      _RutaInicio(settings: const RouteSettings(name: ruta), builder: (_) => pantalla),
      (ruta) => ruta.isFirst,
    );
  }
}

// Atrás en el panel principal queda a cargo de Android. Los menús y las
// pantallas secundarias conservan su navegación, y cerrar sesión usa popUntil.
class _RutaInicio extends MaterialPageRoute<void> {
  _RutaInicio({required super.builder, required super.settings});

  @override
  RoutePopDisposition get popDisposition {
    final accion = super.popDisposition;
    if (willHandlePopInternally || accion != RoutePopDisposition.pop) return accion;
    return RoutePopDisposition.bubble;
  }
}
