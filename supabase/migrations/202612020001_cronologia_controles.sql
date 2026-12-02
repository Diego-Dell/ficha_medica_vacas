-- Reglas mínimas de cronología compartidas por la app y la API de Render.
-- No modifica registros existentes, autores ni permisos.
begin;

create or replace function public.completar_control_con_resultado(
  p_prevencion uuid, p_version integer, p_fecha timestamptz, p_resultado text
) returns void language plpgsql security definer set search_path = '' as $$
declare ficha uuid; nacimiento date;
begin
  select p.ficha_id into ficha from public.prevenciones p where p.id=p_prevencion;
  if not found then raise exception 'El control no existe'; end if;
  perform public.validar_veterinario_indicacion(ficha);
  select f.nacimiento into nacimiento from public.fichas_bovinas f where f.id=ficha;
  if nacimiento is not null and (p_fecha at time zone 'America/La_Paz')::date < nacimiento then
    raise exception 'La fecha de realización no puede ser anterior al nacimiento del animal';
  end if;
  if coalesce(length(btrim(p_resultado)),0) not between 1 and 1000 then
    raise exception 'Ingresá un resultado de hasta 1000 caracteres';
  end if;
  perform public.completar_control_preventivo(p_prevencion,p_version,p_fecha);
  update public.prevenciones set resultado=btrim(p_resultado) where id=p_prevencion;
end $$;

create or replace function public.validar_nacimiento_con_antecedentes()
returns trigger language plpgsql security definer set search_path = '' as $$
declare primera_fecha date;
begin
  if new.nacimiento is null or new.nacimiento is not distinct from old.nacimiento then return new; end if;
  select min(fecha) into primera_fecha from (
    select (a.fecha at time zone 'America/La_Paz')::date as fecha
      from public.atenciones_clinicas a where a.ficha_id=old.id and not a.anulado
    union all select (e.fecha at time zone 'America/La_Paz')::date
      from public.eventos_reproductivos e where e.ficha_id=old.id and not e.anulado
    union all select t.inicio from public.tratamientos t where t.ficha_id=old.id and not t.anulado
    union all select (a.fecha_hora_real at time zone 'America/La_Paz')::date
      from public.aplicaciones a where a.ficha_id=old.id and not a.anulado
    union all select (o.fecha_hora at time zone 'America/La_Paz')::date
      from public.observaciones_cuidados o where o.ficha_id=old.id and not o.anulado
    union all select (p.fecha_realizacion at time zone 'America/La_Paz')::date
      from public.prevenciones p where p.ficha_id=old.id and p.fecha_realizacion is not null
    union all select new.fecha_baja
  ) fechas;
  if primera_fecha < new.nacimiento then
    raise exception 'El nacimiento no puede ser posterior a los registros existentes del animal';
  end if;
  return new;
end $$;

drop trigger if exists vetlink_nacimiento_antecedentes on public.fichas_bovinas;
create trigger vetlink_nacimiento_antecedentes before update of nacimiento on public.fichas_bovinas
for each row execute function public.validar_nacimiento_con_antecedentes();

insert into public.migraciones_vetlink(nombre) values ('202612020001_cronologia_controles.sql') on conflict do nothing;
commit;
