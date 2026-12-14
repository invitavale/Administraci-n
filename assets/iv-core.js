/* Invitavale · núcleo compartido: conexión, utilidades, animación y datos de ejemplo */
(function () {
const SB_URL = 'https://nsujtmfmyoeibbvwkzez.supabase.co';
const SB_KEY = 'sb_publishable_vngm39TRXt50jchjL2_gGQ_kZIl_n_P';
const FORCE_DEMO = false;

const q = new URLSearchParams(location.search);
const DEMO = FORCE_DEMO || q.has('demo');
const $ = id => document.getElementById(id);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const store = {
  get(k) { try { return localStorage.getItem(k) } catch (e) { return null } },
  set(k, v) { try { localStorage.setItem(k, v) } catch (e) {} },
  del(k) { try { localStorage.removeItem(k) } catch (e) {} }
};

/* ---------- conexión ---------- */
async function rpc(fn, args) {
  if (DEMO) return demoRpc(fn, args);
  const r = await fetch(`${SB_URL}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: SB_KEY, 'Content-Type': 'application/json' }, body: JSON.stringify(args) });
  const t = await r.text(); let d = null; try { d = t ? JSON.parse(t) : null } catch (e) {}
  if (!r.ok) throw new Error((d && d.message) || 'No se pudo conectar. Revisa tu internet.');
  return d;
}

/* ---------- textos y fechas ---------- */
const lug = n => n + ' ' + (n === 1 ? 'lugar' : 'lugares');
const veces = n => n + ' ' + (n === 1 ? 'vez' : 'veces');
function hace(d) { if (!d) return ''; const s = (Date.now() - new Date(d)) / 1000; if (s < 60) return 'hace un momento'; const m = s / 60; if (m < 60) return `hace ${Math.floor(m)} min`; const h = m / 60; if (h < 24) return `hace ${Math.floor(h)} h`; const dd = h / 24; if (dd < 2) return 'ayer'; if (dd < 30) return `hace ${Math.floor(dd)} días`; return new Date(d).toLocaleDateString('es-DO', { day: 'numeric', month: 'short' }) }
const fmtFecha = d => d ? new Date(d).toLocaleDateString('es-DO', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' }) : '';
const fmtHora = d => d ? new Date(d).toLocaleTimeString('es-DO', { hour: 'numeric', minute: '2-digit' }) : '';
const dia = s => s ? new Date(s + 'T12:00:00').toLocaleDateString('es-DO', { day: 'numeric', month: 'long' }) : '';
const telFmt = t => { const p = (t || '').replace(/\D/g, ''); return p.length === 10 ? p.replace(/(\d{3})(\d{3})(\d{4})/, '$1-$2-$3') : (t || '') };
const telWa = t => { const p = (t || '').replace(/\D/g, ''); return p.length === 10 ? '1' + p : p };
async function copiar(t) { try { await navigator.clipboard.writeText(t) } catch (e) { const i = document.createElement('textarea'); i.value = t; document.body.appendChild(i); i.select(); try { document.execCommand('copy') } catch (_) {} i.remove() } toast('Enlace copiado') }

const ICON = {
  copy: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><rect x="9" y="9" width="12" height="12" rx="2"/><path d="M5 15V5a2 2 0 0 1 2-2h10"/></svg>',
  wa: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 2a10 10 0 0 0-8.6 15.1L2 22l5-1.3A10 10 0 1 0 12 2Zm0 18.2a8.2 8.2 0 0 1-4.2-1.1l-.3-.2-3 .8.8-2.9-.2-.3A8.2 8.2 0 1 1 12 20.2Zm4.5-6.1c-.2-.1-1.5-.7-1.7-.8s-.4-.1-.6.1-.7.8-.8 1-.3.2-.5.1a6.7 6.7 0 0 1-3.3-2.9c-.2-.4.2-.4.7-1.3a.5.5 0 0 0 0-.5l-.8-1.8c-.2-.5-.4-.4-.6-.4h-.5a1 1 0 0 0-.7.3 3 3 0 0 0-.9 2.2 5.2 5.2 0 0 0 1.1 2.7 11.9 11.9 0 0 0 4.6 4c1.7.7 2.3.8 3.2.7a2.7 2.7 0 0 0 1.8-1.3 2.2 2.2 0 0 0 .1-1.3c0-.1-.2-.2-.5-.3Z"/></svg>',
  edit: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/></svg>',
  del: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6"/></svg>',
  ext: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M14 4h6v6M20 4l-9 9M19 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1h5"/></svg>'
};

/* ---------- movimiento (GSAP + ScrollTrigger + Lenis) ----------
   Estilo: suave, elegante, sin rebotes. power3/power4.out, revelados de 0.75–1.1 s,
   escalonado de 0.05–0.1 s. Si GSAP no carga o la persona prefiere menos movimiento,
   todo se muestra sin animar. */
const G = window.gsap;
const REDUCE = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
const FINE = window.matchMedia('(pointer: fine)').matches;
const MOTION = !!G && !REDUCE;
const html = document.documentElement;
if (MOTION) {
  html.classList.add('has-motion');
  if (window.ScrollTrigger) G.registerPlugin(window.ScrollTrigger);
  G.defaults({ ease: 'power3.out', duration: 0.85 });
  // red de seguridad: si algo falla, nada se queda oculto
  setTimeout(() => G.set('[data-fx]', { autoAlpha: 1 }), 3500);
  if (window.Lenis && FINE) {
    const lenis = new window.Lenis({ lerp: 0.09, smoothWheel: true, wheelMultiplier: 0.9 });
    if (window.ScrollTrigger) lenis.on('scroll', window.ScrollTrigger.update);
    G.ticker.add(t => lenis.raf(t * 1000));
    G.ticker.lagSmoothing(0);
  }
}

const fx = {
  on: MOTION,
  /* parte un título en palabras con máscara */
  words(el) {
    if (!el || el.dataset.split === el.textContent) return el ? el.querySelectorAll('.w') : [];
    const text = el.textContent; el.setAttribute('aria-label', text); el.textContent = '';
    text.split(/(\s+)/).forEach(p => {
      if (!p.trim()) { el.appendChild(document.createTextNode(p)); return }
      const m = document.createElement('span'), w = document.createElement('span');
      m.className = 'w-mask'; m.setAttribute('aria-hidden', 'true'); w.className = 'w'; w.textContent = p;
      m.appendChild(w); el.appendChild(m);
    });
    el.dataset.split = text;
    return el.querySelectorAll('.w');
  },
  show(sel) { if (MOTION) G.set(sel, { autoAlpha: 1 }) },
  /* entrada de una vista: título por palabras, luego lo demás en orden de lectura */
  intro(root) {
    if (!root) return;
    if (!MOTION) { if (G) G.set(root.querySelectorAll('[data-fx]'), { autoAlpha: 1 }); return }
    const items = [...root.querySelectorAll('[data-fx]')];
    G.set(items, { autoAlpha: 1 });
    const tl = G.timeline({ defaults: { ease: 'power4.out' } });
    items.forEach((el, i) => {
      const at = i === 0 ? 0 : '<0.08';
      if (el.dataset.fx === 'words') tl.fromTo(fx.words(el), { yPercent: 110, autoAlpha: 0 }, { yPercent: 0, autoAlpha: 1, duration: 1, stagger: 0.055 }, at);
      else if (el.dataset.fx === 'kids') tl.fromTo(el.children, { y: 22, autoAlpha: 0 }, { y: 0, autoAlpha: 1, duration: 0.8, stagger: 0.07 }, at);
      else tl.fromTo(el, { y: 28, autoAlpha: 0, filter: 'blur(6px)' }, { y: 0, autoAlpha: 1, filter: 'blur(0px)', duration: 0.95, clearProps: 'filter' }, at);
    });
    return tl;
  },
  /* número que sube hasta su valor */
  num(el, to) {
    if (!el) return; to = +to || 0;
    if (!MOTION) { el.textContent = to; el._v = to; return }
    const o = { v: el._v || 0 }; el._v = to;
    G.to(o, { v: to, duration: 1.1, ease: 'power3.out', onUpdate: () => el.textContent = Math.round(o.v) });
  },
  /* barra: cada tramo crece hasta su ancho */
  bar(segs) {
    segs.forEach(s => { const w = s.dataset.w + '%'; if (!MOTION) { s.style.width = w; return } G.to(s, { width: w, duration: 1.1, ease: 'power3.out' }) });
  },
  /* filas: entran escalonadas; las que están más abajo, al llegar con el scroll */
  rows(list, animar) {
    const rows = list.querySelectorAll('.row, .ev');
    if (!MOTION || !animar) { if (G) G.set(rows, { autoAlpha: 1, y: 0 }); return }
    if (fx._batch) fx._batch.forEach(t => t.kill());
    G.set(rows, { autoAlpha: 0, y: 24 });
    if (window.ScrollTrigger) {
      fx._batch = window.ScrollTrigger.batch(rows, {
        start: 'top bottom', once: true,
        onEnter: b => G.to(b, { autoAlpha: 1, y: 0, duration: 0.75, ease: 'power4.out', stagger: 0.06, overwrite: true })
      });
      window.ScrollTrigger.refresh();
    } else G.to(rows, { autoAlpha: 1, y: 0, stagger: 0.05, duration: 0.7 });
  },
  /* salida rápida antes de cambiar el contenido de la lista */
  async out(el) { if (!MOTION) return; await G.to(el, { autoAlpha: 0, y: 8, duration: 0.18, ease: 'power2.in' }); G.set(el, { autoAlpha: 1, y: 0 }) },
  pop(el) { if (MOTION && el) G.fromTo(el, { y: 16, autoAlpha: 0, scale: 0.98 }, { y: 0, autoAlpha: 1, scale: 1, duration: 0.7, ease: 'power4.out' }) },
  glow(el) { if (!el) return; el.classList.add('nuevo'); if (MOTION) G.fromTo(el, { backgroundColor: 'rgba(29,148,97,.22)' }, { backgroundColor: 'rgba(29,148,97,0)', duration: 2.6, delay: 0.4, ease: 'power2.inOut', onComplete: () => { el.classList.remove('nuevo'); G.set(el, { clearProps: 'backgroundColor' }) } }); else setTimeout(() => el.classList.remove('nuevo'), 2500) },
  /* botones que siguen un poco al puntero (solo con mouse) */
  magnetic(root) {
    if (!MOTION || !FINE) return;
    (root || document).querySelectorAll('[data-magnetic]:not([data-mg])').forEach(el => {
      el.dataset.mg = '1';
      const k = +(el.dataset.magnetic || 0.18), xTo = G.quickTo(el, 'x', { duration: 0.45, ease: 'power3.out' }), yTo = G.quickTo(el, 'y', { duration: 0.45, ease: 'power3.out' });
      el.addEventListener('pointermove', e => { const r = el.getBoundingClientRect(); xTo((e.clientX - r.left - r.width / 2) * k); yTo((e.clientY - r.top - r.height / 2) * k) });
      el.addEventListener('pointerleave', () => { xTo(0); yTo(0) });
    });
  },
  /* pastilla que se desliza entre las pestañas */
  seg(seg, btn, inst) {
    const bg = seg.querySelector('.pill-bg'); if (!bg || !btn) return;
    const v = { x: btn.offsetLeft - 4, width: btn.offsetWidth };
    if (!MOTION || inst) G ? G.set(bg, v) : Object.assign(bg.style, { transform: `translateX(${v.x}px)`, width: v.width + 'px' });
    else G.to(bg, { ...v, duration: 0.55, ease: 'power3.out' });
  }
};

/* ---------- aviso y ventana ---------- */
let tTimer;
function toast(m) {
  const t = $('toast'); if (!t) return; t.textContent = m; clearTimeout(tTimer);
  if (MOTION) { G.killTweensOf(t); G.fromTo(t, { autoAlpha: 0, y: 16 }, { autoAlpha: 1, y: 0, duration: 0.45, ease: 'power3.out' }); tTimer = setTimeout(() => G.to(t, { autoAlpha: 0, y: 10, duration: 0.35, ease: 'power2.in' }), 2300) }
  else { t.classList.add('on'); tTimer = setTimeout(() => t.classList.remove('on'), 2300) }
}
function cerrarModal() {
  const m = $('modal'), b = $('mbox'); if (m.hidden) return;
  if (MOTION) G.timeline({ onComplete: () => m.hidden = true }).to(b, { y: 16, autoAlpha: 0, scale: 0.98, duration: 0.25, ease: 'power2.in' }).to(m, { autoAlpha: 0, duration: 0.2 }, '<0.05');
  else m.hidden = true;
}
function modal(htmlStr, onOk) {
  const m = $('modal'), b = $('mbox'); b.innerHTML = htmlStr; m.hidden = false;
  if (MOTION) G.timeline().fromTo(m, { autoAlpha: 0 }, { autoAlpha: 1, duration: 0.3, ease: 'power2.out' }).fromTo(b, { y: 28, autoAlpha: 0, scale: 0.97 }, { y: 0, autoAlpha: 1, scale: 1, duration: 0.6, ease: 'power4.out' }, '<0.05');
  const f = b.querySelector('input,textarea'); (f || b.querySelector('button')) && setTimeout(() => (f || b.querySelector('button')).focus(), 60);
  b.querySelectorAll('[data-x]').forEach(x => x.onclick = cerrarModal);
  const ok = b.querySelector('[data-ok]');
  if (ok) ok.onclick = async () => { ok.disabled = true; try { await onOk(); cerrarModal() } catch (e) { toast(e.message) } ok.disabled = false };
}
document.addEventListener('click', e => { if (e.target.id === 'modal') cerrarModal() });
document.addEventListener('keydown', e => { if (e.key === 'Escape') cerrarModal() });

/* ---------- datos de ejemplo (solo vista previa) ---------- */
let demoRpc = null;
if (DEMO) {
  const H = h => new Date(Date.now() - h * 36e5).toISOString();
  const F = d => new Date(Date.now() + d * 864e5).toISOString();
  const day = d => new Date(Date.now() + d * 864e5).toISOString().slice(0, 10);
  let n = 0; const uid = () => 'd' + (++n); const cod = () => Math.random().toString(16).slice(2, 10);
  const RET = '— Retirado de la lista —';
  const M = (nombre, asiste = null, vistas = 0, hv = 0) => ({ id: uid(), nombre, asiste, vistas, ultima_vista: vistas ? H(hv) : null });
  const Gs = (nombre, pases, tel, o = {}) => ({ id: uid(), codigo: cod(), nombre, pases, telefono: tel, creado: H(o.c ?? 300), vistas: o.v || 0, ultima_vista: o.v ? H(o.hv ?? 5) : null, asiste: o.a ?? null, cantidad: o.n ?? null, mensaje: o.msg || null, respondido_at: o.a != null ? H(o.hr ?? 4) : null, miembros: o.m || [] });
  const R = (categoria, nombre, quien, h) => ({ id: uid(), nombre, categoria, quien: quien || null, at: quien ? H(h || 10) : null });
  const V = (nombre, equipo, h) => ({ id: nombre.toLowerCase(), nombre, equipo, fecha: H(h) });
  const E = {
    'boda-laura-andres': {
      ev: { event: 'boda-laura-andres', titulo: 'Boda de Laura & Andrés', tipo: 'boda', estado: 'lista', fecha_evento: '2027-01-23T18:00:00-04:00', lugar: 'Salón Las Palmas, Santo Domingo', url_invitacion: 'https://invitavale.com/Boda-Laura-Andres/', fecha_limite: '2027-01-10', regalos_ref: 'boda-laura-andres', regalos_sistema: 'gift', modulo_invitados: true, modulo_votos: false },
      inv: [
        Gs('Gabriel & Nicole', 2, '8295550142', { c: .3 }),
        Gs('Familia Peña Almonte', 5, '8095550188', { c: 20, v: 2, hv: 3, m: [M('José Peña', null, 1, 3), M('María Almonte', null, 1, 26), M('Kevin Peña'), M('Yeidy Peña'), M('Abuela Rosa')] }),
        Gs('Familia Méndez Rosario', 4, '8095550110', { c: 70, v: 5, hv: 1, a: true, n: 3, hr: 1, msg: '¡Qué alegría! Allí estaremos los tres. Luis está de viaje, pero les manda un abrazo.', m: [M('Ramón Méndez', true, 2, 1), M('Carmen Rosario', true, 1, 30), M('Luis Méndez', false, 1, 30), M('Ana Méndez', true, 1, 2)] }),
        Gs('Dra. Patricia Bencosme', 2, '8495550133', { c: 90, v: 2, hv: 20, a: true, n: 2, hr: 20, msg: 'Felicidades a los novios, no nos lo perdemos.' }),
        Gs('Junior & Yokasta', 2, '8095550174', { c: 95, v: 2, hv: 3 }),
        Gs('Tía Mercedes', 1, '8095550120', { c: 100, v: 1, hv: 48, a: true, n: 1, hr: 48 }),
        Gs('Carlos Javier Ureña', 1, '8295550165', { c: 110, v: 1, hv: 50, a: false, n: 0, hr: 50, msg: 'Estaré fuera del país esa semana. ¡Les deseo lo mejor!' }),
        Gs('Ing. Rafael Taveras y esposa', 2, '8095550199', { c: 120 }),
        Gs('Wendy Castillo', 1, '8495550107', { c: 130, v: 1, hv: 26 }),
        Gs('Los Guzmán', 3, '8095550151', { c: 140, v: 3, hv: 70, a: true, n: 3, hr: 70 }),
        Gs('Pastor Elías Frías', 2, '8095550116', { c: 150, v: 1, hv: 96, a: true, n: 1, hr: 96, msg: 'Será un honor acompañarlos. Mi esposa no podrá ir.' }),
        Gs('Maribel Santos', 1, '8295550123', { c: 160 }),
        Gs('Compañeros de trabajo de Andrés', 6, '', { c: 170, v: 4, hv: 8 }),
        Gs('Yolanda De la Cruz', 2, '8095550190', { c: 180, v: 1, hv: 120, a: false, n: 0, hr: 120 })
      ],
      regalos: [
        R('Cocina', 'Juego de ollas antiadherentes', 'Tía Mercedes', 40), R('Cocina', 'Licuadora de alta potencia', 'Familia Méndez', 20), R('Cocina', 'Freidora de aire'),
        R('Cocina', 'Vajilla para 8 personas'), R('Cocina', 'Set de cuchillos', 'Dra. Bencosme', 18), R('Cocina', 'Cafetera', RET),
        R('Hogar', 'Juego de sábanas queen', 'Los Guzmán', 60), R('Hogar', 'Toallas de baño (set de 6)'), R('Hogar', 'Aspiradora'),
        R('Hogar', 'Lámpara de mesa', 'Wendy Castillo', 5), R('Hogar', 'Espejo de pared'),
        R('Electrodomésticos', 'Microondas'), R('Electrodomésticos', 'Plancha de vapor', 'Pastor Elías Frías', 90), R('Electrodomésticos', 'Batidora de pedestal')
      ],
      votos: []
    },
    'revelacion-baby-martinez': {
      ev: { event: 'revelacion-baby-martinez', titulo: 'Revelación Baby Martínez', tipo: 'revelacion', estado: 'lista', fecha_evento: F(5), lugar: 'Casa de los abuelos, Santiago', url_invitacion: 'https://invitavale.com/Revelacion-Martinez/', fecha_limite: day(3), regalos_ref: null, modulo_invitados: true, modulo_votos: true },
      inv: [
        Gs('Abuelos Martínez', 2, '8095550201', { c: 50, v: 3, hv: 2, a: true, n: 2, hr: 2 }),
        Gs('Tía Rosa y familia', 4, '8295550202', { c: 48, v: 1, hv: 30 }),
        Gs('Padrinos Luis & Ana', 2, '8495550203', { c: 45, v: 2, hv: 6, a: true, n: 2, hr: 6, msg: '¡Team niña desde el día uno!' }),
        Gs('Compañeras de la oficina', 5, '', { c: 40 })
      ],
      regalos: [],
      votos: [V('Abuela Carmen', 'nina', 2), V('Abuelo Pedro', 'nino', 3), V('Tía Rosa', 'nino', 30), V('Padrino Luis', 'nina', 6), V('Madrina Ana', 'nina', 6), V('Primo Kelvin', 'sorpresa', 12), V('Yesenia', 'nina', 20), V('Don Rafael', 'nino', 44), V('Laura', 'nina', 50), V('Marcos', 'sorpresa', 52), V('Vecina Doña Dulce', 'nino', 70)]
    }
  };
  E['xv-sofia'] = {
    ev: { event: 'xv-sofia', titulo: 'XV años de Sofía', tipo: 'xv', estado: 'lista', fecha_evento: '2027-03-20T19:00:00-04:00', lugar: 'Salón Imperial, Santo Domingo', url_invitacion: 'https://invitavale.com/XV-Sofia/', regalos_ref: 'xv-sofia', regalos_sistema: 'gift', modulo_invitados: false, modulo_votos: false },
    inv: [], votos: [],
    regalos: [R('Belleza', 'Set de maquillaje', 'Tía Carmen', 30), R('Belleza', 'Plancha para el pelo'), R('Belleza', 'Perfume', 'Abuela Rosa', 70), R('Tecnología', 'Audífonos inalámbricos', 'Padrino Luis', 12), R('Tecnología', 'Bocina portátil'), R('Tecnología', 'Reloj inteligente'), R('Accesorios', 'Cartera'), R('Accesorios', 'Juego de pulseras', 'Prima Yeimi', 5), R('Accesorios', 'Mochila de viaje')]
  };
  const otros = [
    { event: 'xv-camila', titulo: 'XV años de Camila', tipo: 'xv', estado: 'lista', fecha_evento: '2027-02-13T19:00:00-04:00', fecha_invitacion: '2027-02-20T19:00:00-04:00', lugar: 'Hotel El Embajador', url_invitacion: 'https://invitavale.com/XV-Camila/', fecha_limite: '2027-02-01', regalos_ref: 'xv-camila', regalos_sistema: 'gift', invitados: 48, confirmados: 21 },
    { event: 'boda-maria-jose', titulo: 'Boda de María & José', tipo: 'boda', estado: 'borrador', fecha_evento: '2026-01-15T17:30:00-04:00', lugar: 'Jardín Botánico, Santo Domingo', url_invitacion: 'https://invitavale.com/Boda-Maria-Jose/', regalos_ref: null, invitados: 0, confirmados: 0 },
    { event: 'boda-kevin-sara', titulo: 'Boda de Kevin & Sara', tipo: 'boda', estado: 'lista', fecha_evento: H(26 * 24), lugar: 'Hotel Hodelpa, Santiago', url_invitacion: 'https://invitavale.com/Boda-Kevin-Sara/', regalos_ref: 'boda-kevin-sara', regalos_sistema: 'gift', invitados: 62, confirmados: 55 },
    { event: 'xv-dayana', titulo: 'XV años de Dayana', tipo: 'xv', estado: 'borrado', fecha_evento: H(70 * 24), borrado_at: H(36 * 24), lugar: 'Salón Imperial', url_invitacion: 'https://invitavale.com/XV-Dayana/', resumen: { invitaciones: 54, personas_confirmadas: 131, vistas: 210, regalos_tomados: 18, votos: 0 }, invitados: 0, confirmados: 0 }
  ];
  const mesas = [{ ref: 'boda-laura-andres', sistema: 'gift', items: 14, usado_por: 'boda-laura-andres' }, { ref: 'xv-camila', sistema: 'gift', items: 25, usado_por: 'xv-camila' }, { ref: 'xv-sofia', sistema: 'gift', items: 9, usado_por: 'xv-sofia' }, { ref: 'boda-kevin-sara', sistema: 'gift', items: 30, usado_por: 'boda-kevin-sara' }, { ref: 'boda-lista', sistema: 'gift', items: 20, usado_por: null }, { ref: 'baby-shower-2', sistema: 'regalos', items: 54, usado_por: null }];
  const borrado = e => { if (e.estado !== 'lista' || !e.fecha_evento) return null; const d = new Date(e.fecha_evento); d.setDate(d.getDate() + 30); let s = d.toISOString().slice(0, 10); if (e.borrado_pospuesto_hasta && e.borrado_pospuesto_hasta > s) s = e.borrado_pospuesto_hasta; return s };
  const evOut = e => ({ ...e, fecha_borrado: borrado(e), modulos: { invitados: e.modulo_invitados !== false, regalos: !!e.regalos_ref, revelacion: e.modulo_votos ?? e.tipo === 'revelacion' } });
  const X = ev => { const x = E[ev]; if (!x) throw new Error('En la vista previa este evento no tiene lista de ejemplo'); return x };
  const find = c => { for (const k in E) { const g = E[k].inv.find(g => g.codigo === c); if (g) return g } };
  const clone = o => JSON.parse(JSON.stringify(o));
  const wait = v => new Promise(r => setTimeout(() => r(clone(v)), 140));
  const allEvents = () => [...Object.values(E).map(x => ({ ...x.ev, invitados: x.inv.length, confirmados: x.inv.filter(g => g.asiste).length, ultima_actividad: H(1) })), ...otros].map(evOut);
  demoRpc = async (fn, a) => {
    const now = new Date().toISOString();
    switch (fn) {
      case 'rsvp_cli_panel': { const x = X(a.p_event); return wait({ evento: evOut(x.ev), invitados: x.inv, respuestas_sin_link: [] }) }
      case 'rsvp_cli_agregar': { const x = X(a.p_event); const m = (a.p_miembros || []).map(v => M(v)); const g = Gs(a.p_nombre, Math.max(m.length, a.p_pases || 1), (a.p_telefono || '').replace(/\D/g, ''), { c: 0, m }); x.inv.unshift(g); return wait({ id: g.id, codigo: g.codigo }) }
      case 'rsvp_cli_editar': { const g = X(a.p_event).inv.find(v => v.id === a.p_id); g.nombre = a.p_nombre; g.telefono = (a.p_telefono || '').replace(/\D/g, ''); g.miembros = a.p_miembros.map(v => g.miembros.find(m => m.nombre === v) || M(v)); g.pases = Math.max(a.p_miembros.length, a.p_pases || 1); return wait(null) }
      case 'rsvp_cli_eliminar': { const x = X(a.p_event); x.inv = x.inv.filter(v => v.id !== a.p_id); return wait(null) }
      case 'rsvp_cli_regalos': { const x = X(a.p_event); return wait({ activa: !!x.ev.regalos_ref, items: x.regalos.map(r => ({ id: r.id, nombre: r.nombre, categoria: r.categoria, retirado: r.quien === RET, tomado_por: r.quien === RET ? null : r.quien, tomado_at: r.at })) }) }
      case 'rsvp_cli_regalo': { const r = X(a.p_event).regalos.find(v => v.id === a.p_item); if (a.p_accion === 'retirar') { if (r.quien && r.quien !== RET) throw new Error('Ese regalo ya lo tomó alguien. Libéralo primero si quieres retirarlo.'); r.quien = RET; r.at = now } else { r.quien = null; r.at = null } return wait(null) }
      case 'rsvp_cli_revelacion': { const v = X(a.p_event).votos; const c = { nino: 0, nina: 0, sorpresa: 0 }; v.forEach(x => c[x.equipo]++); return wait({ conteo: c, votos: [...v].sort((p, q) => new Date(q.fecha) - new Date(p.fecha)) }) }
      case 'rsvp_cli_voto_eliminar': { const x = X(a.p_event); x.votos = x.votos.filter(v => v.id !== a.p_id); return wait(null) }
      case 'rsvp_adm_eventos2': return wait(allEvents());
      case 'rsvp_adm_mesas': return wait(mesas);
      case 'rsvp_adm_guardar_evento3': {
        const v = { modulo_invitados: a.p_mod_invitados, modulo_votos: a.p_mod_votos, event: a.p_event, titulo: a.p_titulo, tipo: a.p_tipo, fecha_evento: a.p_fecha, lugar: a.p_lugar, url_invitacion: a.p_url, fecha_limite: a.p_fecha_limite, regalos_ref: a.p_regalos_ref || null, regalos_sistema: a.p_regalos_sistema || 'gift' };
        if (E[a.p_event]) Object.assign(E[a.p_event].ev, v); else { const o = otros.find(x => x.event === a.p_event); o ? Object.assign(o, v) : otros.unshift({ ...v, estado: 'borrador', invitados: 0, confirmados: 0 }) }
        return wait(null);
      }
      case 'rsvp_adm_estado': { const e = (E[a.p_event] || {}).ev || otros.find(x => x.event === a.p_event); if (a.p_estado === 'lista') { if (!e.fecha_evento) throw new Error('Ponle la fecha del evento antes de marcarlo como listo'); if (new Date(e.fecha_evento) < new Date()) throw new Error('La fecha del evento ya pasó. Revísala antes de marcarlo como listo') } e.estado = a.p_estado; return wait(null) }
      case 'rsvp_adm_posponer': { const e = (E[a.p_event] || {}).ev || otros.find(x => x.event === a.p_event); e.borrado_pospuesto_hasta = day(a.p_dias); return wait(e.borrado_pospuesto_hasta) }
      case 'rsvp_registrar_vista': { const g = find(a.p_codigo); if (g) { g.vistas++; g.ultima_vista = now } return wait(null) }
      case 'rsvp_registrar_vista_miembro': { const g = find(a.p_codigo); const m = g && g.miembros.find(v => v.id === a.p_miembro); if (m) { m.vistas++; m.ultima_vista = now } return wait(null) }
      case 'rsvp_responder': { const g = find(a.p_codigo); g.asiste = a.p_asiste; g.cantidad = a.p_asiste ? Math.min(g.pases, a.p_cantidad) : 0; g.mensaje = a.p_mensaje; g.respondido_at = now; return wait({ ok: true }) }
      case 'rsvp_responder_personas': {
        const g = find(a.p_codigo); if (a.p_personas.length > g.pases) throw new Error(`Esta invitación es para ${g.pases} personas`);
        const keep = [];
        a.p_personas.forEach(x => {
          let m = x.id && g.miembros.find(v => v.id === x.id);
          if (m) { m.asiste = x.asiste; if (m.agregado && x.nombre) m.nombre = x.nombre }
          else if (x.nombre) { m = M(x.nombre, x.asiste); m.agregado = !(x.titular && x.nombre === g.nombre && !g.miembros.some(v => !v.agregado)); g.miembros.push(m) }
          if (m) keep.push(m);
        });
        g.miembros = g.miembros.filter(m => !m.agregado || keep.includes(m)); g.miembros.forEach(m => { if (!m.agregado && !keep.includes(m)) m.asiste = false });
        g.cantidad = g.miembros.filter(m => m.asiste).length; g.asiste = g.cantidad > 0; if (a.p_mensaje) g.mensaje = a.p_mensaje; g.respondido_at = now;
        return wait({ ok: true, cantidad: g.cantidad });
      }
      case 'rsvp_responder_miembros': { const g = find(a.p_codigo); g.miembros.forEach(m => m.asiste = a.p_asisten.includes(m.id)); g.cantidad = g.miembros.filter(m => m.asiste).length; g.asiste = g.cantidad > 0; if (a.p_mensaje) g.mensaje = a.p_mensaje; g.respondido_at = now; return wait({ ok: true }) }
    }
    throw new Error('En la vista previa esto no está disponible');
  };
}

const TIPOS = { boda: 'Boda', xv: 'XV años', revelacion: 'Revelación de género', baby_shower: 'Baby shower', cumpleanos: 'Cumpleaños', otro: 'Otro' };
const fechaCorta = s => s ? new Date((s.length === 10 ? s + 'T12:00:00' : s)).toLocaleDateString('es-DO', { day: 'numeric', month: 'long', year: 'numeric' }) : '';
const diasHasta = s => s ? Math.ceil((new Date((s.length === 10 ? s + 'T12:00:00' : s)) - Date.now()) / 864e5) : null;

window.IV = { TIPOS, fechaCorta, diasHasta, DEMO, FORCE_DEMO, q, $, esc, store, rpc, lug, veces, hace, fmtFecha, fmtHora, dia, telFmt, telWa, copiar, ICON, fx, toast, modal, cerrarModal, G, MOTION };
})();
