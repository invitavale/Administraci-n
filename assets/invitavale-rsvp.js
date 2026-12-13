/*!
 * invitavale-rsvp.js · Conecta una invitación con el panel de Invitavale (Supabase)
 *
 * Uso mínimo en la invitación:
 *   <body data-iv-evento="boda-laura-andres" data-iv-fecha="2027-01-23T18:00:00-04:00">
 *     ...
 *     <span data-iv="nombre">Querido invitado</span>      ← nombre del invitado
 *     <span data-iv="pases"></span>                        ← "2 lugares"
 *     <div id="iv-rsvp"></div>                              ← aquí se dibuja la confirmación
 *     <script src="https://invitavale.com/Administraci-n/assets/invitavale-rsvp.js" defer></script>
 *
 * Enlace personal de cada invitado: https://invitavale.com/Mi-Invitacion/?i=CODIGO
 * Sin ?i= la invitación funciona en modo general (el invitado escribe su nombre).
 * Agrega &prev=1 al enlace para verla sin que cuente como apertura.
 */
(function () {
  'use strict';
  var SB_URL = 'https://nsujtmfmyoeibbvwkzez.supabase.co';
  var SB_KEY = 'sb_publishable_vngm39TRXt50jchjL2_gGQ_kZIl_n_P';

  var EVENTO = '', FECHA = '';
  var params = new URLSearchParams(location.search);
  var CODIGO = (params.get('i') || '').trim().toLowerCase();
  var PREVIEW = params.has('prev');

  function rpc(fn, args) {
    return fetch(SB_URL + '/rest/v1/rpc/' + fn, {
      method: 'POST',
      headers: { apikey: SB_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify(args)
    }).then(function (r) {
      return r.text().then(function (t) {
        var d = null; try { d = t ? JSON.parse(t) : null } catch (e) {}
        if (!r.ok) throw new Error((d && d.message) || 'No se pudo conectar. Revisa tu internet e intenta de nuevo.');
        return d;
      });
    });
  }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c] }) }
  function lug(n) { return n + ' ' + (n === 1 ? 'lugar' : 'lugares') }
  function disp() { return (navigator.userAgent || '').slice(0, 200) }
  function emit(name, detail) { try { document.dispatchEvent(new CustomEvent(name, { detail: detail })) } catch (e) {} }
  function diaLimite(s) { return s ? new Date(s + 'T12:00:00').toLocaleDateString('es-DO', { day: 'numeric', month: 'long' }) : '' }
  function limitePaso(s) { if (!s) return false; var d = new Date(s + 'T23:59:59-04:00'); return Date.now() > d.getTime() }

  var estado = { invitado: null, miembro: null, modo: CODIGO ? 'personal' : 'general' };

  /* Lugares de la invitación: los nombres que puso el anfitrión, los que escribió el invitado
     y espacios vacíos hasta completar los lugares. Nunca más que los lugares. */
  function personas(g) {
    if (!g) return [];
    var ms = g.miembros || [], out = [];
    if (!ms.length) out.push({ id: null, nombre: g.nombre, fijo: true, titular: true, asiste: g.respuesta ? !!g.respuesta.asiste : null });
    ms.forEach(function (m) { out.push({ id: m.id, nombre: m.nombre, fijo: !m.agregado, agregado: !!m.agregado, asiste: m.asiste }) });
    while (out.length < g.pases) out.push({ id: null, nombre: '', fijo: false, vacio: true, asiste: null });
    return out.slice(0, Math.max(g.pases, out.filter(function (p) { return !p.vacio }).length));
  }
  function listaNombres(g) {
    var ps = personas(g), con = ps.filter(function (p) { return !p.vacio }).map(function (p) { return p.nombre });
    var vac = ps.length - con.length;
    if (vac) con.push(vac === 1 ? '1 acompañante' : vac + ' acompañantes');
    return con.length > 1 ? con.slice(0, -1).join(', ') + ' y ' + con[con.length - 1] : (con[0] || '');
  }
  function modoNombres() { return !caja || (caja.getAttribute('data-modo') || '') !== 'cantidad' }
  var listo;

  /* ---------- 1. La invitación informa su fecha (una vez por visita) ---------- */
  function reportarFecha() {
    if (!EVENTO || !FECHA || isNaN(new Date(FECHA))) return;
    try { var k = 'iv-fecha:' + EVENTO; if (sessionStorage.getItem(k) === FECHA) return; sessionStorage.setItem(k, FECHA) } catch (e) {}
    rpc('rsvp_reportar_fecha', { p_event: EVENTO, p_fecha: new Date(FECHA).toISOString() }).catch(function () {});
  }

  /* ---------- 2. Rellena los textos con los datos del invitado ---------- */
  function rellenar() {
    var g = estado.invitado;
    document.querySelectorAll('[data-iv="nombre"]').forEach(function (el) { if (g) el.textContent = (estado.miembro ? estado.miembro.nombre : g.nombre) });
    document.querySelectorAll('[data-iv="pases"]').forEach(function (el) { if (g) el.textContent = lug(g.pases) });
    document.querySelectorAll('[data-iv="lista"]').forEach(function (el) { if (g) el.textContent = listaNombres(g) });
    document.querySelectorAll('[data-iv-solo="personal"]').forEach(function (el) { el.hidden = !g });
    document.querySelectorAll('[data-iv-solo="general"]').forEach(function (el) { el.hidden = !!g });
  }

  /* ---------- 3. Estilos del bloque de confirmación (se adaptan con variables CSS) ---------- */
  function estilos() {
    if (document.getElementById('iv-rsvp-css')) return;
    var css = '' +
      ':where(#iv-rsvp){--iv-acento:#7a2a4f;--iv-texto:inherit;--iv-suave:rgba(0,0,0,.55);--iv-borde:rgba(0,0,0,.15);--iv-fondo:#fff;--iv-radio:14px}' +
      '#iv-rsvp{color:var(--iv-texto);font:inherit;max-width:440px;margin:0 auto;text-align:center}' +
      '#iv-rsvp *{box-sizing:border-box}' +
      '#iv-rsvp .iv-hola{font-size:1.35em;margin:0 0 .2em}#iv-rsvp .iv-sub{color:var(--iv-suave);margin:0 0 1em;font-size:.95em}' +
      '#iv-rsvp .iv-h{font-weight:600;margin:1.1em 0 .6em}' +
      '#iv-rsvp .iv-chips{display:flex;flex-wrap:wrap;gap:8px;justify-content:center}' +
      '#iv-rsvp .iv-chip{border:1px solid var(--iv-borde);background:var(--iv-fondo);color:inherit;border-radius:999px;padding:9px 16px;font:inherit;font-weight:600;cursor:pointer;min-height:42px}' +
      '#iv-rsvp .iv-chip:hover{border-color:var(--iv-acento)}' +
      '#iv-rsvp .iv-lista{display:grid;gap:8px;text-align:left}' +
      '#iv-rsvp .iv-lista label{display:flex;align-items:center;gap:10px;padding:11px 14px;border-radius:var(--iv-radio);background:var(--iv-fondo);border:1px solid var(--iv-borde);cursor:pointer}' +
      '#iv-rsvp input[type=checkbox],#iv-rsvp input[type=radio]{width:20px;height:20px;accent-color:var(--iv-acento);margin:0}' +
      '#iv-rsvp .iv-step{display:flex;align-items:center;justify-content:center;gap:12px}' +
      '#iv-rsvp .iv-step button{width:44px;height:44px;border-radius:50%;border:1px solid var(--iv-borde);background:var(--iv-fondo);color:inherit;font-size:22px;cursor:pointer}' +
      '#iv-rsvp .iv-step output{font-size:1.6em;font-weight:700;min-width:44px}' +
      '#iv-rsvp input[type=text],#iv-rsvp textarea{display:block;width:100%;margin-top:10px;padding:12px 14px;border-radius:var(--iv-radio);border:1px solid var(--iv-borde);background:var(--iv-fondo);color:inherit;font:inherit;font-size:16px}' +
      '#iv-rsvp textarea{min-height:76px;resize:vertical}' +
      '#iv-rsvp .iv-si-no{display:flex;gap:8px;justify-content:center;margin-top:10px}#iv-rsvp .iv-si-no label{display:flex;gap:8px;align-items:center;cursor:pointer}' +
      '#iv-rsvp .iv-btn{display:block;width:100%;margin-top:12px;min-height:50px;border-radius:999px;border:0;background:var(--iv-acento);color:#fff;font:inherit;font-weight:700;font-size:1em;cursor:pointer}' +
      '#iv-rsvp .iv-btn.iv-alt{background:transparent;border:1px solid var(--iv-borde);color:var(--iv-acento)}' +
      '#iv-rsvp .iv-btn:disabled{opacity:.6;cursor:default}' +
      '#iv-rsvp .iv-ok{width:64px;height:64px;border-radius:50%;margin:0 auto 10px;display:grid;place-items:center;background:var(--iv-acento);color:#fff}' +
      '#iv-rsvp .iv-err{color:#b3261e;font-size:.9em;min-height:1.2em;margin:.6em 0 0}' +
      '#iv-rsvp .iv-nota{color:var(--iv-suave);font-size:.9em;margin-top:.8em}' +
      '#iv-rsvp .iv-per{display:grid;gap:8px;text-align:left}' +
      '#iv-rsvp .iv-per label{display:flex;align-items:center;gap:10px;padding:8px 14px;min-height:50px;border-radius:var(--iv-radio);background:var(--iv-fondo);border:1px solid var(--iv-borde);cursor:pointer}' +
      '#iv-rsvp .iv-per label.iv-no{opacity:.55}' +
      '#iv-rsvp .iv-per .iv-n{flex:1;font-weight:600}' +
      '#iv-rsvp .iv-per input[type=text]{flex:1;margin:0;padding:8px 10px;border-style:dashed}' +
      '#iv-rsvp .iv-per small{color:var(--iv-suave);font-weight:400}';
    var s = document.createElement('style'); s.id = 'iv-rsvp-css'; s.textContent = css; document.head.appendChild(s);
  }

  /* ---------- 4. Bloque de confirmación ---------- */
  var caja = null, cant = 1;
  function txt(k, def) { return (caja && caja.getAttribute('data-' + k)) || def }

  function pintar() {
    if (!caja) return;
    var g = estado.invitado, h = '';
    var cerrado = g ? limitePaso(g.fecha_limite) : false;
    var fl = g && g.fecha_limite ? ' Confirma antes del ' + esc(diaLimite(g.fecha_limite)) + '.' : '';

    if (g && g.respuesta) {
      var r = g.respuesta, grupo = g.miembros && g.miembros.length;
      var noVan = grupo ? g.miembros.filter(function (m) { return m.asiste === false }).map(function (m) { return esc(m.nombre) }) : [];
      var quienes = grupo ? g.miembros.filter(function (m) { return m.asiste }).map(function (m) { return esc(m.nombre) }).join(', ') : '';
      h = '<div class="iv-ok" aria-hidden="true"><svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"><path d="M20 6 9 17l-5-5"/></svg></div>' +
        '<p class="iv-hola">' + (r.asiste ? esc(txt('gracias', '¡Gracias por confirmar!')) : esc(txt('gracias-no', 'Gracias por avisarnos'))) + '</p>' +
        '<p class="iv-sub">' + (r.asiste ? (grupo && quienes ? quienes + (r.cantidad === 1 ? ' asistirá.' : ' asistirán.') : 'Te esperamos' + (r.cantidad > 1 ? ' con ' + lug(r.cantidad) : '') + '.') : esc(txt('extrano', 'Te vamos a extrañar.'))) + '</p>' +
        (cerrado ? '' : '<button type="button" class="iv-btn iv-alt" data-x="cambiar">Cambiar mi respuesta</button>');
    } else if (g && cerrado) {
      h = '<p class="iv-hola">Hola, ' + esc(g.nombre) + '</p><p class="iv-sub">La fecha para confirmar ya pasó. Si necesitas cambiar algo, escríbeles directamente a los anfitriones.</p>';
    } else if (g && g.miembros && g.miembros.filter(function (m) { return !m.agregado }).length > 1 && !estado.miembro) {
      h = '<p class="iv-hola">' + esc(txt('titulo', 'Hola')) + '</p><p class="iv-sub">Esta invitación es para ' + g.pases + ' personas.' + fl + '</p>' +
        '<p class="iv-h">¿Quién eres?</p><div class="iv-chips">' +
        g.miembros.filter(function (m) { return !m.agregado }).map(function (m) { return '<button type="button" class="iv-chip" data-m="' + esc(m.id) + '">' + esc(m.nombre) + '</button>' }).join('') + '</div>';
    } else if (g && g.miembros && g.miembros.length && !modoNombres()) {
      h = '<p class="iv-hola">Hola, ' + esc(estado.miembro.nombre) + '</p><p class="iv-sub">Marca quiénes asistirán.' + fl + '</p>' +
        '<div class="iv-lista">' + g.miembros.map(function (m) { return '<label><input type="checkbox" value="' + esc(m.id) + '"' + (m.asiste === false ? '' : ' checked') + '>' + esc(m.nombre) + '</label>' }).join('') + '</div>' +
        '<textarea data-f="msg" maxlength="500" placeholder="' + esc(txt('placeholder', 'Déjales un mensaje (opcional)')) + '"></textarea>' +
        '<button type="button" class="iv-btn" data-x="grupo">Confirmar asistencia</button>' +
        '<button type="button" class="iv-btn iv-alt" data-x="grupo-no">Ninguno podrá asistir</button>';
    } else if (g && modoNombres() && (g.pases > 1 || (g.miembros && g.miembros.length))) {
      var ps = personas(g), quien = estado.miembro ? estado.miembro.nombre : (g.miembros && g.miembros.length && !g.miembros[0].agregado ? g.miembros[0].nombre : g.nombre);
      var hayVac = ps.some(function (p) { return !p.fijo });
      h = '<p class="iv-hola">Hola, ' + esc(quien) + '</p><p class="iv-sub">Esta invitación es para ' + (ps.length === 1 ? '1 persona' : ps.length + ' personas') + '. Marca quiénes asistirán' + (hayVac ? ' y escribe el nombre de tu acompañante' : '') + '.' + fl + '</p>' +
        '<div class="iv-per">' + ps.map(function (p, i) {
          var on = p.asiste === false ? false : (p.vacio ? false : true);
          return '<label' + (on ? '' : ' class="iv-no"') + '><input type="checkbox" data-p="' + i + '"' + (on ? ' checked' : '') + '>' +
            (p.fijo ? '<span class="iv-n">' + esc(p.nombre) + '</span>'
                    : '<input type="text" data-pn="' + i + '" maxlength="120" autocomplete="off" placeholder="Nombre de tu acompañante" value="' + esc(p.nombre) + '">') +
            '</label>';
        }).join('') + '</div>' +
        '<textarea data-f="msg" maxlength="500" placeholder="' + esc(txt('placeholder', 'Déjales un mensaje (opcional)')) + '"></textarea>' +
        '<button type="button" class="iv-btn" data-x="personas">Confirmar asistencia</button>' +
        '<button type="button" class="iv-btn iv-alt" data-x="personas-no">' + (ps.length > 1 ? 'Ninguno podrá asistir' : 'No podré asistir') + '</button>';
      estado.ps = ps;
    } else if (g) {
      cant = Math.min(cant || g.pases, g.pases);
      h = '<p class="iv-hola">Hola, ' + esc(g.nombre) + '</p><p class="iv-sub">Hemos reservado ' + lug(g.pases) + (g.pases > 1 ? ' para ustedes.' : ' para ti.') + fl + '</p>' +
        (g.pases > 1 ? '<p class="iv-h">¿Cuántos asistirán?</p><div class="iv-step"><button type="button" data-x="menos" aria-label="Menos">−</button><output data-f="cant">' + cant + '</output><button type="button" data-x="mas" aria-label="Más">+</button></div>' : '') +
        '<textarea data-f="msg" maxlength="500" placeholder="' + esc(txt('placeholder', 'Déjales un mensaje (opcional)')) + '"></textarea>' +
        '<button type="button" class="iv-btn" data-x="si">Confirmar asistencia</button>' +
        '<button type="button" class="iv-btn iv-alt" data-x="no">No podré asistir</button>';
    } else {
      var max = Math.max(1, Math.min(10, parseInt(txt('max', '6'), 10) || 6));
      h = '<p class="iv-hola">' + esc(txt('titulo-general', 'Confirma tu asistencia')) + '</p>' +
        '<input type="text" data-f="nombre" maxlength="120" autocomplete="name" placeholder="Tu nombre y apellido">' +
        '<div class="iv-si-no"><label><input type="radio" name="iv-asiste" value="si" checked> Asistiré</label><label><input type="radio" name="iv-asiste" value="no"> No podré asistir</label></div>' +
        '<p class="iv-h">¿Cuántas personas, contándote?</p><div class="iv-step"><button type="button" data-x="menos" aria-label="Menos">−</button><output data-f="cant">' + Math.min(cant, max) + '</output><button type="button" data-x="mas" aria-label="Más" data-max="' + max + '">+</button></div>' +
        '<textarea data-f="msg" maxlength="500" placeholder="' + esc(txt('placeholder', 'Déjales un mensaje (opcional)')) + '"></textarea>' +
        '<button type="button" class="iv-btn" data-x="general">Enviar</button>';
    }
    caja.innerHTML = h + '<p class="iv-err" role="alert" data-f="err"></p>';
  }

  function campo(f) { return caja.querySelector('[data-f="' + f + '"]') }
  function error(m) { var e = campo('err'); if (e) e.textContent = m || '' }

  function enviar(btn, fn, args) {
    error(''); btn.disabled = true;
    var envio = args;
    if (fn === 'rsvp_responder_personas') { envio = {}; Object.keys(args).forEach(function (k) { if (k !== 'p_asiste') envio[k] = args[k] }) }
    return rpc(fn, envio).then(function (res) {
      return (estado.modo === 'personal' ? rpc('rsvp_get_invitado', { p_event: EVENTO, p_codigo: CODIGO }) : Promise.resolve(null)).then(function (g) {
        if (g) { estado.invitado = g; rellenar() }
        if (estado.modo !== 'personal') { caja.innerHTML = '<div class="iv-ok" aria-hidden="true"><svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"><path d="M20 6 9 17l-5-5"/></svg></div><p class="iv-hola">' + esc(args.p_asiste ? txt('gracias', '¡Gracias por confirmar!') : txt('gracias-no', 'Gracias por avisarnos')) + '</p>'; }
        else pintar();
        emit('invitavale:respondido', { asiste: args.p_asiste !== false && !(args.p_asisten && !args.p_asisten.length), resultado: res });
      });
    }).catch(function (e) { error(e.message); btn.disabled = false });
  }

  function clic(e) {
    var b = e.target.closest('button'); if (!b || !caja.contains(b)) return;
    var g = estado.invitado, x = b.getAttribute('data-x'), msg = campo('msg'), m = msg ? (msg.value.trim() || null) : null;
    if (b.hasAttribute('data-m')) {
      estado.miembro = g.miembros.filter(function (y) { return y.id === b.getAttribute('data-m') })[0] || null;
      if (estado.miembro && !PREVIEW) rpc('rsvp_registrar_vista_miembro', { p_event: EVENTO, p_codigo: CODIGO, p_miembro: estado.miembro.id, p_dispositivo: disp() }).catch(function () {});
      rellenar(); pintar(); emit('invitavale:miembro', estado.miembro); return;
    }
    if (x === 'menos' || x === 'mas') {
      var max = g ? g.pases : parseInt(b.getAttribute('data-max') || caja.querySelector('[data-max]').getAttribute('data-max'), 10);
      cant = Math.max(1, Math.min(max, cant + (x === 'mas' ? 1 : -1))); campo('cant').textContent = cant; return;
    }
    if (x === 'cambiar') { g.respuesta = null; estado.miembro = null; pintar(); return }
    if (x === 'personas' || x === 'personas-no') {
      var ps = estado.ps || [], lista = [], falta = false, vistos = {}, rep = '';
      ps.forEach(function (p, i) {
        var chk = caja.querySelector('[data-p="' + i + '"]'), inp = caja.querySelector('[data-pn="' + i + '"]');
        var nom = p.fijo ? p.nombre : (inp ? inp.value.trim() : ''), va = x === 'personas' && !!(chk && chk.checked);
        if (!p.fijo && !nom) { if (va) falta = true; return }
        var k = nom.toLowerCase(); if (vistos[k]) rep = nom; vistos[k] = 1;
        var o = { nombre: nom, asiste: va }; if (p.id) o.id = p.id; if (p.titular) o.titular = true;
        lista.push(o);
      });
      if (falta) { error('Escribe el nombre de cada persona que asistirá.'); var v = caja.querySelector('.iv-per input[type=checkbox]:checked ~ input[type=text]'); if (v) v.focus(); return }
      if (rep) { error('El nombre “' + rep + '” está repetido.'); return }
      if (x === 'personas' && !lista.some(function (p) { return p.asiste })) { error('Marca al menos una persona, o pulsa “' + (ps.length > 1 ? 'Ninguno podrá asistir' : 'No podré asistir') + '”.'); return }
      return enviar(b, 'rsvp_responder_personas', { p_event: EVENTO, p_codigo: CODIGO, p_personas: lista, p_mensaje: m, p_asiste: x === 'personas' });
    }
    if (x === 'si') return enviar(b, 'rsvp_responder', { p_event: EVENTO, p_codigo: CODIGO, p_nombre: g.nombre, p_asiste: true, p_cantidad: g.pases > 1 ? cant : 1, p_telefono: null, p_mensaje: m });
    if (x === 'no') return enviar(b, 'rsvp_responder', { p_event: EVENTO, p_codigo: CODIGO, p_nombre: g.nombre, p_asiste: false, p_cantidad: 0, p_telefono: null, p_mensaje: m });
    if (x === 'grupo' || x === 'grupo-no') {
      var ids = x === 'grupo' ? Array.prototype.map.call(caja.querySelectorAll('.iv-lista input:checked'), function (i) { return i.value }) : [];
      if (x === 'grupo' && !ids.length) { error('Marca al menos una persona, o pulsa “Ninguno podrá asistir”.'); return }
      return enviar(b, 'rsvp_responder_miembros', { p_event: EVENTO, p_codigo: CODIGO, p_asisten: ids, p_mensaje: m });
    }
    if (x === 'general') {
      var nom = campo('nombre').value.trim(); if (nom.length < 2) { error('Escribe tu nombre.'); campo('nombre').focus(); return }
      var si = caja.querySelector('input[name="iv-asiste"]:checked').value === 'si';
      return enviar(b, 'rsvp_responder', { p_event: EVENTO, p_codigo: null, p_nombre: nom, p_asiste: si, p_cantidad: si ? cant : 0, p_telefono: null, p_mensaje: m });
    }
  }

  /* ---------- 5. Inicio ---------- */
  function iniciar() {
    EVENTO = (document.body.getAttribute('data-iv-evento') || '').trim();
    FECHA = (document.body.getAttribute('data-iv-fecha') || '').trim();
    if (!EVENTO) { console.warn('[Invitavale] Falta data-iv-evento en <body>.'); return Promise.resolve(null) }
    reportarFecha();
    caja = document.getElementById('iv-rsvp');
    if (caja) {
      estilos(); caja.addEventListener('click', clic);
      caja.addEventListener('change', function (e) { var c = e.target; if (c.matches && c.matches('[data-p]')) c.parentNode.classList.toggle('iv-no', !c.checked) });
      caja.addEventListener('input', function (e) {
        var t = e.target; if (!t.matches || !t.matches('[data-pn]')) return;
        var c = t.parentNode.querySelector('[data-p]'); if (c && t.value.trim() && !c.checked) { c.checked = true; t.parentNode.classList.remove('iv-no') }
      });
    }
    var p = CODIGO ? rpc('rsvp_get_invitado', { p_event: EVENTO, p_codigo: CODIGO }).catch(function () { return null }) : Promise.resolve(null);
    return p.then(function (g) {
      estado.invitado = g || null;
      estado.modo = g ? 'personal' : 'general';
      if (CODIGO && !g) console.warn('[Invitavale] El código ' + CODIGO + ' no existe en el evento ' + EVENTO + '.');
      if (!PREVIEW) rpc('rsvp_registrar_vista', { p_event: EVENTO, p_codigo: g ? CODIGO : null, p_dispositivo: disp() }).catch(function () {});
      rellenar(); pintar();
      emit('invitavale:listo', estado.invitado);
      return estado.invitado;
    });
  }

  /* ---------- API para invitaciones con diseño propio ---------- */
  window.InvitavaleRSVP = {
    get evento() { return EVENTO },
    get codigo() { return CODIGO },
    get invitado() { return estado.invitado },
    get miembro() { return estado.miembro },
    /* [{nombre, fijo, agregado, vacio, asiste}] · nombres de la invitación y lugares vacíos */
    personas: function () { return personas(estado.invitado) },
    lista: function () { return listaNombres(estado.invitado) },
    listo: null,
    rpc: rpc,
    /* Mesa de regalos (sistema gift). ref = identificador de la mesa en Supabase. */
    regalos: {
      tomados: function (ref) { return rpc('get_claimed_gifts', { p_event: ref }) },
      elegir: function (ref, ids, nombre) { return rpc('claim_gifts', { p_event: ref, p_item_ids: ids, p_name: nombre }) }
    },
    /* Revelación de género: equipo = 'nino' | 'nina' | 'sorpresa' */
    revelacion: {
      votar: function (nombre, equipo) { return rpc('revelacion_votar', { p_event: EVENTO, p_nombre: nombre, p_equipo: equipo }) },
      conteo: function () { return rpc('revelacion_conteo', { p_event: EVENTO }) }
    }
  };
  listo = document.readyState === 'loading'
    ? new Promise(function (ok) { document.addEventListener('DOMContentLoaded', function () { iniciar().then(ok) }) })
    : iniciar();
  window.InvitavaleRSVP.listo = listo;
})();
