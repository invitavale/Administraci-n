/*!
 * Invitavale v2 · conecta una invitación (boda o XV) con el panel nuevo.
 *
 *   <span data-iv="nombre">querido invitado</span>       nombre del invitado, pareja, familia o grupo
 *   <span data-iv="lugares"></span>                      "3 lugares"
 *   <span data-iv="para"></span>                         "para ti" / "para ustedes"
 *   <span data-iv="mesa"></span>                         "5" (solo si los anfitriones pusieron mesa)
 *   <div data-iv-solo="mesa" hidden>…</div>              solo se ve si tiene mesa; si no existe, "Tu mesa: 5" sale solo debajo de los lugares
 *   <span data-iv="limite"></span>                       "10 de enero"
 *   <div data-iv-solo="personal" hidden>…</div>          solo se ve con enlace personal
 *   <div id="iv-confirmar"></div>                        aquí se dibuja la confirmación
 *   <script src="https://invitavale.com/Administraci-n/v2/assets/invitacion.js" defer></script>
 *
 * No hay que escribir ningún identificador: la invitación se reconoce por su dirección
 * (invitavale.com/NOMBRE-DEL-REPOSITORIO/). La fecha límite y los cupos los controla la base de datos.
 * ?i=CODIGO es el enlace personal; &prev=1 lo abre sin contar la visita.
 * Si el evento es de confirmación abierta, no hay enlaces personales: cada quien escribe su nombre
 * y su respuesta queda ligada a su teléfono, desde donde la puede cambiar.
 * Si es semiabierta, hay un enlace por cantidad de personas: ?pase=CODIGO. El máximo de cada uno lo controla la base de datos.
 */
(function () {
  'use strict';
  var SB_URL = 'https://nsujtmfmyoeibbvwkzez.supabase.co';
  var SB_KEY = 'sb_publishable_vngm39TRXt50jchjL2_gGQ_kZIl_n_P';
  var q = new URLSearchParams(location.search);
  var COD = (q.get('i') || '').trim().toLowerCase();
  var REPO = decodeURIComponent(location.pathname.split('/')[1] || '');
  var g = null, caja = null, ejemplo = false, aviso = false, abierto = false, plan = null, nota = '';
  var libre = false, MIA = 'iv2-mia:' + REPO.toLowerCase(), mio = '', dudo = '';
  var PASE = (q.get('pase') || '').trim().toLowerCase();

  function rpc(fn, args) {
    return fetch(SB_URL + '/rest/v1/rpc/' + fn, { method: 'POST', headers: { apikey: SB_KEY, 'Content-Type': 'application/json' }, body: JSON.stringify(args) })
      .then(function (r) { return r.text().then(function (t) {
        var d = null; try { d = t ? JSON.parse(t) : null } catch (e) {}
        if (!r.ok) throw new Error((d && d.message) || 'No se pudo conectar. Revisa tu internet e intenta de nuevo.');
        return d;
      }) }, function () { throw new Error('No se pudo conectar. Revisa tu internet e intenta de nuevo.') });
  }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c] }) }
  function lug(n) { return n + (n === 1 ? ' lugar' : ' lugares') }
  function para() { return g.lugares === 1 ? 'para ti' : 'para ustedes' }
  function fecha(s) { return new Date(s + 'T12:00:00').toLocaleDateString('es-DO', { day: 'numeric', month: 'long' }) }
  function yLista(a) { if (a.length < 2) return a[0] || ''; var u = a[a.length - 1]; return a.slice(0, -1).join(', ') + (/^(i|í|hi|hí)/i.test(u) && !/^hi[aeo]/i.test(u) ? ' e ' : ' y ') + u }
  function emit(n, d) { try { document.dispatchEvent(new CustomEvent(n, { detail: d })) } catch (e) {} }
  function txt(k, d) { return caja.getAttribute('data-' + k) || d }

  function css() {
    var s = document.createElement('style');
    s.textContent = ':where(#iv-confirmar){--iv-acento:#8c2f5f;--iv-sobre:#fff;--iv-suave:rgba(0,0,0,.6);--iv-borde:rgba(0,0,0,.18);--iv-fondo:#fff;--iv-radio:14px;--iv-titulo:inherit}' +
      '#iv-confirmar{max-width:30rem;margin:0 auto;text-align:center;font:inherit}#iv-confirmar *{box-sizing:border-box}' +
      '#iv-confirmar p{margin:0 0 .5rem}#iv-confirmar .iv-sub{color:var(--iv-suave)}' +
      '#iv-confirmar .iv-h{font-family:var(--iv-titulo);font-size:1.45em;margin:1rem 0 .75rem}' +
      '#iv-confirmar .iv-lista{display:grid;gap:.6rem;text-align:left}' +
      '#iv-confirmar .iv-persona{display:flex;align-items:center;gap:.75rem;margin:0;padding:.8rem 1rem;min-height:50px;border-radius:var(--iv-radio);background:var(--iv-fondo);border:1px solid var(--iv-borde);cursor:pointer;font-weight:500;overflow-wrap:anywhere}' +
      '#iv-confirmar input[type=checkbox]{width:1.3rem;height:1.3rem;margin:0;flex:none;accent-color:var(--iv-acento)}' +
      '#iv-confirmar input[type=text],#iv-confirmar textarea{display:block;width:100%;margin:0;padding:.8rem 1rem;border-radius:var(--iv-radio);border:1px solid var(--iv-borde);background:var(--iv-fondo);color:inherit;font:inherit;font-size:16px}' +
      '#iv-confirmar textarea{min-height:5rem;resize:vertical;margin-top:1rem}' +
      '#iv-confirmar .iv-btn{display:block;width:100%;margin-top:.7rem;min-height:50px;padding:.6rem 1rem;border-radius:999px;border:1px solid var(--iv-acento);background:var(--iv-acento);color:var(--iv-sobre);font:inherit;font-weight:600;cursor:pointer}' +
      '#iv-confirmar .iv-btn.iv-alt{background:transparent;border-color:var(--iv-borde);color:inherit}#iv-confirmar .iv-btn:disabled{opacity:.6;cursor:default}' +
      '#iv-confirmar :focus-visible{outline:2px solid var(--iv-acento);outline-offset:2px}' +
      '#iv-confirmar .iv-abrir{width:auto!important;max-width:100%;margin:0 auto;padding-left:1.8rem;padding-right:1.8rem}#iv-confirmar .iv-h:focus{outline:none}#iv-confirmar{scroll-margin-top:1.5rem}@media (prefers-reduced-motion:no-preference){#iv-confirmar.iv-entra>*{animation:iv-entra .35s ease-out both}}@keyframes iv-entra{from{opacity:0;transform:translateY(10px)}}' +
      '#iv-confirmar .iv-nota{color:var(--iv-suave);font-size:.88em;margin:.6rem 0 0}' +
      '#iv-confirmar .iv-caja{padding:1.1rem 1rem;border-radius:var(--iv-radio);border:1px solid var(--iv-borde);background:var(--iv-fondo);margin-bottom:.9rem}#iv-confirmar .iv-caja p:last-child{margin:0}' +
      '#iv-confirmar [hidden]{display:none!important}#iv-confirmar .iv-lista input[type=text]:not([hidden]){margin-top:-.15rem}#iv-confirmar .iv-et{display:block;text-align:left;font-size:.9em;margin:0 0 .5rem}#iv-confirmar .iv-et input{margin-top:.25rem!important}#iv-confirmar .iv-al{margin-top:.9rem;text-align:left}#iv-confirmar .iv-al .iv-persona{margin-bottom:.7rem}' +
      '#iv-confirmar .iv-err{color:#b3261e;font-size:.92em;min-height:1.3em;margin:.6rem 0 0}' +
      '#iv-confirmar .iv-link{display:inline-block;border:0;background:none;padding:.5rem .25rem;min-height:44px;color:var(--iv-acento);font:inherit;font-weight:600;text-decoration:underline;text-underline-offset:3px;cursor:pointer}#iv-confirmar .iv-mas{display:flex;gap:.4rem;margin:0 0 .6rem}#iv-confirmar .iv-mas button{flex:none;width:44px;border:0;background:none;color:inherit;font-size:1.5rem;line-height:1;cursor:pointer}' +
      '#iv-confirmar .iv-ej{display:inline-block;margin-bottom:.8rem;padding:.25rem .8rem;border-radius:999px;border:1px dashed var(--iv-borde);color:var(--iv-suave);font-size:.82em}';
    document.head.insertBefore(s, document.head.firstChild);
  }

  function rellenar() {
    function pon(k, v) { document.querySelectorAll('[data-iv="' + k + '"]').forEach(function (e) { e.textContent = v }) }
    var p = g && !ejemplo && !libre;
    if (p) { pon('nombre', g.nombre); pon('lugares', lug(g.lugares)); pon('para', para()); pon('limite', fecha(g.limite)) }
    document.querySelectorAll('[data-iv-solo="personal"]').forEach(function (e) { e.hidden = !p });
    document.querySelectorAll('[data-iv-solo="general"]').forEach(function (e) { e.hidden = !!p });
  }

  /* la mesa es opcional. No se le enseña a quien avisó que no va */
  function mesa() { return g && !ejemplo && g.mesa && !(g.respondio && !g.personas.some(function (p) { return p.asiste })) ? g.mesa : '' }
  function tuMesa() { return (g.lugares === 1 ? 'Tu mesa: ' : 'Su mesa: ') + mesa() }
  function ponMesa() {
    var m = mesa(), suyo = document.querySelectorAll('[data-iv="mesa"]'), solo = document.querySelectorAll('[data-iv-solo="mesa"]'), arriba = suyo.length > 0;
    suyo.forEach(function (e) { e.textContent = m }); solo.forEach(function (e) { e.hidden = !m });
    document.querySelectorAll('.iv-mesa').forEach(function (e) { e.remove() });
    if (!m) return;
    if (!arriba && !libre) document.querySelectorAll('[data-iv="lugares"]').forEach(function (e) {
      var s = document.createElement('span'); s.className = 'iv-mesa'; s.style.display = 'block'; s.textContent = tuMesa(); e.parentNode.appendChild(s); arriba = true;
    });
    // en la confirmación sale cuando ya respondió, o siempre si la invitación no tiene dónde ponerla arriba
    if (caja && (!arriba || g.respondio && (aviso || g.vencida || libre && plan.evento.vencida))) {
      var p = document.createElement('p'), t = caja.querySelector('.iv-caja') || caja, a = t === caja && caja.querySelector('.iv-btn.iv-alt[data-x=cambiar]');
      p.className = 'iv-mesa'; p.style.fontWeight = '600'; p.textContent = tuMesa(); if (a) caja.insertBefore(p, a); else t.appendChild(p);
    }
  }

  function mensaje(t, s) { caja.innerHTML = '<div class="iv-caja"><p class="iv-h" style="margin-top:0">' + esc(t) + '</p><p class="iv-sub">' + esc(s) + '</p></div>' }

  function respuesta() {
    var van = g.personas.filter(function (p) { return p.asiste }).map(function (p) { return p.nombre });
    return van.length ? (van.length === 1 ? 'Confirmado: ' : 'Confirmados: ') + yLista(van) : 'Nos avisaron que no podrán asistir';
  }

  /* ---------- confirmación abierta ---------- */
  function guardado(v) { try { if (v === undefined) return localStorage.getItem(MIA) || ''; if (v) localStorage.setItem(MIA, v); else localStorage.removeItem(MIA) } catch (e) {} return '' }
  function azar() { var a = new Uint8Array(10); crypto.getRandomValues(a); return Array.prototype.map.call(a, function (x) { return ('0' + x.toString(16)).slice(-2) }).join('') }
  function campo(v) { return '<div class="iv-mas"><input type="text" data-ac maxlength="120" autocomplete="off" aria-label="Nombre y apellido del acompañante" placeholder="Su nombre y apellido" value="' + esc(v) + '"><button type="button" data-x="menos" aria-label="Quitar este acompañante">&times;</button></div>' }
  function tope() { var b = caja.querySelector('[data-x=mas]'), n = caja.querySelectorAll('[data-ac]').length; if (b) { b.hidden = n >= plan.evento.abierta - 1; b.textContent = n ? '+ Agregar otra persona' : '+ Voy con alguien más' } }
  function pintarLibre() {
    var e = plan.evento, tag = ejemplo ? '<span class="iv-ej">Ejemplo: lo que escribas no se guarda</span>' : '', yo = g && g.personas.filter(function (p) { return p.origen === 'anfitrion' })[0], va = !!(yo && yo.asiste);
    var quien = g ? yLista(g.personas.filter(function (p) { return p.asiste }).map(function (p) { return p.nombre })) : '';
    if (e.enlace_ok === false && !g) return mensaje('Confirma con el enlace que te enviaron', 'Abre la invitación desde el enlace que te enviaron los anfitriones para confirmar.');
    if (!e.limite) return mensaje('La confirmación todavía no está disponible', 'Vuelve a abrir la invitación más tarde o escríbeles a los anfitriones.');
    if (e.vencida) return g ? mensaje(va ? 'Confirmado: ' + quien : 'Nos avisaste que no podrás asistir', 'La fecha para hacer cambios fue el ' + fecha(e.limite) + '. Si necesitas cambiar algo, escríbeles a los anfitriones.')
      : mensaje('El tiempo para confirmar ya pasó', 'La fecha límite fue el ' + fecha(e.limite) + '. Si aún quieres asistir, escríbeles a los anfitriones.');
    if (aviso && g) {
      caja.innerHTML = tag + '<p class="iv-h" role="status">' + esc(va ? txt('gracias', '¡Gracias por confirmar!') : txt('gracias-no', 'Gracias por avisarnos')) + '</p>' +
        '<p class="iv-sub">' + esc(va ? 'Confirmado: ' + quien : txt('extrano', 'Te vamos a extrañar, ' + (yo ? yo.nombre : '') + '.')) + '</p>' +
        '<button type="button" class="iv-btn iv-alt" data-x="cambiar">Cambiar mi respuesta</button>' + (e.semi ? '' : '<button type="button" class="iv-link" data-x="otra">Confirmar a otra persona desde este teléfono</button>') + '<p class="iv-nota">Puedes cambiarla hasta el ' + esc(fecha(e.limite)) + '.</p>';
      return;
    }
    if (!abierto) {
      caja.innerHTML = '<button type="button" class="iv-btn iv-abrir" data-x="abrir" aria-expanded="false">Confirmar asistencia</button><p class="iv-nota">' + (e.semi ? 'Invitación válida para ' + (e.abierta === 1 ? 'una persona' : e.abierta + ' personas') + '. ' : '') + 'Tienes hasta el ' + esc(fecha(e.limite)) + '.</p>';
      return;
    }
    caja.innerHTML = tag + '<p class="iv-h">¿Nos acompañas?</p><label class="iv-et">Tu nombre y apellido<input type="text" data-yo maxlength="120" autocomplete="name" placeholder="Ej. Ana Pérez" value="' + esc(yo ? yo.nombre : '') + '"></label>' +
      '<div data-acs>' + (g ? g.personas.filter(function (p) { return p.origen === 'invitado' && p.asiste }).map(function (p) { return campo(p.nombre) }).join('') : '') + '</div>' +
      (e.abierta > 1 ? '<button type="button" class="iv-link" data-x="mas"></button><p class="iv-nota" style="margin-top:0">Pueden ir ' + e.abierta + ' personas como máximo, contándote a ti.</p>' : '') +
      (e.alergias ? '<label class="iv-et" style="margin-top:.9rem">Alergias o dieta especial (opcional)<input type="text" data-aler maxlength="200" autocomplete="off" placeholder="Ej. maní, mariscos, vegetariano" value="' + esc(yo && yo.alergia || '') + '"></label>' : '') +
      '<textarea data-f="msg" maxlength="500" aria-label="Mensaje" placeholder="' + esc(txt('placeholder', 'Déjales un mensaje (opcional)')) + '">' + esc(g && g.mensaje || '') + '</textarea>' +
      '<button type="button" class="iv-btn" data-x="si">Sí, asistiré</button><button type="button" class="iv-btn iv-alt" data-x="no">No podré asistir</button><p class="iv-err" role="alert"></p>';
    tope();
  }
  function enviarLibre(si) {
    var err = caja.querySelector('.iv-err'), yo = caja.querySelector('[data-yo]'), nom = yo.value.trim().replace(/\s+/g, ' '), acs = si ? Array.prototype.slice.call(caja.querySelectorAll('[data-ac]')) : []; err.textContent = '';
    function para(m, i) { err.textContent = m; i.focus() }
    if (nom.length < 2) return para('Escribe tu nombre y apellido.', yo);
    if (nom.indexOf(' ') < 0 && dudo !== nom) { dudo = nom; return para('Agrega tu apellido para que los anfitriones sepan quién eres. Si está bien así, toca otra vez.', yo) }
    var junto = [yo].concat(acs).filter(function (i) { return /\s(y|e|&|\+)\s|[,&+]/i.test(i.value.trim()) && dudo !== i.value })[0];
    if (junto) { dudo = junto.value; return para('Escribe una sola persona en cada espacio' + (plan.evento.abierta > 1 ? ' y agrega a las demás aparte' : '') + '. Si es un solo nombre, toca otra vez.', junto) }
    var vacio = acs.filter(function (i) { return !i.value.trim() })[0]; if (vacio) return para('Escribe el nombre de tu acompañante, o quítalo con la ×.', vacio);
    var ac = acs.map(function (i) { return i.value.trim() }), msg = caja.querySelector('[data-f=msg]').value.trim() || null, al = caja.querySelector('[data-aler]'), bs = caja.querySelectorAll('button');
    al = al ? al.value.trim() : null; bs.forEach(function (y) { y.disabled = true });
    // el código se guarda antes de enviar: si se cae el internet, el segundo intento no duplica la respuesta
    if (!mio) { mio = azar(); if (!ejemplo) guardado(mio) }
    (ejemplo ? Promise.resolve({ evento: plan.evento, invitado: { lugares: 1 + ac.length, mensaje: msg, respondio: true, personas: [{ id: 'y', nombre: nom, origen: 'anfitrion', asiste: si, alergia: al }].concat(ac.map(function (n, k) { return { id: 'a' + k, nombre: n, origen: 'invitado', asiste: true } })) } })
      : rpc('iv2_confirmar_abierta', { p_repo: REPO, p_codigo: mio, p_asiste: si, p_nombre: nom, p_acomp: ac, p_mensaje: msg, p_alergia: al, p_enlace: PASE || null })).then(function (r) {
      plan = r; g = r.invitado; aviso = true; dudo = ''; pintar(); caja.scrollIntoView({ block: 'center', behavior: 'smooth' });
      emit('invitavale:respondido', { asiste: si });
    }).catch(function (m) {
      bs.forEach(function (y) { y.disabled = false });
      if (/tiempo para confirmar/i.test(m.message)) { plan.evento.vencida = true; pintar() } else err.textContent = m.message;
    });
  }

  function pintar() { dibujar(); ponMesa() }
  function dibujar() {
    if (!caja) return;
    if (libre) return pintarLibre();
    var tag = ejemplo ? '<span class="iv-ej">Ejemplo: lo que marques no se guarda</span>' : '';
    if (g.vencida) {
      caja.innerHTML = '<div class="iv-caja">' + (g.respondio
        ? '<p class="iv-h" style="margin-top:0">' + esc(respuesta()) + '</p><p class="iv-sub">La fecha para hacer cambios fue el ' + esc(fecha(g.limite)) + '. Si necesitas cambiar algo, escríbeles a los anfitriones.</p>'
        : '<p class="iv-h" style="margin-top:0">El tiempo para confirmar ya pasó</p><p class="iv-sub">La fecha límite fue el ' + esc(fecha(g.limite)) + '. Si aún quieres asistir, escríbeles a los anfitriones.</p>') + '</div>';
      return;
    }
    if (aviso) {
      var si = g.personas.some(function (p) { return p.asiste });
      caja.innerHTML = tag + '<p class="iv-h" role="status">' + esc(si ? txt('gracias', '¡Gracias por confirmar!') : txt('gracias-no', 'Gracias por avisarnos')) + '</p>' +
        '<p class="iv-sub">' + esc(si ? respuesta() : txt('extrano', 'Les vamos a extrañar.')) + '</p>' +
        '<button type="button" class="iv-btn iv-alt" data-x="cambiar">Cambiar mi respuesta</button><p class="iv-nota">Puedes cambiarla hasta el ' + esc(fecha(g.limite)) + '.</p>';
      return;
    }
    // cerrada: solo el botón; las opciones aparecen al tocarlo
    if (!abierto) {
      caja.innerHTML = '<button type="button" class="iv-btn iv-abrir" data-x="abrir" aria-expanded="false">Confirmar asistencia</button><p class="iv-nota">Tienes hasta el ' + esc(fecha(g.limite)) + '.</p>';
      return;
    }
    var fijos = g.personas.filter(function (p) { return p.origen === 'anfitrion' }), puestos = g.personas.filter(function (p) { return p.origen === 'invitado' });
    var libres = Math.max(0, g.lugares - fijos.length), uno = g.lugares === 1, h = '';
    fijos.forEach(function (p) {
      h += '<label class="iv-persona"><input type="checkbox" data-p="' + esc(p.id) + '"' + (g.respondio && !p.asiste ? '' : ' checked') + '><span>' + esc(p.nombre) + '</span></label>';
    });
    for (var k = 0; k < libres; k++) {
      var pu = puestos[k] && puestos[k].asiste ? puestos[k].nombre : '';
      // con nombres del anfitrión, cada lugar que sobra es una casilla: así nadie lo deja vacío sin darse cuenta
      if (fijos.length) h += '<label class="iv-persona"><input type="checkbox" data-s="' + k + '"' + (pu ? ' checked' : '') + '><span>' + (g.tipo === 'persona' ? (k ? 'Llevaré otro acompañante' : 'Llevaré un acompañante') : (k ? 'También irá otra persona más' : 'También irá otra persona')) + '</span></label>';
      var et = fijos.length ? (g.tipo === 'persona' ? 'Nombre del acompañante' : 'Nombre de otra persona') + (libres > 1 ? ' ' + (k + 1) : '') : 'Nombre de la persona ' + (k + 1);
      h += '<input type="text" data-n="' + k + '" maxlength="120" autocomplete="off" aria-label="' + et + '" placeholder="' + et + '" value="' + esc(pu) + '"' + (fijos.length && !pu ? ' hidden' : '') + '>';
    }
    caja.innerHTML = tag + (nota ? '<div class="iv-caja" role="status"><p>' + esc(nota) + '</p></div>' : '') + '<p class="iv-sub">Hemos reservado ' + lug(g.lugares) + ' ' + para() + '. Confirma antes de que termine el ' + esc(fecha(g.limite)) + '.</p>' +
      (g.respondio ? '<div class="iv-caja"><p>' + esc(respuesta()) + '</p></div>' : '') +
      '<p class="iv-h">' + (uno ? '¿Nos acompañas?' : '¿Quiénes asistirán?') + '</p><div class="iv-lista">' + h + '</div>' +
      (libres && !fijos.length ? '<p class="iv-nota">Escribe el nombre de cada persona que asistirá. Solo contamos los nombres que escribas.</p>' : '') +
      (plan.evento && plan.evento.alergias ? '<div class="iv-al"><label class="iv-persona"><input type="checkbox" data-al' + (g.personas.some(function (p) { return p.asiste && p.alergia }) ? ' checked' : '') + '><span>Alguien tiene alergias o una dieta especial (opcional)</span></label><div data-als></div></div>' : '') +
      '<textarea data-f="msg" maxlength="500" aria-label="Mensaje" placeholder="' + esc(txt('placeholder', 'Déjales un mensaje (opcional)')) + '">' + esc(g.mensaje || '') + '</textarea>' +
      '<button type="button" class="iv-btn" data-x="si">Enviar mi respuesta</button>' +
      '<button type="button" class="iv-btn iv-alt" data-x="no">' + (uno ? 'No podré asistir' : 'Ninguno podrá asistir') + '</button><p class="iv-err" role="alert"></p>';
    alergias();
  }

  /* quiénes van según lo marcado ahora mismo: k = id de la persona o "n0", "n1"... para los que se escriben */
  function yendo() {
    var l = [];
    caja.querySelectorAll('[data-p]:checked').forEach(function (i) { l.push({ k: i.getAttribute('data-p'), n: i.parentNode.textContent.trim() }) });
    caja.querySelectorAll('[data-n]:not([hidden])').forEach(function (i) { if (i.value.trim()) l.push({ k: 'n' + i.getAttribute('data-n'), n: i.value.trim(), nuevo: true }) });
    return l;
  }
  var escrito = {};
  function alergias() {
    var z = caja.querySelector('[data-als]'); if (!z) return;
    z.querySelectorAll('[data-a]').forEach(function (i) { escrito[i.getAttribute('data-a')] = i.value });
    if (!caja.querySelector('[data-al]').checked) { z.innerHTML = ''; return }
    var l = yendo(), pn = g.personas.filter(function (p) { return p.origen === 'invitado' });
    z.innerHTML = l.length ? l.map(function (p) {
      var v = escrito[p.k]; if (v == null) { var o = p.nuevo ? pn[+p.k.slice(1)] : g.personas.filter(function (y) { return y.id === p.k })[0]; v = o && o.alergia || '' }
      return '<label class="iv-et">' + esc(p.n) + '<input type="text" data-a="' + esc(p.k) + '" maxlength="200" autocomplete="off" placeholder="Ej. maní, mariscos, vegetariano" value="' + esc(v) + '"></label>';
    }).join('') : '<p class="iv-nota">Primero marca quiénes asistirán.</p>';
  }
  function cambio(e) {
    var s = e.target.getAttribute('data-s');
    if (s != null) { var i = caja.querySelector('[data-n="' + s + '"]'); i.hidden = !e.target.checked; if (e.target.checked) i.focus(); else i.value = '' }
    if (!e.target.hasAttribute('data-a') && !e.target.matches('textarea')) alergias();
  }

  function clic(e) {
    var b = e.target.closest('button[data-x]'); if (!b) return;
    var x = b.getAttribute('data-x');
    if (x === 'mas') { caja.querySelector('[data-acs]').insertAdjacentHTML('beforeend', campo('')); tope(); var ul = caja.querySelectorAll('[data-ac]'); ul[ul.length - 1].focus(); return }
    if (x === 'menos') { b.parentNode.remove(); tope(); return }
    if (x === 'otra') { mio = ''; g = null; x = 'abrir' }
    if (x === 'cambiar' || x === 'abrir') {
      aviso = false; abierto = true; pintar(); caja.classList.add('iv-entra');
      var t = caja.querySelector('.iv-h'); t.tabIndex = -1; t.focus({ preventScroll: true });
      if (caja.getBoundingClientRect().top < 0 || x === 'abrir') caja.scrollIntoView({ block: 'start', behavior: 'smooth' });
      return;
    }
    if (libre) return enviarLibre(x === 'si');
    var err = caja.querySelector('.iv-err'), van = [], nuevos = []; err.textContent = '';
    if (x === 'si') {
      caja.querySelectorAll('[data-p]:checked').forEach(function (i) { van.push(i.getAttribute('data-p')) });
      var falta = Array.prototype.filter.call(caja.querySelectorAll('[data-s]:checked'), function (i) { return !caja.querySelector('[data-n="' + i.getAttribute('data-s') + '"]').value.trim() })[0];
      if (falta) { err.textContent = 'Escribe el nombre de tu acompañante, o quita la marca si irá una persona menos.'; caja.querySelector('[data-n="' + falta.getAttribute('data-s') + '"]').focus(); return }
      alergias(); var con = {}, conN = [];
      caja.querySelectorAll('[data-a]').forEach(function (i) { con[i.getAttribute('data-a')] = i.value.trim() });
      yendo().forEach(function (p) { if (p.nuevo) { nuevos.push(p.n); conN.push(con[p.k] || '') } });
      if (!van.length && !nuevos.length) { err.textContent = caja.querySelector('[data-p]') ? 'Marca al menos una persona, o toca “' + caja.querySelector('[data-x=no]').textContent + '”.' : 'Escribe al menos un nombre.'; return }
    }
    var msg = caja.querySelector('[data-f=msg]').value.trim() || null, bs = caja.querySelectorAll('button');
    bs.forEach(function (y) { y.disabled = true });
    var p = ejemplo ? Promise.resolve({ invitado: Object.assign({}, g, { respondio: true, mensaje: msg, personas: g.personas.filter(function (y) { return y.origen === 'anfitrion' })
        .map(function (y) { return Object.assign({}, y, { asiste: van.indexOf(y.id) > -1, alergia: (con || {})[y.id] }) }).concat(nuevos.map(function (n, k) { return { id: 'n' + k, nombre: n, origen: 'invitado', asiste: true, alergia: conN[k] } })) }) })
      : rpc('iv2_confirmar', { p_repo: REPO, p_codigo: COD, p_van: van, p_nuevos: nuevos, p_mensaje: msg, p_version: g.version, p_alergias: con || {}, p_alergias_nuevos: conN || [] });
    p.then(function (r) {
      g = r.invitado; nota = ''; escrito = {}; aviso = true; pintar();
      caja.scrollIntoView({ block: 'center', behavior: 'smooth' });
      emit('invitavale:respondido', { asiste: x === 'si' });
    }).catch(function (m) {
      bs.forEach(function (y) { y.disabled = false });
      if (m.message.indexOf('CAMBIO|') === 0) return rpc('iv2_abrir', { p_repo: REPO, p_codigo: COD }).then(function (r) {
        g = r.invitado; if (!g) return location.reload();
        nota = g.respondio ? 'Alguien de esta invitación ya respondió. Esto es lo que quedó guardado: revísalo y confirma de nuevo solo si quieres cambiarlo.' : 'Los anfitriones cambiaron esta invitación. Revisa cómo quedó y confirma.';
        escrito = {}; abierto = true; aviso = false; rellenar(); pintar(); caja.scrollIntoView({ block: 'start', behavior: 'smooth' });
      }).catch(function (x) { err.textContent = x.message });
      // si la fecha venció con la página abierta, se muestra el aviso completo
      if (/tiempo para confirmar/i.test(m.message)) { g.vencida = true; pintar() } else err.textContent = m.message;
    });
  }

  function iniciar() {
    caja = document.getElementById('iv-confirmar');
    if (caja) { css(); caja.addEventListener('click', clic); caja.addEventListener('change', cambio); caja.innerHTML = '<p class="iv-sub">Cargando…</p>' }
    // quien ya abrió su enlace en este teléfono puede volver por el enlace corto
    try { PASE = PASE || localStorage.getItem(MIA + ':pase') || '' } catch (e) {}
    return rpc('iv2_abrir', { p_repo: REPO, p_codigo: COD || guardado(), p_enlace: PASE || null }).then(function (d) {
      if (d.evento && d.evento.semi && d.evento.enlace_ok) try { localStorage.setItem(MIA + ':pase', PASE) } catch (e) {}
      plan = d; g = d.invitado; libre = !!(d.evento && d.evento.abierta);
      if (!libre && !COD) g = null; // lo guardado en el teléfono solo vale para la confirmación abierta
      if (libre) {
        ejemplo = !!d.evento.plantilla; if (ejemplo) g = null;
        mio = g ? COD || guardado() : ''; if (!g && !COD) guardado(null);
        if (ejemplo && !d.evento.limite) { var z = new Date(Date.now() + 15 * 864e5); d.evento.limite = z.getFullYear() + '-' + ('0' + (z.getMonth() + 1)).slice(-2) + '-' + ('0' + z.getDate()).slice(-2) }
      } else if (g) { if (!q.has('prev')) rpc('iv2_vista', { p_repo: REPO, p_codigo: COD }).catch(function () {}) }
      else if (!COD && d.evento && d.evento.plantilla) {
        ejemplo = true;
        var f = new Date(Date.now() + 15 * 864e5);
        g = { tipo: 'familia', nombre: 'Familia Pérez', lugares: 4, vencida: false, respondio: false, limite: f.getFullYear() + '-' + ('0' + (f.getMonth() + 1)).slice(-2) + '-' + ('0' + f.getDate()).slice(-2),
          personas: ['Juan Pérez', 'María Gómez', 'Luis Pérez'].map(function (n, k) { return { id: 'e' + k, nombre: n, origen: 'anfitrion', asiste: null } }) };
      }
      if (caja && caja.hasAttribute('data-abierto')) abierto = true; // va dentro de una ventana que ya abrió un botón
      if (g && g.respondio) aviso = true; // ya respondió: se ve su respuesta y el botón para cambiarla
      rellenar();
      if (caja) { if (g || libre) pintar(); else if (!d.evento) mensaje('La confirmación todavía no está disponible', 'Vuelve a abrir la invitación más tarde o escríbeles a los anfitriones.'); else if (COD) mensaje('Este enlace no es válido', 'Puede que esté incompleto. Pídeles a los anfitriones que te lo envíen otra vez.'); else mensaje('Confirma con tu enlace personal', 'Abre la invitación desde el enlace que te enviaron los anfitriones para confirmar.') }
      if (!caja && g) ponMesa();
      emit('invitavale:listo', ejemplo || libre ? null : g);
      return ejemplo || libre ? null : g;
    }).catch(function (e) {
      rellenar(); emit('invitavale:listo', null);
      if (caja) { mensaje('No pudimos cargar la confirmación', e.message); caja.insertAdjacentHTML('beforeend', '<button type="button" class="iv-btn iv-alt" onclick="location.reload()">Intentar de nuevo</button>') }
      return null;
    });
  }

  window.Invitavale = { rpc: rpc, get invitado() { return ejemplo || libre ? null : g }, get repo() { return REPO }, listo: null };
  window.Invitavale.listo = document.readyState === 'loading' ? new Promise(function (ok) { document.addEventListener('DOMContentLoaded', function () { iniciar().then(ok) }) }) : iniciar();
})();
