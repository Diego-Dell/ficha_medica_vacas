begin;
alter table public.prevenciones add column if not exists resultado text;
create or replace function public.completar_control_con_resultado(
  p_prevencion uuid, p_version integer, p_fecha timestamptz, p_resultado text
) returns void language plpgsql security definer set search_path='' as $$
begin
  if coalesce(length(btrim(p_resultado)),0) not between 1 and 1000 then
    raise exception 'Ingresá un resultado de hasta 1000 caracteres';
  end if;
  perform public.completar_control_preventivo(p_prevencion,p_version,p_fecha);
  update public.prevenciones set resultado=btrim(p_resultado) where id=p_prevencion;
end $$;
revoke all on function public.completar_control_con_resultado(uuid,integer,timestamptz,text) from public,anon;
grant execute on function public.completar_control_con_resultado(uuid,integer,timestamptz,text) to authenticated;
commit;
