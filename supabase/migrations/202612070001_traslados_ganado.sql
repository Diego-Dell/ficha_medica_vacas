begin;

-- La ficha no se duplica: sus antecedentes siguen unidos al mismo ficha_id.
create table public.traslados_ganado (
  id uuid primary key,
  ficha_id uuid not null references public.fichas_bovinas(id),
  origen_id uuid not null references public.granjas(id),
  destino_id uuid not null references public.granjas(id),
  solicitado_por uuid not null references public.cuentas(id),
  resuelto_por uuid references public.cuentas(id),
  creado_en timestamptz not null default now(),
  resuelto_en timestamptz,
  estado text not null default 'Pendiente' check (estado in ('Pendiente','Aceptado','Rechazado','Cancelado')),
  version_ficha integer not null,
  gma bytea not null check (octet_length(gma) between 5 and 10485760 and substring(gma from 1 for 5)=decode('255044462d','hex')),
  check (origen_id<>destino_id)
);
create unique index traslado_unico_pendiente on public.traslados_ganado(ficha_id) where estado='Pendiente';
alter table public.traslados_ganado enable row level security;
revoke all on public.traslados_ganado from anon,authenticated;

create function public.dueno_traslado(p_granja uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.vinculaciones v join public.cuentas c on c.id=v.cuenta_id
 join public.granjas g on g.id=v.granja_id where v.granja_id=p_granja and v.cuenta_id=auth.uid()
 and v.rol='dueno' and v.activa and c.activa and g.confirmada);
$$;

create function public.destinos_traslado(p_origen uuid,p_busqueda text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.dueno_traslado(p_origen) then raise exception 'Solo el dueño puede solicitar traslados' using errcode='42501'; end if;
 if length(btrim(p_busqueda))<2 then return '[]'::jsonb; end if;
 return (select coalesce(jsonb_agg(to_jsonb(s)),'[]') from (
 select g.id,g.nombre,g.runsa,string_agg(distinct coalesce(c.nombre,'Dueño'),', ') as dueno,
 public.dueno_traslado(g.id) as propia
 from public.granjas g join public.vinculaciones v on v.granja_id=g.id and v.activa and v.rol='dueno'
 join public.cuentas c on c.id=v.cuenta_id and c.activa
 where g.confirmada and g.id<>p_origen and position(lower(btrim(p_busqueda)) in lower(g.nombre))>0
 group by g.id order by g.nombre,g.id limit 30) s);
end $$;

create function public.listar_traslados(p_granja uuid,p_ficha uuid default null) returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(s) order by s.creado_en desc),'[]') from (
 select t.id,t.ficha_id,t.origen_id,t.destino_id,t.estado,t.creado_en,t.resuelto_en,
 f.nombre as animal,f.identificacion,o.nombre as origen,d.nombre as destino,
 c.nombre as solicitante,r.nombre as receptor,
 public.dueno_traslado(t.origen_id) as puede_cancelar,
 public.dueno_traslado(t.destino_id) as puede_recibir
 from public.traslados_ganado t join public.fichas_bovinas f on f.id=t.ficha_id
 join public.granjas o on o.id=t.origen_id join public.granjas d on d.id=t.destino_id
 join public.cuentas c on c.id=t.solicitado_por left join public.cuentas r on r.id=t.resuelto_por
 where ((p_ficha is null and t.estado='Pendiente' and (t.origen_id=p_granja or t.destino_id=p_granja)
   and public.dueno_traslado(p_granja))
 or (p_ficha=t.ficha_id and f.granja_id=p_granja and public.rol_en_ficha(f.id) is not null))
 ) s;
$$;

create function public.resolver_traslado(p_id uuid,p_accion text) returns text
language plpgsql security definer set search_path='' as $$
declare t public.traslados_ganado; f public.fichas_bovinas;
begin
 select * into t from public.traslados_ganado where id=p_id for update;
 if not found then raise exception 'El traslado no existe'; end if;
 if p_accion='Cancelado' then
   if not public.dueno_traslado(t.origen_id) then raise exception 'Solo el dueño de origen puede cancelar' using errcode='42501'; end if;
 elsif p_accion in ('Aceptado','Rechazado') then
   if not public.dueno_traslado(t.destino_id) then raise exception 'Solo el dueño del destino puede responder' using errcode='42501'; end if;
 else raise exception 'La acción no es válida'; end if;
 if t.estado=p_accion then return t.estado; end if;
 if t.estado<>'Pendiente' then raise exception 'El traslado ya fue resuelto'; end if;
 if p_accion='Aceptado' then
   select * into f from public.fichas_bovinas where id=t.ficha_id for update;
   if f.fecha_baja is not null or f.granja_id<>t.origen_id then raise exception 'El animal ya no está activo en la granja de origen'; end if;
   if not exists(select 1 from public.vinculaciones v join public.cuentas c on c.id=v.cuenta_id
     join public.granjas g on g.id=v.granja_id where v.granja_id=t.origen_id and v.cuenta_id=t.solicitado_por
     and v.rol='dueno' and v.activa and c.activa and g.confirmada) then
     raise exception 'El solicitante ya no es dueño activo de la granja de origen'; end if;
   -- Serializa recepciones hacia el mismo destino; el índice de fichas protege además los registros nuevos.
   perform 1 from public.granjas where id=t.destino_id for update;
   if exists(select 1 from public.fichas_bovinas where granja_id=t.destino_id
      and lower(btrim(identificacion))=lower(btrim(f.identificacion))) then
     raise exception 'Ya existe un animal con esa identificación en la granja de destino'; end if;
   update public.traslados_ganado set estado=p_accion,resuelto_por=auth.uid(),resuelto_en=now(),version_ficha=f.version where id=p_id;
   update public.fichas_bovinas set granja_id=t.destino_id,version=version+1 where id=f.id;
 else
   update public.traslados_ganado set estado=p_accion,resuelto_por=auth.uid(),resuelto_en=now() where id=p_id;
 end if;
 return p_accion;
end $$;

create function public.solicitar_traslado(p_id uuid,p_ficha uuid,p_destino uuid,p_version integer,p_gma bytea) returns text
language plpgsql security definer set search_path='' as $$
declare f public.fichas_bovinas; t public.traslados_ganado;
begin
 -- Reintentar después de una respuesta perdida no duplica la solicitud ni el animal.
 if auth.uid() is null then raise exception 'Iniciá sesión para solicitar el traslado' using errcode='42501'; end if;
 select * into t from public.traslados_ganado where id=p_id;
 if found then
   if t.solicitado_por<>auth.uid() or t.ficha_id<>p_ficha or t.destino_id<>p_destino or t.gma<>p_gma then
     raise exception 'La solicitud no corresponde a estos datos' using errcode='42501'; end if;
   return t.estado;
 end if;
 select * into f from public.fichas_bovinas where id=p_ficha for update;
 if not found or not public.dueno_traslado(f.granja_id) then raise exception 'Solo el dueño puede trasladar este animal' using errcode='42501'; end if;
 if f.fecha_baja is not null then raise exception 'No se puede trasladar una ficha dada de baja'; end if;
 if f.version<>p_version then raise exception 'La ficha cambió. Volvé a abrirla antes de trasladar'; end if;
 if f.granja_id=p_destino then raise exception 'Elegí otra granja de destino'; end if;
 if not exists(select 1 from public.granjas g join public.vinculaciones v on v.granja_id=g.id
 join public.cuentas c on c.id=v.cuenta_id where g.id=p_destino and g.confirmada and v.rol='dueno' and v.activa and c.activa)
 then raise exception 'El destino debe ser una granja confirmada con dueño activo'; end if;
 if p_gma is null or octet_length(p_gma) not between 5 and 10485760 or substring(p_gma from 1 for 5)<>decode('255044462d','hex')
 then raise exception 'Adjuntá una GMA en PDF de hasta 10 MB'; end if;
 if exists(select 1 from public.traslados_ganado where ficha_id=p_ficha and estado='Pendiente') then raise exception 'Este animal ya tiene un traslado pendiente'; end if;
 if exists(select 1 from public.fichas_bovinas where granja_id=p_destino and lower(btrim(identificacion))=lower(btrim(f.identificacion)))
 then raise exception 'Ya existe un animal con esa identificación en la granja de destino'; end if;
 insert into public.traslados_ganado(id,ficha_id,origen_id,destino_id,solicitado_por,version_ficha,gma)
 values(p_id,p_ficha,f.granja_id,p_destino,auth.uid(),p_version,p_gma);
 if public.dueno_traslado(p_destino) then return public.resolver_traslado(p_id,'Aceptado'); end if;
 return 'Pendiente';
end $$;

create function public.documento_traslado(p_id uuid) returns bytea
language plpgsql stable security definer set search_path='' as $$
declare t public.traslados_ganado;
begin
 select * into t from public.traslados_ganado where id=p_id;
 if not found or not (public.dueno_traslado(t.origen_id) or public.dueno_traslado(t.destino_id)
 or coalesce(public.rol_en_ficha(t.ficha_id)='dueno',false)) then raise exception 'No tenés acceso a esta GMA' using errcode='42501'; end if;
 return t.gma;
end $$;

-- Conserva las reglas de edición anteriores. Solo permite cambiar granja cuando
-- la operación autorizada dejó un traslado aceptado de esa misma versión.
do $patch$
declare definicion text;
begin
 select pg_get_functiondef('public.validar_edicion_etapa_ficha()'::regprocedure) into definicion;
 if position('new.id is distinct from old.id or new.granja_id is distinct from old.granja_id' in definicion)=0 then
   raise exception 'La protección de fichas cambió: revisar antes de aplicar';
 end if;
 definicion:=replace(definicion,
 '  if new.id is distinct from old.id or new.granja_id is distinct from old.granja_id then',
 $insercion$  if new.id=old.id and new.granja_id<>old.granja_id and old.fecha_baja is null
    and (to_jsonb(new)-array['granja_id','version'])=(to_jsonb(old)-array['granja_id','version'])
    and exists(select 1 from public.traslados_ganado t where t.ficha_id=old.id
      and t.origen_id=old.granja_id and t.destino_id=new.granja_id and t.estado='Aceptado'
      and t.version_ficha=old.version and t.resuelto_por=auth.uid()
      and public.dueno_traslado(t.destino_id)) then return new; end if;
  if new.id is distinct from old.id or new.granja_id is distinct from old.granja_id then$insercion$);
 execute definicion;
end $patch$;

revoke all on function public.dueno_traslado(uuid),public.destinos_traslado(uuid,text),
 public.listar_traslados(uuid,uuid),public.resolver_traslado(uuid,text),
 public.solicitar_traslado(uuid,uuid,uuid,integer,bytea),public.documento_traslado(uuid) from public,anon;
grant execute on function public.dueno_traslado(uuid),public.destinos_traslado(uuid,text),
 public.listar_traslados(uuid,uuid),public.resolver_traslado(uuid,text),
 public.solicitar_traslado(uuid,uuid,uuid,integer,bytea),public.documento_traslado(uuid) to authenticated;
insert into public.migraciones_vetlink(nombre) values('202612070001_traslados_ganado.sql') on conflict do nothing;
notify pgrst,'reload schema';
commit;
