-- Invitavale · Permite que el cliente (con el PIN de su evento) o tú (con el PIN de administrador)
-- creen, editen y borren invitados, y vean el panel completo.
-- Solo agrega funciones nuevas; no cambia tablas ni funciones existentes.

-- Acceso: PIN del cliente para ese evento, o PIN de administrador
create or replace function public.rsvp_acceso_ok(p_event text, p_pin text)
returns boolean language plpgsql stable security definer set search_path to 'public' as $$
declare ok boolean; h text := public.rsvp_hash_pin(p_pin);
begin
  select exists (select 1 from public.rsvp_eventos where event = p_event and pin_hash = h)
      or exists (select 1 from public.rsvp_config where clave = 'admin_pin_hash' and valor = h)
    into ok;
  if not ok then perform pg_sleep(1); end if;
  return ok;
end $$;

-- Datos del panel (uso interno)
create or replace function public.rsvp_panel_data(p_event text)
returns json language sql stable security definer set search_path to 'public' as $$
  select json_build_object(
    'evento', (select json_build_object('event', event, 'titulo', titulo, 'fecha_evento', fecha_evento, 'lugar', lugar,
               'url_invitacion', url_invitacion, 'fecha_limite', fecha_limite,
               'recordatorios_activos', recordatorios_activos)
               from public.rsvp_eventos where event = p_event),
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

create or replace function public.rsvp_cli_panel(p_event text, p_pin text)
returns json language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  return public.rsvp_panel_data(p_event);
end $$;

create or replace function public.rsvp_cli_agregar(p_event text, p_pin text, p_nombre text, p_pases int, p_telefono text, p_miembros text[])
returns json language plpgsql security definer set search_path to 'public' as $$
declare v_id uuid; v_cod text; v_m text[];
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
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

create or replace function public.rsvp_cli_editar(p_event text, p_pin text, p_id uuid, p_nombre text, p_pases int, p_telefono text, p_miembros text[])
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_m text[];
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  if not exists (select 1 from public.rsvp_invitados where id = p_id and event = p_event) then raise exception 'Invitado no encontrado'; end if;
  if coalesce(btrim(p_nombre),'') = '' then raise exception 'Escribe el nombre del invitado'; end if;
  v_m := array(select left(btrim(t),120) from unnest(coalesce(p_miembros,'{}')) t where btrim(t) <> '');
  update public.rsvp_invitados set nombre = left(btrim(p_nombre),120),
    telefono = nullif(left(regexp_replace(coalesce(p_telefono,''),'\D','','g'),20),''),
    pases = greatest(1, least(50, coalesce(nullif(cardinality(v_m),0), p_pases, 1)))
  where id = p_id;
  delete from public.rsvp_miembros where invitado_id = p_id and nombre <> all(v_m);
  insert into public.rsvp_miembros(invitado_id, nombre, orden)
  select p_id, x.nom, x.ord::int from unnest(v_m) with ordinality x(nom, ord)
  where not exists (select 1 from public.rsvp_miembros m where m.invitado_id = p_id and m.nombre = x.nom);
  update public.rsvp_miembros m set orden = x.ord::int from unnest(v_m) with ordinality x(nom, ord)
  where m.invitado_id = p_id and m.nombre = x.nom;
end $$;

create or replace function public.rsvp_cli_eliminar(p_event text, p_pin text, p_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  if not exists (select 1 from public.rsvp_invitados where id = p_id and event = p_event) then return; end if;
  delete from public.rsvp_vistas where invitado_id = p_id;
  delete from public.rsvp_respuestas where invitado_id = p_id;
  delete from public.rsvp_recordatorios where invitado_id = p_id;
  delete from public.rsvp_miembros where invitado_id = p_id;
  delete from public.rsvp_invitados where id = p_id;
end $$;

revoke execute on function public.rsvp_panel_data(text) from public, anon, authenticated;
revoke execute on function public.rsvp_acceso_ok(text, text) from public, anon, authenticated;
