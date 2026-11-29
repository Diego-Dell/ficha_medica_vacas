begin;
alter table public.prevenciones drop constraint prevenciones_dosis_valida,
  add constraint prevenciones_dosis_valida check ((dosis is null and unidad is null) or (dosis > 0 and unidad in ('ml','L','mg','g','UI','mg/kg','ml/kg','comprimido','bolo','pomo')));
commit;
