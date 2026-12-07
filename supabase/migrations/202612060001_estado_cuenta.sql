-- Consulta previa del login: recuperar contraseña o reenviar confirmación.
-- No envía correos ni devuelve identificadores, nombres o credenciales.
begin;

create or replace function public.estado_cuenta(p_correo text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select case
      when u.banned_until > now() or c.activa = false then 'desactivada'
      when u.email_confirmed_at is null then 'sin_confirmar'
      when c.id is null then 'desactivada'
      else 'activa'
    end
    from auth.users u
    left join public.cuentas c on c.id = u.id
    where lower(u.email) = lower(btrim(p_correo))
      and u.deleted_at is null
      and not coalesce(u.is_anonymous, false)
      and length(btrim(p_correo)) between 3 and 254
    limit 1
  ), 'no_existe');
$$;

revoke all on function public.estado_cuenta(text) from public;
grant execute on function public.estado_cuenta(text) to anon, authenticated;

comment on function public.estado_cuenta(text) is
  'Estado para recuperación y confirmación: activa, sin_confirmar, desactivada o no_existe. Accesible antes de iniciar sesión; solo consulta.';

insert into public.migraciones_vetlink(nombre)
values ('202612060001_estado_cuenta.sql') on conflict do nothing;

notify pgrst, 'reload schema';
commit;
