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
  function yLista(a) { return a.length < 2 ? (a[0] || '') : a.slice(0, -1).join(', ') + ' y ' + a[a.length - 1] }
  function lug(n) { return n + ' ' + (n === 1 ? 'lugar' : 'lugares') }
  function disp() { return (navigator.userAgent || '').slice(0, 200) }
  function emit(name, detail) { try { document.dispatchEvent(new CustomEvent(name, { detail: detail })) } catch (e) {} }
  function diaLimite(s) { return s ? new Date(s + 'T12:00:00').toLocaleDateString('es-DO', { day: 'numeric', month: 'long' }) : '' }
  function limitePaso(s) { if (!s) return false; var d = new Date(s + 'T23:59:59-04:00'); return Date.now() > d.getTime() }

  var estado = { invitado: null, miembro: null, modo: CODIGO ? 'personal' : 'general' };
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
      '#iv-rsvp .iv-lista input.iv-acomp{margin-top:0}';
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
      var quienes = grupo ? g.miembros.filter(function (m) { return m.asiste }).map(function (m) { return esc(m.nombre) }).join(', ') : '';
      var acomp = r.acompanantes || [];
      if (!grupo && r.asiste && acomp.length) quienes = esc(yLista((r.cantidad > acomp.length ? [g.nombre] : []).concat(acomp)));
      h = '<div class="iv-ok" aria-hidden="true"><svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"><path d="M20 6 9 17l-5-5"/></svg></div>' +
        '<p class="iv-hola">' + (r.asiste ? esc(txt('gracias', '¡Gracias por confirmar!')) : esc(txt('gracias-no', 'Gracias por avisarnos'))) + '</p>' +
        '<p class="iv-sub">' + (r.asiste ? (quienes ? 'Asistirán ' + quienes + '.' : 'Te esperamos' + (r.cantidad > 1 ? ' con ' + lug(r.cantidad) : '') + '.') : esc(txt('extrano', 'Te vamos a extrañar.'))) + '</p>' +
        (cerrado ? '' : '<button type="button" class="iv-btn iv-alt" data-x="cambiar">Cambiar mi respuesta</button>');
    } else if (g && cerrado) {
      h = '<p class="iv-hola">Hola, ' + esc(g.nombre) + '</p><p class="iv-sub">La fecha para confirmar ya pasó. Si necesitas cambiar algo, escríbeles directamente a los anfitriones.</p>';
    } else if (g && g.miembros && g.miembros.length && !estado.miembro) {
      h = '<p class="iv-hola">' + esc(txt('titulo', 'Hola')) + '</p><p class="iv-sub">Esta invitación es para ' + g.miembros.length + ' personas.' + fl + '</p>' +
        '<p class="iv-h">¿Quién eres?</p><div class="iv-chips">' +
        g.miembros.map(function (m) { return '<button type="button" class="iv-chip" data-m="' + esc(m.id) + '">' + esc(m.nombre) + '</button>' }).join('') + '</div>';
    } else if (g && g.miembros && g.miembros.length) {
      h = '<p class="iv-hola">Hola, ' + esc(estado.miembro.nombre) + '</p><p class="iv-sub">Marca quiénes asistirán.' + fl + '</p>' +
        '<div class="iv-lista">' + g.miembros.map(function (m) { return '<label><input type="checkbox" value="' + esc(m.id) + '"' + (m.asiste === false ? '' : ' checked') + '>' + esc(m.nombre) + '</label>' }).join('') + '</div>' +
        '<textarea data-f="msg" maxlength="500" placeholder="' + esc(txt('placeholder', 'Déjales un mensaje (opcional)')) + '"></textarea>' +
        '<button type="button" class="iv-btn" data-x="grupo">Confirmar asistencia</button>' +
        '<button type="button" class="iv-btn iv-alt" data-x="grupo-no">Ninguno podrá asistir</button>';
    } else if (g) {
      cant = Math.min(cant || g.pases, g.pases);
      h = '<p class="iv-hola">Hola, ' + esc(g.nombre) + '</p><p class="iv-sub">Hemos reservado ' + lug(g.pases) + (g.pases > 1 ? ' para ustedes.' : ' para ti.') + fl + '</p>' +
        (g.pases > 1 ? formAcomp(g) : '') +
        '<textarea data-f="msg" maxlength="500" placeholder="' + esc(txt('placeholder', 'Déjales un mensaje (opcional)')) + '"></textarea>' +
        '<button type="button" class="iv-btn" data-x="si">Confirmar asistencia</button>' +
        '<button type="button" class="iv-btn iv-alt" data-x="no">No podré asistir</button>';
    } else {
      var max = Math.max(1, Math.min(10, parseInt(txt('max', '6'), 10) || 6));
      h = '<p class="iv-hola">' + esc(txt('titulo-general', 'Confirma tu asistencia')) + '</p>' +
        '<input type="text" data-f="nombre" maxlength="120" autocomplete="name" placeholder="Tu nombre y apellido">' +
        '<div class="iv-si-no"><label><input type="radio" name="iv-asiste" value="si" checked> Asistiré</label><label><input type="radio" name="iv-asiste" value="no"> No podré asistir</label></div>' +
        (max > 1 ? '<p class="iv-h">¿Cuántas personas, contándote?</p><div class="iv-step"><button type="button" data-x="menos" aria-label="Menos">−</button><output data-f="cant">' + Math.min(cant, max) + '</output><button type="button" data-x="mas" aria-label="Más" data-max="' + max + '">+</button></div>' : '') +
        '<textarea data-f="msg" maxlength="500" placeholder="' + esc(txt('placeholder', 'Déjales un mensaje (opcional)')) + '"></textarea>' +
        '<button type="button" class="iv-btn" data-x="general">Enviar</button>';
    }
    caja.innerHTML = h + '<p class="iv-err" role="alert" data-f="err"></p>';
  }

  // Un solo nombre con 2 o más lugares: el titular se marca y escribe los nombres
  // de quienes lo acompañan (nunca más que los lugares asignados).
  function formAcomp(g) {
    var prev = estado.acompPrev || { titular: true, nombres: [] }, h = '';
    for (var i = 1; i < g.pases; i++) {
      h += '<input type="text" class="iv-acomp" data-f="acomp" maxlength="120" autocomplete="off" placeholder="Nombre del acompañante' + (g.pases > 2 ? ' ' + i : '') + '" value="' + esc(prev.nombres[i - 1] || '') + '">';
    }
    return '<p class="iv-h">¿Quiénes asistirán?</p><div class="iv-lista">' +
      '<label><input type="checkbox" data-f="titular"' + (prev.titular ? ' checked' : '') + '>' + esc(g.nombre) + '</label>' + h + '</div>' +
      '<p class="iv-nota">Escribe el nombre de cada persona que te acompañará. Hasta ' + lug(g.pases) + ' en total.</p>';
  }

  function campo(f) { return caja.querySelector('[data-f="' + f + '"]') }
  function error(m) { var e = campo('err'); if (e) e.textContent = m || '' }

  function enviar(btn, fn, args) {
    error(''); btn.disabled = true;
    return rpc(fn, args).then(function (res) {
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
    if (x === 'cambiar') {
      var ra = g.respuesta || {}, ac = ra.acompanantes || [];
      estado.acompPrev = { titular: !ra.asiste || !ac.length || ra.cantidad > ac.length, nombres: ac };
      g.respuesta = null; estado.miembro = null; pintar(); return;
    }
    if (x === 'si') {
      if (g.pases > 1) {
        var tit = campo('titular').checked;
        var noms = Array.prototype.map.call(caja.querySelectorAll('[data-f="acomp"]'), function (i) { return i.value.trim() }).filter(function (v) { return v.length });
        var total = (tit ? 1 : 0) + noms.length;
        if (!total) { error('Marca tu nombre o escribe quién asistirá, o pulsa “No podré asistir”.'); return }
        if (total > g.pases) { error('Esta invitación es para ' + lug(g.pases) + '.'); return }
        estado.acompPrev = null;
        return enviar(b, 'rsvp_responder', { p_event: EVENTO, p_codigo: CODIGO, p_nombre: g.nombre, p_asiste: true, p_cantidad: total, p_telefono: null, p_mensaje: m, p_acompanantes: noms });
      }
      return enviar(b, 'rsvp_responder', { p_event: EVENTO, p_codigo: CODIGO, p_nombre: g.nombre, p_asiste: true, p_cantidad: 1, p_telefono: null, p_mensaje: m });
    }
    if (x === 'no') return enviar(b, 'rsvp_responder', { p_event: EVENTO, p_codigo: CODIGO, p_nombre: g.nombre, p_asiste: false, p_cantidad: 0, p_telefono: null, p_mensaje: m });
    if (x === 'grupo' || x === 'grupo-no') {
      var ids = x === 'grupo' ? Array.prototype.map.call(caja.querySelectorAll('.iv-lista input:checked'), function (i) { return i.value }) : [];
      if (x === 'grupo' && !ids.length) { error('Marca al menos una persona, o pulsa “Ninguno podrá asistir”.'); return }
      return enviar(b, 'rsvp_responder_miembros', { p_event: EVENTO, p_codigo: CODIGO, p_asisten: ids, p_mensaje: m });
    }
    if (x === 'general') {
      var nom = campo('nombre').value.trim(); if (nom.length < 2) { error('Escribe tu nombre.'); campo('nombre').focus(); return }
      var si = caja.querySelector('input[name="iv-asiste"]:checked').value === 'si';
      return enviar(b, 'rsvp_responder', { p_event: EVENTO, p_codigo: null, p_nombre: nom, p_asiste: si, p_cantidad: si ? Math.min(cant, Math.max(1, Math.min(10, parseInt(txt('max', '6'), 10) || 6))) : 0, p_telefono: null, p_mensaje: m });
    }
  }

  /* ---------- 5. Inicio ---------- */
  function iniciar() {
    EVENTO = (document.body.getAttribute('data-iv-evento') || '').trim();
    FECHA = (document.body.getAttribute('data-iv-fecha') || '').trim();
    if (!EVENTO) { console.warn('[Invitavale] Falta data-iv-evento en <body>.'); return Promise.resolve(null) }
    reportarFecha();
    caja = document.getElementById('iv-rsvp');
    if (caja) { estilos(); caja.addEventListener('click', clic) }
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
