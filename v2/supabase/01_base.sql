-- Invitavale · Panel v2 (bodas y XV). Tablas aparte (iv2_*); no toca nada del panel anterior.
-- Reglas que se controlan aquí, no en la página: fecha límite, cupos y lugares por invitación.

create table public.iv2_eventos (
  repo text primary key check (repo ~ '^[A-Za-z0-9._-]{1,100}$'),
  tipo text not null check (tipo in ('boda','xv')),
  titulo text not null check (length(btrim(titulo)) between 1 and 120),
  fecha_evento timestamptz not null,
  lugar text,
  cupos int check (cupos between 1 and 2000),
  pin_hash text not null,
  plantilla boolean not null default false,
  created_at timestamptz not null default now()
);
create unique index iv2_eventos_repo_lower on public.iv2_eventos (lower(repo));

create table public.iv2_rondas (
  id uuid primary key default gen_random_uuid(),
  repo text not null references public.iv2_eventos(repo) on delete cascade on update cascade,
  numero int not null,
  fecha_limite date not null,
  created_at timestamptz not null default now(),
  unique (repo, numero)
);

create table public.iv2_invitados (
  id uuid primary key default gen_random_uuid(),
  repo text not null references public.iv2_eventos(repo) on delete cascade on update cascade,
  ronda_id uuid not null references public.iv2_rondas(id) on delete cascade,
  codigo text not null unique default encode(extensions.gen_random_bytes(5), 'hex'),
  tipo text not null check (tipo in ('persona','pareja','familia','grupo')),
  titulo text,
  lugares int not null check (lugares between 1 and 50),
  telefono text,
  fecha_extra date,
  respondido_at timestamptz,
  mensaje text,
  created_at timestamptz not null default now()
);
create index iv2_invitados_repo on public.iv2_invitados (repo);
create index iv2_invitados_ronda on public.iv2_invitados (ronda_id);

create table public.iv2_personas (
  id uuid primary key default gen_random_uuid(),
  invitado_id uuid not null references public.iv2_invitados(id) on delete cascade,
  nombre text not null check (length(btrim(nombre)) between 1 and 120),
  orden int not null default 0,
  origen text not null default 'anfitrion' check (origen in ('anfitrion','invitado')),
  asiste boolean
);
create index iv2_personas_inv on public.iv2_personas (invitado_id);

create table public.iv2_vistas (
  id bigint generated always as identity primary key,
  invitado_id uuid not null references public.iv2_invitados(id) on delete cascade,
  visto_at timestamptz not null default now()
);
create index iv2_vistas_inv on public.iv2_vistas (invitado_id, visto_at desc);

alter table public.iv2_eventos enable row level security;
alter table public.iv2_rondas enable row level security;
alter table public.iv2_invitados enable row level security;
alter table public.iv2_personas enable row level security;
alter table public.iv2_vistas enable row level security;
revoke all on public.iv2_eventos, public.iv2_rondas, public.iv2_invitados, public.iv2_personas, public.iv2_vistas from anon, authenticated;

/* ---------- ayudas internas ---------- */
create function public.iv2_hoy() returns date language sql stable set search_path to 'public' as $$
  select (now() at time zone 'America/Santo_Domingo')::date $$;

create function public.iv2_norm(t text) returns text language sql immutable set search_path to 'public' as $$
  select regexp_replace(translate(lower(btrim(coalesce(t,''))), 'áéíóúüñ', 'aeiouun'), '\s+', ' ', 'g') $$;

create function public.iv2_lista(p text[]) returns text language sql immutable set search_path to 'public' as $$
  select case when coalesce(cardinality(p),0) = 0 then ''
    when cardinality(p) = 1 then p[1]
    else array_to_string(p[1:cardinality(p)-1], ', ')
      || case when p[cardinality(p)] ~* '^(i|í|hi|hí)' and p[cardinality(p)] !~* '^hi[aeo]' then ' e ' else ' y ' end
      || p[cardinality(p)] end $$;

create function public.iv2_nombre(i public.iv2_invitados) returns text language sql stable set search_path to 'public' as $$
  select case when i.tipo in ('familia','grupo') then i.titulo
    else public.iv2_lista(array(select nombre from public.iv2_personas where invitado_id = i.id and origen = 'anfitrion' order by orden)) end $$;

create function public.iv2_limite(i public.iv2_invitados) returns date language sql stable set search_path to 'public' as $$
  select greatest(r.fecha_limite, i.fecha_extra) from public.iv2_rondas r where r.id = i.ronda_id $$;

-- vencida: pasó el día límite completo (11:59 p. m. de RD) o ya empezó el evento
create function public.iv2_vencida(i public.iv2_invitados) returns boolean language sql stable set search_path to 'public' as $$
  select public.iv2_hoy() > public.iv2_limite(i) or now() > (select fecha_evento from public.iv2_eventos where repo = i.repo) $$;

-- cupos que ocupa una invitación: los que confirmaron; si falta responder y hay tiempo, sus lugares; si venció, nada
create function public.iv2_ocupa(i public.iv2_invitados) returns int language sql stable set search_path to 'public' as $$
  select case
    when i.respondido_at is not null then (select count(*)::int from public.iv2_personas p where p.invitado_id = i.id
        and (p.asiste or (p.asiste is null and not public.iv2_vencida(i))))
    when public.iv2_vencida(i) then 0
    else i.lugares end $$;

create function public.iv2_ocupados(p_repo text, p_menos uuid default null) returns int language sql stable set search_path to 'public' as $$
  select coalesce(sum(public.iv2_ocupa(i)),0)::int from public.iv2_invitados i where i.repo = p_repo and i.id is distinct from p_menos $$;

create function public.iv2_repo(p_repo text) returns text language sql stable set search_path to 'public' as $$
  select repo from public.iv2_eventos where lower(repo) = lower(btrim(p_repo)) $$;

-- entra el PIN del cliente o el de administrador; devuelve el repo y lo bloquea si se va a escribir
create function public.iv2_entrar(p_repo text, p_pin text, p_escribir boolean default false) returns text
language plpgsql set search_path to 'public' as $$
declare v text; h text := public.rsvp_hash_pin(p_pin);
begin
  select repo into v from public.iv2_eventos where lower(repo) = lower(btrim(p_repo))
    and (pin_hash = h or exists (select 1 from public.rsvp_config where clave = 'admin_pin_hash' and valor = h));
  if v is null then perform pg_sleep(1); raise exception 'PIN incorrecto'; end if;
  if p_escribir then perform 1 from public.iv2_eventos where repo = v for update; end if;
  return v;
end $$;

create function public.iv2_revisar_fecha(p_repo text, p_fecha date) returns void language plpgsql stable set search_path to 'public' as $$
declare f date;
begin
  if p_fecha is null then raise exception 'Elige la fecha límite para confirmar'; end if;
  if p_fecha < public.iv2_hoy() then raise exception 'Esa fecha ya pasó. Elige de hoy en adelante'; end if;
  select (fecha_evento at time zone 'America/Santo_Domingo')::date into f from public.iv2_eventos where repo = p_repo;
  if p_fecha > f then raise exception 'La fecha límite no puede ser después del evento (%)', to_char(f,'DD/MM/YYYY'); end if;
end $$;

create function public.iv2_revisar_cupos(p_repo text) returns void language plpgsql stable set search_path to 'public' as $$
declare c int; o int;
begin
  select cupos into c from public.iv2_eventos where repo = p_repo;
  o := public.iv2_ocupados(p_repo);
  if o > c then raise exception 'No alcanzan los cupos: con esto serían % y el total es %. Sube el total de cupos o baja los lugares', o, c; end if;
end $$;

/* ---------- administrador ---------- */
create function public.iv2_adm_eventos(p_admin text) returns json language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  return coalesce((select json_agg(json_build_object('repo', e.repo, 'tipo', e.tipo, 'titulo', e.titulo, 'fecha_evento', e.fecha_evento,
    'lugar', e.lugar, 'cupos', e.cupos, 'plantilla', e.plantilla,
    'invitaciones', (select count(*) from public.iv2_invitados i where i.repo = e.repo),
    'confirmados', (select count(*) from public.iv2_invitados i join public.iv2_personas p on p.invitado_id = i.id where i.repo = e.repo and i.respondido_at is not null and p.asiste))
    order by e.created_at desc) from public.iv2_eventos e), '[]'::json);
end $$;

create function public.iv2_adm_guardar(p_admin text, p_nuevo boolean, p_repo text, p_tipo text, p_titulo text, p_fecha timestamptz, p_lugar text, p_pin text, p_plantilla boolean)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_repo(p_repo); pin text := btrim(coalesce(p_pin,''));
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  if coalesce(btrim(p_titulo),'') = '' then raise exception 'Escribe los nombres del evento'; end if;
  if p_fecha is null then raise exception 'Pon la fecha y la hora del evento'; end if;
  if p_nuevo and v is not null then raise exception 'Esa invitación ya tiene un evento en el panel'; end if;
  if not p_nuevo and v is null then raise exception 'Evento no encontrado'; end if;
  if (p_nuevo or pin <> '') and length(pin) < 4 then raise exception 'El PIN del cliente debe tener al menos 4 caracteres'; end if;
  if p_nuevo then
    insert into public.iv2_eventos(repo, tipo, titulo, fecha_evento, lugar, pin_hash, plantilla)
    values (btrim(p_repo), p_tipo, btrim(p_titulo), p_fecha, nullif(btrim(coalesce(p_lugar,'')),''), public.rsvp_hash_pin(pin), coalesce(p_plantilla,false));
  else
    update public.iv2_eventos set tipo = p_tipo, titulo = btrim(p_titulo), fecha_evento = p_fecha, lugar = nullif(btrim(coalesce(p_lugar,'')),''),
      plantilla = coalesce(p_plantilla,false), pin_hash = case when pin = '' then pin_hash else public.rsvp_hash_pin(pin) end where repo = v;
  end if;
end $$;

create function public.iv2_adm_borrar(p_admin text, p_repo text) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.rsvp_admin_ok(p_admin) then raise exception 'PIN de administrador incorrecto'; end if;
  delete from public.iv2_eventos where repo = public.iv2_repo(p_repo);
end $$;

/* ---------- panel de los novios / quinceañera ---------- */
create function public.iv2_panel(p_repo text, p_pin text) returns json language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin); o int;
begin
  o := public.iv2_ocupados(v);
  return json_build_object(
    'evento', (select json_build_object('repo', repo, 'tipo', tipo, 'titulo', titulo, 'fecha_evento', fecha_evento, 'lugar', lugar,
        'cupos', cupos, 'ocupados', o, 'libres', cupos - o, 'plantilla', plantilla, 'hoy', public.iv2_hoy()) from public.iv2_eventos where repo = v),
    'rondas', coalesce((select json_agg(json_build_object('id', id, 'numero', numero, 'fecha_limite', fecha_limite,
        'vencida', public.iv2_hoy() > fecha_limite) order by numero) from public.iv2_rondas where repo = v), '[]'::json),
    'invitados', coalesce((select json_agg(json_build_object('id', i.id, 'codigo', i.codigo, 'tipo', i.tipo, 'titulo', i.titulo,
        'nombre', public.iv2_nombre(i), 'lugares', i.lugares, 'telefono', i.telefono, 'ronda_id', i.ronda_id,
        'limite', public.iv2_limite(i), 'extra', i.fecha_extra, 'vencida', public.iv2_vencida(i), 'creado', i.created_at,
        'respondido_at', i.respondido_at, 'mensaje', i.mensaje,
        'vistas', (select count(*) from public.iv2_vistas w where w.invitado_id = i.id),
        'ultima_vista', (select max(visto_at) from public.iv2_vistas w where w.invitado_id = i.id),
        'personas', coalesce((select json_agg(json_build_object('id', p.id, 'nombre', p.nombre, 'origen', p.origen, 'asiste', p.asiste) order by p.origen, p.orden)
            from public.iv2_personas p where p.invitado_id = i.id), '[]'::json)) order by i.created_at desc)
      from public.iv2_invitados i where i.repo = v), '[]'::json));
end $$;

create function public.iv2_cupos(p_repo text, p_pin text, p_cupos int) returns void language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin, true); o int;
begin
  if p_cupos is null or p_cupos < 1 or p_cupos > 2000 then raise exception 'Escribe el total de cupos (1 a 2000)'; end if;
  o := public.iv2_ocupados(v);
  if p_cupos < o then raise exception 'Ya hay % cupos ocupados. El total no puede ser menor', o; end if;
  update public.iv2_eventos set cupos = p_cupos where repo = v;
end $$;

-- p_id nulo: crea una ronda nueva. Con p_id: cambia la fecha de esa ronda y de todos sus enlaces
create function public.iv2_ronda(p_repo text, p_pin text, p_id uuid, p_fecha date) returns uuid language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin, true); r uuid;
begin
  perform public.iv2_revisar_fecha(v, p_fecha);
  if p_id is null then
    if (select cupos from public.iv2_eventos where repo = v) is null then raise exception 'Primero escribe el total de cupos'; end if;
    insert into public.iv2_rondas(repo, numero, fecha_limite)
    values (v, (select coalesce(max(numero),0) + 1 from public.iv2_rondas where repo = v), p_fecha) returning id into r;
  else
    update public.iv2_rondas set fecha_limite = p_fecha where id = p_id and repo = v returning id into r;
    if r is null then raise exception 'Ronda no encontrada'; end if;
    perform public.iv2_revisar_cupos(v);
  end if;
  return r;
end $$;

create function public.iv2_invitado(p_repo text, p_pin text, p_id uuid, p_ronda uuid, p_tipo text, p_titulo text, p_lugares int, p_telefono text, p_personas jsonb, p_repetido boolean default false)
returns json language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin, true); t text; i public.iv2_invitados; n int; na int; x record; rep text;
begin
  if p_tipo not in ('persona','pareja','familia','grupo') then raise exception 'Elige a quién invitas'; end if;
  if p_id is not null then
    select * into i from public.iv2_invitados where id = p_id and repo = v;
    if i.id is null then raise exception 'Invitación no encontrada'; end if;
  elsif not exists (select 1 from public.iv2_rondas where id = p_ronda and repo = v and fecha_limite >= public.iv2_hoy()) then
    raise exception 'La fecha límite de esa ronda ya pasó. Crea una ronda nueva';
  end if;

  create temp table if not exists iv2_t (id uuid, nombre text, orden int, origen text) on commit drop;
  truncate iv2_t;
  insert into iv2_t select p.id, left(btrim(e.x->>'nombre'),120), e.o::int, coalesce(p.origen,'anfitrion')
    from jsonb_array_elements(coalesce(p_personas,'[]'::jsonb)) with ordinality e(x,o)
    left join public.iv2_personas p on p.id = nullif(e.x->>'id','')::uuid and p.invitado_id = p_id
    where btrim(coalesce(e.x->>'nombre','')) <> '';
  select count(*), count(*) filter (where origen = 'anfitrion') into n, na from iv2_t;

  if p_tipo = 'familia' then
    t := regexp_replace(btrim(coalesce(p_titulo,'')), '^((la\s+)?(familia|fam\.?|flia\.?)\s+|los\s+)+', '', 'i');
    if t = '' or t ~* '^(familia|fam\.?|flia\.?)$' then raise exception 'Escribe el apellido de la familia'; end if;
    t := 'Familia ' || left(t, 110);
  elsif p_tipo = 'grupo' then
    t := left(btrim(coalesce(p_titulo,'')), 120);
    if t = '' then raise exception 'Escribe el nombre del grupo'; end if;
  elsif p_tipo = 'pareja' then
    if na <> 2 or n <> 2 then raise exception 'Escribe los dos nombres de la pareja'; end if;
    p_lugares := 2;
  elsif na < 1 then raise exception 'Escribe el nombre del invitado';
  end if;
  if p_lugares is null or p_lugares < 1 or p_lugares > 50 then raise exception 'Los lugares van de 1 a 50'; end if;
  if n > p_lugares then raise exception 'Escribiste % nombres pero solo hay % lugares. Sube los lugares o quita un nombre', n, p_lugares; end if;

  if not coalesce(p_repetido, false) then
    select string_agg(distinct a.nombre, ', ') into rep from iv2_t a where a.origen = 'anfitrion' and (
      exists (select 1 from iv2_t b where b.orden <> a.orden and public.iv2_norm(b.nombre) = public.iv2_norm(a.nombre))
      or exists (select 1 from public.iv2_personas p join public.iv2_invitados o on o.id = p.invitado_id
        where o.repo = v and o.id is distinct from p_id and public.iv2_norm(p.nombre) = public.iv2_norm(a.nombre)));
    if rep is null and n = 0 and exists (select 1 from public.iv2_invitados o where o.repo = v and o.id is distinct from p_id and public.iv2_norm(o.titulo) = public.iv2_norm(t)) then rep := t; end if;
    if rep is not null then raise exception 'REPETIDO|%', rep; end if;
  end if;

  if p_id is null then
    insert into public.iv2_invitados(repo, ronda_id, tipo, titulo, lugares, telefono)
    values (v, p_ronda, p_tipo, t, p_lugares, nullif(left(regexp_replace(coalesce(p_telefono,''),'\D','','g'),20),'')) returning * into i;
  else
    update public.iv2_invitados set tipo = p_tipo, titulo = t, lugares = p_lugares,
      telefono = nullif(left(regexp_replace(coalesce(p_telefono,''),'\D','','g'),20),'') where id = p_id returning * into i;
  end if;
  delete from public.iv2_personas p where p.invitado_id = i.id and not exists (select 1 from iv2_t a where a.id = p.id);
  update public.iv2_personas p set nombre = a.nombre, orden = a.orden from iv2_t a where a.id = p.id;
  insert into public.iv2_personas(invitado_id, nombre, orden) select i.id, nombre, orden from iv2_t where id is null;
  perform public.iv2_revisar_cupos(v);
  return json_build_object('id', i.id, 'codigo', i.codigo);
end $$;

-- más tiempo para una sola invitación; el enlace sigue siendo el mismo
create function public.iv2_tiempo(p_repo text, p_pin text, p_id uuid, p_fecha date) returns void language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin, true);
begin
  perform public.iv2_revisar_fecha(v, p_fecha);
  update public.iv2_invitados set fecha_extra = p_fecha where id = p_id and repo = v;
  if not found then raise exception 'Invitación no encontrada'; end if;
  perform public.iv2_revisar_cupos(v);
end $$;

create function public.iv2_quitar(p_repo text, p_pin text, p_id uuid) returns void language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin, true);
begin
  delete from public.iv2_invitados where id = p_id and repo = v;
end $$;

/* ---------- invitación ---------- */
create function public.iv2_abrir(p_repo text, p_codigo text) returns json language sql stable security definer set search_path to 'public' as $$
  select json_build_object(
    'evento', (select json_build_object('titulo', titulo, 'tipo', tipo, 'plantilla', plantilla) from public.iv2_eventos where repo = public.iv2_repo(p_repo)),
    'invitado', (select json_build_object('tipo', i.tipo, 'nombre', public.iv2_nombre(i), 'lugares', i.lugares,
        'limite', public.iv2_limite(i), 'vencida', public.iv2_vencida(i), 'respondio', i.respondido_at is not null, 'mensaje', i.mensaje,
        'personas', coalesce((select json_agg(json_build_object('id', p.id, 'nombre', p.nombre, 'origen', p.origen, 'asiste', p.asiste) order by p.origen, p.orden)
          from public.iv2_personas p where p.invitado_id = i.id), '[]'::json))
      from public.iv2_invitados i where i.repo = public.iv2_repo(p_repo) and i.codigo = lower(btrim(p_codigo)))) $$;

create function public.iv2_vista(p_repo text, p_codigo text) returns void language sql security definer set search_path to 'public' as $$
  insert into public.iv2_vistas(invitado_id) select i.id from public.iv2_invitados i
  where i.repo = public.iv2_repo(p_repo) and i.codigo = lower(btrim(p_codigo))
    and not exists (select 1 from public.iv2_vistas w where w.invitado_id = i.id and w.visto_at > now() - interval '30 minutes') $$;

create function public.iv2_confirmar(p_repo text, p_codigo text, p_van uuid[], p_nuevos text[], p_mensaje text) returns json
language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_repo(p_repo); i public.iv2_invitados; na int; nuevos text[]; van int; c int;
begin
  perform 1 from public.iv2_eventos where repo = v for update;
  select * into i from public.iv2_invitados where repo = v and codigo = lower(btrim(p_codigo));
  if i.id is null then raise exception 'Este enlace no es válido. Pídeles a los anfitriones que te lo envíen otra vez'; end if;
  if public.iv2_vencida(i) then raise exception 'El tiempo para confirmar ya pasó'; end if;

  nuevos := array(select left(btrim(x),120) from unnest(coalesce(p_nuevos,'{}')) with ordinality q(x,o) where btrim(coalesce(x,'')) <> '' order by o);
  select count(*), count(*) filter (where id = any(coalesce(p_van,'{}'))) into na, van
    from public.iv2_personas where invitado_id = i.id and origen = 'anfitrion';
  if na + cardinality(nuevos) > i.lugares then raise exception 'Esta invitación es para % %', i.lugares, case when i.lugares = 1 then 'persona' else 'personas' end; end if;
  van := van + cardinality(nuevos);
  select cupos into c from public.iv2_eventos where repo = v;
  if van > 0 and public.iv2_ocupados(v, i.id) + van > c then
    raise exception 'Esos lugares ya fueron asignados a otras personas. Escríbeles a los anfitriones';
  end if;

  update public.iv2_personas set asiste = (id = any(coalesce(p_van,'{}'))) where invitado_id = i.id and origen = 'anfitrion';
  delete from public.iv2_personas where invitado_id = i.id and origen = 'invitado';
  insert into public.iv2_personas(invitado_id, nombre, orden, origen, asiste)
    select i.id, x, 100 + o::int, 'invitado', true from unnest(nuevos) with ordinality q(x,o);
  update public.iv2_invitados set respondido_at = now(), mensaje = nullif(left(btrim(coalesce(p_mensaje,'')),500),'') where id = i.id;
  return public.iv2_abrir(v, i.codigo);
end $$;

/* ---------- limpieza: 30 días después del evento (las plantillas no se borran) ---------- */
create function public.iv2_limpiar() returns int language plpgsql set search_path to 'public' as $$
declare n int;
begin
  delete from public.iv2_eventos e where not e.plantilla and e.fecha_evento < now() - interval '30 days'
    and not exists (select 1 from public.iv2_invitados i where i.repo = e.repo and (i.created_at > now() - interval '14 days' or i.respondido_at > now() - interval '14 days'
      or exists (select 1 from public.iv2_vistas w where w.invitado_id = i.id and w.visto_at > now() - interval '14 days')))
    and e.created_at < now() - interval '14 days';
  get diagnostics n = row_count; return n;
end $$;

/* ---------- permisos: lo interno no se puede llamar desde internet ---------- */
do $$ declare f record; publicas text[] := array['iv2_adm_eventos','iv2_adm_guardar','iv2_adm_borrar','iv2_panel','iv2_cupos','iv2_ronda','iv2_invitado','iv2_tiempo','iv2_quitar','iv2_abrir','iv2_vista','iv2_confirmar'];
begin
  for f in select p.oid::regprocedure s, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like 'iv2\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.s);
    if f.proname = any(publicas) then execute format('grant execute on function %s to anon, authenticated', f.s); end if;
  end loop;
end $$;

select cron.schedule('invitavale-v2-limpieza', '15 7 * * *', 'select public.iv2_limpiar()');
