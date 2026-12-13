import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/granja.dart';
import '../patrones/observer/avisos.dart';
import 'fichas.dart';
import 'datos_render.dart';
import 'clinica.dart';
import 'tratamientos.dart';
import 'granjas.dart';
import 'validaciones.dart';
import 'notificaciones.dart';
import 'segundo_plano.dart';
import 'sincronizacion.dart';
import 'documentos.dart';

/// 1. Comparte una sola sesión en toda la app (Singleton) y esconde los detalles de Supabase Auth detrás de métodos simples (Facade).
class Sesion {
  Sesion._();
  static final instance = Sesion._();

  // 2. Lee la URL y la clave pública de config.json al compilar.
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _clavePublica = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Enlaces que abren la app desde los correos de Supabase Auth; deben estar en Redirect URLs de Supabase.
  static const enlaceRecuperacion = 'vetlink://restablecer';
  static const enlaceConfirmacion = 'vetlink://confirmar';
  static const cuentaExistente = 'Ya existe una cuenta con ese correo. Iniciá sesión';

  GoTrueClient? _auth;
  SupabaseClient? _datos;
  String? _nombreCuenta, _cuentaDelNombre;

  /// Pantalla del último enlace del correo que abrió la app, mientras su resultado no se atienda.
  String? _enlace;

  /// Códigos de enlace ya validados, para no gastar dos veces el mismo.
  final _tokensAtendidos = <String>{};

  /// Quién muestra los enlaces que fallan y el aviso que llegó antes de que alguien escuchara.
  ValueChanged<String>? _alFallar;
  String? _falloPendiente;
  VoidCallback? _alConfirmar;
  bool _confirmacionPendiente = false;
  VoidCallback? _alInvitar;
  bool _invitacionPendiente = false;
  VoidCallback? _alRecuperar;
  bool _recuperacionPendiente = false;
  bool _recuperacionDetectada = false;

  void _recuperarEnlace() {
    if (_recuperacionDetectada) return;
    _recuperacionDetectada = true;
    _enlace = null;
    final accion = _alRecuperar;
    if (accion == null) {
      _recuperacionPendiente = true;
    } else {
      accion();
    }
  }

  void _confirmarEnlace() {
    _enlace = null;
    final accion = _alConfirmar;
    if (accion == null) {
      _confirmacionPendiente = true;
    } else {
      accion();
    }
  }

  static const _enlaceVencido = 'El enlace venció o ya se usó. Pedí uno nuevo';

  /// 3. Conecta con Supabase; sin configuración nadie puede iniciar sesión.
  Future<void> inicializar() async {
    if (_url.isEmpty || _clavePublica.isEmpty) return;
    await Supabase.initialize(
      url: _url,
      publishableKey: _clavePublica,
      authOptions: FlutterAuthClientOptions(detectSessionInUriPredicate: recordarEnlace),
    );
    _auth = Supabase.instance.client.auth;
    // El SDK genera las solicitudes de datos, pero su destino es exclusivamente Render.
    _datos = DatosRender.cliente(_clavePublica, () async => (await _auth?.getSession())?.accessToken);
    Granjas.instance.conectar(_datos!);
    Fichas.instance.conectar(Supabase.instance.client);
    Clinica.instance.conectar(Supabase.instance.client);
    Tratamientos.instance.conectar(Supabase.instance.client);
    // RF-07: abre la base local y sincroniza pendientes al recuperar conexión.
    unawaited(Sincronizacion.instance.iniciar(Supabase.instance.client));
    // RF-07: también envía los pendientes con la app cerrada.
    unawaited(programarSincronizacion());
    unawaited(Notificaciones.instance.iniciar());
    // Observer: los recordatorios se reprograman cada vez que cambian los avisos sanitarios.
    Avisos.instance.suscribir(Notificaciones.instance);

    // 3.2. Escucha los enlaces con token_hash; el que abrió la app llega antes de escuchar, así que se pide aparte.
    final enlaces = AppLinks();
    enlaces.uriLinkStream.listen(atenderEnlace);
    final inicial = await enlaces.getInitialLink();
    if (inicial != null) unawaited(atenderEnlace(inicial));
  }

  /// 3.3. Valida el token_hash que trae el enlace; llega desde la función abrir-cuenta, que solo redirige para que ningún revisor de correo lo gaste.
  Future<void> atenderEnlace(Uri uri) async {
    if (uri.scheme == 'vetlink' && uri.host == 'invitacion') {
      final accion = _alInvitar;
      if (accion == null) {
        _invitacionPendiente = true;
      } else {
        accion();
      }
      return;
    }
    final token = uri.queryParameters['token_hash'];
    final auth = _auth;
    if (token == null || auth == null || !_tokensAtendidos.add(token)) return;
    _enlace = uri.host;
    if (uri.queryParameters['type'] == 'recovery') _recuperacionDetectada = false;
    try {
      final tipo = uri.queryParameters['type'] == 'recovery' ? OtpType.recovery : OtpType.email;
      await auth.verifyOTP(tokenHash: token, type: tipo);
      if (tipo == OtpType.recovery) _recuperarEnlace();
      if (tipo == OtpType.email && _enlace == 'confirmar') _confirmarEnlace();
    } on Exception {
      _enlace = null;
      _avisarFallo(_enlaceVencido);
    }
  }

  /// 3.4. Entrega el aviso de un enlace fallido o lo guarda hasta que alguien escuche.
  void _avisarFallo(String mensaje) {
    final alFallar = _alFallar;
    if (alFallar == null) {
      _falloPendiente = mensaje;
    } else {
      alFallar(mensaje);
    }
  }

  /// 3.1. Anota qué enlace del correo abrió la app y le dice a Supabase si trae datos de sesión.
  @visibleForTesting
  bool recordarEnlace(Uri uri) {
    final fragmento = Uri.splitQueryString(uri.fragment);
    bool tiene(String clave) => uri.queryParameters.containsKey(clave) || fragmento.containsKey(clave);
    final deSesion = ['code', 'access_token', 'error', 'error_description'].any(tiene);
    if (deSesion) {
      _enlace = uri.host;
      if (uri.host == 'restablecer') _recuperacionDetectada = false;
    }
    return deSesion;
  }

  @visibleForTesting
  set auth(GoTrueClient cliente) {
    _auth = cliente;
    _enlace = null;
    _nombreCuenta = null;
    _cuentaDelNombre = null;
    _alRecuperar = null;
    _recuperacionPendiente = false;
    _recuperacionDetectada = false;
  }

  String? get id => _auth?.currentUser?.id;

  String? get usuario => _auth?.currentUser?.email;

  /// 4. Devuelve el nombre registrado o, si no tiene, el correo.
  String get nombre => _cuentaDelNombre == id && _nombreCuenta != null
      ? _nombreCuenta!
      : _auth?.currentUser?.userMetadata?['nombre'] as String? ?? usuario ?? '';

  // La administración y los encabezados usan la misma fuente: cuentas.nombre.
  // RF-07 conserva una copia por cuenta; los metadatos son solo un respaldo.
  Future<void> actualizarNombre({SupabaseClient? cliente, bool soloCopia = false}) async {
    final cuenta = id;
    final db = cliente ?? _datos;
    if (cuenta == null || db == null) return;
    try {
      final fila = await Sincronizacion.instance.leer('perfil/nombre', () =>
          db.from('cuentas').select('nombre').eq('id', cuenta).single().timeout(const Duration(seconds: 8)), soloCopia: soloCopia);
      if (id != cuenta) return;
      final nombre = (fila as Map)['nombre'] as String?;
      if (nombre != null && nombre.trim().isNotEmpty) {
        _nombreCuenta = nombre.trim();
        _cuentaDelNombre = cuenta;
      }
    } on Exception {
      // Una falta de conexión no impide continuar con el perfil guardado.
    }
  }

  // Los enlaces de correo tienen prioridad sobre el inicio automático.
  bool get puedeReanudar => iniciada && _enlace == null && !_recuperacionDetectada &&
      !_recuperacionPendiente && !_confirmacionPendiente && !_invitacionPendiente && _falloPendiente == null;

  bool get iniciada => _auth?.currentSession != null;
  Granja? granjaRegistrada;
  bool correoRegistroEnviado = true;

  @visibleForTesting
  http.Client? registroCliente;

  @visibleForTesting
  http.Client? consultaCliente;
  @visibleForTesting
  String? urlPrueba;

  static const correoSinCuenta = 'No hay una cuenta con ese correo. Revisá cómo lo escribiste o registrate';

  /// 4.1. Pregunta a la base si hay una cuenta con ese correo, sin iniciar sesión (función estado_cuenta).
  ///      Devuelve 'activa', 'sin_confirmar', 'desactivada' o 'no_existe'; null si no se pudo saber.
  Future<String?> estadoCuenta(String correo) async {
    final url = urlPrueba ?? (_url.isEmpty ? '' : DatosRender.base);
    if (url.isEmpty) return null;
    final cliente = consultaCliente ?? http.Client();
    try {
      final respuesta = await cliente
          .post(Uri.parse('$url/rest/v1/rpc/estado_cuenta'),
              headers: {
                'apikey': _clavePublica,
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'p_correo': correo.trim()}))
          .timeout(const Duration(seconds: 20));
      if (respuesta.statusCode != 200) return null;
      final estado = jsonDecode(respuesta.body);
      return estado is String ? estado : null;
    } on Exception {
      return null;
    } finally {
      if (consultaCliente == null) cliente.close();
    }
  }

  /// 5. Envía el enlace de recuperación solo a una cuenta que existe y está confirmada; devuelve null o el mensaje de error.
  Future<String?> recuperar(String correo) async {
    if (validarCorreo(correo) case final String error) return error;
    final auth = _auth;
    if (auth == null) return 'La app no está configurada';
    // 5.1. Sin cuenta, sin confirmar o desactivada: no se envía ningún correo.
    switch (await estadoCuenta(correo)) {
      case 'no_existe':
        return correoSinCuenta;
      case 'sin_confirmar':
        return 'Esa cuenta todavía no está confirmada. Primero abrí el correo de confirmación';
      case 'desactivada':
        return 'Esa cuenta está desactivada. Contactá al administrador';
    }
    try {
      await auth.resetPasswordForEmail(correo.trim(), redirectTo: enlaceRecuperacion);
      return null;
    } on AuthRetryableFetchException {
      return 'No se pudo conectar. Revisa tu internet';
    } on AuthException catch (e) {
      return e.code == 'over_email_send_rate_limit'
          ? 'Se enviaron demasiados correos. Intenta más tarde'
          : 'No se pudo enviar el enlace';
    }
  }

  /// 6. Crea la cuenta del dueño con los datos de su granja; devuelve null o el mensaje de error.
  Future<String?> registrar(String correo, String contrasena, Granja granja) async {
    granjaRegistrada = null;
    correoRegistroEnviado = true;
    // 6.1. Las mismas reglas que el formulario, por si se llama desde otro lado.
    final invalido = validarCorreo(correo) ?? validarContrasena(contrasena) ?? validarNombrePersona(granja.dueno) ??
        validarRunsa(granja.runsa) ?? (granja.superficie.isFinite && granja.superficie > 0 ? null : 'La superficie debe ser mayor a 0');
    if (invalido != null) return invalido;
    try {
      final archivo = await Documentos.local(granja.documento);
      final bytes = await archivo.readAsBytes();
      Documentos.tipo(Documentos.nombre(granja.documento), bytes);
      final cliente = registroCliente ?? http.Client();
      try {
        final pedido = http.MultipartRequest('POST', Uri.parse('${DatosRender.base}/functions/v1/registrar-granja'))
          ..headers['apikey'] = _clavePublica
          ..fields.addAll({'correo': correo.trim(), 'contrasena': contrasena,
            'nombre': granja.dueno, 'granja': granja.nombre,
            'superficie': granja.superficie.toString(), 'runsa': granja.runsa})
          ..files.add(http.MultipartFile.fromBytes('pdf', bytes, filename: Documentos.nombre(granja.documento)));
        final respuesta = await http.Response.fromStream(await cliente.send(pedido));
        final datos = jsonDecode(respuesta.body) as Map<String, dynamic>;
        if (respuesta.statusCode != 200) return datos['error'] as String? ?? 'No se pudo enviar el registro';
        correoRegistroEnviado = datos['correoEnviado'] != false;
        granjaRegistrada = Granja(id: datos['id'] as String, nombre: granja.nombre,
          dueno: granja.dueno, superficie: granja.superficie, runsa: granja.runsa,
          documento: datos['documento'] as String);
        return null;
      } finally {
        if (registroCliente == null) cliente.close();
      }
    } on FormatException catch (e) {
      return e.message;
    } on Exception {
      return 'No se pudo enviar el registro con el PDF. Revisá la conexión e intentá nuevamente';
    }
  }

  /// 7. Crea la cuenta de una persona invitada, sin granja propia; devuelve null o el mensaje de error.
  Future<String?> crearCuentaInvitada(String nombre, String correo, String contrasena) =>
      _crearCuenta(correo, contrasena, {'nombre': nombre.trim()});

  Future<String?> _crearCuenta(String correo, String contrasena, Map<String, dynamic> datos) async {
    final invalido = validarCorreo(correo) ?? validarContrasena(contrasena) ??
        (datos['nombre'] is String ? validarNombrePersona(datos['nombre'] as String) : null);
    if (invalido != null) return invalido;
    final auth = _auth;
    if (auth == null) return 'La app no está configurada';
    try {
      final respuesta = await auth.signUp(email: correo.trim(), password: contrasena, data: datos, emailRedirectTo: enlaceConfirmacion);
      // Supabase puede ocultar un registro duplicado devolviendo identities vacío.
      // Esa respuesta no significa que haya creado una cuenta o enviado un correo.
      if (respuesta.user?.identities?.isEmpty == true) return cuentaExistente;
      if (respuesta.user == null) return 'No se pudo completar el registro';
      return null;
    } on AuthRetryableFetchException {
      return 'No se pudo conectar. Revisa tu internet';
    } on AuthException catch (e) {
      return switch (e.code) {
        'user_already_exists' || 'email_exists' => cuentaExistente,
        'weak_password' => 'La contraseña es muy débil',
        'over_email_send_rate_limit' => 'Se enviaron demasiados correos. Intenta más tarde',
        _ => 'No se pudo completar el registro',
      };
    }
  }

  /// 8. Inicia la sesión; devuelve null o el mensaje de error.
  Future<String?> iniciar(String correo, String contrasena) async {
    final auth = _auth;
    if (auth == null) return 'La app no está configurada';
    try {
      await auth.signInWithPassword(email: correo.trim(), password: contrasena);
      return null;
    } on AuthRetryableFetchException {
      return 'No se pudo conectar. Revisa tu internet';
    } on AuthException catch (e) {
      return switch (e.code) {
        'invalid_credentials' => 'Correo o contraseña incorrectos',
        'email_not_confirmed' => 'Falta confirmar el correo',
        _ => 'No se pudo iniciar sesión',
      };
    }
  }

  /// 9. Avisa cuando la app se abre desde el enlace de recuperación (patrón Observer).
  StreamSubscription<AuthState>? alRecuperar(VoidCallback accion) {
    _alRecuperar = accion;
    if (_recuperacionPendiente) {
      _recuperacionPendiente = false;
      accion();
    }
    return _auth?.onAuthStateChange.where((estado) => estado.event == AuthChangeEvent.passwordRecovery)
      .listen((_) => _recuperarEnlace(), onError: (Object _) {});
  }

  /// Reintenta el correo de una cuenta existente, sin volver a registrar su granja.
  Future<String?> reenviarConfirmacion(String correo) async {
    if (validarCorreo(correo) case final String error) return error;
    final auth = _auth;
    if (auth == null) return 'La app no está configurada';
    // Sin cuenta o ya confirmada: no se reenvía nada.
    switch (await estadoCuenta(correo)) {
      case 'no_existe':
        return correoSinCuenta;
      case 'activa':
        return 'Esa cuenta ya está confirmada. Iniciá sesión';
      case 'desactivada':
        return 'Esa cuenta está desactivada. Contactá al administrador';
    }
    try {
      await auth.resend(type: OtpType.signup, email: correo.trim(), emailRedirectTo: enlaceConfirmacion);
      return null;
    } on AuthRetryableFetchException {
      return 'No se pudo conectar. Revisá tu internet y reintentá el correo';
    } on AuthException catch (e) {
      return switch (e.code) {
        'over_email_send_rate_limit' || 'over_request_rate_limit' => 'Se enviaron demasiados correos. Intentá más tarde',
        _ => 'No se pudo reenviar el correo. Intentá nuevamente',
      };
    }
  }

  /// 10. Guarda la nueva contraseña de la sesión abierta por el enlace; devuelve null o el mensaje de error.
  Future<String?> cambiarContrasena(String contrasena) async {
    if (validarContrasena(contrasena) case final String error) return error;
    final auth = _auth;
    if (auth == null) return 'La app no está configurada';
    try {
      await auth.updateUser(UserAttributes(password: contrasena));
      return null;
    } on AuthRetryableFetchException {
      return 'No se pudo conectar. Revisa tu internet';
    } on AuthException catch (e) {
      return switch (e.code) {
        'same_password' => 'La nueva contraseña debe ser distinta de la anterior',
        'weak_password' => 'La contraseña es muy débil',
        'session_not_found' || 'session_expired' => 'El enlace venció. Pedí uno nuevo',
        _ => 'No se pudo guardar la contraseña',
      };
    }
  }

  /// 11. Cierra la sesión; si no hay conexión, igual la olvida en este dispositivo.
  Future<void> cerrar() async {
    try {
      await _auth?.signOut();
    } on Exception {
      return;
    }
  }

  /// 12. Avisa cuando el enlace de confirmación abre la app o cuando un enlace del correo ya no sirve (patrón Observer).
  StreamSubscription<AuthState>? alAbrirEnlace({
    required VoidCallback alConfirmar,
    required VoidCallback alCerrarSesion,
    required ValueChanged<String> alFallar,
    VoidCallback? alInvitar,
  }) {
    _alInvitar = alInvitar;
    if (_invitacionPendiente && alInvitar != null) {
      _invitacionPendiente = false;
      alInvitar();
    }
    _alConfirmar = alConfirmar;
    if (_confirmacionPendiente) {
      _confirmacionPendiente = false;
      alConfirmar();
    }
    _alFallar = alFallar;
    final pendiente = _falloPendiente;
    _falloPendiente = null;
    if (pendiente != null) alFallar(pendiente);
    return _auth?.onAuthStateChange.listen(
      (estado) {
        if (estado.event == AuthChangeEvent.signedOut) {
          alCerrarSesion();
          return;
        }
        if (estado.event != AuthChangeEvent.signedIn || _enlace != 'confirmar') return;
        _confirmarEnlace();
      },
      onError: (Object _) {
        if (_enlace == null) return;
        _enlace = null;
        _avisarFallo(_enlaceVencido);
      },
    );
  }

  void dejarDeEscucharEnlaces() {
    _alInvitar = null;
    _alConfirmar = null;
    _alFallar = null;
  }
}
