-- 04 · Nombres de acompañantes
-- Cuando el cliente pone un solo nombre con 2 o más lugares, el invitado escribe
-- en la invitación los nombres de quienes lo acompañan. Se guardan aquí y se ven
-- en el panel y en el Excel. Solo agrega: no borra ni cambia datos existentes.

alter table public.rsvp_respuestas add column if not exists acompanantes text[];

-- rsvp_responder gana p_acompanantes (opcional). Las invitaciones viejas que no lo
-- envían siguen funcionando igual y no borran nombres ya guardados.
drop function if exists public.rsvp_responder(text, text, text, boolean, integer, text, text);

create or replace function public.rsvp_responder(
  p_event text, p_codigo text, p_nombre text, p_asiste boolean,
  p_cantidad integer default 1, p_telefono text default null, p_mensaje text default null,
  p_acompanantes text[] default null)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare v_inv public.rsvp_invitados; v_cant int; v_acomp text[];
begin
  if not exists (select 1 from public.rsvp_eventos where event = p_event) then
    raise exception 'Evento no encontrado';
  end if;
  if p_codigo is not null and btrim(p_codigo) <> '' then
    select * into v_inv from public.rsvp_invitados where event = p_event and codigo = lower(btrim(p_codigo));
  end if;

  v_cant := case when p_asiste then greatest(1, coalesce(p_cantidad,1)) else 0 end;

  if v_inv.id is not null then
    v_cant := least(v_cant, v_inv.pases);
    if p_asiste and p_acompanantes is not null then
      -- nombres limpios, sin vacíos, nunca más que los lugares extra asignados
      select array_agg(n) into v_acomp from (
        select left(btrim(x), 120) n from unnest(p_acompanantes) with ordinality t(x, o)
        where coalesce(btrim(x), '') <> '' order by o limit greatest(v_inv.pases - 1, 0)) s;
      v_acomp := coalesce(v_acomp, '{}');
    end if;
    insert into public.rsvp_respuestas(event, invitado_id, nombre, telefono, asiste, cantidad, mensaje, acompanantes)
    values (p_event, v_inv.id, v_inv.nombre, coalesce(v_inv.telefono, p_telefono), p_asiste, v_cant, left(p_mensaje, 500), v_acomp)
    on conflict (invitado_id) do update set asiste = excluded.asiste, cantidad = excluded.cantidad,
      mensaje = excluded.mensaje, actualizado_at = now(),
      acompanantes = case when not excluded.asiste then null
                          when p_acompanantes is null then public.rsvp_respuestas.acompanantes
                          else excluded.acompanantes end;
  else
    if coalesce(btrim(p_nombre),'') = '' then raise exception 'Falta el nombre'; end if;
    insert into public.rsvp_respuestas(event, nombre, telefono, asiste, cantidad, mensaje)
    values (p_event, left(btrim(p_nombre),120), left(p_telefono,30), p_asiste, least(v_cant, 10), left(p_mensaje,500));
  end if;
  return json_build_object('ok', true, 'cantidad', v_cant);
end $function$;

grant execute on function public.rsvp_responder(text, text, text, boolean, integer, text, text, text[]) to anon, authenticated;

-- La invitación recibe los acompañantes guardados (para "Cambiar mi respuesta")
create or replace function public.rsvp_get_invitado(p_event text, p_codigo text)
returns json language sql stable security definer set search_path to 'public' as $function$
  select json_build_object(
    'nombre', i.nombre, 'pases', i.pases,
    'miembros', public.rsvp_miembros_json(i.id, false),
    'respuesta', (select json_build_object('asiste', r.asiste, 'cantidad', r.cantidad, 'mensaje', r.mensaje,
                                           'acompanantes', r.acompanantes)
                  from public.rsvp_respuestas r where r.invitado_id = i.id),
    'fecha_limite', e.fecha_limite)
  from public.rsvp_invitados i join public.rsvp_eventos e on e.event = i.event
  where i.event = p_event and i.codigo = lower(btrim(p_codigo));
$function$;

-- El panel del cliente recibe los acompañantes de cada invitado
create or replace function public.rsvp_panel_data(p_event text)
returns json language sql stable security definer set search_path to 'public' as $function$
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
        'acompanantes', r.acompanantes,
        'respondido_at', coalesce(r.actualizado_at, r.respondido_at),
        'miembros', public.rsvp_miembros_json(i.id, true)) order by i.created_at desc)
      from public.rsvp_invitados i left join public.rsvp_respuestas r on r.invitado_id = i.id
      where i.event = p_event), '[]'::json),
    'respuestas_sin_link', coalesce((select json_agg(json_build_object('nombre', nombre, 'asiste', asiste,
        'cantidad', cantidad, 'mensaje', mensaje, 'respondido_at', respondido_at) order by respondido_at desc)
      from public.rsvp_respuestas where event = p_event and invitado_id is null), '[]'::json));
$function$;

notify pgrst, 'reload schema';
