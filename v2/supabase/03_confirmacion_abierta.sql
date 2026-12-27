-- Panel v2 · confirmación abierta: un solo enlace para todos y cada quien escribe su nombre.
-- Usa las mismas tablas: cada respuesta es una fila de iv2_invitados y sus personas.
-- abierta = máximo de personas por respuesta (contando a quien confirma). Nulo = personalizada, como siempre.

alter table public.iv2_eventos add column abierta int check (abierta between 1 and 10);

create function public.iv2_limite_abierta(p_repo text) returns date language sql stable set search_path to 'public' as $$
  select max(fecha_limite) from public.iv2_rondas where repo = p_repo $$;

/* ---------- administrador ---------- */
create or replace function public.iv2_adm_eventos(p_admin text) returns json language plpgsql security definer set search_path to 'public' as $$
begin
  perform public.iv2_admin(p_admin);
  return coalesce((select json_agg(json_build_object('repo', e.repo, 'tipo', e.tipo, 'titulo', e.titulo, 'fecha_evento', e.fecha_evento,
    'lugar', e.lugar, 'cupos', e.cupos, 'plantilla', e.plantilla, 'alergias', e.alergias,
    'abierta', e.abierta, 'limite', public.iv2_limite_abierta(e.repo),
    'invitaciones', (select count(*) from public.iv2_invitados i where i.repo = e.repo),
    'confirmados', (select count(*) from public.iv2_invitados i join public.iv2_personas p on p.invitado_id = i.id where i.repo = e.repo and i.respondido_at is not null and p.asiste))
    order by e.created_at desc) from public.iv2_eventos e), '[]'::json);
end $$;

-- p_abierta: nulo = no cambiar; 0 = personalizada; 1 a 10 = abierta con ese máximo por respuesta
drop function public.iv2_adm_guardar(text, boolean, text, text, text, timestamptz, text, text, boolean, boolean);
create function public.iv2_adm_guardar(p_admin text, p_nuevo boolean, p_repo text, p_tipo text, p_titulo text, p_fecha timestamptz, p_lugar text, p_pin text, p_plantilla boolean, p_alergias boolean default false,
  p_abierta int default null, p_limite date default null)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_repo(p_repo); pin text := btrim(coalesce(p_pin,'')); antes int; ahora int;
begin
  perform public.iv2_admin(p_admin);
  if coalesce(btrim(p_titulo),'') = '' then raise exception 'Escribe los nombres del evento'; end if;
  if p_fecha is null then raise exception 'Pon la fecha y la hora del evento'; end if;
  if p_nuevo and v is not null then raise exception 'Esa invitación ya tiene un evento en el panel'; end if;
  if not p_nuevo and v is null then raise exception 'Evento no encontrado'; end if;
  if (p_nuevo or pin <> '') and length(pin) < 6 then raise exception 'El PIN del cliente debe tener al menos 6 caracteres'; end if;
  if p_abierta is not null and p_abierta not between 0 and 10 then raise exception 'El máximo por confirmación va de 1 a 10'; end if;
  if p_nuevo then
    insert into public.iv2_eventos(repo, tipo, titulo, fecha_evento, lugar, pin_hash, plantilla, alergias)
    values (btrim(p_repo), p_tipo, btrim(p_titulo), p_fecha, nullif(btrim(coalesce(p_lugar,'')),''), public.rsvp_hash_pin(pin), coalesce(p_plantilla,false), coalesce(p_alergias,false))
    returning repo into v;
  else
    update public.iv2_eventos set tipo = p_tipo, titulo = btrim(p_titulo), fecha_evento = p_fecha, lugar = nullif(btrim(coalesce(p_lugar,'')),''),
      plantilla = coalesce(p_plantilla,false), alergias = coalesce(p_alergias,false),
      pin_hash = case when pin = '' then pin_hash else public.rsvp_hash_pin(pin) end where repo = v;
  end if;
  select abierta into antes from public.iv2_eventos where repo = v for update;
  ahora := case when p_abierta is null then antes else nullif(p_abierta, 0) end;
  if (antes is null) <> (ahora is null) and exists (select 1 from public.iv2_invitados where repo = v) then
    raise exception 'Este evento ya tiene invitados guardados. Bórralos de la lista antes de cambiar la forma de confirmar';
  end if;
  update public.iv2_eventos set abierta = ahora where repo = v;
  if ahora is not null and p_limite is not null and p_limite is distinct from public.iv2_limite_abierta(v) then
    perform public.iv2_revisar_fecha(v, p_limite);
    update public.iv2_rondas set fecha_limite = p_limite where id = (select id from public.iv2_rondas where repo = v order by numero desc limit 1);
    if not found then insert into public.iv2_rondas(repo, numero, fecha_limite) values (v, 1, p_limite); end if;
  end if;
end $$;

/* ---------- panel ---------- */
create or replace function public.iv2_panel(p_repo text, p_pin text) returns json language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin); o int;
begin
  o := public.iv2_ocupados(v);
  return json_build_object(
    'evento', (select json_build_object('repo', repo, 'tipo', tipo, 'titulo', titulo, 'fecha_evento', fecha_evento, 'lugar', lugar,
        'cupos', cupos, 'ocupados', o, 'libres', cupos - o, 'plantilla', plantilla, 'alergias', alergias, 'abierta', abierta, 'hoy', public.iv2_hoy()) from public.iv2_eventos where repo = v),
    'rondas', coalesce((select json_agg(json_build_object('id', id, 'numero', numero, 'fecha_limite', fecha_limite,
        'vencida', public.iv2_hoy() > fecha_limite) order by numero) from public.iv2_rondas where repo = v), '[]'::json),
    'invitados', coalesce((select json_agg(json_build_object('id', i.id, 'codigo', i.codigo, 'tipo', i.tipo, 'titulo', i.titulo,
        'nombre', public.iv2_nombre(i), 'lugares', i.lugares, 'telefono', i.telefono, 'ronda_id', i.ronda_id,
        'limite', public.iv2_limite(i), 'extra', i.fecha_extra, 'vencida', public.iv2_vencida(i), 'creado', i.created_at,
        'respondido_at', i.respondido_at, 'marcado', i.marcado, 'mensaje', i.mensaje,
        'vistas', (select count(*) from public.iv2_vistas w where w.invitado_id = i.id),
        'ultima_vista', (select max(visto_at) from public.iv2_vistas w where w.invitado_id = i.id),
        'personas', coalesce((select json_agg(json_build_object('id', p.id, 'nombre', p.nombre, 'origen', p.origen, 'asiste', p.asiste, 'alergia', p.alergia) order by p.origen, p.orden)
            from public.iv2_personas p where p.invitado_id = i.id), '[]'::json)) order by i.created_at desc)
      from public.iv2_invitados i where i.repo = v), '[]'::json));
end $$;

-- igual que antes, pero la abierta no necesita total de cupos y solo lleva una fecha
create or replace function public.iv2_ronda(p_repo text, p_pin text, p_id uuid, p_fecha date) returns uuid language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin, true); r uuid; e public.iv2_eventos;
begin
  perform public.iv2_revisar_fecha(v, p_fecha);
  select * into e from public.iv2_eventos where repo = v;
  if p_id is null then
    if e.abierta is null and e.cupos is null then raise exception 'Primero escribe el total de cupos'; end if;
    if e.abierta is not null and exists (select 1 from public.iv2_rondas where repo = v) then raise exception 'Este evento ya tiene su fecha límite. Cámbiala en vez de crear otra'; end if;
    insert into public.iv2_rondas(repo, numero, fecha_limite)
    values (v, (select coalesce(max(numero),0) + 1 from public.iv2_rondas where repo = v), p_fecha) returning id into r;
  else
    update public.iv2_rondas set fecha_limite = p_fecha where id = p_id and repo = v returning id into r;
    if r is null then raise exception 'Ronda no encontrada'; end if;
    perform public.iv2_revisar_cupos(v);
  end if;
  return r;
end $$;

/* ---------- invitación ---------- */
create or replace function public.iv2_abrir(p_repo text, p_codigo text) returns json language sql stable security definer set search_path to 'public' as $$
  select json_build_object(
    'evento', (select json_build_object('titulo', titulo, 'tipo', tipo, 'plantilla', plantilla, 'alergias', alergias, 'abierta', abierta,
        'limite', case when abierta is not null then public.iv2_limite_abierta(repo) end,
        'vencida', abierta is not null and (public.iv2_hoy() > public.iv2_limite_abierta(repo) or now() > fecha_evento)) from public.iv2_eventos where repo = public.iv2_repo(p_repo)),
    'invitado', (select json_build_object('tipo', i.tipo, 'nombre', public.iv2_nombre(i), 'lugares', i.lugares, 'version', i.version,
        'limite', public.iv2_limite(i), 'vencida', public.iv2_vencida(i), 'respondio', i.respondido_at is not null, 'mensaje', i.mensaje,
        'personas', coalesce((select json_agg(json_build_object('id', p.id, 'nombre', p.nombre, 'origen', p.origen, 'asiste', p.asiste, 'alergia', p.alergia) order by p.origen, p.orden)
          from public.iv2_personas p where p.invitado_id = i.id), '[]'::json))
      from public.iv2_invitados i where i.repo = public.iv2_repo(p_repo) and i.codigo = lower(btrim(p_codigo)))) $$;

-- El código lo crea el teléfono del invitado (20 letras y números al azar) y se queda guardado en él:
-- si se cae el internet y vuelve a enviar no se duplica, y solo desde ahí puede cambiar su respuesta.
create function public.iv2_confirmar_abierta(p_repo text, p_codigo text, p_asiste boolean, p_nombre text, p_acomp text[] default '{}', p_mensaje text default null, p_alergia text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_repo(p_repo); e public.iv2_eventos; i public.iv2_invitados; r uuid; cod text := lower(btrim(coalesce(p_codigo,'')));
  nom text := left(regexp_replace(btrim(coalesce(p_nombre,'')), '\s+', ' ', 'g'), 120); ac text[]; n int;
begin
  select * into e from public.iv2_eventos where repo = v for update;
  if e.repo is null or e.abierta is null then raise exception 'Esta invitación se confirma con el enlace personal que te enviaron los anfitriones'; end if;
  if e.plantilla then raise exception 'Esta es una invitación de muestra y no guarda respuestas'; end if;
  select id into r from public.iv2_rondas where repo = v order by numero desc limit 1;
  if r is null then raise exception 'La confirmación todavía no está disponible'; end if;
  if public.iv2_hoy() > public.iv2_limite_abierta(v) or now() > e.fecha_evento then raise exception 'El tiempo para confirmar ya pasó'; end if;
  if cod !~ '^[0-9a-f]{20}$' then raise exception 'No pudimos guardar tu respuesta. Vuelve a abrir la invitación'; end if;
  if p_asiste is null then raise exception 'Dinos si asistirás o no'; end if;
  if length(nom) < 2 then raise exception 'Escribe tu nombre y apellido'; end if;

  ac := case when p_asiste then array(select left(regexp_replace(btrim(x), '\s+', ' ', 'g'),120) from unnest(coalesce(p_acomp,'{}')) with ordinality q(x,o) where btrim(coalesce(x,'')) <> '' order by o) else '{}' end;
  n := 1 + cardinality(ac);
  if n > e.abierta then raise exception 'Puedes confirmar para % % como máximo', e.abierta, case when e.abierta = 1 then 'persona' else 'personas' end; end if;
  if (select count(distinct public.iv2_norm(x)) from unnest(array_append(ac, nom)) x) < n then raise exception 'Escribiste el mismo nombre dos veces'; end if;

  select * into i from public.iv2_invitados where repo = v and codigo = cod;
  if exists (select 1 from public.iv2_invitados o join public.iv2_personas p on p.invitado_id = o.id and p.origen = 'anfitrion'
      where o.repo = v and o.id is distinct from i.id and public.iv2_norm(p.nombre) = public.iv2_norm(nom)) then
    raise exception 'Ya hay una respuesta a nombre de %. Si eres tú, cámbiala desde el teléfono donde confirmaste o escríbeles a los anfitriones. Si eres otra persona, agrega tu segundo apellido', nom;
  end if;
  if i.id is null then
    -- freno para que nadie llene la lista con un programa
    if (select count(*) from public.iv2_invitados where repo = v) >= 1500
      or (select count(*) from public.iv2_invitados where repo = v and created_at > now() - interval '1 minute') >= 40 then
      raise exception 'Hay muchas respuestas en este momento. Intenta de nuevo en un minuto';
    end if;
    insert into public.iv2_invitados(repo, ronda_id, codigo, tipo, lugares) values (v, r, cod, 'persona', n) returning * into i;
  end if;
  delete from public.iv2_personas where invitado_id = i.id;
  insert into public.iv2_personas(invitado_id, nombre, orden, origen, asiste, alergia)
    values (i.id, nom, 1, 'anfitrion', p_asiste, case when e.alergias and p_asiste then nullif(left(btrim(coalesce(p_alergia,'')),200),'') end);
  insert into public.iv2_personas(invitado_id, nombre, orden, origen, asiste) select i.id, x, 100 + o::int, 'invitado', true from unnest(ac) with ordinality q(x,o);
  update public.iv2_invitados set lugares = n, respondido_at = now(), marcado = false, mensaje = nullif(left(btrim(coalesce(p_mensaje,'')),500),'') where id = i.id;
  return public.iv2_abrir(v, cod);
end $$;

/* ---------- permisos de lo nuevo ---------- */
revoke all on function public.iv2_limite_abierta(text) from public, anon, authenticated;
revoke all on function public.iv2_adm_guardar(text, boolean, text, text, text, timestamptz, text, text, boolean, boolean, int, date) from public;
revoke all on function public.iv2_confirmar_abierta(text, text, boolean, text, text[], text, text) from public;
grant execute on function public.iv2_adm_guardar(text, boolean, text, text, text, timestamptz, text, text, boolean, boolean, int, date) to anon, authenticated;
grant execute on function public.iv2_confirmar_abierta(text, text, boolean, text, text[], text, text) to anon, authenticated;
