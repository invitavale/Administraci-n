-- Panel v2 · arreglos: sesiones con límite de intentos, alergias, marcar desde el panel, respuestas que se pisaban

alter table public.iv2_eventos add column alergias boolean not null default false;
alter table public.iv2_personas add column alergia text check (length(alergia) <= 200);
alter table public.iv2_invitados add column version int not null default 0, add column marcado boolean not null default false;

/* cada cambio en una invitación sube su versión; el teléfono tiene que estar completo */
create function public.iv2_inv_antes() returns trigger language plpgsql set search_path to 'public' as $$
begin
  if new.telefono is not null and (tg_op = 'INSERT' or new.telefono is distinct from old.telefono) and length(new.telefono) not between 10 and 15 then
    raise exception 'El WhatsApp está incompleto. Escribe los 10 números, o con el código del país si es de otro país';
  end if;
  if tg_op = 'UPDATE' then new.version := old.version + 1; end if;
  return new;
end $$;
create trigger iv2_inv_antes before insert or update on public.iv2_invitados for each row execute function public.iv2_inv_antes();

/* ---------- entrar: el PIN solo se prueba aquí, con límite; lo demás usa una sesión ---------- */
create table public.iv2_sesiones (token_hash text primary key, repo text references public.iv2_eventos(repo) on delete cascade on update cascade, pin_hash text not null, expira timestamptz not null);
create table public.iv2_intentos (id bigint generated always as identity primary key, lugar text not null, ip text not null, at timestamptz not null default now());
create index iv2_intentos_at on public.iv2_intentos (at);
create index iv2_sesiones_repo on public.iv2_sesiones (repo);
alter table public.iv2_sesiones enable row level security;
alter table public.iv2_intentos enable row level security;
revoke all on public.iv2_sesiones, public.iv2_intentos from anon, authenticated;

-- p_repo nulo = administrador. No lanza error al fallar, para que el intento quede guardado
create function public.iv2_login(p_repo text, p_pin text) returns json language plpgsql security definer set search_path to 'public' as $$
declare v text; donde text; h text := public.rsvp_hash_pin(p_pin); bueno boolean; t text; enc json; dir text;
begin
  enc := nullif(current_setting('request.headers', true), '')::json;
  dir := coalesce(enc->>'cf-connecting-ip', split_part(enc->>'x-forwarded-for', ',', 1), 'desconocida');
  if p_repo is not null then
    v := public.iv2_repo(p_repo);
    if v is null then return json_build_object('ok', false, 'error', 'Este evento no existe. Revisa el enlace que te enviaron'); end if;
  end if;
  donde := coalesce(v, '*admin*');
  perform pg_advisory_xact_lock(hashtext('iv2_login'));
  delete from public.iv2_intentos where at < now() - interval '1 day';
  if (select count(*) from public.iv2_intentos where ip = dir and at > now() - interval '15 minutes') >= 8
     or (select count(*) from public.iv2_intentos where lugar = donde and at > now() - interval '1 hour') >= 60 then
    return json_build_object('ok', false, 'error', 'Demasiados intentos. Espera 15 minutos y prueba otra vez');
  end if;
  if v is null then bueno := exists (select 1 from public.rsvp_config where clave = 'admin_pin_hash' and valor = h);
  else bueno := exists (select 1 from public.iv2_eventos where repo = v and pin_hash = h); end if;
  if not bueno then
    insert into public.iv2_intentos(lugar, ip) values (donde, dir);
    return json_build_object('ok', false, 'error', 'PIN incorrecto');
  end if;
  delete from public.iv2_sesiones where expira < now();
  t := encode(extensions.gen_random_bytes(24), 'hex');
  insert into public.iv2_sesiones values (encode(sha256(convert_to(t,'UTF8')),'hex'), v, h, now() + interval '90 days');
  return json_build_object('ok', true, 'sesion', t);
end $$;

-- la sesión deja de servir si vence o si cambia el PIN con el que se creó
create function public.iv2_admin(p_sesion text) returns void language plpgsql stable set search_path to 'public' as $$
begin
  if not exists (select 1 from public.iv2_sesiones s join public.rsvp_config c on c.clave = 'admin_pin_hash' and c.valor = s.pin_hash
    where s.token_hash = encode(sha256(convert_to(coalesce(p_sesion,''),'UTF8')),'hex') and s.repo is null and s.expira > now()) then
    raise exception 'Tu sesión terminó. Escribe el PIN otra vez';
  end if;
end $$;

create or replace function public.iv2_entrar(p_repo text, p_pin text, p_escribir boolean default false) returns text
language plpgsql set search_path to 'public' as $$
declare v text := public.iv2_repo(p_repo);
begin
  if v is null or not exists (select 1 from public.iv2_sesiones s join public.iv2_eventos e on e.repo = s.repo and e.pin_hash = s.pin_hash
    where s.token_hash = encode(sha256(convert_to(coalesce(p_pin,''),'UTF8')),'hex') and s.repo = v and s.expira > now()) then
    perform public.iv2_admin(p_pin);
    if v is null then raise exception 'Este evento no existe'; end if;
  end if;
  if p_escribir then perform 1 from public.iv2_eventos where repo = v for update; end if;
  return v;
end $$;

/* ---------- administrador ---------- */
create or replace function public.iv2_adm_eventos(p_admin text) returns json language plpgsql security definer set search_path to 'public' as $$
begin
  perform public.iv2_admin(p_admin);
  return coalesce((select json_agg(json_build_object('repo', e.repo, 'tipo', e.tipo, 'titulo', e.titulo, 'fecha_evento', e.fecha_evento,
    'lugar', e.lugar, 'cupos', e.cupos, 'plantilla', e.plantilla, 'alergias', e.alergias,
    'invitaciones', (select count(*) from public.iv2_invitados i where i.repo = e.repo),
    'confirmados', (select count(*) from public.iv2_invitados i join public.iv2_personas p on p.invitado_id = i.id where i.repo = e.repo and i.respondido_at is not null and p.asiste))
    order by e.created_at desc) from public.iv2_eventos e), '[]'::json);
end $$;

drop function public.iv2_adm_guardar(text, boolean, text, text, text, timestamptz, text, text, boolean);
create function public.iv2_adm_guardar(p_admin text, p_nuevo boolean, p_repo text, p_tipo text, p_titulo text, p_fecha timestamptz, p_lugar text, p_pin text, p_plantilla boolean, p_alergias boolean default false)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_repo(p_repo); pin text := btrim(coalesce(p_pin,''));
begin
  perform public.iv2_admin(p_admin);
  if coalesce(btrim(p_titulo),'') = '' then raise exception 'Escribe los nombres del evento'; end if;
  if p_fecha is null then raise exception 'Pon la fecha y la hora del evento'; end if;
  if p_nuevo and v is not null then raise exception 'Esa invitación ya tiene un evento en el panel'; end if;
  if not p_nuevo and v is null then raise exception 'Evento no encontrado'; end if;
  if (p_nuevo or pin <> '') and length(pin) < 6 then raise exception 'El PIN del cliente debe tener al menos 6 caracteres'; end if;
  if p_nuevo then
    insert into public.iv2_eventos(repo, tipo, titulo, fecha_evento, lugar, pin_hash, plantilla, alergias)
    values (btrim(p_repo), p_tipo, btrim(p_titulo), p_fecha, nullif(btrim(coalesce(p_lugar,'')),''), public.rsvp_hash_pin(pin), coalesce(p_plantilla,false), coalesce(p_alergias,false));
  else
    update public.iv2_eventos set tipo = p_tipo, titulo = btrim(p_titulo), fecha_evento = p_fecha, lugar = nullif(btrim(coalesce(p_lugar,'')),''),
      plantilla = coalesce(p_plantilla,false), alergias = coalesce(p_alergias,false),
      pin_hash = case when pin = '' then pin_hash else public.rsvp_hash_pin(pin) end where repo = v;
  end if;
end $$;

create or replace function public.iv2_adm_borrar(p_admin text, p_repo text) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform public.iv2_admin(p_admin);
  delete from public.iv2_eventos where repo = public.iv2_repo(p_repo);
end $$;

/* ---------- panel ---------- */
create or replace function public.iv2_panel(p_repo text, p_pin text) returns json language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin); o int;
begin
  o := public.iv2_ocupados(v);
  return json_build_object(
    'evento', (select json_build_object('repo', repo, 'tipo', tipo, 'titulo', titulo, 'fecha_evento', fecha_evento, 'lugar', lugar,
        'cupos', cupos, 'ocupados', o, 'libres', cupos - o, 'plantilla', plantilla, 'alergias', alergias, 'hoy', public.iv2_hoy()) from public.iv2_eventos where repo = v),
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

-- los anfitriones marcan quién va, aunque haya pasado la fecha (alguien llamó para confirmar o cancelar)
create function public.iv2_marcar(p_repo text, p_pin text, p_id uuid, p_van uuid[], p_nuevos text[] default '{}') returns void
language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin, true); i public.iv2_invitados; n int; van int; nuevos text[]; c int;
begin
  select * into i from public.iv2_invitados where id = p_id and repo = v;
  if i.id is null then raise exception 'Invitación no encontrada'; end if;
  nuevos := array(select left(btrim(x),120) from unnest(coalesce(p_nuevos,'{}')) with ordinality q(x,o) where btrim(coalesce(x,'')) <> '' order by o);
  select count(*), count(*) filter (where id = any(coalesce(p_van,'{}'))) into n, van from public.iv2_personas where invitado_id = i.id;
  if n + cardinality(nuevos) > i.lugares then raise exception 'Esta invitación solo tiene % %', i.lugares, case when i.lugares = 1 then 'lugar' else 'lugares' end; end if;
  van := van + cardinality(nuevos);
  select cupos into c from public.iv2_eventos where repo = v;
  if van > 0 and public.iv2_ocupados(v, i.id) + van > c then raise exception 'No alcanzan los cupos. Sube el total de cupos primero'; end if;
  update public.iv2_personas set asiste = (id = any(coalesce(p_van,'{}'))) where invitado_id = i.id;
  insert into public.iv2_personas(invitado_id, nombre, orden, origen, asiste) select i.id, x, 200 + o::int, 'invitado', true from unnest(nuevos) with ordinality q(x,o);
  update public.iv2_invitados set respondido_at = now(), marcado = true where id = i.id;
end $$;

/* ---------- invitación ---------- */
create or replace function public.iv2_abrir(p_repo text, p_codigo text) returns json language sql stable security definer set search_path to 'public' as $$
  select json_build_object(
    'evento', (select json_build_object('titulo', titulo, 'tipo', tipo, 'plantilla', plantilla, 'alergias', alergias) from public.iv2_eventos where repo = public.iv2_repo(p_repo)),
    'invitado', (select json_build_object('tipo', i.tipo, 'nombre', public.iv2_nombre(i), 'lugares', i.lugares, 'version', i.version,
        'limite', public.iv2_limite(i), 'vencida', public.iv2_vencida(i), 'respondio', i.respondido_at is not null, 'mensaje', i.mensaje,
        'personas', coalesce((select json_agg(json_build_object('id', p.id, 'nombre', p.nombre, 'origen', p.origen, 'asiste', p.asiste, 'alergia', p.alergia) order by p.origen, p.orden)
          from public.iv2_personas p where p.invitado_id = i.id), '[]'::json))
      from public.iv2_invitados i where i.repo = public.iv2_repo(p_repo) and i.codigo = lower(btrim(p_codigo)))) $$;

-- p_alergias: {"id de la persona": "texto"}; p_alergias_nuevos va en el mismo orden que p_nuevos
drop function public.iv2_confirmar(text, text, uuid[], text[], text);
create function public.iv2_confirmar(p_repo text, p_codigo text, p_van uuid[], p_nuevos text[], p_mensaje text,
  p_version int default null, p_alergias jsonb default '{}', p_alergias_nuevos text[] default '{}') returns json
language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_repo(p_repo); i public.iv2_invitados; na int; nn int; van int; c int; pide boolean; rep text;
begin
  select cupos, alergias into c, pide from public.iv2_eventos where repo = v for update;
  select * into i from public.iv2_invitados where repo = v and codigo = lower(btrim(p_codigo));
  if i.id is null then raise exception 'Este enlace no es válido. Pídeles a los anfitriones que te lo envíen otra vez'; end if;
  if public.iv2_vencida(i) then raise exception 'El tiempo para confirmar ya pasó'; end if;
  if p_version is not null and p_version <> i.version then raise exception 'CAMBIO|Esta invitación cambió mientras la tenías abierta'; end if;

  create temp table if not exists iv2_n (nombre text, orden int, alergia text) on commit drop;
  truncate iv2_n;
  insert into iv2_n select left(btrim(x),120), o::int, nullif(left(btrim(coalesce(p_alergias_nuevos[o],'')),200),'')
    from unnest(coalesce(p_nuevos,'{}')) with ordinality q(x,o) where btrim(coalesce(x,'')) <> '';
  select count(*) into nn from iv2_n;
  select count(*), count(*) filter (where id = any(coalesce(p_van,'{}'))) into na, van from public.iv2_personas where invitado_id = i.id and origen = 'anfitrion';
  if na + nn > i.lugares then raise exception 'Esta invitación es para % %', i.lugares, case when i.lugares = 1 then 'persona' else 'personas' end; end if;
  select a.nombre into rep from iv2_n a where exists (select 1 from iv2_n b where b.orden <> a.orden and public.iv2_norm(b.nombre) = public.iv2_norm(a.nombre))
    or exists (select 1 from public.iv2_personas p where p.invitado_id = i.id and p.origen = 'anfitrion' and public.iv2_norm(p.nombre) = public.iv2_norm(a.nombre)) limit 1;
  if rep is not null then raise exception '% ya está en esta invitación. Escribe a otra persona', rep; end if;
  van := van + nn;
  if van > 0 and public.iv2_ocupados(v, i.id) + van > c then
    raise exception 'Esos lugares ya fueron asignados a otras personas. Escríbeles a los anfitriones';
  end if;

  update public.iv2_personas set asiste = (id = any(coalesce(p_van,'{}'))),
    alergia = case when pide and id = any(coalesce(p_van,'{}')) then nullif(left(btrim(coalesce(p_alergias->>(id::text),'')),200),'') end
    where invitado_id = i.id and origen = 'anfitrion';
  delete from public.iv2_personas where invitado_id = i.id and origen = 'invitado';
  insert into public.iv2_personas(invitado_id, nombre, orden, origen, asiste, alergia)
    select i.id, nombre, 100 + orden, 'invitado', true, case when pide then alergia end from iv2_n;
  update public.iv2_invitados set respondido_at = now(), marcado = false, mensaje = nullif(left(btrim(coalesce(p_mensaje,'')),500),'') where id = i.id;
  return public.iv2_abrir(v, i.codigo);
end $$;

do $$ declare f record; publicas text[] := array['iv2_login','iv2_adm_eventos','iv2_adm_guardar','iv2_adm_borrar','iv2_panel','iv2_cupos','iv2_ronda','iv2_invitado','iv2_tiempo','iv2_quitar','iv2_marcar','iv2_abrir','iv2_vista','iv2_confirmar'];
begin
  for f in select p.oid::regprocedure s, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like 'iv2\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.s);
    if f.proname = any(publicas) then execute format('grant execute on function %s to anon, authenticated', f.s); end if;
  end loop;
end $$;
