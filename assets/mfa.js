// Tweestapsverificatie met een authenticator-app (Google Authenticator, Microsoft Authenticator, 1Password, ...).
// Heeft een account een app gekoppeld, dan vraagt de portal na het wachtwoord ook om de 6-cijferige code.
// De database geeft beheerdersgegevens alleen vrij als die tweede stap gedaan is.
(function () {
  const css = `
    .mfa-bg { position: fixed; inset: 0; z-index: 9999; background: rgba(0,0,0,.92); display: flex; align-items: center; justify-content: center; padding: 22px; }
    .mfa-card { width: 100%; max-width: 360px; background: #0e0e0e; border: 1px solid #262626; border-radius: 18px; padding: 24px 20px; text-align: center; color: #EEE; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif; }
    .mfa-card h2 { font-size: 19px; margin: 6px 0 6px; }
    .mfa-card p { color: #999; font-size: 13.5px; line-height: 1.5; margin: 0 0 16px; }
    .mfa-code { width: 100%; text-align: center; font-size: 28px; letter-spacing: .35em; font-weight: 800; background: #141414; border: 1px solid #2a2a2a; border-radius: 12px; padding: 12px 8px; color: #fff; font-family: ui-monospace, Consolas, monospace; }
    .mfa-btn { width: 100%; margin-top: 12px; border: 0; border-radius: 999px; padding: 13px; font-weight: 800; font-size: 14px; background: #C8F135; color: #000; cursor: pointer; }
    .mfa-btn:disabled { opacity: .5; }
    .mfa-link { background: none; border: 0; color: #888; font-size: 12.5px; margin-top: 14px; cursor: pointer; text-decoration: underline; }
    .mfa-err { color: #ff7a7a; font-size: 13px; margin-top: 10px; min-height: 1em; }
    .mfa-qr { background: #fff; border-radius: 12px; padding: 10px; width: 190px; height: 190px; margin: 0 auto 12px; }
    .mfa-qr img { width: 100%; height: 100%; }
    .mfa-secret { font-family: ui-monospace, Consolas, monospace; font-size: 12px; color: #C8F135; word-break: break-all; background: #141414; border-radius: 8px; padding: 8px; margin-bottom: 14px; user-select: all; }
  `;
  function addCss() {
    if (document.getElementById('mfaCss')) return;
    const s = document.createElement('style'); s.id = 'mfaCss'; s.textContent = css; document.head.appendChild(s);
  }
  function overlay(html) {
    addCss();
    const bg = document.createElement('div');
    bg.className = 'mfa-bg';
    bg.innerHTML = `<div class="mfa-card">${html}</div>`;
    document.body.appendChild(bg);
    return bg;
  }
  function codeInput(el, onFull) {
    el.addEventListener('input', () => { el.value = el.value.replace(/\D/g, '').slice(0, 6); if (el.value.length === 6) onFull(); });
  }

  window.vspMfa = {
    // verified TOTP-factoren van dit account
    async factors() {
      const { data, error } = await supabaseClient.auth.mfa.listFactors();
      if (error || !data) return [];
      return (data.all || []).filter((f) => f.factor_type === 'totp' && f.status === 'verified');
    },
    async level() {
      const { data } = await supabaseClient.auth.mfa.getAuthenticatorAssuranceLevel();
      return data || { currentLevel: 'aal1', nextLevel: 'aal1' };
    },
    // vraagt om de code als dit account een app gekoppeld heeft en de tweede stap nog niet gedaan is
    async gate() {
      const lvl = await this.level();
      if (lvl.nextLevel !== 'aal2' || lvl.currentLevel === 'aal2') return true;
      const factors = await this.factors();
      if (!factors.length) return true;
      return new Promise((resolve) => {
        const bg = overlay(`
          <div style="font-size:34px;">🔐</div>
          <h2>Code uit je authenticator-app</h2>
          <p>Open de app op je telefoon en vul de 6 cijfers in voor Vansambeek Performance.</p>
          <input class="mfa-code" id="mfaCode" inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="000000" />
          <button class="mfa-btn" id="mfaGo">Bevestigen</button>
          <div class="mfa-err" id="mfaErr"></div>
          <button class="mfa-link" id="mfaOut">Uitloggen</button>`);
        const input = bg.querySelector('#mfaCode');
        const btn = bg.querySelector('#mfaGo');
        const err = bg.querySelector('#mfaErr');
        const go = async () => {
          if (input.value.length !== 6) { err.textContent = 'Vul 6 cijfers in.'; return; }
          btn.disabled = true; err.textContent = '';
          let ok = false;
          for (const f of factors) {
            const { error } = await supabaseClient.auth.mfa.challengeAndVerify({ factorId: f.id, code: input.value });
            if (!error) { ok = true; break; }
          }
          btn.disabled = false;
          if (!ok) { err.textContent = 'Deze code klopt niet of is verlopen. Probeer de nieuwe code.'; input.value = ''; input.focus(); return; }
          bg.remove();
          resolve(true);
        };
        codeInput(input, go);
        btn.addEventListener('click', go);
        bg.querySelector('#mfaOut').addEventListener('click', async () => { await supabaseClient.auth.signOut(); location.href = 'login.html'; });
        setTimeout(() => input.focus(), 50);
      });
    },
    // koppelt een (extra) authenticator-app; resolve(true) als het gelukt is
    async enroll() {
      // half afgemaakte koppelingen opruimen
      const { data: list } = await supabaseClient.auth.mfa.listFactors();
      for (const f of (list?.all || []).filter((x) => x.status !== 'verified')) await supabaseClient.auth.mfa.unenroll({ factorId: f.id });
      const name = 'Telefoon ' + new Date().toLocaleDateString('nl-NL') + ' ' + Math.random().toString(36).slice(2, 6);
      const { data, error } = await supabaseClient.auth.mfa.enroll({ factorType: 'totp', friendlyName: name, issuer: 'Vansambeek Performance' });
      if (error) { alert('Koppelen lukte niet: ' + error.message); return false; }
      return new Promise((resolve) => {
        const bg = overlay(`
          <h2>Koppel je authenticator-app</h2>
          <p>1. Installeer Google Authenticator of Microsoft Authenticator.<br>2. Tik op + en scan deze QR-code.</p>
          <div class="mfa-qr"><img src="${data.totp.qr_code}" alt="QR-code" /></div>
          <p style="margin-bottom:6px;">Scannen lukt niet? Voer deze sleutel handmatig in:</p>
          <div class="mfa-secret">${data.totp.secret}</div>
          <p style="margin-bottom:8px;">3. Vul de 6 cijfers in die de app nu toont:</p>
          <input class="mfa-code" id="mfaCode" inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="000000" />
          <button class="mfa-btn" id="mfaGo">Koppelen</button>
          <div class="mfa-err" id="mfaErr"></div>
          <button class="mfa-link" id="mfaCancel">Annuleren</button>`);
        const input = bg.querySelector('#mfaCode');
        const btn = bg.querySelector('#mfaGo');
        const err = bg.querySelector('#mfaErr');
        const go = async () => {
          if (input.value.length !== 6) { err.textContent = 'Vul 6 cijfers in.'; return; }
          btn.disabled = true; err.textContent = '';
          const { error: e2 } = await supabaseClient.auth.mfa.challengeAndVerify({ factorId: data.id, code: input.value });
          btn.disabled = false;
          if (e2) { err.textContent = 'Deze code klopt niet. Wacht op de volgende code en probeer opnieuw.'; input.value = ''; return; }
          bg.remove();
          resolve(true);
        };
        codeInput(input, go);
        btn.addEventListener('click', go);
        bg.querySelector('#mfaCancel').addEventListener('click', async () => { await supabaseClient.auth.mfa.unenroll({ factorId: data.id }); bg.remove(); resolve(false); });
      });
    },
    async remove(factorId) {
      const { error } = await supabaseClient.auth.mfa.unenroll({ factorId });
      if (error) { alert('Verwijderen lukte niet: ' + error.message); return false; }
      await supabaseClient.auth.refreshSession();
      return true;
    },
  };
})();
