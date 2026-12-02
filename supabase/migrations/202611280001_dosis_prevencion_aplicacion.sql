begin;

create or replace function public.exigir_dosis_prevencion() returns trigger
language plpgsql set search_path = '' as $$
begin
  if lower(new.tipo::text) <> 'control' and
     (new.dosis is null or new.dosis <= 0 or new.dosis::text in ('NaN','Infinity')
      or nullif(btrim(new.unidad),'') is null) then
    raise exception 'La prevención requiere dosis positiva y unidad prescritas.' using errcode='23514';
  end if;
  return new;
end $$;
create or replace trigger exigir_dosis_prevencion before insert or update of tipo,dosis,unidad
on public.prevenciones for each row execute function public.exigir_dosis_prevencion();

create or replace function public.validar_dosis_aplicada() returns trigger
language plpgsql set search_path = '' as $$
declare indicada numeric; medida text;
begin
  if tg_op = 'UPDATE' and (new.tratamiento_id,new.prevencion_id,new.dosis,new.unidad)
      is not distinct from (old.tratamiento_id,old.prevencion_id,old.dosis,old.unidad) then
    return new;
  end if;
  if new.prevencion_id is not null then
    select dosis,unidad into indicada,medida from public.prevenciones where id=new.prevencion_id;
  else
    select dosis,unidad into indicada,medida from public.tratamientos where id=new.tratamiento_id;
  end if;
  if indicada is null or indicada <= 0 or nullif(btrim(medida),'') is null
     or new.dosis is distinct from indicada or lower(btrim(new.unidad)) is distinct from lower(btrim(medida)) then
    raise exception 'La aplicación requiere la dosis y unidad prescritas.' using errcode='23514';
  end if;
  return new;
end $$;
create or replace trigger validar_dosis_aplicada before insert or update of tratamiento_id,prevencion_id,dosis,unidad
on public.aplicaciones for each row execute function public.validar_dosis_aplicada();
commit;
