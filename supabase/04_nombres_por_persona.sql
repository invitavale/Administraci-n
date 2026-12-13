-- 04 · Nombres por persona
-- Una invitación puede tener menos nombres que lugares: el invitado escribe en la
-- invitación el nombre de las personas que faltan (nunca más que los lugares).
-- Cada persona se marca por separado (va / no va) y el conteo suma solo las que van.
-- Solo agrega; no borra datos.

alter table public.rsvp_miembros add column if not exists agregado boolean not null default false;
comment on column public.rsvp_miembros.agregado is 'true = nombre escrito por el invitado en la invitación';

-- Lista de personas con la marca "agregado"
create or replace function public.rsvp_miembros_json(p_inv uuid, p_detalle boolean default false)
returns json language sql stable security definer set search_path to 'public' as $$
  select coalesce(json_agg(case when p_detalle then json_build_object(
      'id', m.id, 'nombre', m.nombre, 'asiste', m.asiste, 'agregado', m.agregado,
      'vistas', (select count(*) from public.rsvp_vistas v where v.miembro_id = m.id),
      'ultima_vista', (select max(visto_at) from public.rsvp_vistas v where v.miembro_id = m.id))
    else json_build_object('id', m.id, 'nombre', m.nombre, 'asiste', m.asiste, 'agregado', m.agregado) end
    order by m.orden, m.nombre), '[]'::json)
  from public.rsvp_miembros m where m.invitado_id = p_inv;
$$;

-- Crear invitado (panel del cliente): los lugares ya no se reducen a la cantidad de nombres
create or replace function public.rsvp_cli_agregar(p_event text, p_pin text, p_nombre text, p_pases integer, p_telefono text, p_miembros text[])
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
          greatest(1, least(50, greatest(cardinality(v_m), coalesce(p_pases, 1)))))
  returning id, codigo into v_id, v_cod;
  insert into public.rsvp_miembros(invitado_id, nombre, orden)
  select v_id, t.nom, t.ord::int from unnest(v_m) with ordinality t(nom, ord);
  return json_build_object('id', v_id, 'codigo', v_cod);
end $$;

-- Editar invitado (panel del cliente): conserva los nombres que escribió el invitado
create or replace function public.rsvp_cli_editar(p_event text, p_pin text, p_id uuid, p_nombre text, p_pases integer, p_telefono text, p_miembros text[])
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_m text[]; v_agr int;
begin
  if not public.rsvp_acceso_ok(p_event, p_pin) then raise exception 'PIN incorrecto'; end if;
  if not exists (select 1 from public.rsvp_invitados where id = p_id and event = p_event) then raise exception 'Invitado no encontrado'; end if;
  if coalesce(btrim(p_nombre),'') = '' then raise exception 'Escribe el nombre del invitado'; end if;
  v_m := array(select left(btrim(t),120) from unnest(coalesce(p_miembros,'{}')) t where btrim(t) <> '');
  select count(*) into v_agr from public.rsvp_miembros where invitado_id = p_id and agregado and nombre <> all(v_m);
  update public.rsvp_invitados set nombre = left(btrim(p_nombre),120),
    telefono = nullif(left(regexp_replace(coalesce(p_telefono,''),'\D','','g'),20),''),
    pases = greatest(1, least(50, greatest(cardinality(v_m) + v_agr, coalesce(p_pases, 1))))
  where id = p_id;
  delete from public.rsvp_miembros where invitado_id = p_id and not agregado and nombre <> all(v_m);
  update public.rsvp_miembros set agregado = false where invitado_id = p_id and nombre = any(v_m);
  insert into public.rsvp_miembros(invitado_id, nombre, orden)
  select p_id, x.nom, x.ord::int from unnest(v_m) with ordinality x(nom, ord)
  where not exists (select 1 from public.rsvp_miembros m where m.invitado_id = p_id and m.nombre = x.nom);
  update public.rsvp_miembros m set orden = x.ord::int from unnest(v_m) with ordinality x(nom, ord)
  where m.invitado_id = p_id and m.nombre = x.nom;
end $$;

-- Crear invitados (panel de administrador): igual, los lugares no bajan a la cantidad de nombres
create or replace function public.rsvp_adm_agregar(p_admin text, p_event text, p_invitados jsonb)
returns integer language plpgsql security definer set search_path to 'public' as $$
declare x jsonb; v_id uuid; n int := 0; v_m text[];
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  for x in select * from jsonb_array_elements(p_invitados) loop
    if coalesce(btrim(x->>'nombre'),'') = '' then continue; end if;
    v_m := case when jsonb_typeof(x->'miembros') = 'array'
                then array(select btrim(t) from jsonb_array_elements_text(x->'miembros') t where btrim(t) <> '') else '{}' end;
    insert into public.rsvp_invitados(event, nombre, telefono, pases)
    values (p_event, left(btrim(x->>'nombre'),120), nullif(regexp_replace(coalesce(x->>'telefono',''),'\D','','g'),''),
            greatest(1, least(50, greatest(cardinality(v_m), coalesce((x->>'pases')::int, 1)))))
    returning id into v_id;
    insert into public.rsvp_miembros(invitado_id, nombre, orden)
    select v_id, left(t.nom,120), t.ord::int from unnest(v_m) with ordinality t(nom, ord);
    n := n + 1;
  end loop;
  return n;
end $$;

-- Nombres (panel de administrador): conserva los que escribió el invitado; los lugares solo suben
create or replace function public.rsvp_adm_miembros(p_admin text, p_invitado uuid, p_nombres text[])
returns integer language plpgsql security definer set search_path to 'public' as $$
declare n int;
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  delete from public.rsvp_miembros where invitado_id = p_invitado and not agregado
    and nombre <> all(coalesce(p_nombres, '{}'));
  update public.rsvp_miembros set agregado = false where invitado_id = p_invitado and nombre = any(coalesce(p_nombres, '{}'));
  insert into public.rsvp_miembros(invitado_id, nombre, orden)
  select p_invitado, left(btrim(x.nom), 120), x.ord::int from unnest(p_nombres) with ordinality x(nom, ord)
  where btrim(x.nom) <> '' and not exists (select 1 from public.rsvp_miembros m where m.invitado_id = p_invitado and m.nombre = btrim(x.nom));
  update public.rsvp_miembros m set orden = x.ord::int from unnest(p_nombres) with ordinality x(nom, ord)
    where m.invitado_id = p_invitado and m.nombre = btrim(x.nom);
  select count(*) into n from public.rsvp_miembros where invitado_id = p_invitado;
  if n > 0 then update public.rsvp_invitados set pases = greatest(pases, least(50, n)) where id = p_invitado; end if;
  return n;
end $$;

-- Confirmación por persona desde la invitación.
-- p_personas: [{"id": uuid|null, "nombre": "...", "asiste": true|false, "titular": true|false}]
--   id     → persona que ya existe en esta invitación
--   sin id → nombre nuevo escrito por el invitado (titular = el nombre de la invitación,
--            cuando todavía no tiene nombres)
create or replace function public.rsvp_responder_personas(p_event text, p_codigo text, p_personas jsonb, p_mensaje text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
declare v_inv public.rsvp_invitados; x jsonb; v_id uuid; v_nom text; v_ord int; v_keep uuid[] := '{}';
        v_total int; v_cant int; v_host boolean; v_asiste boolean;
begin
  select * into v_inv from public.rsvp_invitados where event = p_event and codigo = lower(btrim(p_codigo));
  if v_inv.id is null then raise exception 'Invitación no encontrada'; end if;
  if jsonb_typeof(p_personas) is distinct from 'array' then raise exception 'Datos inválidos'; end if;
  if jsonb_array_length(p_personas) > v_inv.pases then
    raise exception 'Esta invitación es para % %', v_inv.pases, case when v_inv.pases = 1 then 'persona' else 'personas' end;
  end if;
  select coalesce(max(orden), 0) into v_ord from public.rsvp_miembros where invitado_id = v_inv.id;
  v_host := exists (select 1 from public.rsvp_miembros where invitado_id = v_inv.id and not agregado);

  for x in select * from jsonb_array_elements(p_personas) loop
    v_nom := left(btrim(coalesce(x->>'nombre', '')), 120);
    v_asiste := coalesce((x->>'asiste')::boolean, false);
    v_id := nullif(x->>'id', '')::uuid;
    if v_id is not null then
      if not exists (select 1 from public.rsvp_miembros where id = v_id and invitado_id = v_inv.id) then
        raise exception 'Persona no encontrada en esta invitación';
      end if;
      update public.rsvp_miembros set asiste = v_asiste, respondido_at = now(),
        nombre = case when agregado and v_nom <> '' then v_nom else nombre end
      where id = v_id;
      v_keep := v_keep || v_id;
    elsif v_nom <> '' then
      if exists (select 1 from public.rsvp_miembros where invitado_id = v_inv.id and id = any(v_keep) and lower(nombre) = lower(v_nom)) then
        raise exception 'El nombre % está repetido', v_nom;
      end if;
      v_ord := v_ord + 1;
      insert into public.rsvp_miembros(invitado_id, nombre, orden, asiste, respondido_at, agregado)
      values (v_inv.id, v_nom, v_ord, v_asiste, now(),
              not (coalesce((x->>'titular')::boolean, false) and not v_host and v_nom = v_inv.nombre))
      returning id into v_id;
      v_keep := v_keep || v_id;
    elsif v_asiste then
      raise exception 'Escribe el nombre de cada persona que asistirá';
    end if;
  end loop;

  delete from public.rsvp_miembros where invitado_id = v_inv.id and agregado and id <> all(v_keep);
  update public.rsvp_miembros set asiste = false, respondido_at = now()
    where invitado_id = v_inv.id and not agregado and id <> all(v_keep);

  select count(*), count(*) filter (where asiste) into v_total, v_cant
    from public.rsvp_miembros where invitado_id = v_inv.id;
  if v_total > v_inv.pases then
    raise exception 'Esta invitación es para % personas', v_inv.pases;
  end if;

  insert into public.rsvp_respuestas(event, invitado_id, nombre, telefono, asiste, cantidad, mensaje)
  values (p_event, v_inv.id, v_inv.nombre, v_inv.telefono, v_cant > 0, v_cant, left(p_mensaje, 500))
  on conflict (invitado_id) do update set asiste = excluded.asiste, cantidad = excluded.cantidad,
    mensaje = coalesce(excluded.mensaje, public.rsvp_respuestas.mensaje), actualizado_at = now();
  return json_build_object('ok', true, 'cantidad', v_cant);
end $$;

grant execute on function public.rsvp_responder_personas(text, text, jsonb, text) to anon, authenticated;
