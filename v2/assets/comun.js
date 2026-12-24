/* Invitavale v2 · utilidades compartidas por el panel del cliente y el de administrador */
window.V2 = (function () {
  const SB_URL = 'https://nsujtmfmyoeibbvwkzez.supabase.co', SB_KEY = 'sb_publishable_vngm39TRXt50jchjL2_gGQ_kZIl_n_P';
  const $ = id => document.getElementById(id);
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const store = { get(k) { try { return localStorage.getItem(k) } catch (e) { return null } }, set(k, v) { try { localStorage.setItem(k, v) } catch (e) {} }, del(k) { try { localStorage.removeItem(k) } catch (e) {} } };
  async function rpc(fn, args) {
    let r; try { r = await fetch(`${SB_URL}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: SB_KEY, 'Content-Type': 'application/json' }, body: JSON.stringify(args) }) } catch (e) { throw new Error('No se pudo conectar. Revisa tu internet.') }
    const t = await r.text(); let d = null; try { d = t ? JSON.parse(t) : null } catch (e) {}
    if (!r.ok) throw new Error((d && d.message) || 'No se pudo conectar. Revisa tu internet.');
    return d;
  }
  /* el PIN no se guarda: se cambia por una sesión de 90 días */
  async function entrar(repo, pin) { const r = await rpc('iv2_login', { p_repo: repo, p_pin: pin }); if (!r.ok) throw new Error(r.error); store.set(llave(repo), r.sesion); return r.sesion }
  const llave = repo => 'iv2-ses:' + (repo || '*').toLowerCase();
  const BASE = 'https://invitavale.com/';
  const urlInv = repo => BASE + repo + '/';
  const urlPanel = repo => BASE + 'Administraci-n/v2/?e=' + encodeURIComponent(repo);
  const lug = n => n + (n === 1 ? ' lugar' : ' lugares');
  const cup = n => n + (n === 1 ? ' cupo' : ' cupos');
  const RD = { timeZone: 'America/Santo_Domingo' };
  const dia = s => s ? new Date(s + 'T12:00:00').toLocaleDateString('es-DO', { day: 'numeric', month: 'long' }) : '';
  const fechaHora = s => new Date(s).toLocaleDateString('es-DO', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric', ...RD }) + ' · ' + new Date(s).toLocaleTimeString('es-DO', { hour: 'numeric', minute: '2-digit', ...RD });
  const isoRD = s => new Date(s).toLocaleDateString('en-CA', RD);
  function hace(d) { const m = (Date.now() - new Date(d)) / 6e4; if (m < 1) return 'hace un momento'; if (m < 60) return `hace ${Math.floor(m)} min`; if (m < 1440) return `hace ${Math.floor(m / 60)} h`; const x = Math.floor(m / 1440); return x === 1 ? 'ayer' : `hace ${x} días` }
  let tt; function toast(m) { const t = $('toast'); t.textContent = m; t.classList.add('on'); clearTimeout(tt); tt = setTimeout(() => t.classList.remove('on'), Math.max(2600, m.length * 65)) }
  async function copiar(t, m) { try { await navigator.clipboard.writeText(t) } catch (e) { const i = document.createElement('textarea'); i.value = t; document.body.append(i); i.select(); try { document.execCommand('copy') } catch (_) {} i.remove() } toast(m || 'Enlace copiado') }
  let foco; function cerrar() { $('modal').hidden = true; if (foco && foco.isConnected) foco.focus() }
  /* ventana: el error se ve dentro, y no se cierra si algo falla */
  function modal(html, ok) {
    foco = document.activeElement; const b = $('mbox'); b.innerHTML = html + (ok ? '<p class="err" role="alert"></p>' : ''); $('modal').hidden = false; b.scrollTop = 0;
    const f = b.querySelector('input,textarea,button'); if (f) setTimeout(() => f.focus(), 40);
    b.querySelectorAll('[data-cerrar]').forEach(x => x.onclick = cerrar);
    const k = b.querySelector('[data-ok]'); if (k && ok) k.onclick = async () => { k.disabled = true; b.querySelector('.err').textContent = ''; try { if (await ok() !== false) cerrar() } catch (e) { b.querySelector('.err').textContent = e.message } k.disabled = false };
  }
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && !$('modal').hidden) cerrar() });
  const svg = p => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${p}</svg>`;
  const IC = {
    copiar: svg('<rect x="9" y="9" width="12" height="12" rx="2"/><path d="M5 15V5a2 2 0 0 1 2-2h10"/>'), editar: svg('<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/>'),
    quitar: svg('<path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6"/>'), reloj: svg('<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>'), ver: svg('<path d="M14 4h6v6M20 4l-9 9M19 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1h5"/>'),
    wa: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 2a10 10 0 0 0-8.6 15.1L2 22l5-1.3A10 10 0 1 0 12 2Zm0 18.2a8.2 8.2 0 0 1-4.2-1.1l-.3-.2-3 .8.8-2.9-.2-.3A8.2 8.2 0 1 1 12 20.2Zm4.5-6.1c-.2-.1-1.5-.7-1.7-.8s-.4-.1-.6.1-.7.8-.8 1-.3.2-.5.1a6.7 6.7 0 0 1-3.3-2.9c-.2-.4.2-.4.7-1.3a.5.5 0 0 0 0-.5l-.8-1.8c-.2-.5-.4-.4-.6-.4h-.5a1 1 0 0 0-.7.3 3 3 0 0 0-.9 2.2 5.2 5.2 0 0 0 1.1 2.7 11.9 11.9 0 0 0 4.6 4c1.7.7 2.3.8 3.2.7a2.7 2.7 0 0 0 1.8-1.3 2.2 2.2 0 0 0 .1-1.3c0-.1-.2-.2-.5-.3Z"/></svg>'
  };
  return { $, esc, store, rpc, entrar, llave, BASE, urlInv, urlPanel, lug, cup, dia, fechaHora, isoRD, hace, toast, copiar, modal, cerrar, IC };
})();
