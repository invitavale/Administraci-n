-- Invitavale · Elegir qué incluye cada evento: invitados y confirmación, mesa de regalos, votos.
-- El panel del cliente muestra solo lo que esté marcado. Requiere 01 y 02 aplicados.

alter table public.rsvp_eventos
  add column if not exists modulo_invitados boolean not null default true,
  add column if not exists modulo_votos boolean not null default false;

-- los eventos de revelación que ya existen conservan sus votos
update public.rsvp_eventos set modulo_votos = true where tipo = 'revelacion' and modulo_votos = false;

-- Datos del panel: ahora los módulos salen de lo que marcaste
create or replace function public.rsvp_panel_data(p_event text)
returns json language sql stable security definer set search_path to 'public' as $$
  select json_build_object(
    'evento', (select json_build_object('event', e.event, 'titulo', e.titulo, 'tipo', e.tipo, 'estado', e.estado,
               'fecha_evento', e.fecha_evento, 'lugar', e.lugar, 'url_invitacion', e.url_invitacion, 'fecha_limite', e.fecha_limite,
               'recordatorios_activos', e.recordatorios_activos,
               'fecha_borrado', case when e.estado = 'lista' then public.rsvp_fecha_borrado(e) end,
               'borrado_at', e.borrado_at, 'resumen', e.resumen,
               'modulos', json_build_object('invitados', e.modulo_invitados, 'regalos', e.regalos_ref is not null, 'revelacion', e.modulo_votos))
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
revoke execute on function public.rsvp_panel_data(text) from public, anon, authenticated;

-- El cliente solo puede crear invitados si el evento incluye "Invitados y confirmación"
create or replace function public.rsvp_evento_activo(p_event text)
returns void language plpgsql stable security definer set search_path to 'public' as $$
begin
  if exists (select 1 from public.rsvp_eventos where event = p_event and estado = 'borrado') then
    raise exception 'Este evento ya terminó y sus datos fueron borrados';
  end if;
  if exists (select 1 from public.rsvp_eventos where event = p_event and not modulo_invitados) then
    raise exception 'Este evento no incluye la lista de invitados';
  end if;
end $$;

-- Lista de eventos para tu panel, con lo que incluye cada uno
create or replace function public.rsvp_adm_eventos2(p_admin text)
returns json language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  return coalesce((select json_agg(json_build_object(
    'event', e.event, 'titulo', e.titulo, 'tipo', e.tipo, 'estado', e.estado,
    'fecha_evento', e.fecha_evento, 'lugar', e.lugar, 'url_invitacion', e.url_invitacion, 'fecha_limite', e.fecha_limite,
    'regalos_ref', e.regalos_ref, 'regalos_sistema', e.regalos_sistema,
    'modulo_invitados', e.modulo_invitados, 'modulo_votos', e.modulo_votos,
    'fecha_invitacion', e.fecha_invitacion,
    'fecha_borrado', case when e.estado = 'lista' then public.rsvp_fecha_borrado(e) end,
    'borrado_pospuesto_hasta', e.borrado_pospuesto_hasta, 'borrado_bloqueo', e.borrado_bloqueo,
    'borrado_at', e.borrado_at, 'resumen', e.resumen,
    'ultima_actividad', public.rsvp_ultima_actividad(e),
    'invitados', (select count(*) from public.rsvp_invitados i where i.event = e.event),
    'confirmados', (select count(*) from public.rsvp_respuestas r where r.event = e.event and r.asiste)
  ) order by (e.estado = 'borrado'), e.fecha_evento nulls last) from public.rsvp_eventos e), '[]'::json);
end $$;

-- Guardar evento con lo que incluye
create or replace function public.rsvp_adm_guardar_evento3(p_admin text, p_event text, p_titulo text, p_tipo text, p_fecha timestamptz,
  p_lugar text, p_url text, p_pin_cliente text, p_fecha_limite date, p_regalos_ref text, p_regalos_sistema text,
  p_mod_invitados boolean, p_mod_votos boolean)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if not coalesce(p_mod_invitados, false) and nullif(btrim(coalesce(p_regalos_ref,'')),'') is null and not coalesce(p_mod_votos, false) then
    raise exception 'Marca al menos una opción: invitados, mesa de regalos o votos';
  end if;
  perform public.rsvp_adm_guardar_evento2(p_admin, p_event, p_titulo, p_tipo, p_fecha, p_lugar, p_url, p_pin_cliente, p_fecha_limite, p_regalos_ref, p_regalos_sistema);
  update public.rsvp_eventos set modulo_invitados = coalesce(p_mod_invitados, true), modulo_votos = coalesce(p_mod_votos, false) where event = p_event;
end $$;
