-- 05 · Formulario "lista" (por ahora solo boda-f-lix-scarlett)
-- Reglas del modo lista:
--   · El nombre principal cuenta como persona, salvo que empiece con "Familia" (es solo título).
--   · Los nombres de abajo son personas. Los lugares los pone el cliente y nunca son menos que las personas.
--   · Los lugares sin nombre quedan para que el invitado escriba a sus acompañantes.
--   · El invitado marca quién va; al volver ve lo guardado y puede cambiarlo.
-- Los eventos sin formulario = 'lista' siguen exactamente igual que antes.

alter table public.rsvp_eventos    add column if not exists formulario text;
alter table public.rsvp_respuestas add column if not exists titular_asiste boolean;

update public.rsvp_eventos set formulario = 'lista' where event = 'boda-f-lix-scarlett';

create or replace function public.rsvp_titular_cuenta(p_nombre text)
returns boolean language sql immutable as $$
  select coalesce(btrim(p_nombre), '') !~* '^familia(\s|$)'
$$;

create or replace function public.rsvp_cli_agregar(p_event text, p_pin text, p_nombre text, p_pases integer, p_telefono text, p_miembros text[])
returns json language plpgsql security definer set search_path to 'public' as $function$
declare v_id uuid; v_cod text; v_m text[]; v_lista boolean; v_pases int;
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  perform public.rsvp_evento_activo(p_event);
  if coalesce(btrim(p_nombre),'') = '' then raise exception 'Escribe el nombre del invitado'; end if;
  if (select count(*) from public.rsvp_invitados where event = p_event) >= 1000 then raise exception 'Límite de invitados alcanzado'; end if;
  v_m := array(select left(btrim(t),120) from unnest(coalesce(p_miembros,'{}')) t where btrim(t) <> '');
  select coalesce(formulario = 'lista', false) into v_lista from public.rsvp_eventos where event = p_event;
  if v_lista then
    v_pases := greatest(1, least(50, greatest(coalesce(p_pases, 1),
               cardinality(v_m) + case when public.rsvp_titular_cuenta(p_nombre) then 1 else 0 end)));
  else
    v_pases := greatest(1, least(50, coalesce(nullif(cardinality(v_m),0), p_pases, 1)));
  end if;
  insert into public.rsvp_invitados(event, nombre, telefono, pases)
  values (p_event, left(btrim(p_nombre),120), nullif(left(regexp_replace(coalesce(p_telefono,''),'\D','','g'),20),''), v_pases)
  returning id, codigo into v_id, v_cod;
  insert into public.rsvp_miembros(invitado_id, nombre, orden)
  select v_id, t.nom, t.ord::int from unnest(v_m) with ordinality t(nom, ord);
  return json_build_object('id', v_id, 'codigo', v_cod);
end $function$;

create or replace function public.rsvp_cli_editar(p_event text, p_pin text, p_id uuid, p_nombre text, p_pases integer, p_telefono text, p_miembros text[])
returns void language plpgsql security definer set search_path to 'public' as $function$
declare v_m text[]; v_lista boolean; v_pases int;
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  if not exists (select 1 from public.rsvp_invitados where id = p_id and event = p_event) then raise exception 'Invitado no encontrado'; end if;
  if coalesce(btrim(p_nombre),'') = '' then raise exception 'Escribe el nombre del invitado'; end if;
  v_m := array(select left(btrim(t),120) from unnest(coalesce(p_miembros,'{}')) t where btrim(t) <> '');
  select coalesce(formulario = 'lista', false) into v_lista from public.rsvp_eventos where event = p_event;
  if v_lista then
    v_pases := greatest(1, least(50, greatest(coalesce(p_pases, 1),
               cardinality(v_m) + case when public.rsvp_titular_cuenta(p_nombre) then 1 else 0 end)));
  else
    v_pases := greatest(1, least(50, coalesce(nullif(cardinality(v_m),0), p_pases, 1)));
  end if;
  update public.rsvp_invitados set nombre = left(btrim(p_nombre),120),
    telefono = nullif(left(regexp_replace(coalesce(p_telefono,''),'\D','','g'),20),''),
    pases = v_pases
  where id = p_id;
  delete from public.rsvp_miembros where invitado_id = p_id and nombre <> all(v_m);
  insert into public.rsvp_miembros(invitado_id, nombre, orden)
  select p_id, x.nom, x.ord::int from unnest(v_m) with ordinality x(nom, ord)
  where not exists (select 1 from public.rsvp_miembros m where m.invitado_id = p_id and m.nombre = x.nom);
  update public.rsvp_miembros m set orden = x.ord::int from unnest(v_m) with ordinality x(nom, ord)
  where m.invitado_id = p_id and m.nombre = x.nom;
end $function$;

-- Confirmación del modo lista: titular (si cuenta), personas con nombre y acompañantes escritos
create or replace function public.rsvp_responder_lista(p_event text, p_codigo text, p_titular boolean,
  p_asisten uuid[] default null, p_acompanantes text[] default null, p_mensaje text default null)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare v_inv public.rsvp_invitados; v_tc boolean; v_tit boolean; v_nm int; v_mie int; v_libres int; v_acomp text[]; v_cant int;
begin
  if not exists (select 1 from public.rsvp_eventos where event = p_event and formulario = 'lista') then
    raise exception 'Evento no encontrado';
  end if;
  select * into v_inv from public.rsvp_invitados where event = p_event and codigo = lower(btrim(p_codigo));
  if v_inv.id is null then raise exception 'Invitación no encontrada'; end if;

  v_tc  := public.rsvp_titular_cuenta(v_inv.nombre);
  v_tit := v_tc and coalesce(p_titular, false);

  update public.rsvp_miembros set asiste = (id = any(coalesce(p_asisten, '{}'))), respondido_at = now()
    where invitado_id = v_inv.id;
  select count(*), count(*) filter (where asiste) into v_nm, v_mie from public.rsvp_miembros where invitado_id = v_inv.id;

  v_libres := greatest(v_inv.pases - v_nm - case when v_tc then 1 else 0 end, 0);
  select coalesce(array_agg(n), '{}') into v_acomp from (
    select left(btrim(x), 120) n from unnest(coalesce(p_acompanantes, '{}')) with ordinality t(x, o)
    where coalesce(btrim(x), '') <> '' order by o limit v_libres) s;

  v_cant := least(v_inv.pases, (case when v_tit then 1 else 0 end) + v_mie + cardinality(v_acomp));

  insert into public.rsvp_respuestas(event, invitado_id, nombre, telefono, asiste, cantidad, mensaje, acompanantes, titular_asiste)
  values (p_event, v_inv.id, v_inv.nombre, v_inv.telefono, v_cant > 0, v_cant, left(p_mensaje, 500), v_acomp, case when v_tc then v_tit end)
  on conflict (invitado_id) do update set asiste = excluded.asiste, cantidad = excluded.cantidad,
    mensaje = excluded.mensaje, acompanantes = excluded.acompanantes, titular_asiste = excluded.titular_asiste,
    actualizado_at = now();
  return json_build_object('ok', true, 'cantidad', v_cant);
end $function$;

grant execute on function public.rsvp_responder_lista(text, text, boolean, uuid[], text[], text) to anon, authenticated;

create or replace function public.rsvp_get_invitado(p_event text, p_codigo text)
returns json language sql stable security definer set search_path to 'public' as $function$
  select json_build_object(
    'nombre', i.nombre, 'pases', i.pases,
    'miembros', public.rsvp_miembros_json(i.id, false),
    'respuesta', (select json_build_object('asiste', r.asiste, 'cantidad', r.cantidad, 'mensaje', r.mensaje,
                                           'acompanantes', r.acompanantes, 'titular_asiste', r.titular_asiste)
                  from public.rsvp_respuestas r where r.invitado_id = i.id),
    'fecha_limite', e.fecha_limite)
  from public.rsvp_invitados i join public.rsvp_eventos e on e.event = i.event
  where i.event = p_event and i.codigo = lower(btrim(p_codigo));
$function$;

create or replace function public.rsvp_panel_data(p_event text)
returns json language sql stable security definer set search_path to 'public' as $function$
  select json_build_object(
    'evento', (select json_build_object('event', e.event, 'titulo', e.titulo, 'tipo', e.tipo, 'estado', e.estado,
               'fecha_evento', e.fecha_evento, 'lugar', e.lugar, 'url_invitacion', e.url_invitacion, 'fecha_limite', e.fecha_limite,
               'recordatorios_activos', e.recordatorios_activos,
               'fecha_borrado', case when e.estado = 'lista' then public.rsvp_fecha_borrado(e) end,
               'borrado_at', e.borrado_at, 'resumen', e.resumen, 'formulario', e.formulario,
               'modulos', json_build_object('invitados', e.modulo_invitados, 'regalos', e.regalos_ref is not null, 'revelacion', e.modulo_votos))
               from public.rsvp_eventos e where e.event = p_event),
    'invitados', coalesce((select json_agg(json_build_object(
        'id', i.id, 'codigo', i.codigo, 'nombre', i.nombre, 'telefono', i.telefono, 'pases', i.pases,
        'creado', i.created_at,
        'vistas', (select count(*) from public.rsvp_vistas v where v.invitado_id = i.id),
        'ultima_vista', (select max(visto_at) from public.rsvp_vistas v where v.invitado_id = i.id),
        'asiste', r.asiste, 'cantidad', r.cantidad, 'mensaje', r.mensaje,
        'acompanantes', r.acompanantes, 'titular_asiste', r.titular_asiste,
        'respondido_at', coalesce(r.actualizado_at, r.respondido_at),
        'miembros', public.rsvp_miembros_json(i.id, true)) order by i.created_at desc)
      from public.rsvp_invitados i left join public.rsvp_respuestas r on r.invitado_id = i.id
      where i.event = p_event), '[]'::json),
    'respuestas_sin_link', coalesce((select json_agg(json_build_object('nombre', nombre, 'asiste', asiste,
        'cantidad', cantidad, 'mensaje', mensaje, 'respondido_at', respondido_at) order by respondido_at desc)
      from public.rsvp_respuestas where event = p_event and invitado_id is null), '[]'::json));
$function$;

notify pgrst, 'reload schema';
