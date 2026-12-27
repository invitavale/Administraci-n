/* Invitavale v2 · mesa del invitado (opcional).
   La ponen los novios en el panel y el invitado la ve en su invitación. Es texto: "5" o "Principal". */

alter table public.iv2_invitados add column if not exists mesa text;

/* poner solo la mesa no cuenta como un cambio de la invitación: si el invitado la tiene abierta, puede confirmar normal */
create or replace function public.iv2_inv_antes() returns trigger language plpgsql set search_path to 'public' as $$
begin
  if new.telefono is not null and (tg_op = 'INSERT' or new.telefono is distinct from old.telefono) and length(new.telefono) not between 10 and 15 then
    raise exception 'El WhatsApp está incompleto. Escribe los 10 números, o con el código del país si es de otro país';
  end if;
  if tg_op = 'UPDATE' and new.mesa is not distinct from old.mesa then new.version := old.version + 1; end if;
  return new;
end $$;

create or replace function public.iv2_mesa(p_repo text, p_pin text, p_id uuid, p_mesa text) returns void
language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin, true); m text;
begin
  -- "Mesa 5", "mesa #5" y "5" son la misma
  m := btrim(regexp_replace(coalesce(p_mesa,''), '\s+', ' ', 'g'));
  m := regexp_replace(m, '^mesa(\s+|$|(?=[#0-9]))', '', 'i');
  m := nullif(btrim(regexp_replace(m, '^(#|no\.?|n[°º])\s*(?=[0-9])', '', 'i')), '');
  if length(m) > 30 then raise exception 'El nombre de la mesa es muy largo (máximo 30 letras)'; end if;
  update public.iv2_invitados set mesa = m where id = p_id and repo = v and mesa is distinct from m;
  if not found and not exists (select 1 from public.iv2_invitados where id = p_id and repo = v) then raise exception 'Invitación no encontrada'; end if;
end $$;
revoke all on function public.iv2_mesa(text, text, uuid, text) from public;
grant execute on function public.iv2_mesa(text, text, uuid, text) to anon, authenticated;

create or replace function public.iv2_abrir(p_repo text, p_codigo text) returns json
language sql stable security definer set search_path to 'public' as $$
  select json_build_object(
    'evento', (select json_build_object('titulo', titulo, 'tipo', tipo, 'plantilla', plantilla, 'alergias', alergias, 'abierta', abierta,
        'limite', case when abierta is not null then public.iv2_limite_abierta(repo) end,
        'vencida', abierta is not null and (public.iv2_hoy() > public.iv2_limite_abierta(repo) or now() > fecha_evento)) from public.iv2_eventos where repo = public.iv2_repo(p_repo)),
    'invitado', (select json_build_object('tipo', i.tipo, 'nombre', public.iv2_nombre(i), 'lugares', i.lugares, 'mesa', i.mesa, 'version', i.version,
        'limite', public.iv2_limite(i), 'vencida', public.iv2_vencida(i), 'respondio', i.respondido_at is not null, 'mensaje', i.mensaje,
        'personas', coalesce((select json_agg(json_build_object('id', p.id, 'nombre', p.nombre, 'origen', p.origen, 'asiste', p.asiste, 'alergia', p.alergia) order by p.origen, p.orden)
          from public.iv2_personas p where p.invitado_id = i.id), '[]'::json))
      from public.iv2_invitados i where i.repo = public.iv2_repo(p_repo) and i.codigo = lower(btrim(p_codigo)))) $$;

create or replace function public.iv2_panel(p_repo text, p_pin text) returns json
language plpgsql security definer set search_path to 'public' as $$
declare v text := public.iv2_entrar(p_repo, p_pin); o int;
begin
  o := public.iv2_ocupados(v);
  return json_build_object(
    'evento', (select json_build_object('repo', repo, 'tipo', tipo, 'titulo', titulo, 'fecha_evento', fecha_evento, 'lugar', lugar,
        'cupos', cupos, 'ocupados', o, 'libres', cupos - o, 'plantilla', plantilla, 'alergias', alergias, 'abierta', abierta, 'hoy', public.iv2_hoy()) from public.iv2_eventos where repo = v),
    'rondas', coalesce((select json_agg(json_build_object('id', id, 'numero', numero, 'fecha_limite', fecha_limite,
        'vencida', public.iv2_hoy() > fecha_limite) order by numero) from public.iv2_rondas where repo = v), '[]'::json),
    'invitados', coalesce((select json_agg(json_build_object('id', i.id, 'codigo', i.codigo, 'tipo', i.tipo, 'titulo', i.titulo,
        'nombre', public.iv2_nombre(i), 'lugares', i.lugares, 'mesa', i.mesa, 'telefono', i.telefono, 'ronda_id', i.ronda_id,
        'limite', public.iv2_limite(i), 'extra', i.fecha_extra, 'vencida', public.iv2_vencida(i), 'creado', i.created_at,
        'respondido_at', i.respondido_at, 'marcado', i.marcado, 'mensaje', i.mensaje,
        'vistas', (select count(*) from public.iv2_vistas w where w.invitado_id = i.id),
        'ultima_vista', (select max(visto_at) from public.iv2_vistas w where w.invitado_id = i.id),
        'personas', coalesce((select json_agg(json_build_object('id', p.id, 'nombre', p.nombre, 'origen', p.origen, 'asiste', p.asiste, 'alergia', p.alergia) order by p.origen, p.orden)
            from public.iv2_personas p where p.invitado_id = i.id), '[]'::json)) order by i.created_at desc)
      from public.iv2_invitados i where i.repo = v), '[]'::json));
end $$;
