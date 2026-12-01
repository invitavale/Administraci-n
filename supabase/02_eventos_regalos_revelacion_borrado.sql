-- Invitavale · Tipos de evento, mesa de regalos y votos en el panel, y borrado automático 30 días después.
-- Requiere 01_cliente_gestiona_invitados.sql aplicado antes.
-- No cambia ni borra ninguna función que usen las invitaciones actuales.

-- ============ 1. Columnas nuevas del evento ============
alter table public.rsvp_eventos
  add column if not exists tipo text not null default 'boda',
  add column if not exists estado text not null default 'borrador',
  add column if not exists regalos_ref text,
  add column if not exists regalos_sistema text not null default 'gift',
  add column if not exists fecha_invitacion timestamptz,
  add column if not exists fecha_invitacion_at timestamptz,
  add column if not exists borrado_pospuesto_hasta date,
  add column if not exists borrado_bloqueo text,
  add column if not exists borrado_at timestamptz,
  add column if not exists resumen jsonb;

do $$ begin
  alter table public.rsvp_eventos add constraint rsvp_eventos_tipo_chk check (tipo in ('boda','xv','revelacion','baby_shower','cumpleanos','otro'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.rsvp_eventos add constraint rsvp_eventos_estado_chk check (estado in ('borrador','lista','borrado'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.rsvp_eventos add constraint rsvp_eventos_regsis_chk check (regalos_sistema in ('gift','regalos'));
exception when duplicate_object then null; end $$;

-- eventos que ya existen: quedan en borrador (nunca se borran solos hasta que los marques como listos)
update public.rsvp_eventos set tipo = 'revelacion' where event like 'revelacion-%' and tipo = 'boda';

-- Nombre con el que se marca un regalo retirado por los novios / quinceañera.
-- En la invitación aparece como tomado (tachado), así nadie lo elige.
create or replace function public.rsvp_regalo_retirado() returns text language sql immutable as $$ select '— Retirado de la lista —'::text $$;

-- ============ 2. Fechas de borrado ============
-- Día en que se borra: fecha del evento + 30 días (hora de República Dominicana), o la fecha pospuesta si es mayor.
create or replace function public.rsvp_fecha_borrado(e public.rsvp_eventos)
returns date language sql stable as $$
  select case when e.fecha_evento is null then null else
    greatest(((e.fecha_evento at time zone 'America/Santo_Domingo')::date + 30), coalesce(e.borrado_pospuesto_hasta, '-infinity'::date)) end
$$;

-- Última actividad de invitados en el evento (vistas, respuestas, regalos, votos)
create or replace function public.rsvp_ultima_actividad(e public.rsvp_eventos)
returns timestamptz language sql stable security definer set search_path to 'public' as $$
  select max(t) from (
    select max(visto_at) t from public.rsvp_vistas where event = e.event
    union all select max(coalesce(actualizado_at, respondido_at)) from public.rsvp_respuestas where event = e.event
    union all select max(coalesce(updated_at, created_at)) from public.revelacion_votos where event = e.event
    union all select max(created_at) from public.gift_claims where e.regalos_sistema = 'gift' and event = e.regalos_ref and guest_name is distinct from public.rsvp_regalo_retirado()
    union all select max(created_at) from public.regalos_claims where e.regalos_sistema = 'regalos' and event = e.regalos_ref and guest_name is distinct from public.rsvp_regalo_retirado()
  ) x
$$;

-- ============ 3. Datos del panel (ahora con tipo, módulos y borrado) ============
create or replace function public.rsvp_panel_data(p_event text)
returns json language sql stable security definer set search_path to 'public' as $$
  select json_build_object(
    'evento', (select json_build_object('event', e.event, 'titulo', e.titulo, 'tipo', e.tipo, 'estado', e.estado,
               'fecha_evento', e.fecha_evento, 'lugar', e.lugar, 'url_invitacion', e.url_invitacion, 'fecha_limite', e.fecha_limite,
               'recordatorios_activos', e.recordatorios_activos,
               'fecha_borrado', case when e.estado = 'lista' then public.rsvp_fecha_borrado(e) end,
               'borrado_at', e.borrado_at, 'resumen', e.resumen,
               'modulos', json_build_object('regalos', e.regalos_ref is not null, 'revelacion', e.tipo = 'revelacion'))
               from public.rsvp_eventos e where e.event = p_event),
    'invitados', coalesce((select json_agg(json_build_object(
        'id', i.id, 'codigo', i.codigo, 'nombre', i.nombre, 'telefono', i.telefono, 'pases', i.pases,
        'creado', i.created_at,
        'vistas', (select count(*) from public.rsvp_vistas v where v.invitado_id = i.id),
        'ultima_vista', (select max(visto_at) from public.rsvp_vistas v where v.invitado_id = i.id),
        'asiste', r.asiste, 'cantidad', r.cantidad, 'mensaje', r.mensaje,
        'respondido_at', coalesce(r.actualizado_at, r.respondido_at),
        'miembros', public.rsvp_miembros_json(i.id, true)) order by i.created_at desc)
      from public.rsvp_invitados i left join public.rsvp_respuestas r on r.invitado_id = i.id
      where i.event = p_event), '[]'::json),
    'respuestas_sin_link', coalesce((select json_agg(json_build_object('nombre', nombre, 'asiste', asiste,
        'cantidad', cantidad, 'mensaje', mensaje, 'respondido_at', respondido_at) order by respondido_at desc)
      from public.rsvp_respuestas where event = p_event and invitado_id is null), '[]'::json));
$$;

-- No se puede agregar invitados a un evento ya borrado
create or replace function public.rsvp_evento_activo(p_event text)
returns void language plpgsql stable security definer set search_path to 'public' as $$
begin
  if exists (select 1 from public.rsvp_eventos where event = p_event and estado = 'borrado') then
    raise exception 'Este evento ya terminó y sus datos fueron borrados';
  end if;
end $$;

create or replace function public.rsvp_cli_agregar(p_event text, p_pin text, p_nombre text, p_pases int, p_telefono text, p_miembros text[])
returns json language plpgsql security definer set search_path to 'public' as $$
declare v_id uuid; v_cod text; v_m text[];
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  perform public.rsvp_evento_activo(p_event);
  if coalesce(btrim(p_nombre),'') = '' then raise exception 'Escribe el nombre del invitado'; end if;
  if (select count(*) from public.rsvp_invitados where event = p_event) >= 1000 then raise exception 'Límite de invitados alcanzado'; end if;
  v_m := array(select left(btrim(t),120) from unnest(coalesce(p_miembros,'{}')) t where btrim(t) <> '');
  insert into public.rsvp_invitados(event, nombre, telefono, pases)
  values (p_event, left(btrim(p_nombre),120), nullif(left(regexp_replace(coalesce(p_telefono,''),'\D','','g'),20),''),
          greatest(1, least(50, coalesce(nullif(cardinality(v_m),0), p_pases, 1))))
  returning id, codigo into v_id, v_cod;
  insert into public.rsvp_miembros(invitado_id, nombre, orden)
  select v_id, t.nom, t.ord::int from unnest(v_m) with ordinality t(nom, ord);
  return json_build_object('id', v_id, 'codigo', v_cod);
end $$;

-- ============ 4. Mesa de regalos en el panel ============
create or replace function public.rsvp_cli_regalos(p_event text, p_pin text)
returns json language plpgsql stable security definer set search_path to 'public' as $$
declare e public.rsvp_eventos;
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  select * into e from public.rsvp_eventos where event = p_event;
  if e.regalos_ref is null then return json_build_object('activa', false, 'items', '[]'::json); end if;
  if e.regalos_sistema = 'gift' then
    return json_build_object('activa', true, 'items', coalesce((select json_agg(json_build_object(
      'id', i.id, 'nombre', i.name, 'categoria', i.category,
      'tomado_por', case when c.guest_name = public.rsvp_regalo_retirado() then null else coalesce(c.guest_name, case when c.item_id is not null then 'Sin nombre' end) end,
      'retirado', c.guest_name = public.rsvp_regalo_retirado(),
      'tomado_at', c.created_at) order by i.position, i.name)
      from public.gift_items i left join public.gift_claims c on c.event = i.event and c.item_id = i.id
      where i.event = e.regalos_ref), '[]'::json));
  else
    return json_build_object('activa', true, 'items', coalesce((select json_agg(json_build_object(
      'id', i.item_id, 'nombre', initcap(replace(i.item_id, '-', ' ')), 'categoria', null,
      'tomado_por', case when c.guest_name = public.rsvp_regalo_retirado() then null else c.guest_name end,
      'retirado', c.guest_name = public.rsvp_regalo_retirado(),
      'tomado_at', c.created_at) order by i.item_id)
      from public.regalos_items i left join public.regalos_claims c on c.event = i.event and c.item_id = i.item_id
      where i.event = e.regalos_ref), '[]'::json));
  end if;
end $$;

-- p_accion: 'liberar' (quita quién lo tomó), 'retirar' (lo saca de la lista), 'restaurar' (lo vuelve a poner)
create or replace function public.rsvp_cli_regalo(p_event text, p_pin text, p_item text, p_accion text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare e public.rsvp_eventos; v_taken text;
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  select * into e from public.rsvp_eventos where event = p_event;
  if e.regalos_ref is null then raise exception 'Este evento no tiene mesa de regalos'; end if;
  if p_accion not in ('liberar','retirar','restaurar') then raise exception 'Acción no válida'; end if;
  if e.regalos_sistema = 'gift' then
    if not exists (select 1 from public.gift_items where event = e.regalos_ref and id = p_item) then raise exception 'Regalo no encontrado'; end if;
    select guest_name into v_taken from public.gift_claims where event = e.regalos_ref and item_id = p_item;
    if p_accion in ('liberar','restaurar') then
      delete from public.gift_claims where event = e.regalos_ref and item_id = p_item;
    else
      if found and v_taken is distinct from public.rsvp_regalo_retirado() then raise exception 'Ese regalo ya lo tomó alguien. Libéralo primero si quieres retirarlo.'; end if;
      insert into public.gift_claims(event, item_id, guest_name) values (e.regalos_ref, p_item, public.rsvp_regalo_retirado())
      on conflict (event, item_id) do nothing;
    end if;
  else
    if not exists (select 1 from public.regalos_items where event = e.regalos_ref and item_id = p_item) then raise exception 'Regalo no encontrado'; end if;
    select guest_name into v_taken from public.regalos_claims where event = e.regalos_ref and item_id = p_item;
    if p_accion in ('liberar','restaurar') then
      delete from public.regalos_claims where event = e.regalos_ref and item_id = p_item;
    else
      if found and v_taken is distinct from public.rsvp_regalo_retirado() then raise exception 'Ese regalo ya lo tomó alguien. Libéralo primero si quieres retirarlo.'; end if;
      insert into public.regalos_claims(event, item_id, guest_name) values (e.regalos_ref, p_item, public.rsvp_regalo_retirado())
      on conflict (event, item_id) do nothing;
    end if;
  end if;
end $$;

-- ============ 5. Votos de revelación en el panel ============
create or replace function public.rsvp_cli_revelacion(p_event text, p_pin text)
returns json language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  return json_build_object(
    'conteo', public.revelacion_conteo(p_event),
    'votos', coalesce((select json_agg(json_build_object('id', invitado, 'nombre', nombre, 'equipo', equipo, 'fecha', coalesce(updated_at, created_at)) order by coalesce(updated_at, created_at) desc)
              from public.revelacion_votos where event = p_event), '[]'::json));
end $$;

create or replace function public.rsvp_cli_voto_eliminar(p_event text, p_pin text, p_id text)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  delete from public.revelacion_votos where event = p_event and invitado = p_id;
end $$;

-- ============ 6. La invitación informa su fecha (solo informa, no cambia nada) ============
create or replace function public.rsvp_reportar_fecha(p_event text, p_fecha timestamptz)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if p_fecha is null or p_fecha < '2020-01-01' or p_fecha > now() + interval '5 years' then return; end if;
  update public.rsvp_eventos set fecha_invitacion = p_fecha, fecha_invitacion_at = now()
  where event = p_event and estado <> 'borrado' and fecha_invitacion is distinct from p_fecha;
end $$;

-- ============ 7. Funciones de tu panel de administrador ============
create or replace function public.rsvp_adm_eventos2(p_admin text)
returns json language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  return coalesce((select json_agg(json_build_object(
    'event', e.event, 'titulo', e.titulo, 'tipo', e.tipo, 'estado', e.estado,
    'fecha_evento', e.fecha_evento, 'lugar', e.lugar, 'url_invitacion', e.url_invitacion, 'fecha_limite', e.fecha_limite,
    'regalos_ref', e.regalos_ref, 'regalos_sistema', e.regalos_sistema,
    'fecha_invitacion', e.fecha_invitacion,
    'fecha_borrado', case when e.estado = 'lista' then public.rsvp_fecha_borrado(e) end,
    'borrado_pospuesto_hasta', e.borrado_pospuesto_hasta, 'borrado_bloqueo', e.borrado_bloqueo,
    'borrado_at', e.borrado_at, 'resumen', e.resumen,
    'ultima_actividad', public.rsvp_ultima_actividad(e),
    'invitados', (select count(*) from public.rsvp_invitados i where i.event = e.event),
    'confirmados', (select count(*) from public.rsvp_respuestas r where r.event = e.event and r.asiste)
  ) order by (e.estado = 'borrado'), e.fecha_evento nulls last) from public.rsvp_eventos e), '[]'::json);
end $$;

create or replace function public.rsvp_adm_mesas(p_admin text)
returns json language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  return coalesce((select json_agg(x order by x->>'ref') from (
    select json_build_object('ref', event, 'sistema', 'gift', 'items', count(*),
      'usado_por', (select string_agg(e.event, ', ') from public.rsvp_eventos e where e.regalos_ref = g.event and e.regalos_sistema = 'gift')) x
    from public.gift_items g group by event
    union all
    select json_build_object('ref', event, 'sistema', 'regalos', 'items', count(*),
      'usado_por', (select string_agg(e.event, ', ') from public.rsvp_eventos e where e.regalos_ref = r.event and e.regalos_sistema = 'regalos'))
    from public.regalos_items r group by event) t), '[]'::json);
end $$;

create or replace function public.rsvp_adm_guardar_evento2(p_admin text, p_event text, p_titulo text, p_tipo text, p_fecha timestamptz,
  p_lugar text, p_url text, p_pin_cliente text, p_fecha_limite date, p_regalos_ref text, p_regalos_sistema text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_ref text := nullif(btrim(coalesce(p_regalos_ref,'')),''); v_sis text := coalesce(nullif(p_regalos_sistema,''),'gift');
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  if p_event !~ '^[a-z0-9-]{3,60}$' then raise exception 'El identificador solo puede tener minúsculas, números y guiones'; end if;
  if coalesce(btrim(p_titulo),'') = '' or coalesce(btrim(p_url),'') = '' then raise exception 'Faltan el nombre o el enlace'; end if;
  if exists (select 1 from public.rsvp_eventos where event = p_event and estado = 'borrado') then raise exception 'Ese evento ya fue borrado; crea uno con otro identificador'; end if;
  if v_ref is not null then
    if v_sis = 'gift' and not exists (select 1 from public.gift_items where event = v_ref) then raise exception 'Esa mesa de regalos no existe'; end if;
    if v_sis = 'regalos' and not exists (select 1 from public.regalos_items where event = v_ref) then raise exception 'Esa mesa de regalos no existe'; end if;
    if exists (select 1 from public.rsvp_eventos where regalos_ref = v_ref and regalos_sistema = v_sis and event <> p_event and estado <> 'borrado') then
      raise exception 'Esa mesa de regalos ya está conectada a otro evento';
    end if;
  end if;
  if not exists (select 1 from public.rsvp_eventos where event = p_event) and length(btrim(coalesce(p_pin_cliente,''))) < 4 then
    raise exception 'El PIN del cliente debe tener al menos 4 caracteres';
  end if;
  insert into public.rsvp_eventos(event, titulo, tipo, fecha_evento, lugar, url_invitacion, pin_hash, fecha_limite, regalos_ref, regalos_sistema)
  values (p_event, btrim(p_titulo), coalesce(p_tipo,'boda'), p_fecha, nullif(btrim(coalesce(p_lugar,'')),''), btrim(p_url), public.rsvp_hash_pin(p_pin_cliente), p_fecha_limite, v_ref, v_sis)
  on conflict (event) do update set titulo = excluded.titulo, tipo = excluded.tipo, fecha_evento = excluded.fecha_evento,
    lugar = excluded.lugar, url_invitacion = excluded.url_invitacion, fecha_limite = excluded.fecha_limite,
    regalos_ref = excluded.regalos_ref, regalos_sistema = excluded.regalos_sistema,
    pin_hash = case when coalesce(btrim(p_pin_cliente),'') = '' then rsvp_eventos.pin_hash else excluded.pin_hash end,
    -- si mueves la fecha a futuro, se quita cualquier bloqueo viejo
    borrado_bloqueo = case when excluded.fecha_evento is distinct from rsvp_eventos.fecha_evento then null else rsvp_eventos.borrado_bloqueo end;
  -- un evento listo no puede quedarse sin fecha
  if exists (select 1 from public.rsvp_eventos where event = p_event and estado = 'lista' and fecha_evento is null) then
    raise exception 'Un evento listo necesita fecha. Pásalo a borrador primero si quieres quitarla.';
  end if;
end $$;

create or replace function public.rsvp_adm_estado(p_admin text, p_event text, p_estado text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare e public.rsvp_eventos;
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  select * into e from public.rsvp_eventos where event = p_event;
  if e.event is null then raise exception 'Evento no encontrado'; end if;
  if e.estado = 'borrado' then raise exception 'Este evento ya fue borrado'; end if;
  if p_estado = 'lista' then
    if e.fecha_evento is null then raise exception 'Ponle la fecha del evento antes de marcarlo como listo'; end if;
    if e.fecha_evento < now() then raise exception 'La fecha del evento ya pasó. Revísala antes de marcarlo como listo'; end if;
    update public.rsvp_eventos set estado = 'lista', borrado_bloqueo = null where event = p_event;
  elsif p_estado = 'borrador' then
    update public.rsvp_eventos set estado = 'borrador', borrado_bloqueo = null where event = p_event;
  else raise exception 'Estado no válido'; end if;
end $$;

create or replace function public.rsvp_adm_posponer(p_admin text, p_event text, p_dias int)
returns date language plpgsql security definer set search_path to 'public' as $$
declare d date;
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  d := (now() at time zone 'America/Santo_Domingo')::date + greatest(1, least(90, coalesce(p_dias, 30)));
  update public.rsvp_eventos set borrado_pospuesto_hasta = d, borrado_bloqueo = null where event = p_event and estado = 'lista';
  return d;
end $$;

-- ============ 8. Limpieza ============
-- p_simular = true: solo dice qué borraría, no toca nada.
create or replace function public.rsvp_limpiar_eventos(p_simular boolean default true)
returns json language plpgsql security definer set search_path to 'public' as $$
declare e public.rsvp_eventos; hoy date := (now() at time zone 'America/Santo_Domingo')::date;
  act timestamptz; res jsonb; borrados json[] := '{}'; bloqueados json[] := '{}';
begin
  for e in select * from public.rsvp_eventos where estado = 'lista' and fecha_evento is not null for update skip locked loop
    if public.rsvp_fecha_borrado(e) > hoy then continue; end if;
    act := public.rsvp_ultima_actividad(e);
    if act is not null and act > now() - interval '14 days' then
      bloqueados := bloqueados || json_build_object('event', e.event, 'ultima_actividad', act);
      if not p_simular then
        update public.rsvp_eventos set borrado_bloqueo = 'Hubo actividad de invitados el ' || to_char(act at time zone 'America/Santo_Domingo', 'DD/MM/YYYY') || '. Revisa la fecha del evento.'
        where event = e.event;
      end if;
      continue;
    end if;
    res := jsonb_build_object(
      'invitaciones', (select count(*) from public.rsvp_invitados where event = e.event),
      'personas_confirmadas', (select coalesce(sum(cantidad),0) from public.rsvp_respuestas where event = e.event and asiste),
      'vistas', (select count(*) from public.rsvp_vistas where event = e.event),
      'votos', (select count(*) from public.revelacion_votos where event = e.event),
      'regalos_tomados', case e.regalos_sistema
        when 'gift' then (select count(*) from public.gift_claims where event = e.regalos_ref and guest_name is distinct from public.rsvp_regalo_retirado())
        else (select count(*) from public.regalos_claims where event = e.regalos_ref and guest_name is distinct from public.rsvp_regalo_retirado()) end);
    borrados := borrados || json_build_object('event', e.event, 'resumen', res);
    if p_simular then continue; end if;

    delete from public.rsvp_recordatorios where invitado_id in (select id from public.rsvp_invitados where event = e.event);
    delete from public.rsvp_vistas where event = e.event;
    delete from public.rsvp_respuestas where event = e.event;
    delete from public.rsvp_miembros where invitado_id in (select id from public.rsvp_invitados where event = e.event);
    delete from public.rsvp_invitados where event = e.event;
    delete from public.revelacion_votos where event = e.event;
    if e.regalos_ref is not null and not exists (select 1 from public.rsvp_eventos o where o.regalos_ref = e.regalos_ref and o.regalos_sistema = e.regalos_sistema and o.event <> e.event and o.estado <> 'borrado') then
      if e.regalos_sistema = 'gift' then
        delete from public.gift_claims where event = e.regalos_ref;
        delete from public.gift_items where event = e.regalos_ref;
        delete from public.gift_event_admins where event = e.regalos_ref;
      else
        delete from public.regalos_claims where event = e.regalos_ref;
        delete from public.regalos_items where event = e.regalos_ref;
        delete from public.regalos_eventos where event = e.regalos_ref;
      end if;
    end if;
    update public.rsvp_eventos set estado = 'borrado', borrado_at = now(), resumen = res || jsonb_build_object('mesa', e.regalos_ref),
      regalos_ref = null, fecha_invitacion = null, borrado_bloqueo = null where event = e.event;
  end loop;
  return json_build_object('simulacion', p_simular, 'fecha', hoy, 'borrados', to_json(borrados), 'bloqueados_por_actividad', to_json(bloqueados));
end $$;

-- solo la tarea diaria (y tú desde el SQL Editor) puede ejecutar la limpieza
revoke execute on function public.rsvp_limpiar_eventos(boolean) from public, anon, authenticated;
revoke execute on function public.rsvp_ultima_actividad(public.rsvp_eventos) from public, anon, authenticated;
revoke execute on function public.rsvp_panel_data(text) from public, anon, authenticated;

-- ============ 9. Tarea diaria: 3:00 a. m. en República Dominicana (7:00 UTC) ============
select cron.unschedule('invitavale-limpieza') where exists (select 1 from cron.job where jobname = 'invitavale-limpieza');
select cron.schedule('invitavale-limpieza', '0 7 * * *', $$select public.rsvp_limpiar_eventos(false)$$);
