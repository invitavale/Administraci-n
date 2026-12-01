/* Agrega esto a invitavale-rsvp.js (o al final de cada invitación).
   La invitación le informa a Supabase la fecha que tiene escrita. Solo informa:
   no cambia la fecha del evento ni dispara ningún borrado. Si no coincide con la
   de tu panel de administrador, ahí te aparece un aviso.

   En el HTML de la invitación, pon la fecha real del evento así (hora de RD):
     <body data-iv-evento="boda-laura-andres" data-iv-fecha="2027-01-23T18:00:00-04:00">
*/
(function () {
  var SB_URL = 'https://nsujtmfmyoeibbvwkzez.supabase.co';
  var SB_KEY = 'sb_publishable_vngm39TRXt50jchjL2_gGQ_kZIl_n_P';
  var b = document.body, ev = b.dataset.ivEvento, f = b.dataset.ivFecha;
  if (!ev || !f || isNaN(new Date(f))) return;
  try {
    var k = 'iv-fecha:' + ev;
    if (sessionStorage.getItem(k) === f) return; // una vez por visita
    sessionStorage.setItem(k, f);
  } catch (e) {}
  fetch(SB_URL + '/rest/v1/rpc/rsvp_reportar_fecha', {
    method: 'POST',
    headers: { apikey: SB_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ p_event: ev, p_fecha: new Date(f).toISOString() })
  }).catch(function () {});
})();
