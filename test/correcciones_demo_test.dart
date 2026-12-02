import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ficha_medica_vacas/logic/clinica.dart';
import 'package:ficha_medica_vacas/logic/fichas.dart';
import 'package:ficha_medica_vacas/logic/granjas.dart';
import 'package:ficha_medica_vacas/logic/sesion.dart';
import 'package:ficha_medica_vacas/logic/sincronizacion.dart';
import 'package:ficha_medica_vacas/logic/tratamientos.dart';
import 'package:ficha_medica_vacas/models/animal.dart';
import 'package:ficha_medica_vacas/models/miembro.dart';
import 'package:ficha_medica_vacas/models/prevencion.dart';
import 'package:ficha_medica_vacas/screens/acceso_general/login_screen.dart';
import 'package:ficha_medica_vacas/screens/dueno_granja/mi_granja_screen.dart';
import 'package:ficha_medica_vacas/screens/trabajador/registro_cuidados_screen.dart';
import 'package:ficha_medica_vacas/screens/ganado/registro_guardado.dart';
import 'package:ficha_medica_vacas/widgets/vetlink.dart';
import 'apoyo.dart';

http.Response _json(Object? datos, [int estado = 200]) => http.Response(
  jsonEncode(datos), estado, headers: {'content-type':'application/json'});

Future<GoTrueClient> _sesion({void Function()? alAutenticar}) async {
  String parte(Object valor) => base64Url.encode(utf8.encode(jsonEncode(valor))).replaceAll('=', '');
  final vence=DateTime.now().add(const Duration(hours:1)).millisecondsSinceEpoch~/1000;
  final auth=GoTrueClient(url:'https://prueba.invalid/auth/v1',autoRefreshToken:false,httpClient:MockClient((p) async {
    alAutenticar?.call();
    return _json({
      'access_token':'${parte({'alg':'HS256'})}.${parte({'sub':'cuenta','exp':vence})}.firma',
      'refresh_token':'prueba','token_type':'bearer','expires_in':3600,'expires_at':vence,
      'user':{'id':'cuenta','aud':'authenticated','email':'prueba@ejemplo.com','created_at':'2026-01-01T00:00:00Z',
        'app_metadata':{},'user_metadata':{'nombre':'Nombre anterior'}},
    });
  }));
  await auth.signInWithPassword(email:'prueba@ejemplo.com',password:'Granja1234');
  return auth;
}

void main() {
  setUp(() {
    entrarALosPinos(rol:RolMiembro.veterinario);
    Sincronizacion.instance.usar(almacen:null);
  });

  test('Completar control rechaza una fecha anterior al nacimiento sin enviar', () async {
    final pedidos=<http.Request>[];
    Tratamientos.instance.usarApi('https://prueba.invalid',MockClient((p) async {pedidos.add(p);return http.Response('',204);}),token:()=>'token');
    final animal=Animal(id:'f1',arete:'A-1',etapa:Etapa.vaca,nacimiento:DateTime(2025,1,1));
    final control=Prevencion.fromMap({'id':'p1','fichaBovinaId':'f1','cuentaVeterinarioId':'v1','tipo':'Control','nombre':'Control','fechaProgramada':'2026-12-02','estado':'Pendiente','version':1});
    expect(await Tratamientos.instance.completarControl(animal:animal,prevencion:control,resultado:'Sin novedades',fecha:DateTime(2024,1,1)),contains('nacimiento'));
    expect(pedidos,isEmpty);
    expect(await Tratamientos.instance.completarControl(animal:animal,prevencion:control,resultado:'Sin novedades',fecha:DateTime(2025,1,2)),isNull);
    expect(pedidos,hasLength(1));
  });

  testWidgets('Un 500 conserva el registro y avisa que aún no llegó a Supabase', (tester) async {
    final almacen=AlmacenMemoria();
    Sincronizacion.instance.usar(almacen:almacen,cuenta:()=>'cuenta');
    Clinica.instance.usarApi('https://prueba.invalid',MockClient((p) async=>_json({'error':'Error interno'},500)),token:()=>'token',autor:()=>'cuenta');
    expect(await Clinica.instance.registrar(reproductivo:false,datos:{'fichaBovinaId':'f1','tipo':'Diagnostico','fecha':'2026-12-02T04:00:00Z','detalle':'Prueba'}),isNull);
    expect((await almacen.todos()).single.porEnviar,isTrue);
    expect(Sincronizacion.instance.ultimoMotivoPendiente,contains('servidor'));
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>TextButton(
      onPressed:()=>mostrarRegistroGuardado(context,estado:Sincronizacion.instance.ultimoEstado),child:const Text('Ver resultado')))));
    await tester.tap(find.text('Ver resultado')); await tester.pumpAndSettle();
    expect(find.textContaining('aún no se confirmó en Supabase'),findsOneWidget);
    expect(find.textContaining('solo en este dispositivo'),findsOneWidget);
    expect(find.text('Registro guardado'),findsNothing);
  });

  test('El perfil usa cuentas.nombre y conserva su copia al quedar sin red', () async {
    final auth=await _sesion();
    Sesion.instance.auth=auth;
    Sincronizacion.instance.usar(almacen:AlmacenMemoria(),cuenta:()=>Sesion.instance.id);
    var sinRed=false;
    final db=SupabaseClient('https://prueba.invalid','clave-publica-simulada',authOptions:const AuthClientOptions(autoRefreshToken:false),postgrestOptions:const PostgrestClientOptions(retryEnabled:false),httpClient:MockClient((p) async {
      if(sinRed) throw const SocketException('Sin conexión');
      return http.Response('{"nombre":"Nombre corregido"}',200,headers:{'content-type':'application/json'},request:p);
    }));
    await Sesion.instance.actualizarNombre(cliente:db);
    expect(Sesion.instance.nombre,'Nombre corregido');
    Sesion.instance.auth=auth; // Simula volver a abrir con los metadatos anteriores.
    sinRed=true;
    await Sesion.instance.actualizarNombre(cliente:db);
    expect(Sesion.instance.nombre,'Nombre corregido');
    auth.dispose();
  });

  testWidgets('Continúa la sesión guardada sin otra autenticación y usando las granjas descargadas', (tester) async {
    var autenticaciones=0;
    Sesion.instance.auth=await _sesion(alAutenticar:()=>autenticaciones++);
    final almacen=AlmacenMemoria();
    Sincronizacion.instance.usar(almacen:almacen,cuenta:()=>Sesion.instance.id);
    await almacen.guardarCopia('cuenta:granjas/administrador','false');
    await almacen.guardarCopia('cuenta:granjas/vinculos',jsonEncode([{'rol':'dueno','granjas':filaLosPinos}]));
    await almacen.guardarCopia('cuenta:granjas/miembros/g1','[]');
    await almacen.guardarCopia('cuenta:fichas/g1','[]');
    simularDatos({},sinRed:true);
    Fichas.instance.usarApi('https://prueba.invalid',MockClient((p) async=>throw const SocketException('Sin conexión')));
    await tester.runAsync(() async {
      expect(await Granjas.instance.esAdministrador(),isFalse);
      expect(await Granjas.instance.misVinculos(),hasLength(1));
    });
    await tester.pumpWidget(MaterialApp(theme:temaVetLink(),home:const LoginScreen()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continuar con mi sesión'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Continuar con mi sesión'));
      await Future<void>.delayed(const Duration(milliseconds:50));
    });
    await tester.pumpAndSettle();
    expect(find.byType(MiGranjaScreen),findsOneWidget,
      reason:tester.widgetList<Text>(find.byType(Text)).map((t)=>t.data).join(' | '));
    expect(autenticaciones,1);
    expect(find.text('No se pudieron cargar tus granjas. Intenta de nuevo'),findsNothing);
    // Deja terminar los reintentos del SDK en la consulta del resumen.
    for (var i=0;i<4;i++) { await tester.pump(const Duration(seconds:30)); }
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
  });

  testWidgets('El inicio del dueño actualiza los contadores al volver de Ganado', (tester) async {
    entrarALosPinos(rol:RolMiembro.dueno);
    simularDatos({'vinculaciones':[]});
    final animales=<Map<String,dynamic>>[];
    Fichas.instance.usarApi('https://prueba.invalid',MockClient((p) async=>_json(animales)));
    Clinica.instance.usarApi('https://prueba.invalid',MockClient((p) async=>_json([])),token:()=>'token',autor:()=>'cuenta');
    await tester.pumpWidget(MaterialApp(theme:temaVetLink(),home:const MiGranjaScreen()));
    await tester.pumpAndSettle();
    expect(find.text('0'),findsNWidgets(2));
    animales.add({'id':'f1','identificacion':'A-1','nombre':'Luna','etapa':'Vaca'});
    await tester.tap(find.byType(NavigationDestination).at(1)); await tester.pumpAndSettle();
    await tester.tap(find.byType(NavigationDestination).first); await tester.pumpAndSettle();
    expect(find.text('1'),findsNWidgets(2));
    expect(tester.takeException(),isNull);
  });

  testWidgets('El calendario sigue funcionando al cambiar a un animal más joven', (tester) async {
    final hoy=DateTime.now(), anterior=DateTime(DateTime.now().year-1,1,15);
    Fichas.instance.usarApi('https://prueba.invalid',MockClient((p) async=>_json([
      {'id':'f1','identificacion':'A-1','nombre':'Mayor','etapa':'Vaca','nacimiento':'${hoy.year-5}-01-01'},
      {'id':'f2','identificacion':'A-2','nombre':'Menor','etapa':'Ternera','nacimiento':'${hoy.year}-01-01'},
    ])));
    tester.view.physicalSize=const Size(1080,2400); tester.view.devicePixelRatio=3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme:temaVetLink(),home:const ObservacionScreen()));
    await tester.pumpAndSettle();
    final selector=find.byType(DropdownButtonFormField<String>);
    await tester.tap(selector); await tester.pumpAndSettle();
    await tester.tap(find.text('Mayor · A-1').last); await tester.pumpAndSettle();
    await tester.tap(find.textContaining(fechaCorta(hoy)).first); await tester.pumpAndSettle();
    Navigator.pop(tester.element(find.byType(DatePickerDialog)),anterior); await tester.pumpAndSettle();
    Navigator.pop(tester.element(find.byType(TimePickerDialog)),const TimeOfDay(hour:8,minute:0)); await tester.pumpAndSettle();
    await tester.tap(selector); await tester.pumpAndSettle();
    await tester.tap(find.text('Menor · A-2').last); await tester.pumpAndSettle();
    await tester.tap(find.textContaining(fechaCorta(DateTime(hoy.year,1,1))).first); await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
