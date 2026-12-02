-- RF-07: la API conserva el UUID del dispositivo incluso cuando una función
-- existente crea la fila. No modifica registros ni funciones anteriores.
begin;
create or replace function public.identidad_creacion_api()
returns trigger language plpgsql set search_path = '' as $$
declare identificador text := current_setting('vetlink.id_creacion', true);
begin
  if nullif(identificador, '') is not null and
     current_setting('vetlink.tabla_creacion', true) = tg_table_name then
    new.id := identificador::uuid;
  end if;
  return new;
end $$;
drop trigger if exists identidad_creacion_api on public.tratamientos;
create trigger identidad_creacion_api before insert on public.tratamientos
for each row execute function public.identidad_creacion_api();
drop trigger if exists identidad_creacion_api on public.prevenciones;
create trigger identidad_creacion_api before insert on public.prevenciones
for each row execute function public.identidad_creacion_api();
insert into public.migraciones_vetlink(nombre) values ('202612010001_identidad_registros.sql') on conflict do nothing;
commit;
