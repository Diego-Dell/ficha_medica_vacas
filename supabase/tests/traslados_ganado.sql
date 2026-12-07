-- Ejecutar después de la migración. No deja cuentas, granjas ni animales: ROLLBACK.
begin;
do $$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); trabajador uuid:=gen_random_uuid();
 origen uuid:=gen_random_uuid(); destino uuid:=gen_random_uuid(); propia uuid:=gen_random_uuid();
 ficha uuid:=gen_random_uuid(); historia uuid:=gen_random_uuid(); solicitud uuid:=gen_random_uuid();
 pdf bytea:=convert_to('%PDF-1.4 documento de prueba transaccional','UTF8');
 resultado text; bloqueado boolean; n integer; version_actual integer;
begin
 insert into auth.users(id,email,raw_user_meta_data) values
 (a,a||'@traslados.example.invalid','{}'),(b,b||'@traslados.example.invalid','{}'),
 (trabajador,trabajador||'@traslados.example.invalid','{}');
 insert into storage.objects(bucket_id,name,metadata)
 select 'documentos-granjas',a||'/'||g||'/prueba.pdf','{"mimetype":"application/pdf","size":100}'::jsonb
 from unnest(array[origen,destino,propia]) g;
 insert into public.granjas(id,nombre,hectareas,runsa,confirmada,documentos_terreno) values
 (origen,'Origen transaccional',1,origen::text,true,'storage/'||a||'/'||origen||'/prueba.pdf'),
 (destino,'Destino transaccional',1,destino::text,true,'storage/'||a||'/'||destino||'/prueba.pdf'),
 (propia,'Propia transaccional',1,propia::text,true,'storage/'||a||'/'||propia||'/prueba.pdf');
 insert into public.vinculaciones(cuenta_id,granja_id,rol) values
 (a,origen,'dueno'),(a,propia,'dueno'),(b,destino,'dueno'),(trabajador,origen,'trabajador');
 insert into public.fichas_bovinas(id,granja_id,identificacion,nombre,etapa) values(ficha,origen,'TRASLADO-TEST','Animal transaccional','vaca');
 insert into public.atenciones_clinicas(id,ficha_id,registrado_por,tipo,detalle) values(historia,ficha,a,'consulta','Antecedente conservado');

 perform set_config('request.jwt.claims',jsonb_build_object('sub',trabajador,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 bloqueado:=false;
 begin perform public.solicitar_traslado(solicitud,ficha,destino,1,pdf);
 exception when insufficient_privilege then bloqueado:=true; end;
 if not bloqueado then raise exception 'El trabajador pudo trasladar'; end if;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 if jsonb_array_length(public.destinos_traslado(origen,'Destino transaccional'))<>1 then raise exception 'Falló búsqueda'; end if;
 bloqueado:=false;
 begin perform public.solicitar_traslado(solicitud,ficha,destino,1,convert_to('no pdf','UTF8'));
 exception when raise_exception then bloqueado:=true; end;
 if not bloqueado then raise exception 'Aceptó un documento inválido'; end if;
 resultado:=public.solicitar_traslado(solicitud,ficha,destino,1,pdf);
 if resultado<>'Pendiente' then raise exception 'Debe esperar recepción'; end if;
 if public.solicitar_traslado(solicitud,ficha,destino,1,pdf)<>'Pendiente' then raise exception 'Falló reintento idempotente'; end if;
 bloqueado:=false;
 begin perform public.solicitar_traslado(gen_random_uuid(),ficha,destino,1,pdf);
 exception when raise_exception then bloqueado:=true; end;
 if not bloqueado then raise exception 'Permitió dos pendientes'; end if;
 if not exists(select 1 from public.fichas_bovinas where id=ficha and granja_id=origen) then raise exception 'Se movió antes de aceptar'; end if;
 bloqueado:=false;
 begin perform public.resolver_traslado(solicitud,'Aceptado');
 exception when insufficient_privilege then bloqueado:=true; end;
 if not bloqueado then raise exception 'Origen aceptó por el destino'; end if;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 if jsonb_array_length(public.listar_traslados(destino))<>1 then raise exception 'Destino no ve solicitud'; end if;
 if exists(select 1 from public.atenciones_clinicas where id=historia) then raise exception 'Destino vio historial antes de aceptar'; end if;
 if public.documento_traslado(solicitud)<>pdf then raise exception 'GMA no conservada'; end if;
 if public.resolver_traslado(solicitud,'Aceptado')<>'Aceptado' then raise exception 'No aceptó'; end if;
 if public.resolver_traslado(solicitud,'Aceptado')<>'Aceptado' then raise exception 'Doble aceptación no idempotente'; end if;
 if not exists(select 1 from public.fichas_bovinas where id=ficha and granja_id=destino and fecha_baja is null) then raise exception 'No trasladó misma ficha'; end if;
 if not exists(select 1 from public.atenciones_clinicas where id=historia and ficha_id=ficha and registrado_por=a and detalle='Antecedente conservado') then raise exception 'Historial perdido'; end if;
 if jsonb_array_length(public.listar_traslados(destino,ficha))<>1 then raise exception 'Falta antecedente de traslado'; end if;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 if exists(select 1 from public.fichas_bovinas where id=ficha) or exists(select 1 from public.atenciones_clinicas where id=historia) then raise exception 'Origen conserva acceso al animal'; end if;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',trabajador,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 bloqueado:=false;
 begin perform public.documento_traslado(solicitud);
 exception when insufficient_privilege then bloqueado:=true; end;
 if not bloqueado then raise exception 'Un tercero puede leer la GMA'; end if;
 execute 'reset role';
 perform set_config('request.jwt.claims','{}',true);
 -- Otro animal: rechazo, cancelación y traslado entre granjas propias.
 ficha:=gen_random_uuid(); solicitud:=gen_random_uuid();
 insert into public.fichas_bovinas(id,granja_id,identificacion,etapa) values(ficha,origen,'OTRA-TEST','vaquilla');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 perform public.solicitar_traslado(solicitud,ficha,destino,1,pdf);
 perform public.resolver_traslado(solicitud,'Cancelado');
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 solicitud:=gen_random_uuid();
 perform public.solicitar_traslado(solicitud,ficha,destino,1,pdf);
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 perform public.resolver_traslado(solicitud,'Rechazado');
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 resultado:=public.solicitar_traslado(gen_random_uuid(),ficha,propia,1,pdf);
 if resultado<>'Aceptado' then raise exception 'Falló traslado propio'; end if;
 if not exists(select 1 from public.fichas_bovinas where id=ficha and granja_id=propia) then raise exception 'No recibió en propia'; end if;
 -- La edición común no puede saltarse la solicitud aunque posea ambas granjas.
 bloqueado:=false;
 begin update public.fichas_bovinas set granja_id=origen where id=ficha;
 exception when insufficient_privilege then bloqueado:=true; end;
 if not bloqueado then raise exception 'Se permitió cambiar granja con edición común'; end if;
 select version into version_actual from public.fichas_bovinas where id=ficha;
 bloqueado:=false;
 begin perform public.solicitar_traslado(gen_random_uuid(),ficha,origen,version_actual-1,pdf);
 exception when raise_exception then bloqueado:=true; end;
 if not bloqueado then raise exception 'Se aceptó una versión vieja'; end if;
 execute 'reset role';
end $$;
rollback;
