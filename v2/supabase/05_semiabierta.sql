-- Panel v2 · confirmación semiabierta: varios enlaces para compartir, uno por cantidad de personas (1, 2, 3, 4...).
-- Es una abierta (cada quien escribe su nombre) con un máximo distinto en cada enlace: INVITACION/?pase=CODIGO
-- enlaces[n] = código del enlace para n personas. Nulo = abierta normal o personalizada, como siempre.
alter table public.iv2_eventos add column enlaces text[];

-- Las funciones se cambian sobre su versión actual; si algún texto no aparece, se cancela todo.
create function pg_temp.cambia(fn text, pares text[]) returns void language plpgsql as $f$
declare o oid; d text; g text; k int; begin
  select p.oid into strict o from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = fn;
  d := pg_get_functiondef(o); g := o::regprocedure::text;
  for k in 1..array_length(pares,1) by 2 loop
    if position(pares[k] in d) = 0 then raise exception 'No encontré en %: %', fn, pares[k]; end if;
    d := replace(d, pares[k], pares[k+1]);
  end loop;
  execute 'drop function ' || g; execute d;
  select p.oid into strict o from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = fn;
  execute format('revoke all on function %s from public', o::regprocedure);
  execute format('grant execute on function %s to anon, authenticated, service_role', o::regprocedure);
end $f$;

select pg_temp.cambia('iv2_abrir', array[
  'p_codigo text)', 'p_codigo text, p_enlace text DEFAULT NULL::text)',
  '''abierta'', abierta,', '''abierta'', coalesce(array_position(enlaces, lower(btrim(p_enlace))), abierta), ''semi'', enlaces is not null, ''enlace_ok'', enlaces is null or array_position(enlaces, lower(btrim(p_enlace))) is not null,']);

select pg_temp.cambia('iv2_confirmar_abierta', array[
  'p_alergia text DEFAULT NULL::text)', 'p_alergia text DEFAULT NULL::text, p_enlace text DEFAULT NULL::text)',
  '  if e.plantilla then', '  if e.enlaces is not null then
    e.abierta := array_position(e.enlaces, lower(btrim(p_enlace)));
    if e.abierta is null then raise exception ''Abre la invitación desde el enlace que te enviaron los anfitriones para confirmar''; end if;
  end if;
  if e.plantilla then',
  'public.iv2_abrir(v, cod)', 'public.iv2_abrir(v, cod, p_enlace)']);

-- p_semi: nulo = no cambiar; true = un enlace por cantidad, de 1 al máximo; false = un solo enlace
select pg_temp.cambia('iv2_adm_guardar', array[
  'p_limite date DEFAULT NULL::date)', 'p_limite date DEFAULT NULL::date, p_semi boolean DEFAULT NULL::boolean)',
  '  update public.iv2_eventos set abierta = ahora where repo = v;', '  update public.iv2_eventos set abierta = ahora, enlaces = case when ahora is null or not coalesce(p_semi, enlaces is not null) then null
    else (select array_agg(coalesce(enlaces[k], k || ''-'' || substr(md5(gen_random_uuid()::text), 1, 6)) order by k) from generate_series(1, ahora) k) end where repo = v;']);

select pg_temp.cambia('iv2_adm_eventos', array['''abierta'', e.abierta,', '''abierta'', e.abierta, ''semi'', e.enlaces is not null,']);
select pg_temp.cambia('iv2_panel', array['''abierta'', abierta,', '''abierta'', abierta, ''enlaces'', enlaces,']);
