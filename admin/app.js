// Vastu Talks admin console: the "Vastu Talks Admin" design, filled from Firebase.
import { html, Component, render } from 'https://unpkg.com/htm@3.1.1/preact/standalone.module.js';
import * as fb from './data.js';
import { TINTS, MONTHS, H, ST, derive, ruleScore, initialsOf, rupee, short, pctChange, fmtWhen, fmtDate, ist } from './model.js';

const CHECKS = [['phone', 'Phone number verified', 'Confirmed by OTP at sign-up', true], ['photo', 'Clear profile photo', 'Face clearly visible, no group photos or filters', false], ['fee', 'Fee is within policy', '₹20–₹50/min is typical', false], ['call', 'Test consultation done', '15-minute call with the onboarding team', false]];
const REASONS = ['Incomplete profile', 'Profile photo not clear', 'Not enough experience', 'Fee outside policy', 'Did not pass test consultation', 'Other'];
const INFO_ITEMS = ['Clearer profile photo', 'More about their experience', 'Revise consultation fee'];
const SRC = [['fee', 'Expert session fees', '', '#6C5CE7'], ['ai', 'Anayra AI', 'Paid minutes after the free ones', '#0E9F8F'], ['store', 'Vastu Store', 'Margin on product sales', '#E69A1F']];
const STORE_FEE = 0.15;

// ---------- icons ----------
const ICON = {
  compass: (s, w = 2) => html`<svg aria-hidden="true" width=${s} height=${s} viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width=${w} stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"></circle><polygon points="16.24 7.76 14.12 14.12 7.76 16.24 9.88 9.88 16.24 7.76" fill="#FFD93D" stroke="#FFD93D"></polygon></svg>`,
  check: (s) => html`<svg width=${s} height=${s} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"><path d="M20 6 9 17l-5-5"></path></svg>`,
  back: html`<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 18-6-6 6-6"></path></svg>`,
  close: html`<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M18 6 6 18M6 6l12 12"></path></svg>`,
  spark: html`<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m12 3-1.9 5.8a2 2 0 0 1-1.3 1.3L3 12l5.8 1.9a2 2 0 0 1 1.3 1.3L12 21l1.9-5.8a2 2 0 0 1 1.3-1.3L21 12l-5.8-1.9a2 2 0 0 1-1.3-1.3Z"></path></svg>`,
  nav: {
    overview: html`<svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="7" height="9" rx="1.5"></rect><rect x="14" y="3" width="7" height="5" rx="1.5"></rect><rect x="14" y="12" width="7" height="9" rx="1.5"></rect><rect x="3" y="16" width="7" height="5" rx="1.5"></rect></svg>`,
    revenue: html`<svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 3v18h18"></path><path d="m7 15 4-4 3 3 5-6"></path></svg>`,
    applications: html`<svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"></path><path d="M14 2v4a2 2 0 0 0 2 2h4"></path><path d="m9 15 2 2 4-4"></path></svg>`,
    experts: html`<svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="8" r="6"></circle><path d="M15.48 12.89 17 22l-5-3-5 3 1.52-9.11"></path></svg>`,
    users: html`<svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"></path><circle cx="9" cy="7" r="4"></circle><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"></path></svg>`,
  },
  mail: html`<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="20" height="16" x="2" y="4" rx="2"></rect><path d="m22 7-8.97 5.7a1.94 1.94 0 0 1-2.06 0L2 7"></path></svg>`,
  sms: html`<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="14" height="20" x="5" y="2" rx="2"></rect><path d="M12 18h.01"></path></svg>`,
  app: html`<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"></path><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"></path></svg>`,
};

const Avatar = ({ size, font, tint, name, photo }) => {
  const [bg, fg] = TINTS[tint || 0];
  return html`<span class="av" style=${`position:relative;overflow:hidden;width:${size}px;height:${size}px;background:${bg};color:${fg};font-size:${font}px`}>${initialsOf(name)}${photo ? html`<img src=${photo} alt="" style="position:absolute;inset:0;width:100%;height:100%;object-fit:cover" onError=${(e) => { e.currentTarget.style.display = 'none'; }} />` : null}</span>`;
};
const Pill = ({ bg, color, dot, children, style = '' }) => html`<span class="pill" style=${`background:${bg};color:${color};${style}`}>${dot ? html`<span class="dot" style=${`background:${dot}`}></span>` : null}${children}</span>`;
const Box = ({ on, size = 20, radius = 6, border }) => html`<span aria-hidden="true" style=${`width:${size}px;height:${size}px;border-radius:${radius}px;border:2px solid ${border || '#6C5CE7'};background:${on ? '#6C5CE7' : '#fff'};color:#fff;display:flex;align-items:center;justify-content:center;flex:none;margin-top:1px`}>${on ? ICON.check(size - 8) : null}</span>`;
const stPill = (st) => html`<${Pill} bg=${st[1]} color=${st[2]} dot=${st[3]}>${st[0]}<//>`;

class App extends Component {
  state = {
    authReady: false, signedIn: false, lgStep: 'creds', lgEmail: '', lgPw: '', lgShow: false, lgKeep: true, lgCode: '', lgErr: {}, lgResend: 0, lgBusy: false, mfa: null,
    view: 'overview', q: '', appTab: 'pending', spec: 'All', exFilter: 'all',
    data: null, loading: false, selId: null, modal: null, drawer: null, toast: '', busy: false,
    apv: { eid: '', methods: { phone: true, email: true } }, creds: null,
    rj: { reason: '', msg: '', reapply: true }, ri: { items: [], msg: '' }, period: 'month', hoverM: null, ai: {}, docKind: '', notes: {}, txns: {},
  };

  componentDidMount() {
    this.unsub = fb.watchAuth(async (u) => {
      if (u && fb.isAdminEmail(u) && u.emailVerified) {
        if (fb.sessionExpired()) { await fb.logOut(); return this.setState({ authReady: true, signedIn: false }); }
        this.setState({ authReady: true, signedIn: true, user: u, lgPw: '', lgCode: '' });
        if (!this.state.data) this.reload();
      } else this.setState({ authReady: true, signedIn: false, data: null });
    });
  }
  componentWillUnmount() { this.unsub && this.unsub(); clearTimeout(this.ft); clearInterval(this.rsT); }
  flash(t) { clearTimeout(this.ft); this.setState({ toast: t }); this.ft = setTimeout(() => this.setState({ toast: '' }), t.length > 60 ? 6000 : 2600); }
  go = (view, extra = {}) => { this.setState({ view, q: '', modal: null, drawer: null, ...extra }); window.scrollTo(0, 0); };
  copy(text, label) { try { navigator.clipboard && navigator.clipboard.writeText(text); } catch (e) { /* ignore */ } this.flash(label + ' copied'); }

  async reload() {
    this.setState({ loading: true });
    try {
      const raw = await fb.loadAll();
      this.raw = raw;
      this.setState({ data: derive(raw), loading: false });
      if (raw.failed.length) this.flash('Couldn’t read: ' + raw.failed.join(', ') + '. Check the Firestore rules.');
    } catch (e) { this.setState({ loading: false }); this.flash('Couldn’t load data: ' + (e.message || e)); }
  }
  /** Applies a change to the loaded raw data and re-derives, so the screen updates without a full reload. */
  patchRaw(name, id, patch) {
    const list = this.raw[name], i = list.findIndex((x) => x.id === id);
    if (i >= 0) list[i] = { ...list[i], ...patch }; else list.push({ id, ...patch });
    this.setState({ data: derive(this.raw) });
  }
  async write(fn, okText) {
    if (this.state.busy) return false;
    this.setState({ busy: true });
    try { await fn(); if (okText) this.flash(okText); return true; }
    catch (e) { console.error(e); this.flash('Couldn’t save: ' + (e.code === 'permission-denied' ? 'no permission (check Firestore rules)' : e.message || e)); return false; }
    finally { this.setState({ busy: false }); }
  }

  render() {
    const s = this.state;
    if (!s.authReady) return html`<div style="min-height:100vh;display:flex;align-items:center;justify-content:center"><span aria-hidden="true" style="width:28px;height:28px;border-radius:50%;border:3px solid #E9E5FB;border-top-color:#6C5CE7;animation:aispin 0.9s linear infinite"></span></div>`;
    return html`${s.signedIn ? this.shell() : this.login()}${this.drawer()}${this.modal()}${s.toast ? html`<div role="status" aria-live="polite" style="position:fixed;bottom:24px;left:50%;transform:translateX(-50%);z-index:60;background:#1A202C;color:#fff;padding:10px 18px;border-radius:999px;font-size:13px;font-weight:500;box-shadow:0 10px 30px -10px rgba(0,0,0,.4);max-width:calc(100vw - 32px);text-align:center">${s.toast}</div>` : null}`;
  }

  // =================== LOGIN ===================
  login() {
    const s = this.state, err = s.lgErr || {}, email = s.lgEmail.trim().toLowerCase();
    const startResend = () => { clearInterval(this.rsT); this.setState({ lgResend: 30 }); this.rsT = setInterval(() => { const n = this.state.lgResend - 1; this.setState({ lgResend: Math.max(0, n) }); if (n <= 0) clearInterval(this.rsT); }, 1000); };
    const submit = async () => {
      const e = {};
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) e.email = email ? 'Enter a valid email address' : 'Enter your work email';
      if (s.lgPw.length < 6) e.pw = s.lgPw ? 'Password is at least 6 characters' : 'Enter your password';
      if (Object.keys(e).length) return this.setState({ lgErr: e });
      this.setState({ lgBusy: true, lgErr: {} });
      try {
        const r = await fb.signIn(email, s.lgPw, s.lgKeep);
        if (r.mfa) { this.setState({ mfa: r.mfa, lgStep: 'code', lgCode: '', lgBusy: false }); startResend(); }
        else this.setState({ lgBusy: false, lgPw: '' });
      } catch (x) { this.setState({ lgBusy: false, lgErr: { pw: x.message } }); }
    };
    const verify = async () => {
      if (!/^\d{6}$/.test(s.lgCode)) return this.setState({ lgErr: { code: 'Enter the 6-digit code' } });
      this.setState({ lgBusy: true });
      try { await fb.verifyMfaCode(s.mfa, s.lgCode); clearInterval(this.rsT); this.setState({ mfa: null, lgBusy: false, lgStep: 'creds', lgCode: '' }); }
      catch (x) { this.setState({ lgBusy: false, lgErr: { code: x.message } }); }
    };
    const onKey = (e) => { if (e.key === 'Enter') { e.preventDefault(); s.lgStep === 'code' ? verify() : submit(); } };
    const masked = s.mfa ? s.mfa.phone.replace(/\d(?=\d{3})/g, '•') : '';
    const forgot = async () => {
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return this.setState({ lgErr: { email: 'Enter your email first, then tap Forgot password' } });
      try { await fb.resetPassword(email); } catch (e) { /* don't reveal whether the account exists */ }
      this.flash('If ' + email + ' has an account, a reset link is on its way');
    };
    const chip = (t) => html`<span style="padding:7px 12px;border-radius:999px;background:rgba(255,255,255,.1);border:1px solid rgba(255,255,255,.16);font-size:12px">${t}</span>`;
    return html`
<div style="min-height:100vh;display:flex;flex-wrap:wrap;background:#fff">
<section aria-label="Vastu Talks" style="flex:1 1 420px;min-height:340px;position:relative;overflow:hidden;background:linear-gradient(160deg,#0F0B2E 0%,#241A5C 55%,#3B1D6E 100%);color:#fff;padding:40px 48px;display:flex;flex-direction:column;justify-content:space-between;gap:32px">
<div aria-hidden="true" style="position:absolute;inset:0;background-image:radial-gradient(rgba(255,255,255,.12) 1px,transparent 1px);background-size:20px 20px;opacity:.5"></div>
<div aria-hidden="true" style="position:absolute;top:-120px;right:-120px;width:380px;height:380px;border-radius:50%;background:#6C5CE7;filter:blur(90px);opacity:.55"></div>
<div aria-hidden="true" style="position:absolute;bottom:-140px;left:-80px;width:340px;height:340px;border-radius:50%;background:#DB2777;filter:blur(90px);opacity:.28"></div>
<div style="position:relative;display:flex;align-items:center;gap:12px"><span style="width:44px;height:44px;border-radius:13px;background:rgba(255,255,255,.1);border:1px solid rgba(255,255,255,.18);display:flex;align-items:center;justify-content:center">${ICON.compass(22)}</span><div><p style="margin:0;font-size:18px;font-weight:700">Vastu Talks</p><p style="margin:0;font-size:12px;color:rgba(255,255,255,.75);letter-spacing:.06em">ADMIN CONSOLE</p></div></div>
<div style="position:relative;max-width:440px">
<div aria-hidden="true" style="position:relative;width:132px;height:132px;margin-bottom:28px"><div style="position:absolute;inset:0;border-radius:50%;background:conic-gradient(from 0deg,#C084FC,#6366F1,#F472B6,#FFD93D,#C084FC);animation:aispin 8s linear infinite;box-shadow:0 0 50px rgba(192,132,252,.5)"></div><div style="position:absolute;inset:5px;border-radius:50%;background:radial-gradient(circle at 35% 30%,#3B2F8F,#14103A 70%);display:flex;align-items:center;justify-content:center"><div style="position:absolute;inset:18px;border-radius:50%;border:1px dashed rgba(255,255,255,.22)"></div>${ICON.compass(54, 1.4)}</div></div>
<h1 style="margin:0;font-size:32px;font-weight:700;line-height:1.2">Run <span style="background:linear-gradient(90deg,#FFD93D,#F472B6,#C084FC);-webkit-background-clip:text;background-clip:text;color:transparent">Vastu Talks</span> with confidence.</h1>
<p style="margin:12px 0 0;font-size:14px;line-height:1.6;color:rgba(255,255,255,.8)">Review expert applications, manage experts and users, and keep an eye on revenue, all in one place.</p>
</div>
<div style="position:relative;display:flex;gap:8px;flex-wrap:wrap">${chip('Expert onboarding')}${chip('AI profile scoring')}${chip('Revenue')}</div>
</section>
<section aria-label="Sign in" style="flex:1 1 420px;display:flex;align-items:center;justify-content:center;padding:40px 24px;background:#F6F5FB">
<div class="card" style="width:min(420px,100%);padding:32px 28px;box-shadow:0 30px 60px -30px rgba(20,16,58,.35)">
<span class="pill" style="background:#FFF7D6;color:#7A5A00"><svg aria-hidden="true" width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><rect width="18" height="11" x="3" y="11" rx="2"></rect><path d="M7 11V7a5 5 0 0 1 10 0v4"></path></svg>Staff only</span>
${s.lgStep === 'creds' ? html`
<h2 style="margin:14px 0 4px;font-size:22px;font-weight:700">Sign in to the admin console</h2>
<p class="muted" style="margin:0 0 22px;font-size:13px;line-height:1.5">Use your Vastu Talks work email. Access is limited to office staff.</p>
<div style="display:flex;flex-direction:column;gap:14px">
<label style="display:flex;flex-direction:column;gap:6px;font-size:13px;font-weight:600">Work email<input class="field" type="email" autocomplete="username" value=${s.lgEmail} onInput=${(e) => this.setState({ lgEmail: e.target.value, lgErr: { ...err, email: '' } })} onKeyDown=${onKey} placeholder="name@vastutalks.in" style=${`height:46px;font-weight:400;border-color:${err.email ? '#D92D20' : '#DCDCE6'}`} />${err.email ? html`<span role="alert" style="font-size:12px;font-weight:500;color:#B42318">${err.email}</span>` : null}</label>
<label style="display:flex;flex-direction:column;gap:6px;font-size:13px;font-weight:600">Password<span style="position:relative;display:block"><input class="field" type=${s.lgShow ? 'text' : 'password'} autocomplete="current-password" value=${s.lgPw} onInput=${(e) => this.setState({ lgPw: e.target.value, lgErr: { ...err, pw: '' } })} onKeyDown=${onKey} placeholder="Enter your password" style=${`width:100%;height:46px;padding-right:72px;font-weight:400;border-color:${err.pw ? '#D92D20' : '#DCDCE6'}`} /><button type="button" onClick=${() => this.setState({ lgShow: !s.lgShow })} aria-label=${s.lgShow ? 'Hide password' : 'Show password'} style="position:absolute;right:6px;top:6px;height:34px;padding:0 10px;border:0;border-radius:8px;background:#F3F0FF;color:#4C3DB8;font-size:12px;font-weight:600">${s.lgShow ? 'Hide' : 'Show'}</button></span>${err.pw ? html`<span role="alert" style="font-size:12px;font-weight:500;color:#B42318">${err.pw}</span>` : null}</label>
<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap">
<button role="checkbox" aria-checked=${s.lgKeep} onClick=${() => this.setState({ lgKeep: !s.lgKeep })} style="display:flex;align-items:center;gap:8px;padding:0;border:0;background:none;font-size:13px;color:#1A202C"><${Box} on=${s.lgKeep} size=${18} radius=${5} />Keep me signed in for 8 hours</button>
<button onClick=${forgot} style="padding:0;border:0;background:none;font-size:13px;font-weight:600;color:#5B4BD6">Forgot password?</button>
</div>
<button class="btn btn-primary" onClick=${submit} aria-disabled=${s.lgBusy} style="height:46px;font-size:14px;margin-top:4px">${s.lgBusy ? 'Signing in…' : 'Continue'}</button>
</div>` : html`
<button onClick=${() => { clearInterval(this.rsT); fb.logOut(); this.setState({ lgStep: 'creds', lgErr: {}, mfa: null }); }} style="margin-top:14px;padding:0;border:0;background:none;display:flex;align-items:center;gap:4px;font-size:13px;font-weight:600;color:#5B4BD6">${ICON.back}${email}</button>
<h2 style="margin:10px 0 4px;font-size:22px;font-weight:700">Confirm it’s you</h2>
<p class="muted" style="margin:0 0 20px;font-size:13px;line-height:1.5">We sent a 6-digit code to your registered phone ${masked}.</p>
<label style="display:flex;flex-direction:column;gap:6px;font-size:13px;font-weight:600">Verification code<input class="field" inputmode="numeric" autocomplete="one-time-code" maxlength="6" value=${s.lgCode} onInput=${(e) => this.setState({ lgCode: e.target.value.replace(/\D/g, '').slice(0, 6), lgErr: { ...err, code: '' } })} onKeyDown=${onKey} placeholder="••••••" style=${`height:52px;text-align:center;font-size:22px;font-weight:700;letter-spacing:.5em;border-color:${err.code ? '#D92D20' : '#DCDCE6'}`} />${err.code ? html`<span role="alert" style="font-size:12px;font-weight:500;color:#B42318">${err.code}</span>` : null}</label>
<button class="btn btn-primary" onClick=${verify} aria-disabled=${s.lgBusy} style="width:100%;height:46px;font-size:14px;margin-top:16px">Verify and sign in</button>
<p class="muted" style="margin:14px 0 0;font-size:12.5px;text-align:center">${s.lgResend > 0 ? 'Didn’t get it? Resend in 0:' + String(s.lgResend).padStart(2, '0') : 'Didn’t get it?'} ${s.lgResend <= 0 ? html`<button onClick=${async () => { try { this.setState({ mfa: await fb.resendMfaCode(s.mfa) }); startResend(); this.flash('New code sent'); } catch (e) { this.flash('Couldn’t send a new code. Try again.'); } }} style="padding:0;border:0;background:none;font-size:12.5px;font-weight:600;color:#5B4BD6">Resend code</button>` : null}</p>`}
<div style="margin-top:24px;padding-top:16px;border-top:1px solid #ECECF3;display:flex;gap:10px;align-items:flex-start"><svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#15803D" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" style="flex:none;margin-top:1px"><path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"></path><path d="m9 12 2 2 4-4"></path></svg><p class="muted" style="margin:0;font-size:12px;line-height:1.5">Every sign-in is logged. Need access? Ask your team lead to add you.</p></div>
</div>
</section>
</div>`;
  }

  // =================== SHELL ===================
  shell() {
    const s = this.state, d = s.data, u = s.user || {};
    const pending = d ? d.apps.filter((a) => a.status === 'pending').length : 0;
    const navActive = s.view === 'review' ? 'applications' : s.view;
    const nav = [['overview', 'Overview'], ['revenue', 'Revenue'], ['applications', 'Expert applications'], ['experts', 'Experts'], ['users', 'Users']];
    const name = u.displayName || (u.email || 'Admin').split('@')[0].split(/[._-]/).filter(Boolean).map((w) => w[0].toUpperCase() + w.slice(1)).join(' ');
    const ph = { overview: 'Search applications, experts, users…', applications: 'Search applicants by name, city or ID', review: 'Search applicants by name, city or ID', experts: 'Search experts by name or Expert ID', revenue: 'Search applications, experts, users…', users: 'Search users by name, email or phone' }[s.view];
    const onQ = (e) => { const q = e.target.value; const v = s.view === 'overview' || s.view === 'revenue' ? 'applications' : s.view === 'review' ? 'applications' : s.view; this.setState({ q, view: q && v !== s.view ? v : s.view, appTab: q && v !== s.view ? 'all' : s.appTab }); };
    return html`
<div style="min-height:100vh;display:flex;flex-wrap:wrap;background:#F6F5FB">
<aside aria-label="Admin navigation" style="flex:1 1 256px;max-width:100%;background:#14103A;color:#fff;padding:20px 14px;display:flex;flex-direction:column;gap:22px">
<div style="display:flex;align-items:center;gap:10px;padding:0 6px">
<span style="width:34px;height:34px;border-radius:10px;background:rgba(255,255,255,.1);border:1px solid rgba(255,255,255,.16);display:flex;align-items:center;justify-content:center">${ICON.compass(18)}</span>
<div><p style="margin:0;font-size:15px;font-weight:700">Vastu Talks</p><p style="margin:0;font-size:12px;color:rgba(255,255,255,.7)">Admin console</p></div>
</div>
<nav style="display:flex;flex-direction:column;gap:4px">
${nav.map(([k, label]) => { const on = navActive === k; return html`<button class="nav" onClick=${() => this.go(k)} aria-current=${on ? 'page' : 'false'} style=${`background:${on ? 'rgba(255,255,255,.12)' : 'transparent'};color:${on ? '#fff' : 'rgba(255,255,255,.78)'}`}>${ICON.nav[k]}<span style="flex:1">${label}</span>${k === 'applications' && pending ? html`<span style="min-width:22px;height:20px;padding:0 7px;border-radius:999px;background:#FFD93D;color:#1A202C;font-size:12px;font-weight:700;display:inline-flex;align-items:center;justify-content:center">${pending}</span>` : null}</button>`; })}
</nav>
<div style="margin-top:auto;padding:12px;border-radius:12px;background:rgba(255,255,255,.06);border:1px solid rgba(255,255,255,.1)">
<p style="margin:0;font-size:12px;font-weight:600">Review promise</p>
<p style="margin:4px 0 0;font-size:12px;line-height:1.5;color:rgba(255,255,255,.75)">Applicants are told they’ll hear back within 24 working hours.</p>
</div>
</aside>
<main style="flex:999 1 720px;min-width:0;display:flex;flex-direction:column">
<header style="display:flex;align-items:center;justify-content:space-between;gap:16px;flex-wrap:wrap;padding:14px 28px;background:#fff;border-bottom:1px solid #ECECF3">
<label style="flex:1 1 280px;max-width:420px;height:40px;display:flex;align-items:center;gap:10px;padding:0 12px;border:1px solid #DCDCE6;border-radius:10px;background:#FAFAFC;color:#5B6475">
<svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="11" cy="11" r="8"></circle><path d="m21 21-4.3-4.3"></path></svg>
<input value=${s.q} onInput=${onQ} aria-label="Search" placeholder=${ph} style="flex:1;min-width:0;border:0;background:transparent;font-size:13px;color:#1A202C;outline:none" />
</label>
<div style="display:flex;align-items:center;gap:12px;flex-wrap:wrap">
<button class="btn btn-ghost btn-sm" onClick=${() => this.reload()} aria-disabled=${s.loading}>${s.loading ? 'Refreshing…' : 'Refresh'}</button>
${d && d.failed && d.failed.length ? html`<${Pill} bg="#FFF4E5" color="#9A4B00" dot="#E69A1F">Some data unavailable<//>` : html`<${Pill} bg="#ECFDF5" color="#15803D" dot="#16A34A">All systems normal<//>`}
<div style="display:flex;align-items:center;gap:10px"><span class="av" style="width:36px;height:36px;background:#EEEAFE;color:#5B4BD6;font-size:13px">${initialsOf(name)}</span><div><p style="margin:0;font-size:13px;font-weight:600">${name}</p><p style="margin:0;font-size:12px" class="muted">${u.email}</p></div><button class="btn btn-ghost btn-sm" onClick=${async () => { await fb.logOut(); this.setState({ modal: null, drawer: null, view: 'overview' }); this.flash('Signed out'); }}>Sign out</button></div>
</div>
</header>
<div style="padding:24px 28px 40px;display:flex;flex-direction:column;gap:20px">
${!d ? html`<div role="status" style="display:flex;align-items:center;gap:12px;padding:40px 0;justify-content:center"><span aria-hidden="true" style="width:28px;height:28px;border-radius:50%;border:3px solid #E9E5FB;border-top-color:#6C5CE7;animation:aispin 0.9s linear infinite"></span><span class="muted" style="font-size:13px">Loading Vastu Talks data…</span></div>`
    : s.view === 'overview' ? this.overview() : s.view === 'revenue' ? this.revenue() : s.view === 'applications' ? this.applications() : s.view === 'review' ? this.review() : s.view === 'experts' ? this.experts() : this.users()}
</div>
</main>
</div>`;
  }

  decorate(a) {
    const left = 24 - (Date.now() - a.at) / H, open = a.status === 'pending';
    const r = this.state.ai[a.id] || (a.review.ai ? { status: 'done', ...a.review.ai } : {}), done = r.status === 'done';
    const c = done ? (r.rec === 'approve' ? ['#ECFDF5', '#15803D'] : r.rec === 'review' ? ['#FFF7D6', '#7A5A00'] : ['#FEF3F2', '#B42318']) : ['', ''];
    return { ...a, st: ST[a.status], open,
      slaText: left >= 0 ? 'Due in ' + Math.max(1, Math.round(left)) + 'h' : 'Overdue ' + Math.round(-left) + 'h',
      slaBg: left < 0 ? '#FEF3F2' : left < 6 ? '#FFF4E5' : '#F1F5F9', slaColor: left < 0 ? '#B42318' : left < 6 ? '#9A4B00' : '#334155', overdue: left < 0,
      hasAi: done, aiBusy: r.status === 'loading', aiText: done ? r.score + ' · ' + ({ approve: 'Approve', review: 'Review', reject: 'Reject' })[r.rec] : '', aiBg: c[0], aiColor: c[1], aiTitle: done ? r.summary : '',
      feeFlag: a.feeChat > 50 || a.feeVideo > 80, specText: a.specs.join(', '), openIt: () => this.go('review', { selId: a.id }) };
  }

  // =================== OVERVIEW ===================
  overview() {
    const d = this.state.data, apps = d.apps.map((a) => this.decorate(a));
    const pending = apps.filter((a) => a.status === 'pending').sort((x, y) => x.at - y.at);
    const overdue = pending.filter((a) => a.overdue).length;
    const week = Date.now() - 7 * 24 * H;
    const active = apps.filter((a) => a.status === 'approved' && !a.suspended);
    const newExperts = apps.filter((a) => a.status === 'approved' && (a.review.decidedAtMillis || a.at) > week).length;
    const newUsers = d.people.filter((p) => p.at > week).length;
    const feeNow = d.FIN.fee[12 + d.month];
    const hr = Number(new Date().toLocaleString('en-US', { hour: 'numeric', hour12: false, timeZone: 'Asia/Kolkata' }));
    const greet = hr < 12 ? 'Good morning' : hr < 17 ? 'Good afternoon' : 'Good evening';
    const kpis = [
      { label: 'Pending review', value: String(pending.length), icon: '!', tint: '#FFF7D6', color: '#7A5A00', note: overdue ? overdue + ' overdue' : 'All on time', noteBg: overdue ? '#FEF3F2' : '#ECFDF5', noteColor: overdue ? '#B42318' : '#15803D', go: () => this.go('applications', { appTab: 'pending' }) },
      { label: 'Active experts', value: String(active.length), icon: '★', tint: '#EEEAFE', color: '#4C3DB8', note: '+' + newExperts + ' this week', noteBg: '#F1F5F9', noteColor: '#334155', go: () => this.go('experts') },
      { label: 'Registered users', value: d.people.length.toLocaleString('en-IN'), icon: '◎', tint: '#EAF2FD', color: '#0F3F82', note: '+' + newUsers + ' this week', noteBg: '#F1F5F9', noteColor: '#334155', go: () => this.go('users') },
      { label: 'Platform fee · this month', value: rupee(feeNow), icon: '₹', tint: '#ECFDF5', color: '#15803D', note: (100 - d.share) + '% of session revenue', noteBg: '#F1F5F9', noteColor: '#334155', go: () => this.go('revenue') },
    ];
    // Applications received (sign-ups) vs decided, last 7 days in India time.
    const days = [...Array(7)].map((_, i) => { const t = Date.now() - (6 - i) * 24 * H; return { day: ist(t).day, d: new Date(t).toLocaleDateString('en-IN', { weekday: 'short', timeZone: 'Asia/Kolkata' }) }; });
    const inC = days.map((x) => d.apps.filter((a) => a.at && ist(a.at).day === x.day).length);
    const outC = days.map((x) => d.apps.filter((a) => a.review.decidedAtMillis && ist(a.review.decidedAtMillis).day === x.day).length);
    const maxC = Math.max(1, ...inC, ...outC);
    const activity = apps.filter((a) => a.review.decidedAtMillis && a.status !== 'pending').sort((x, y) => y.review.decidedAtMillis - x.review.decidedAtMillis).slice(0, 4);
    const goPending = () => this.go('applications', { appTab: 'pending', spec: 'All' });
    return html`
<div style="display:flex;align-items:flex-end;justify-content:space-between;gap:12px;flex-wrap:wrap">
<div><h1 class="h1">${greet}</h1><p class="muted" style="margin:4px 0 0;font-size:13px">${new Date().toLocaleDateString('en-IN', { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'Asia/Kolkata' })} · Here’s what needs your attention.</p></div>
<button class="btn btn-primary" onClick=${goPending}>Review pending applications <span aria-hidden="true">→</span></button>
</div>
<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:14px">
${kpis.map((k) => html`<button onClick=${k.go} class="card" style="padding:16px;text-align:left;display:flex;flex-direction:column;gap:10px;color:#1A202C">
<span style="display:flex;align-items:center;justify-content:space-between;width:100%"><span class="muted" style="font-size:13px;font-weight:500">${k.label}</span><span style=${`width:32px;height:32px;border-radius:10px;background:${k.tint};color:${k.color};display:flex;align-items:center;justify-content:center;font-size:15px;font-weight:700`}>${k.icon}</span></span>
<span style="font-size:26px;font-weight:700;line-height:1;font-variant-numeric:tabular-nums">${k.value}</span>
<${Pill} bg=${k.noteBg} color=${k.noteColor} style="align-self:flex-start">${k.note}<//>
</button>`)}
</div>
<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(340px,1fr));gap:14px;align-items:start">
<section class="card" aria-labelledby="needs" style="padding:4px 0 8px">
<div style="display:flex;align-items:center;justify-content:space-between;padding:14px 18px 10px"><h2 id="needs" class="h2">Needs review · oldest first</h2><button class="btn btn-ghost btn-sm" onClick=${goPending}>See all</button></div>
${pending.slice(0, 5).map((a) => html`<div style="display:flex;align-items:center;gap:12px;padding:10px 18px;border-top:1px solid #F1F1F5">
<${Avatar} size=${38} font=${13} tint=${a.tint} name=${a.name} photo=${a.photo} />
<div style="flex:1;min-width:0"><p style="margin:0;font-size:13.5px;font-weight:600">${a.name}</p><p class="muted small" style="margin:1px 0 0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${a.specText} · ${a.city} · ${a.exp} yrs</p></div>
<${Pill} bg=${a.slaBg} color=${a.slaColor}>${a.slaText}<//>
<button class="btn btn-primary btn-sm" onClick=${a.openIt}>Review</button>
</div>`)}
${pending.length === 0 ? html`<p class="muted" style="margin:0;padding:18px;font-size:13px;border-top:1px solid #F1F1F5">No pending applications. Nice work.</p>` : null}
</section>
<section class="card" aria-labelledby="flow" style="padding:16px 18px">
<h2 id="flow" class="h2">Applications this week</h2>
<p class="muted small" style="margin:2px 0 14px">Received vs. decided, last 7 days</p>
<div role="img" aria-label=${'Applications received and decided over the last 7 days: ' + days.map((x, i) => x.d + ' ' + inC[i] + ' received, ' + outC[i] + ' decided').join('; ')} style="height:150px;display:flex;align-items:flex-end;gap:14px;padding:0 4px">
${days.map((x, i) => html`<div style="flex:1;height:100%;display:flex;flex-direction:column;justify-content:flex-end;align-items:center;gap:6px"><div style="width:100%;display:flex;gap:3px;align-items:flex-end;height:100%"><div style=${`flex:1;height:${inC[i] / maxC * 100}%;min-height:${inC[i] ? 2 : 0}px;background:#C4B5FD;border-radius:4px 4px 2px 2px`}></div><div style=${`flex:1;height:${outC[i] / maxC * 100}%;min-height:${outC[i] ? 2 : 0}px;background:#6C5CE7;border-radius:4px 4px 2px 2px`}></div></div><span class="muted small">${x.d}</span></div>`)}
</div>
<div style="display:flex;gap:16px;margin-top:12px" class="small"><span style="display:flex;align-items:center;gap:6px"><span style="width:10px;height:10px;border-radius:3px;background:#C4B5FD"></span>Received</span><span style="display:flex;align-items:center;gap:6px"><span style="width:10px;height:10px;border-radius:3px;background:#6C5CE7"></span>Decided</span></div>
<div style="margin-top:16px;padding-top:14px;border-top:1px solid #F1F1F5;display:flex;flex-direction:column;gap:10px">
<h3 class="h2" style="font-size:14px">Recent decisions</h3>
${activity.length ? activity.map((a) => html`<p style="margin:0;display:flex;align-items:center;gap:10px;font-size:13px"><span class="dot" style=${`background:${a.st[3]}`}></span><span style="flex:1">${a.name} · ${a.st[0].toLowerCase()}</span><span class="muted small">${fmtWhen(a.review.decidedAtMillis)}</span></p>`) : html`<p class="muted" style="margin:0;font-size:13px">No decisions made here yet.</p>`}
</div>
</section>
</div>`;
  }

  // =================== REVENUE ===================
  revenue() {
    const s = this.state, d = this.state.data, F = d.FIN, m = 12 + d.month, y = d.year;
    const monthName = (k) => MONTHS[k % 12] + ' ' + (k < 12 ? y - 1 : y);
    const P = {
      month: { idx: [m], prev: [m - 1], text: new Date().toLocaleDateString('en-IN', { month: 'long', year: 'numeric', timeZone: 'Asia/Kolkata' }) + ' (month to date)', short: MONTHS[d.month], cmp: 'compared with ' + monthName(m - 1) },
      quarter: { idx: [m - 2, m - 1, m], prev: [m - 5, m - 4, m - 3], text: monthName(m - 2) + '–' + monthName(m), short: MONTHS[(m - 2) % 12] + '–' + MONTHS[d.month], cmp: 'compared with ' + monthName(m - 5) + '–' + monthName(m - 3) },
      year: { idx: [...Array(d.month + 1).keys()].map((i) => 12 + i), prev: [...Array(d.month + 1).keys()].map((i) => i), text: 'January–' + MONTHS[d.month] + ' ' + y, short: 'Jan–' + MONTHS[d.month], cmp: 'compared with the same months of ' + (y - 1) },
    }[s.period];
    const sum = (arr, idx) => idx.reduce((t, i) => t + arr[i], 0);
    const finFor = (idx) => {
      const fee = sum(F.fee, idx), ai = sum(F.ai, idx), store = sum(F.store, idx), refund = sum(F.refund, idx), gmv = sum(F.gmv, idx), topups = sum(F.topups, idx);
      const storeFee = topups * STORE_FEE, rev = fee + ai + store, net = rev - refund, costs = storeFee, margin = net - costs;
      return { fee, ai, store, refund, gmv, payout: gmv - fee, topups, storeFee, rev, net, costs, margin, bookings: gmv + ai };
    };
    const f = finFor(P.idx), pf = finFor(P.prev), hasPrev = pf.rev > 0 || pf.costs > 0;
    const dl = (a, b, costLike) => { const c = hasPrev ? pctChange(a, b) : null; if (c == null) return { hasDelta: false }; const good = costLike ? c <= 0 : c >= 0; return { hasDelta: true, delta: (c >= 0 ? '▲ ' : '▼ ') + Math.abs(c) + '% vs before', dBg: good ? '#ECFDF5' : '#FFF4E5', dColor: good ? '#15803D' : '#9A4B00' }; };
    const kpis = [
      { label: 'Platform revenue', value: rupee(f.rev), note: 'Your share, before refunds', ...dl(f.rev, pf.rev) },
      { label: 'Net revenue', value: rupee(f.net), note: rupee(f.refund) + ' refunded', ...dl(f.net, pf.net) },
      { label: 'Operating costs', value: rupee(f.costs), note: 'Store fees on top-ups', ...dl(f.costs, pf.costs, true) },
      { label: 'Contribution margin', value: rupee(f.margin), note: f.net ? Math.round(f.margin / f.net * 100) + '% of net revenue' : 'No revenue yet', ...dl(f.margin, pf.margin) },
    ];
    const months = [...Array(12).keys()].map((i) => 12 + i);
    const tot = (k) => F.fee[k] + F.ai[k] + F.store[k];
    const maxM = Math.max(...months.map(tot));
    const top = maxM > 0 ? Math.ceil(maxM / Math.pow(10, Math.floor(Math.log10(maxM)))) * Math.pow(10, Math.floor(Math.log10(maxM))) : 1000;
    const hv = s.hoverM;
    const src = SRC.map(([k, label, how, color]) => [k, label, k === 'fee' ? (100 - d.share) + '% of every paid chat and call' : how, color]);
    const sources = src.map(([k, label, how, color]) => { const c = hasPrev ? pctChange(f[k], pf[k]) : null; return { label, how, color, value: rupee(f[k]), share: f.rev ? Math.round(f[k] / f.rev * 100) + '%' : '—', delta: c == null ? (hasPrev && f[k] ? 'New' : '—') : (c >= 0 ? '+' : '−') + Math.abs(c) + '%', dColor: c == null ? '#5B6475' : c >= 0 ? '#15803D' : '#B42318' }; });
    const tc = hasPrev ? pctChange(f.rev, pf.rev) : null;
    const pl = [
      ['Gross bookings', rupee(f.bookings), 'head'], ['Paid to experts (' + d.share + '% of sessions)', '−' + rupee(f.payout), 'sub'], ['Vastu Store product cost', '−' + rupee(0), 'sub'],
      ['Platform revenue', rupee(f.rev), 'total'], ['Refunds', '−' + rupee(f.refund), 'sub'], ['Net revenue', rupee(f.net), 'total'],
      ['Play / App Store fee (15% of ' + rupee(f.topups) + ' top-ups)', '−' + rupee(f.storeFee), 'sub'], ['Anayra AI compute', 'Not tracked', 'sub'], ['SMS & OTP', 'Not tracked', 'sub'], ['Cloud & storage', 'Not tracked', 'sub'],
      ['Contribution margin', rupee(f.margin), 'grand'],
    ];
    // Today's balances.
    const dueEarn = d.earnings.reduce((t, e) => t + (e.balancePaise || 0), 0) / 100;
    const waiting = d.payouts.filter((p) => p.status === 'requested');
    const waitingAmt = waiting.reduce((t, p) => t + (p.amountPaise || 0), 0) / 100;
    const walletSum = d.wallets.reduce((t, w) => t + (w.balance || 0), 0);
    const cash = [
      { k: 'Expert payouts due', v: rupee(dueEarn + waitingAmt), note: rupee(waitingAmt) + ' requested by ' + waiting.length + ' expert' + (waiting.length === 1 ? '' : 's') + ', ' + rupee(dueEarn) + ' not yet withdrawn' },
      { k: 'User wallet balances', v: rupee(walletSum), note: 'Prepaid by users, not yet spent. Owed back if refunded.' },
      { k: 'Wallet top-ups', v: rupee(f.topups), note: 'Bought through Google Play and the App Store in this period' },
    ];
    const payerSet = new Set(); P.idx.forEach((i) => d.payers[i].forEach((x) => payerSet.add(x)));
    const aiU = new Set(), aiP = new Set(); P.idx.forEach((i) => { d.aiUsers[i].forEach((x) => aiU.add(x)); d.aiPayers[i].forEach((x) => aiP.add(x)); });
    const inPeriod = (t) => { if (!t) return false; const x = ist(t); const k = (x.y - y + 1) * 12 + x.m; return P.idx.includes(k); };
    const exS = d.expertSessions.filter((x) => inPeriod(x.at));
    const avgMin = exS.length ? Math.round(exS.reduce((t, x) => t + (x.minutes || 0), 0) / exS.length) : 0;
    const units = [
      { k: 'Paying users', v: payerSet.size.toLocaleString('en-IN'), note: P.idx.length > 1 ? 'Across the period' : 'This month' },
      { k: 'Revenue per paying user', v: payerSet.size ? rupee(f.rev / payerSet.size) : '—', note: 'Platform revenue ÷ paying users' },
      { k: 'Anayra free → paid', v: aiU.size ? Math.round(aiP.size / aiU.size * 100) + '%' : '—', note: 'Users who keep talking after the free minutes' },
      { k: 'Average expert session', v: avgMin + ' min', note: exS.length + ' paid sessions in this period' },
    ];
    // Top experts by platform fee, this month.
    const byExpert = new Map();
    d.expertSessions.filter((x) => { const t = ist(x.at); return x.at && t.y === y && t.m === d.month; }).forEach((x) => { const r = byExpert.get(x.targetId) || { n: 0, gmv: 0 }; r.n++; r.gmv += x.cost || 0; byExpert.set(x.targetId, r); });
    const topEx = [...byExpert.entries()].sort((a, b) => b[1].gmv - a[1].gmv).slice(0, 5).map(([id, r], i) => { const ex = d.apps.find((a) => a.id === id) || { name: 'Unknown expert', tint: 0, photo: '' }; return { rank: i + 1, ...r, name: ex.name, tint: ex.tint, photo: ex.photo, fee: r.gmv * d.cut }; });
    return html`
<div style="display:flex;align-items:flex-end;justify-content:space-between;gap:12px;flex-wrap:wrap">
<div><h1 class="h1">Revenue</h1><p class="muted" style="margin:4px 0 0;font-size:13px">${P.text} · ${P.cmp}</p></div>
<div role="tablist" aria-label="Period" style="display:flex;padding:4px;background:#ECEAF4;border-radius:12px">
${[['month', 'This month'], ['quarter', 'Last 3 months'], ['year', 'This year']].map(([k, label]) => { const on = s.period === k; return html`<button role="tab" aria-selected=${on} onClick=${() => this.setState({ period: k, hoverM: null })} style=${`height:34px;padding:0 14px;border:0;border-radius:9px;background:${on ? '#fff' : 'transparent'};color:${on ? '#1A202C' : '#5B6475'};box-shadow:${on ? '0 1px 3px rgba(20,16,58,.15)' : 'none'};font-size:12.5px;font-weight:600`}>${label}</button>`; })}
</div>
</div>
<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:14px">
${kpis.map((k) => html`<div class="card" style="padding:16px;display:flex;flex-direction:column;gap:8px">
<span class="muted" style="font-size:13px;font-weight:500">${k.label}</span>
<span style="font-size:26px;font-weight:700;line-height:1.1;font-variant-numeric:tabular-nums">${k.value}</span>
<span style="display:flex;align-items:center;gap:8px;flex-wrap:wrap">${k.hasDelta ? html`<${Pill} bg=${k.dBg} color=${k.dColor}>${k.delta}<//>` : null}<span class="muted small">${k.note}</span></span>
</div>`)}
</div>
<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(340px,1fr));gap:14px;align-items:start">
<section class="card" aria-labelledby="rvtrend" style="padding:16px 18px;grid-column:1/-1;min-width:0">
<div style="display:flex;align-items:flex-start;justify-content:space-between;gap:12px;flex-wrap:wrap">
<div><h2 id="rvtrend" class="h2">Platform revenue by month</h2><p class="muted small" style="margin:2px 0 0">${y}, in ₹ · ${MONTHS[d.month]} is month to date · highlighted: ${P.short}</p></div>
<div style="display:flex;gap:14px;flex-wrap:wrap" class="small">${src.map(([, label, , color]) => html`<span style="display:flex;align-items:center;gap:6px"><span style=${`width:10px;height:10px;border-radius:3px;background:${color}`}></span>${label}</span>`)}</div>
</div>
<div style="position:relative;margin-top:14px">
<div aria-hidden="true" style="position:absolute;inset:0 0 22px 0;display:flex;flex-direction:column;justify-content:space-between;pointer-events:none">${[1, 0.75, 0.5, 0.25, 0].map((t) => html`<div style="display:flex;align-items:center;gap:8px"><span class="muted" style="width:44px;text-align:right;font-size:11.5px;font-variant-numeric:tabular-nums">${t ? short(top * t) : '₹0'}</span><span style="flex:1;height:1px;background:#F1F1F5"></span></div>`)}</div>
<div role="img" aria-label="Stacked monthly platform revenue by source. The same numbers are in the table below." style="position:relative;height:220px;margin-left:52px;display:flex;align-items:flex-end;gap:8px">
${months.map((k, i) => { const t = tot(k); const hover = () => this.setState({ hoverM: k }); return html`<button onMouseEnter=${hover} onFocus=${hover} onMouseLeave=${() => this.setState({ hoverM: null })} onBlur=${() => this.setState({ hoverM: null })} aria-label=${MONTHS[i] + ' ' + y + ': ' + rupee(t) + ' platform revenue'} style=${`flex:1;height:100%;border:0;background:none;padding:0;display:flex;flex-direction:column;justify-content:flex-end;align-items:stretch;gap:0;opacity:${P.idx.includes(k) ? 1 : 0.4};cursor:default`}>
<span style=${`display:flex;flex-direction:column;justify-content:flex-end;gap:${t ? 2 : 0}px;height:${t / top * 100}%`}><span style=${`flex:${F.store[k]} 1 0;min-height:${F.store[k] ? '2px' : '0'};background:#E69A1F;border-radius:4px 4px 0 0`}></span><span style=${`flex:${F.ai[k]} 1 0;min-height:${F.ai[k] ? '2px' : '0'};background:#0E9F8F`}></span><span style=${`flex:${F.fee[k]} 1 0;background:#6C5CE7;border-radius:0 0 2px 2px`}></span></span>
<span class="muted" style="height:22px;display:flex;align-items:flex-end;justify-content:center;font-size:11.5px">${MONTHS[i]}</span>
</button>`; })}
${hv != null ? html`<div role="status" style=${`position:absolute;top:0;left:${(hv - 12 + 0.5) / 12 * 100}%;transform:translateX(-50%);min-width:190px;padding:10px 12px;border-radius:10px;background:#1A202C;color:#fff;font-size:12px;line-height:1.55;pointer-events:none;box-shadow:0 10px 24px -10px rgba(0,0,0,.4)`}><p style="margin:0 0 4px;font-weight:700">${MONTHS[hv - 12]} ${y} · ${rupee(tot(hv))}</p>${src.map(([k, label, , color]) => html`<p style="margin:0;display:flex;justify-content:space-between;gap:14px"><span style="display:flex;align-items:center;gap:6px"><span style=${`width:8px;height:8px;border-radius:2px;background:${color}`}></span>${label}</span><span style="font-variant-numeric:tabular-nums">${rupee(F[k][hv])}</span></p>`)}</div>` : null}
</div>
</div>
</section>
<section class="card" aria-labelledby="rvsrc" style="padding:4px 0 8px;min-width:0;grid-column:span 2;overflow-x:auto">
<h2 id="rvsrc" class="h2" style="padding:14px 18px 10px">Where revenue comes from</h2>
<table style="width:100%;border-collapse:collapse">
<thead><tr><th class="th" scope="col">Source</th><th class="th" scope="col" style="text-align:right">Revenue</th><th class="th" scope="col" style="text-align:right">Share</th><th class="th" scope="col" style="text-align:right">Change</th></tr></thead>
<tbody>
${sources.map((sr) => html`<tr><td class="td"><span style="display:flex;align-items:center;gap:8px"><span style=${`width:10px;height:10px;border-radius:3px;background:${sr.color};flex:none`}></span><span><span style="display:block;font-weight:600">${sr.label}</span><span class="muted small" style="display:block">${sr.how}</span></span></span></td><td class="td" style="text-align:right;font-variant-numeric:tabular-nums;font-weight:600">${sr.value}</td><td class="td" style="text-align:right;font-variant-numeric:tabular-nums">${sr.share}</td><td class="td" style=${`text-align:right;font-variant-numeric:tabular-nums;color:${sr.dColor}`}>${sr.delta}</td></tr>`)}
<tr><td class="td" style="font-weight:700">Total</td><td class="td" style="text-align:right;font-weight:700;font-variant-numeric:tabular-nums">${rupee(f.rev)}</td><td class="td" style="text-align:right">${f.rev ? '100%' : '—'}</td><td class="td" style=${`text-align:right;font-variant-numeric:tabular-nums;color:${tc == null ? '#5B6475' : tc >= 0 ? '#15803D' : '#B42318'}`}>${tc == null ? '—' : (tc >= 0 ? '+' : '−') + Math.abs(tc) + '%'}</td></tr>
</tbody>
</table>
</section>
<section class="card" aria-labelledby="rvcash" style="padding:16px 18px;min-width:0">
<h2 id="rvcash" class="h2" style="margin-bottom:4px">Money you’re holding</h2>
<p class="muted small" style="margin:0 0 10px">Today, not for the selected period (except top-ups)</p>
${cash.map((c) => html`<div style="padding:10px 0;border-top:1px solid #F1F1F5"><p style="margin:0;display:flex;justify-content:space-between;gap:12px;font-size:13px"><span style="font-weight:600">${c.k}</span><span style="font-weight:700;font-variant-numeric:tabular-nums">${c.v}</span></p><p class="muted small" style="margin:2px 0 0">${c.note}</p></div>`)}
</section>
<section class="card" aria-labelledby="rvpl" style="padding:16px 18px;min-width:0">
<h2 id="rvpl" class="h2" style="margin-bottom:10px">From revenue to margin</h2>
${pl.map(([k, v, t], i) => html`<div style=${`display:flex;justify-content:space-between;gap:12px;padding:${t === 'sub' ? '6px 0' : '9px 0'};border-top:${i && t !== 'sub' ? '1px solid #ECECF3' : '0'};font-size:13px`}><span style=${`color:${t === 'sub' ? '#5B6475' : '#1A202C'};font-weight:${t === 'sub' ? 400 : 700};padding-left:${t === 'sub' ? '12px' : '0'}`}>${k}</span><span style=${`font-variant-numeric:tabular-nums;white-space:nowrap;font-weight:${t === 'sub' ? 400 : 700};color:${t === 'grand' ? (f.margin < 0 ? '#B42318' : '#15803D') : t === 'sub' ? '#334155' : '#1A202C'}`}>${v}</span></div>`)}
</section>
<section class="card" aria-labelledby="rvunit" style="padding:16px 18px;min-width:0">
<h2 id="rvunit" class="h2" style="margin-bottom:10px">Unit economics</h2>
<div style="display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:10px">
${units.map((u) => html`<div style="padding:12px;border-radius:12px;background:#FAFAFC;border:1px solid #F1F1F5"><p class="muted small" style="margin:0">${u.k}</p><p style="margin:2px 0 0;font-size:18px;font-weight:700;font-variant-numeric:tabular-nums">${u.v}</p><p class="muted small" style="margin:2px 0 0">${u.note}</p></div>`)}
</div>
</section>
<section class="card" aria-labelledby="rvtop" style="padding:4px 0 8px;min-width:0">
<h2 id="rvtop" class="h2" style="padding:14px 18px 2px">Top experts by platform fee</h2>
<p class="muted small" style="margin:0;padding:0 18px 8px">This month</p>
${topEx.length ? topEx.map((t) => html`<div style="display:flex;align-items:center;gap:12px;padding:9px 18px;border-top:1px solid #F1F1F5"><span class="muted" style="width:18px;font-size:12px;font-weight:600">${t.rank}</span><${Avatar} size=${32} font=${12} tint=${t.tint} name=${t.name} photo=${t.photo} /><span style="flex:1;min-width:0"><span style="display:block;font-size:13px;font-weight:600">${t.name}</span><span class="muted small" style="display:block">${t.n} sessions · ${rupee(t.gmv)} booked</span></span><span style="font-size:13px;font-weight:700;font-variant-numeric:tabular-nums">${rupee(t.fee)}</span></div>`) : html`<p class="muted" style="margin:0;padding:12px 18px;font-size:13px;border-top:1px solid #F1F1F5">No paid expert sessions this month yet.</p>`}
</section>
</div>
<p class="muted small" style="margin:0">Live figures from Firebase (billing sessions and wallet top-ups, India time). Platform revenue = ${100 - d.share}% fee on expert sessions + Anayra paid minutes + Vastu Store margin. Expert payouts (${d.share}%) are shown as money passed through, not revenue. Refunds, AI compute, SMS and cloud costs aren’t recorded in Firebase, so they’re not included.</p>`;
  }

  // =================== APPLICATIONS ===================
  applications() {
    const s = this.state, q = s.q.trim().toLowerCase(), apps = s.data.apps.map((a) => this.decorate(a));
    const count = (st) => apps.filter((a) => st === 'all' || a.status === st).length;
    const specs = ['All', ...[...new Set(apps.flatMap((a) => a.specs))].sort()];
    const rows = apps.filter((a) => (s.appTab === 'all' || a.status === s.appTab) && (s.spec === 'All' || a.specs.includes(s.spec)) && (!q || (a.name + ' ' + a.city + ' ' + a.appId + ' ' + a.specText + ' ' + a.email).toLowerCase().includes(q)))
      .sort((x, y) => (x.status === 'pending' && y.status === 'pending') ? x.at - y.at : y.at - x.at);
    const scoring = !!this._scoringAll;
    return html`
<div style="display:flex;align-items:flex-end;justify-content:space-between;gap:12px;flex-wrap:wrap">
<div><h1 class="h1">Expert applications</h1><p class="muted" style="margin:4px 0 0;font-size:13px">Review new Vastu experts. Approving makes them visible in the app and unlocks their Partner app.</p></div>
</div>
<div role="tablist" aria-label="Application status" style="display:flex;gap:4px;border-bottom:1px solid #E5E3EE;flex-wrap:wrap">
${[['pending', 'Pending'], ['info', 'Awaiting info'], ['approved', 'Approved'], ['rejected', 'Rejected'], ['all', 'All']].map(([k, label]) => { const on = s.appTab === k; return html`<button role="tab" aria-selected=${on} onClick=${() => this.setState({ appTab: k })} style=${`height:42px;padding:0 14px;border:0;background:none;font-size:13.5px;font-weight:600;color:${on ? '#1A202C' : '#5B6475'};border-bottom:2px solid ${on ? '#6C5CE7' : 'transparent'};margin-bottom:-1px;display:flex;align-items:center;gap:8px`}>${label}<span style=${`min-width:22px;height:20px;padding:0 7px;border-radius:999px;background:${on ? '#6C5CE7' : '#ECECF3'};color:${on ? '#fff' : '#334155'};font-size:12px;display:inline-flex;align-items:center;justify-content:center`}>${count(k)}</span></button>`; })}
</div>
<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">${s.appTab === 'pending' || s.appTab === 'all' ? html`<button class="btn btn-primary btn-sm" onClick=${() => this.scoreAllPending()} aria-disabled=${scoring} style="margin-right:8px">${ICON.spark}${scoring ? ' Scoring…' : ' Score all pending with AI'}</button>` : null}<span class="muted small" style="margin-right:4px">Specialty</span>${specs.map((l) => html`<button class="chip" aria-pressed=${s.spec === l} onClick=${() => this.setState({ spec: l })}>${l}</button>`)}</div>
<div class="card" style="overflow-x:auto">
<table style="width:100%;border-collapse:collapse;min-width:960px">
<thead><tr><th class="th" scope="col">Applicant</th><th class="th" scope="col">Specialties</th><th class="th" scope="col">Experience</th><th class="th" scope="col">AI score</th><th class="th" scope="col">Fee (chat / video)</th><th class="th" scope="col">Submitted</th><th class="th" scope="col">Status</th><th class="th" scope="col"><span class="sr">Action</span></th></tr></thead>
<tbody>
${rows.map((a) => html`<tr class="row">
<td class="td"><div style="display:flex;align-items:center;gap:10px"><${Avatar} size=${36} font=${12.5} tint=${a.tint} name=${a.name} photo=${a.photo} /><div><p style="margin:0;font-weight:600">${a.name}</p><p class="muted small" style="margin:1px 0 0">${a.appId} · ${a.city}</p></div></div></td>
<td class="td"><div style="display:flex;gap:4px;flex-wrap:wrap;max-width:220px">${a.specs.map((sp) => html`<${Pill} bg="#F3F0FF" color="#4C3DB8" style="font-weight:500">${sp}<//>`)}</div></td>
<td class="td">${a.exp} yrs</td>
<td class="td">${a.hasAi ? html`<span class="pill" style=${`background:${a.aiBg};color:${a.aiColor}`} title=${a.aiTitle}>${a.aiText}</span>` : a.aiBusy ? html`<span class="muted small">Scoring…</span>` : html`<span class="muted small">Not scored</span>`}</td>
<td class="td"><span style="font-variant-numeric:tabular-nums">₹${a.feeChat} / ₹${a.feeVideo}</span><span class="muted small"> per min</span>${a.feeFlag ? html`<${Pill} bg="#FFF4E5" color="#9A4B00" style="margin-left:6px">Above range<//>` : null}</td>
<td class="td"><p style="margin:0">${fmtWhen(a.at)}</p>${a.open ? html`<${Pill} bg=${a.slaBg} color=${a.slaColor} style="margin-top:4px">${a.slaText}<//>` : null}</td>
<td class="td">${stPill(a.st)}</td>
<td class="td" style="text-align:right"><button class=${'btn btn-sm ' + (a.open ? 'btn-primary' : 'btn-ghost')} onClick=${a.openIt} aria-label=${(a.open ? 'Review ' : 'View ') + a.name}>${a.open ? 'Review' : 'View'}</button></td>
</tr>`)}
</tbody>
</table>
${rows.length === 0 ? html`<div style="padding:36px;text-align:center"><p class="h2">Nothing here</p><p class="muted" style="margin:4px 0 0;font-size:13px">No applications match this view.</p></div>` : null}
</div>`;
  }

  checksFor(a) {
    const saved = (this.state.data && a.review.checks) || {};
    return { ...saved, phone: !!a.phone };
  }

  async scoreApp(id) {
    const a = this.state.data.apps.find((x) => x.id === id); if (!a) return;
    this.setState((s) => ({ ai: { ...s.ai, [id]: { status: 'loading' } } }));
    await new Promise((r) => setTimeout(r, 450));
    const r = { ...ruleScore(a, this.checksFor(a)), source: 'Quick estimate from the policy rules', at: Date.now() };
    this.setState((s) => ({ ai: { ...s.ai, [id]: { status: 'done', ...r } } }));
    try { await fb.saveReview(id, { ai: r }); this.patchRaw('adminReviews', id, { ...(a.review || {}), ai: r }); } catch (e) { /* the score still shows */ }
  }
  async scoreAllPending() {
    if (this._scoringAll) return; this._scoringAll = true; this.forceUpdate();
    const ids = this.state.data.apps.filter((a) => a.status === 'pending' && !(this.state.ai[a.id] && this.state.ai[a.id].status === 'done') && !a.review.ai).map((a) => a.id);
    for (const id of ids) await this.scoreApp(id);
    this._scoringAll = false; this.forceUpdate(); this.flash(ids.length ? ids.length + ' applications scored' : 'All pending applications are already scored');
  }

  // =================== REVIEW ===================
  review() {
    const s = this.state, d = s.data;
    const raw = d.apps.find((a) => a.id === s.selId);
    if (!raw) return html`<p class="muted">This application no longer exists. <button class="btn btn-ghost btn-sm" onClick=${() => this.go('applications')}>Back to applications</button></p>`;
    const a = this.decorate(raw), chk = this.checksFor(raw), first = a.name.split(' ')[0];
    const checks = CHECKS.map(([k, label, sub, auto]) => { const on = !!chk[k]; return { label, sub, on, locked: auto, toggle: () => {
      if (auto) return this.flash(a.phone ? 'Verified automatically at sign-up' : 'No verified phone on this account');
      if (a.status === 'approved') return;
      const next = { ...(a.review.checks || {}), [k]: !on };
      this.patchRaw('adminReviews', a.id, { ...a.review, checks: next });
      fb.saveReview(a.id, { checks: next }).catch(() => this.flash('Couldn’t save the checklist'));
    } }; });
    const done = checks.filter((c) => c.on).length, allDone = done === checks.length;
    const fee = (p) => ({ price: p, net: Math.round(p * d.share) / 100, cut: Math.round(p * (100 - d.share)) / 100 });
    const rv = a.review;
    const banner = {
      approved: ['✓', 'Approved' + (a.eid ? ' · ' + a.eid : ''), a.name + ' is visible to users in the app and can use the Partner app. They sign in with ' + [a.phone && 'their phone number (OTP)', a.email && (a.eid ? 'their Expert ID and password' : 'their email and password')].filter(Boolean).join(' or ') + '.', '#ECFDF5', '#BBF7D0', '#14532D'],
      rejected: ['✕', 'Rejected', (rv.reason || 'Application rejected') + '. The applicant was notified in the app' + (rv.reapply === false ? '.' : ' and can apply again after 30 days.'), '#FEF3F2', '#FECDCA', '#7A271A'],
      info: ['i', 'Waiting for the applicant', 'Asked for: ' + (rv.infoAsked || 'more information') + '. The review clock is paused until they reply.', '#EAF2FD', '#C7DDF8', '#0F3F82'],
    }[a.status];
    const history = [{ text: 'Application submitted', when: fmtWhen(a.at), dot: '#94A3B8' }];
    if (a.phone) history.push({ text: 'Phone verified by OTP', when: fmtWhen(a.at), dot: '#16A34A' });
    (rv.history || []).forEach((h) => history.push({ text: h.text, when: fmtWhen(h.at) + (h.by ? ' · ' + h.by : ''), dot: h.dot || '#94A3B8' }));
    const r = s.ai[a.id] || (rv.ai ? { status: 'done', ...rv.ai } : {}), st = r.status;
    const tone = r.rec === 'approve' ? ['Recommend approve', '#ECFDF5', '#15803D', '#16A34A'] : r.rec === 'review' ? ['Review carefully', '#FFF7D6', '#7A5A00', '#D4A106'] : ['Recommend reject', '#FEF3F2', '#B42318', '#D92D20'];
    const isOpen = a.status !== 'approved';
    const note = s.notes[a.id] != null ? s.notes[a.id] : (rv.note || '');
    const facts = [{ k: 'Phone', v: a.phone || 'Not provided', ok: !!a.phone, okText: 'OTP verified' }, { k: 'Email', v: a.email || '—' }, { k: 'City', v: a.city }, { k: 'Experience', v: a.exp + ' years' }, { k: 'Joined', v: fmtDate(a.at) }, { k: 'Application ID', v: a.appId }];
    return html`
<button onClick=${() => this.go('applications')} style="align-self:flex-start;height:34px;border:0;background:none;padding:0;display:flex;align-items:center;gap:6px;font-size:13px;font-weight:600;color:#5B4BD6">${ICON.back}Expert applications</button>
<div class="card" style="padding:18px 20px;display:flex;align-items:center;gap:16px;flex-wrap:wrap">
<${Avatar} size=${56} font=${18} tint=${a.tint} name=${a.name} photo=${a.photo} />
<div style="flex:1 1 240px;min-width:0">
<div style="display:flex;align-items:center;gap:10px;flex-wrap:wrap"><h1 class="h1">${a.name}</h1>${stPill(a.st)}${a.open ? html`<${Pill} bg=${a.slaBg} color=${a.slaColor}>${a.slaText}<//>` : null}</div>
<p class="muted" style="margin:4px 0 0;font-size:13px">${a.appId} · Applied ${fmtWhen(a.at)} · ${a.city}</p>
</div>
${isOpen ? html`<div style="display:flex;gap:8px;flex-wrap:wrap">
${a.status !== 'rejected' ? html`<button class="btn btn-danger" onClick=${() => this.setState({ modal: 'reject', rj: { reason: '', msg: 'Namaste ' + first + ', thank you for applying to Vastu Talks. We’re unable to approve your expert profile right now.', reapply: true } })}>Reject</button>` : null}
<button class="btn btn-ghost" onClick=${() => this.setState({ modal: 'info', ri: { items: [], msg: 'Namaste ' + first + ', we need a little more information to finish reviewing your application.' } })}>Request info</button>
<button class="btn btn-primary" onClick=${() => { if (!allDone) return this.flash('Complete the verification checklist first'); this.setState({ modal: 'approve', apv: { eid: this.nextEid(), methods: { phone: !!a.phone, email: !!a.email } } }); }} aria-disabled=${!allDone} title=${allDone ? 'Approve this expert' : 'Complete the checklist to approve'}>Approve</button>
</div>` : null}
</div>
${banner ? html`<div role="status" style=${`display:flex;gap:12px;align-items:flex-start;padding:14px 16px;border-radius:14px;background:${banner[3]};border:1px solid ${banner[4]};color:${banner[5]}`}><span style="font-size:18px;line-height:1" aria-hidden="true">${banner[0]}</span><div style="flex:1"><p style="margin:0;font-size:14px;font-weight:700">${banner[1]}</p><p style="margin:3px 0 0;font-size:13px;line-height:1.5">${banner[2]}</p></div>${a.status === 'approved' ? html`<button class="btn btn-ghost btn-sm" onClick=${() => this.setState({ modal: 'creds', creds: this.credsFor(a, rv.logins || ['Phone OTP', 'Email'], a.eid, false) })}>View login details</button>` : null}</div>` : null}
<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(320px,1fr));gap:16px;align-items:start">
<div style="display:flex;flex-direction:column;gap:16px;grid-column:span 2;min-width:0">
<section class="card" style="padding:18px 20px" aria-labelledby="pf">
<h2 id="pf" class="h2" style="margin-bottom:12px">Profile</h2>
<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:14px 20px">
${facts.map((f) => html`<div><p class="muted small" style="margin:0">${f.k}</p><p style="margin:2px 0 0;font-size:13.5px;font-weight:600;display:flex;align-items:center;gap:6px;flex-wrap:wrap;word-break:break-word">${f.v}${f.ok ? html`<${Pill} bg="#ECFDF5" color="#15803D" style="padding:1px 8px">✓ ${f.okText}<//>` : null}</p></div>`)}
</div>
<p class="muted small" style="margin:16px 0 4px">Specialties</p>
<div style="display:flex;gap:6px;flex-wrap:wrap">${a.specs.map((sp) => html`<${Pill} bg="#F3F0FF" color="#4C3DB8" style="font-weight:500">${sp}<//>`)}</div>
<p class="muted small" style="margin:16px 0 4px">About</p>
<p style="margin:0;font-size:13.5px;line-height:1.65;color:#334155;white-space:pre-line">${a.bio || 'No introduction added yet.'}</p>
</section>
<section class="card" style="padding:18px 20px" aria-labelledby="fees">
<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap;margin-bottom:12px"><h2 id="fees" class="h2">Consultation fee</h2><span class="muted small">Platform keeps ${100 - d.share}% · expert receives ${d.share}%</span></div>
<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:12px">
${[{ label: 'Chat', ...fee(a.feeChat) }, { label: 'Video call', ...fee(a.feeVideo) }].map((fe) => html`<div style="padding:14px;border-radius:12px;background:#FAFAFC;border:1px solid #F1F1F5"><p class="muted small" style="margin:0">${fe.label}</p><p style="margin:2px 0 8px;font-size:20px;font-weight:700">₹${fe.price}<span class="muted" style="font-size:13px;font-weight:500">/min</span></p><p style="margin:0;font-size:12.5px;display:flex;justify-content:space-between"><span class="muted">Expert earns</span><span style="font-weight:600;color:#15803D">₹${fe.net}/min</span></p><p style="margin:2px 0 0;font-size:12.5px;display:flex;justify-content:space-between"><span class="muted">Platform fee</span><span style="font-weight:600">₹${fe.cut}/min</span></p></div>`)}
</div>
${!a.ownFee ? html`<p class="muted small" style="margin:12px 0 0">No fee set by the expert: the app’s default rate (₹${d.defaultRate}/min) applies.</p>` : null}
${a.feeFlag ? html`<p style="margin:12px 0 0;padding:10px 12px;border-radius:10px;background:#FFF4E5;color:#7A3E00;font-size:12.5px;line-height:1.5">Fee is above the usual ₹20–₹50/min range for ${a.exp} years’ experience. Consider asking the applicant to review it before approving.</p>` : null}
</section>
<section class="card" style="padding:18px 20px" aria-labelledby="docs">
<h2 id="docs" class="h2" style="margin-bottom:12px">Profile photo</h2>
<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(180px,220px));gap:12px">
<button onClick=${() => this.setState({ modal: 'doc', docKind: 'Photo' })} style="padding:0;border:1px solid #ECECF3;border-radius:12px;background:#fff;text-align:left;overflow:hidden;color:#1A202C"><span style="position:relative;display:flex;height:96px;align-items:center;justify-content:center;background:repeating-linear-gradient(135deg,#F7F6FC 0 8px,#F0EEF9 8px 16px);color:#5B6475;font-size:12px;font-family:ui-monospace,Menlo,monospace;overflow:hidden">${a.photo ? 'Photo' : 'No photo'}${a.photo ? html`<img src=${a.photo} alt="" style="position:absolute;inset:0;width:100%;height:100%;object-fit:cover" />` : null}</span><span style="display:block;padding:10px 12px"><span style="display:block;font-size:13px;font-weight:600">Profile photo (required)</span><span class="muted small" style="display:block">${a.photo ? 'JPG · ' + Math.round(a.photo.length * 0.75 / 1024) + ' KB' : 'Not uploaded'} · View</span></span></button>
</div>
</section>
</div>
<div style="display:flex;flex-direction:column;gap:16px;min-width:0">
<section class="card" aria-labelledby="aiscore" style="padding:18px 20px;border-color:#DDD6FE;background:linear-gradient(180deg,#FBFAFF,#fff)">
<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;margin-bottom:8px"><h2 id="aiscore" class="h2" style="display:flex;align-items:center;gap:8px"><span style="width:28px;height:28px;border-radius:8px;background:#6C5CE7;color:#fff;display:flex;align-items:center;justify-content:center">${ICON.spark}</span>AI profile score</h2>${st === 'done' ? html`<button class="btn btn-ghost btn-sm" onClick=${() => this.scoreApp(a.id)}>Re-score</button>` : null}</div>
${!st ? html`<p class="muted" style="margin:0 0 12px;font-size:12.5px;line-height:1.55">Reviews the profile, experience, fee, bio and checklist against the policy, then suggests whether to approve. You make the final decision.</p><button class="btn btn-primary" onClick=${() => this.scoreApp(a.id)} style="width:100%">${ICON.spark} Score this profile</button>` : null}
${st === 'loading' ? html`<div role="status" aria-live="polite" style="display:flex;align-items:center;gap:12px;padding:8px 0"><span aria-hidden="true" style="width:28px;height:28px;border-radius:50%;border:3px solid #E9E5FB;border-top-color:#6C5CE7;animation:aispin 0.9s linear infinite;flex:none"></span><span style="font-size:13px">Analysing ${a.name}’s profile… <span class="muted small" style="display:block">This takes a few seconds.</span></span></div>` : null}
${st === 'done' ? html`
<div style="display:flex;align-items:center;gap:14px;margin:4px 0 12px">
<div role="img" aria-label=${'AI score ' + r.score + ' out of 100'} style=${`width:76px;height:76px;border-radius:50%;background:conic-gradient(${tone[3]} 0 ${r.score * 3.6}deg,#EEEAFE ${r.score * 3.6}deg 360deg);display:flex;align-items:center;justify-content:center;flex:none`}><div style="width:60px;height:60px;border-radius:50%;background:#fff;display:flex;flex-direction:column;align-items:center;justify-content:center"><span style="font-size:22px;font-weight:700;line-height:1">${r.score}</span><span class="muted" style="font-size:11px">/100</span></div></div>
<div style="min-width:0"><${Pill} bg=${tone[1]} color=${tone[2]}>${tone[0]}<//><p style="margin:6px 0 0;font-size:13px;line-height:1.5">${r.summary}</p></div>
</div>
${r.strengths && r.strengths.length ? html`<p style="margin:0 0 4px;font-size:12.5px;font-weight:700;color:#15803D">Why it scores well</p>${r.strengths.map((x) => html`<p style="margin:0 0 4px;font-size:12.5px;line-height:1.5;display:flex;gap:8px"><span aria-hidden="true" style="color:#15803D;font-weight:700">✓</span><span>${x}</span></p>`)}` : null}
${r.concerns && r.concerns.length ? html`<p style="margin:10px 0 4px;font-size:12.5px;font-weight:700;color:#9A4B00">What lowers the score</p>${r.concerns.map((x) => html`<p style="margin:0 0 4px;font-size:12.5px;line-height:1.5;display:flex;gap:8px"><span aria-hidden="true" style="color:#9A4B00;font-weight:700">!</span><span>${x}</span></p>`)}` : null}
<div style="margin-top:10px;padding:10px 12px;border-radius:10px;background:#F7F6FC;font-size:12.5px;line-height:1.5"><b>Suggested next step:</b> ${r.next}</div>
<p class="muted small" style="margin:8px 0 0">${r.source} · ${fmtWhen(r.at)}</p>` : null}
</section>
<section class="card" style="padding:18px 20px" aria-labelledby="chk">
<div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:6px"><h2 id="chk" class="h2">Verification checklist</h2><${Pill} bg=${allDone ? '#ECFDF5' : '#F1F5F9'} color=${allDone ? '#15803D' : '#334155'}>${done} of ${checks.length} done<//></div>
<p class="muted small" style="margin:0 0 10px">All items are needed to approve. A clear profile photo is mandatory.</p>
${checks.map((c) => html`<button role="checkbox" aria-checked=${c.on} onClick=${c.toggle} aria-disabled=${c.locked} style="width:100%;display:flex;align-items:flex-start;gap:10px;padding:9px 0;border:0;border-top:1px solid #F1F1F5;background:none;text-align:left;color:#1A202C"><${Box} on=${c.on} border=${c.on ? '#6C5CE7' : '#BDBDCB'} /><span><span style="display:block;font-size:13px;font-weight:500">${c.label}</span><span class="muted small" style="display:block">${c.sub}</span></span></button>`)}
</section>
<section class="card" style="padding:18px 20px" aria-labelledby="notes">
<h2 id="notes" class="h2" style="margin-bottom:10px">Internal notes</h2>
<textarea class="field" rows="3" value=${note} onInput=${(e) => this.setState({ notes: { ...s.notes, [a.id]: e.target.value } })} onBlur=${(e) => { const v = e.target.value; if (v === (rv.note || '')) return; fb.saveReview(a.id, { note: v }).then(() => { this.patchRaw('adminReviews', a.id, { ...rv, note: v }); this.flash('Note saved'); }).catch(() => this.flash('Couldn’t save the note')); }} aria-label="Internal note" placeholder="Only visible to the admin team"></textarea>
</section>
<section class="card" style="padding:18px 20px" aria-labelledby="hist">
<h2 id="hist" class="h2" style="margin-bottom:10px">History</h2>
${history.map((h) => html`<div style="display:flex;gap:10px;padding:6px 0"><span class="dot" style=${`margin-top:6px;background:${h.dot}`}></span><div><p style="margin:0;font-size:13px">${h.text}</p><p class="muted small" style="margin:0">${h.when}</p></div></div>`)}
</section>
</div>
</div>`;
  }

  nextEid() {
    const used = this.state.data.apps.map((a) => Number((a.eid || '').replace(/\D/g, ''))).filter(Boolean);
    return 'VT-EXP-' + (used.length ? Math.max(...used) + 1 : 1001);
  }

  credsFor(a, logins, eid, sent) {
    const rows = [];
    if (logins.includes('Phone OTP') && a.phone) rows.push({ k: 'Sign-in phone (OTP)', v: a.phone, mono: false });
    if (logins.includes('Email') && a.email) rows.push({ k: 'Sign-in email', v: a.email, mono: false });
    if (eid) rows.push({ k: 'Expert ID', v: eid, mono: true });
    return { rows, sent, note: 'They sign in to the Partner app with ' + [logins.includes('Phone OTP') && 'their phone number and a one-time code', logins.includes('Email') && 'their Expert ID and the password they chose at sign-up'].filter(Boolean).join(', or ') + '. Forgot it? Use “Send password reset email” in their expert profile.' };
  }

  history(rv, text, dot) {
    const by = (this.state.user && this.state.user.email) || '';
    return [...(rv.history || []), { text, at: Date.now(), dot, by }];
  }

  async approve(a) {
    const s = this.state, apv = s.apv;
    const logins = [apv.methods.phone && 'Phone OTP', apv.methods.email && 'Email'].filter(Boolean);
    if (!logins.length) return this.flash('Choose at least one sign-in method');
    if (!/^VT-EXP-\d{3,}$/.test(apv.eid)) return this.flash('Expert ID should look like VT-EXP-1025');
    if (s.data.apps.some((x) => x.eid === apv.eid && x.id !== a.id)) return this.flash('That Expert ID is already in use');
    const rv = a.review, now = Date.now();
    const review = { status: 'approved', expertId: apv.eid, logins, decidedAtMillis: now, history: this.history(rv, 'Approved · ' + apv.eid, '#16A34A') };
    const ok = await this.write(async () => {
      await fb.setExpertFields(a.id, { pendingReview: false, expertId: apv.eid });
      await fb.saveReview(a.id, review);
      await fb.notifyUser(a.id, 'Your expert profile is approved', this.approveMessage(a, apv), 'login').catch(() => {});
    });
    if (!ok) return;
    this.patchRaw('experts', a.id, { pendingReview: false, expertId: apv.eid });
    this.patchRaw('adminReviews', a.id, { ...rv, ...review });
    this.setState({ modal: 'creds', creds: this.credsFor(a, logins, apv.eid, true) });
  }
  approveMessage(a, apv) {
    const first = a.name.split(' ')[0];
    const how = [apv.methods.phone && a.phone && a.phone + ' and an OTP', apv.methods.email && a.email && (apv.eid ? 'your Expert ID ' + apv.eid : 'your email ' + a.email) + ' and your password'].filter(Boolean).join(', or ');
    return 'Namaste ' + first + ', your Vastu Talks expert profile is approved' + (apv.eid ? ' (Expert ID ' + apv.eid + ')' : '') + '. ' + (how ? 'Sign in to the Partner app with ' + how + '.' : 'You can now sign in to the Partner app.');
  }

  // =================== EXPERTS ===================
  experts() {
    const s = this.state, q = s.q.trim().toLowerCase();
    const list = s.data.apps.filter((a) => a.status === 'approved');
    const rows = list.filter((e) => (s.exFilter === 'all' || (s.exFilter === 'suspended') === e.suspended) && (!q || (e.name + ' ' + e.eid + ' ' + e.city + ' ' + e.specText + ' ' + e.specs.join(' ') + ' ' + e.email).toLowerCase().includes(q)));
    const week = Date.now() - 7 * 24 * H;
    const logins = (e) => [e.phone && 'Phone OTP', e.email && 'Email'].filter(Boolean);
    return html`
<div><h1 class="h1">Experts</h1><p class="muted" style="margin:4px 0 0;font-size:13px">Approved experts, how they sign in, and their account status.</p></div>
<div style="display:flex;gap:8px;flex-wrap:wrap">${[['all', 'All'], ['active', 'Active'], ['suspended', 'Suspended']].map(([k, label]) => html`<button class="chip" aria-pressed=${s.exFilter === k} onClick=${() => this.setState({ exFilter: k })}>${label} · ${k === 'all' ? list.length : list.filter((e) => (k === 'suspended') === e.suspended).length}</button>`)}</div>
<div class="card" style="overflow-x:auto">
<table style="width:100%;border-collapse:collapse;min-width:860px">
<thead><tr><th class="th" scope="col">Expert</th><th class="th" scope="col">Expert ID</th><th class="th" scope="col">Sign-in</th><th class="th" scope="col">Rating</th><th class="th" scope="col">Sessions</th><th class="th" scope="col">Earned (net)</th><th class="th" scope="col">Status</th><th class="th" scope="col"><span class="sr">Action</span></th></tr></thead>
<tbody>
${rows.map((e) => html`<tr class="row">
<td class="td"><div style="display:flex;align-items:center;gap:10px"><${Avatar} size=${36} font=${12.5} tint=${e.tint} name=${e.name} photo=${e.photo} /><div><p style="margin:0;font-weight:600;display:flex;align-items:center;gap:6px">${e.name}${(e.review.decidedAtMillis || 0) > week ? html`<${Pill} bg="#FFF7D6" color="#7A5A00" style="padding:1px 8px">New<//>` : null}</p><p class="muted small" style="margin:1px 0 0">${e.specs.join(', ')} · ${e.city}</p></div></div></td>
<td class="td">${e.eid ? html`<code style="font-size:12.5px;padding:3px 8px;border-radius:6px;background:#F3F0FF;color:#4C3DB8;white-space:nowrap">${e.eid}</code>` : html`<span class="muted small">Not assigned</span>`}</td>
<td class="td"><div style="display:flex;gap:4px;flex-wrap:wrap">${logins(e).map((l) => html`<${Pill} bg="#F1F5F9" color="#334155" style="font-weight:500">${l}<//>`)}</div></td>
<td class="td" style="white-space:nowrap">${e.rating ? '★ ' + e.rating : 'No ratings yet'}</td>
<td class="td" style="font-variant-numeric:tabular-nums">${e.sessions.toLocaleString('en-IN')}</td>
<td class="td" style="font-variant-numeric:tabular-nums">${rupee(e.earned)}</td>
<td class="td">${e.suspended ? html`<${Pill} bg="#F1F5F9" color="#475569" dot="#94A3B8">Suspended<//>` : html`<${Pill} bg="#ECFDF5" color="#15803D" dot="#16A34A">Active<//>`}</td>
<td class="td" style="text-align:right"><button class="btn btn-ghost btn-sm" onClick=${() => this.setState({ drawer: { kind: 'expert', id: e.id } })} aria-label=${'Manage ' + e.name}>Manage</button></td>
</tr>`)}
</tbody>
</table>
${rows.length === 0 ? html`<div style="padding:36px;text-align:center"><p class="h2">No experts found</p><p class="muted" style="margin:4px 0 0;font-size:13px">Try another name, city or Expert ID.</p></div>` : null}
</div>`;
  }

  // =================== USERS ===================
  users() {
    const s = this.state, d = s.data, q = s.q.trim().toLowerCase();
    const rows = d.people.filter((u) => !q || (u.name + ' ' + u.email + ' ' + u.phone).toLowerCase().includes(q)).sort((x, y) => y.at - x.at);
    const thisMonth = (t) => { const x = ist(t); return t && x.y === d.year && x.m === d.month; };
    const monthSessions = d.sessions.filter((x) => thisMonth(x.at));
    const stats = [
      { label: 'Registered users', value: d.people.length.toLocaleString('en-IN') },
      { label: 'Active this month', value: new Set(monthSessions.map((x) => x.uid)).size.toLocaleString('en-IN') },
      { label: 'Anayra sessions this month', value: monthSessions.filter((x) => x.kind === 'agent').length.toLocaleString('en-IN') },
      { label: 'Paid consultations', value: d.expertSessions.filter((x) => (x.cost || 0) > 0).length.toLocaleString('en-IN') },
    ];
    return html`
<div><h1 class="h1">Users</h1><p class="muted" style="margin:4px 0 0;font-size:13px">People who use Vastu Talks to talk to Anayra and consult experts. A profile photo is required for every account.</p></div>
<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:14px">
${stats.map((k) => html`<div class="card" style="padding:14px 16px"><p class="muted" style="margin:0;font-size:12.5px">${k.label}</p><p style="margin:4px 0 0;font-size:22px;font-weight:700">${k.value}</p></div>`)}
</div>
<div class="card" style="overflow-x:auto">
<table style="width:100%;border-collapse:collapse;min-width:820px">
<thead><tr><th class="th" scope="col">User</th><th class="th" scope="col">Phone</th><th class="th" scope="col">Joined</th><th class="th" scope="col">Consultations</th><th class="th" scope="col">Anayra sessions</th><th class="th" scope="col">Wallet</th><th class="th" scope="col">Status</th><th class="th" scope="col"><span class="sr">Action</span></th></tr></thead>
<tbody>
${rows.map((u) => html`<tr class="row">
<td class="td"><div style="display:flex;align-items:center;gap:10px"><${Avatar} size=${36} font=${12.5} tint=${u.tint} name=${u.name} photo=${u.photo} /><div><p style="margin:0;font-weight:600">${u.name}</p><p class="muted small" style="margin:1px 0 0">${u.email}</p></div></div></td>
<td class="td">${u.phone}</td>
<td class="td">${fmtDate(u.at)}</td>
<td class="td" style="font-variant-numeric:tabular-nums">${u.consults}</td>
<td class="td" style="font-variant-numeric:tabular-nums">${u.scans}</td>
<td class="td" style="font-variant-numeric:tabular-nums">${rupee(u.wallet)}</td>
<td class="td">${u.blocked ? html`<${Pill} bg="#FEF3F2" color="#B42318" dot="#D92D20">Blocked<//>` : html`<${Pill} bg="#ECFDF5" color="#15803D" dot="#16A34A">Active<//>`}</td>
<td class="td" style="text-align:right"><button class="btn btn-ghost btn-sm" onClick=${() => this.openUser(u)} aria-label=${'View ' + u.name}>View</button></td>
</tr>`)}
</tbody>
</table>
${rows.length === 0 ? html`<div style="padding:36px;text-align:center"><p class="h2">No users found</p><p class="muted" style="margin:4px 0 0;font-size:13px">Try another name, email or phone number.</p></div>` : null}
</div>`;
  }

  async openUser(u) {
    this.setState({ drawer: { kind: 'user', id: u.id } });
    if (!this.state.txns[u.id]) { const t = await fb.recentTransactions(u.id); this.setState((s) => ({ txns: { ...s.txns, [u.id]: t } })); }
  }

  // =================== DRAWER ===================
  drawer() {
    const s = this.state;
    if (!s.drawer || !s.data) return null;
    const close = () => this.setState({ drawer: null });
    const rowsOf = (pairs) => pairs.map(([k, v], i) => html`<div style=${`display:flex;justify-content:space-between;gap:12px;padding:10px 0;border-bottom:${i < pairs.length - 1 ? '1px solid #F1F1F5' : '0'};font-size:13px`}><span class="muted">${k}</span><span style="font-weight:600;text-align:right;word-break:break-word">${v}</span></div>`);
    let body, foot, title, who;
    if (s.drawer.kind === 'expert') {
      const e = s.data.apps.find((x) => x.id === s.drawer.id); if (!e) return null;
      const act = !e.suspended;
      title = 'Expert profile';
      who = { name: e.name, sub: e.specs.join(', ') + ' · ' + e.city, photo: e.photo, tint: e.tint, pill: act ? ['Active', '#ECFDF5', '#15803D', '#16A34A'] : ['Suspended', '#F1F5F9', '#475569', '#94A3B8'] };
      body = html`<div style="border:1px solid #ECECF3;border-radius:12px;padding:2px 14px">${rowsOf([['Expert ID', e.eid || 'Not assigned'], ['Sign-in', [e.phone && 'Phone OTP', e.email && 'Email'].filter(Boolean).join(' · ') || '—'], ['Phone', e.phone || '—'], ['Email', e.email || '—'], ['Rating', e.rating ? '★ ' + e.rating + ' (' + e.ratingCount + ')' : 'No ratings yet'], ['Sessions', e.sessions.toLocaleString('en-IN')], ['Fee (chat / video)', '₹' + e.feeChat + ' / ₹' + e.feeVideo + ' per min'], ['Earned (after ' + (100 - s.data.share) + '% fee)', rupee(e.earned)]])}</div>
<div style="display:flex;flex-direction:column;gap:8px"><p class="h2" style="font-size:14px">Sign-in access</p>
<button class="btn btn-ghost" onClick=${() => this.write(() => fb.notifyUser(e.id, 'Your Vastu Talks Partner login', this.approveMessage(e, { eid: e.eid, methods: { phone: true, email: true } }), 'login'), 'Login details sent to ' + e.name.replace('Dr. ', '').split(' ')[0] + ' in the app and by email')} style="justify-content:flex-start">Resend login details (app + email)</button>
${e.email ? html`<button class="btn btn-ghost" onClick=${() => this.write(() => fb.resetPassword(e.email), 'Password reset email sent to ' + e.email)} style="justify-content:flex-start">Send password reset email</button>` : null}
</div>`;
      foot = html`<button class=${'btn ' + (act ? 'btn-danger' : 'btn-primary')} onClick=${async () => { if (await this.write(() => fb.setExpertFields(e.id, { suspended: act }), act ? e.name + ' suspended · hidden from users' : e.name + ' reactivated')) this.patchRaw('experts', e.id, { suspended: act }); }}>${act ? 'Suspend expert' : 'Reactivate expert'}</button>`;
    } else {
      const u = s.data.people.find((x) => x.id === s.drawer.id); if (!u) return null;
      const act = !u.blocked, tx = s.txns[u.id];
      title = 'User profile';
      who = { name: u.name, sub: u.email, photo: u.photo, tint: u.tint, pill: act ? ['Active', '#ECFDF5', '#15803D', '#16A34A'] : ['Blocked', '#FEF3F2', '#B42318', '#D92D20'] };
      body = html`<div style="border:1px solid #ECECF3;border-radius:12px;padding:2px 14px">${rowsOf([['Phone', u.phone], ['Joined', fmtDate(u.at)], ['Expert consultations', String(u.consults)], ['Anayra sessions', String(u.scans)], ['Total spent', rupee(u.spent)], ['Wallet balance', rupee(u.wallet)]])}</div>
<div style="display:flex;flex-direction:column;gap:8px"><p class="h2" style="font-size:14px">Recent activity</p>
${!tx ? html`<p class="muted small" style="margin:0">Loading…</p>` : tx.length === 0 ? html`<p class="muted small" style="margin:0">No wallet activity yet.</p>` : tx.map((t) => html`<p style="margin:0;font-size:13px;display:flex;justify-content:space-between;gap:12px"><span>${t.title || 'Wallet'} · ${(t.amount || 0) < 0 ? '−' : '+'}${rupee(Math.abs(t.amount || 0))}</span><span class="muted small">${fmtWhen(t.at)}</span></p>`)}
</div>`;
      foot = html`<button class=${'btn ' + (act ? 'btn-danger' : 'btn-primary')} onClick=${async () => { if (await this.write(() => fb.setUserFlag(u.id, { blocked: act }), act ? u.name + ' blocked' : u.name + ' unblocked')) this.patchRaw('adminFlags', u.id, { blocked: act }); }}>${act ? 'Block user' : 'Unblock user'}</button>`;
    }
    return html`
<div onClick=${close} style="position:fixed;inset:0;background:rgba(20,16,58,.35);z-index:40"></div>
<aside role="dialog" aria-modal="true" aria-label=${who.name} style="position:fixed;top:0;right:0;bottom:0;width:min(420px,100%);background:#fff;z-index:41;box-shadow:-20px 0 40px -20px rgba(20,16,58,.35);display:flex;flex-direction:column">
<div style="display:flex;align-items:center;justify-content:space-between;padding:16px 20px;border-bottom:1px solid #ECECF3"><p class="h2">${title}</p><button onClick=${close} aria-label="Close" style="width:36px;height:36px;border-radius:50%;border:0;background:#F1F1F6;display:flex;align-items:center;justify-content:center">${ICON.close}</button></div>
<div style="flex:1;overflow-y:auto;padding:20px;display:flex;flex-direction:column;gap:18px">
<div style="display:flex;align-items:center;gap:14px"><${Avatar} size=${56} font=${18} tint=${who.tint} name=${who.name} photo=${who.photo} /><div style="min-width:0"><p style="margin:0;font-size:17px;font-weight:700">${who.name}</p><p class="muted" style="margin:2px 0 0;font-size:13px;word-break:break-word">${who.sub}</p><${Pill} bg=${who.pill[1]} color=${who.pill[2]} dot=${who.pill[3]} style="margin-top:6px">${who.pill[0]}<//></div></div>
${body}
</div>
<div style="padding:14px 20px;border-top:1px solid #ECECF3;display:flex;gap:8px;justify-content:flex-end">${foot}</div>
</aside>`;
  }

  // =================== MODALS ===================
  modal() {
    const s = this.state;
    if (!s.modal || !s.data) return null;
    const a0 = s.data.apps.find((a) => a.id === s.selId); if (!a0) return null;
    const a = this.decorate(a0), first = a.name.split(' ')[0];
    const closeModal = () => this.setState({ modal: null });
    const titles = { approve: ['Approve ' + a.name, 'Make them visible in the app and choose how they sign in.'], creds: [a.name + ' is approved', 'Share these details if they need them again.'], reject: ['Reject ' + a.name + '’s application', 'The applicant will be told why.'], info: ['Ask ' + first + ' for more information', 'They’ll get a notification in the app with your request.'], doc: ['Profile photo · ' + a.name, 'Uploaded with the application'] };
    let body;
    if (s.modal === 'approve') {
      const apv = s.apv, methodsOn = apv.methods.phone || apv.methods.email;
      const disabled = !methodsOn || !/^VT-EXP-\d{3,}$/.test(apv.eid) || s.busy;
      const methods = [['phone', 'Phone number + OTP', a.phone ? 'Signs in with ' + a.phone + '. No password needed.' : 'No phone number on this account.', !!a.phone], ['email', 'Email + password', a.email ? 'Signs in with ' + a.email + ' and the password they chose at sign-up.' : 'No email on this account.', !!a.email]];
      const recipients = [['app', 'Partner app notification', a.name, 'Sent', '#EEEAFE', '#4C3DB8'], ['mail', 'Expert’s registered email', a.email || '—', 'Copy', '#ECFDF5', '#15803D'], ['sms', 'Expert’s registered phone', a.phone || '—', 'Copy', '#FFF7D6', '#7A5A00']];
      body = html`<div style="padding:12px 22px 22px;display:flex;flex-direction:column;gap:16px">
<label style="display:flex;flex-direction:column;gap:6px;font-size:13px;font-weight:600">Expert ID
<span style="display:flex;gap:8px"><input class="field" value=${apv.eid} onInput=${(e) => this.setState({ apv: { ...apv, eid: e.target.value.toUpperCase().slice(0, 14) } })} style="font-family:ui-monospace,Menlo,monospace;font-weight:600;letter-spacing:.02em" /><button class="btn btn-ghost" onClick=${() => this.setState({ apv: { ...apv, eid: 'VT-EXP-' + (Number(this.nextEid().slice(7)) + 1 + Math.floor(Math.random() * 20)) } })} style="height:42px">New ID</button></span>
<span class="muted small" style="font-weight:400">Generated automatically. Shown on their profile and used by the team to find them.</span></label>
<fieldset style="border:0;padding:0;margin:0;display:flex;flex-direction:column;gap:8px">
<legend style="font-size:13px;font-weight:600;margin-bottom:6px">How can the expert sign in?</legend>
${methods.map(([k, title, sub, possible]) => { const on = !!apv.methods[k]; return html`<button role="checkbox" aria-checked=${on} aria-disabled=${!possible} onClick=${() => possible && this.setState({ apv: { ...apv, methods: { ...apv.methods, [k]: !on } } })} style=${`display:flex;gap:12px;align-items:flex-start;padding:12px;border-radius:12px;border:1px solid ${on ? '#C4B5FD' : '#DCDCE6'};background:${on ? '#F7F5FF' : '#fff'};text-align:left;color:#1A202C`}><${Box} on=${on} /><span><span style="display:block;font-size:13.5px;font-weight:600">${title}</span><span class="muted small" style="display:block;line-height:1.45">${sub}</span></span></button>`; })}
</fieldset>
<div style="display:flex;flex-direction:column;gap:8px">
<p style="margin:0;font-size:13px;font-weight:600">Login details will be shared with</p>
<div style="border:1px solid #ECECF3;border-radius:12px;padding:2px 14px">
${recipients.map(([k, label, v, tag, tint, color], i) => html`<div style=${`display:flex;align-items:center;gap:12px;padding:10px 0;border-bottom:${i < 2 ? '1px solid #F1F1F5' : '0'}`}><span style=${`width:32px;height:32px;border-radius:10px;background:${tint};color:${color};display:flex;align-items:center;justify-content:center;flex:none`}>${ICON[k]}</span><span style="flex:1;min-width:0"><span class="muted small" style="display:block">${label}</span><span style="display:block;font-size:13px;font-weight:600;word-break:break-all">${v}</span></span><${Pill} bg="#F1F5F9" color="#334155">${tag}<//></div>`)}
</div>
</div>
<div style="padding:12px 14px;border-radius:12px;background:#F7F6FC;font-size:12.5px;line-height:1.6;color:#334155"><b>Message preview:</b> ${this.approveMessage(a, apv)}</div>
<div style="display:flex;gap:8px;justify-content:flex-end"><button class="btn btn-ghost" onClick=${closeModal}>Cancel</button><button class="btn btn-primary" onClick=${() => !disabled && this.approve(a)} aria-disabled=${disabled}>${s.busy ? 'Approving…' : 'Approve & create login'}</button></div>
</div>`;
    } else if (s.modal === 'creds') {
      const cr = s.creds || { rows: [] };
      const msg = this.approveMessage(a, { eid: a.eid, methods: { phone: true, email: true } });
      body = html`<div style="padding:12px 22px 22px;display:flex;flex-direction:column;gap:14px">
<div style="padding:12px 14px;border-radius:12px;background:#ECFDF5;color:#14532D;font-size:13px;display:flex;flex-direction:column;gap:6px"><p style="margin:0;font-weight:700">✓ ${cr.sent ? 'Approved · expert notified' : 'Approved'}</p><p style="margin:0;display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap"><span>Partner app notification</span><span style="font-weight:600">${cr.sent ? 'Sent just now' : 'Sent when approved'}</span></p><p style="margin:0;display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap"><span>Email with Expert ID</span><span style="font-weight:600">${cr.sent ? 'Sent just now' : 'Sent when approved'}</span></p><p style="margin:0;display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap"><span>Visible to users</span><span style="font-weight:600">${a.suspended ? 'No (suspended)' : 'Yes'}</span></p></div>
${cr.rows.map((r) => html`<div style="display:flex;align-items:center;gap:12px;padding:12px 14px;border:1px solid #ECECF3;border-radius:12px"><div style="flex:1;min-width:0"><p class="muted small" style="margin:0">${r.k}</p><p style=${`margin:2px 0 0;font-size:15px;font-weight:700;word-break:break-all;font-family:${r.mono ? 'ui-monospace,Menlo,monospace' : 'inherit'}`}>${r.v}</p></div><button class="btn btn-ghost btn-sm" onClick=${() => this.copy(r.v, r.k)} aria-label=${'Copy ' + r.k}>Copy</button></div>`)}
<div style="display:flex;align-items:center;gap:12px;padding:12px 14px;border:1px solid #ECECF3;border-radius:12px"><div style="flex:1;min-width:0"><p class="muted small" style="margin:0">Message for email or SMS</p><p style="margin:2px 0 0;font-size:12.5px;line-height:1.5">${msg}</p></div><button class="btn btn-ghost btn-sm" onClick=${() => this.copy(msg, 'Message')} aria-label="Copy message">Copy</button></div>
<p class="muted small" style="margin:0;line-height:1.5">${cr.note}</p>
<div style="display:flex;gap:8px;justify-content:flex-end"><button class="btn btn-ghost" onClick=${() => this.go('experts', { exFilter: 'all' })}>View in Experts</button><button class="btn btn-primary" onClick=${() => this.go('applications', { appTab: 'pending' })}>Back to applications</button></div>
</div>`;
    } else if (s.modal === 'reject') {
      const rj = s.rj, disabled = !rj.reason || s.busy;
      const confirm = async () => {
        if (!rj.reason) return this.flash('Choose a reason');
        const review = { status: 'rejected', reason: rj.reason, reapply: rj.reapply, decidedAtMillis: Date.now(), history: this.history(a.review, 'Rejected · ' + rj.reason, '#D92D20') };
        const ok = await this.write(async () => { await fb.saveReview(a.id, review); await fb.notifyUser(a.id, 'Update on your expert application', rj.msg + (rj.reapply ? ' You can apply again after 30 days.' : '')).catch(() => {}); }, a.name + '’s application rejected · applicant notified');
        if (ok) { this.patchRaw('adminReviews', a.id, { ...a.review, ...review }); this.setState({ modal: null }); }
      };
      body = html`<div style="padding:12px 22px 22px;display:flex;flex-direction:column;gap:14px">
<fieldset style="border:0;padding:0;margin:0"><legend style="font-size:13px;font-weight:600;margin-bottom:8px">Reason</legend><div role="radiogroup" style="display:flex;flex-wrap:wrap;gap:8px">${REASONS.map((r) => html`<button role="radio" aria-checked=${rj.reason === r} class="chip" aria-pressed=${rj.reason === r} onClick=${() => this.setState({ rj: { ...rj, reason: r } })}>${r}</button>`)}</div></fieldset>
<label style="display:flex;flex-direction:column;gap:6px;font-size:13px;font-weight:600">Message to applicant<textarea class="field" rows="4" value=${rj.msg} onInput=${(e) => this.setState({ rj: { ...rj, msg: e.target.value } })} style="font-weight:400"></textarea></label>
<button role="checkbox" aria-checked=${rj.reapply} onClick=${() => this.setState({ rj: { ...rj, reapply: !rj.reapply } })} style="display:flex;gap:10px;align-items:center;padding:0;border:0;background:none;text-align:left;font-size:13px;color:#1A202C"><${Box} on=${rj.reapply} />Allow them to apply again after 30 days</button>
<div style="display:flex;gap:8px;justify-content:flex-end"><button class="btn btn-ghost" onClick=${closeModal}>Cancel</button><button class="btn btn-danger-solid" onClick=${() => !disabled && confirm()} aria-disabled=${disabled}>Reject application</button></div>
</div>`;
    } else if (s.modal === 'info') {
      const ri = s.ri, disabled = !ri.items.length || s.busy;
      const confirm = async () => {
        if (!ri.items.length) return this.flash('Choose what’s missing');
        const review = { status: 'info', infoAsked: ri.items.join(', '), history: this.history(a.review, 'More information requested · ' + ri.items.join(', '), '#1D6FE0') };
        const ok = await this.write(async () => { await fb.saveReview(a.id, review); await fb.notifyUser(a.id, 'We need a little more information', ri.msg + ' Needed: ' + ri.items.join(', ') + '.'); }, 'Request sent to ' + first);
        if (ok) {
          this.patchRaw('adminReviews', a.id, { ...a.review, ...review }); this.setState({ modal: null });
          // Also by email, SMS and WhatsApp (onInfoRequested sends them); report how each went.
          this.flash('Sent in the app · sending email, SMS and WhatsApp…');
          const d = await fb.requestInfo(a.id, ri.items, ri.msg).catch((e) => { console.error(e); return null; });
          const label = (v) => v === 'sent' ? 'sent' : v || 'no answer';
          this.flash(d ? 'Email ' + label(d.email) + ' · SMS ' + label(d.sms) + ' · WhatsApp ' + label(d.whatsapp) : 'Couldn’t confirm email/SMS/WhatsApp. Check the function logs.');
          if (d) fb.saveReview(a.id, { infoDelivery: d }).catch(() => {});
        }
      };
      body = html`<div style="padding:12px 22px 22px;display:flex;flex-direction:column;gap:14px">
<fieldset style="border:0;padding:0;margin:0"><legend style="font-size:13px;font-weight:600;margin-bottom:8px">What’s missing?</legend><div style="display:flex;flex-wrap:wrap;gap:8px">${INFO_ITEMS.map((r) => { const on = ri.items.includes(r); return html`<button class="chip" aria-pressed=${on} onClick=${() => this.setState({ ri: { ...ri, items: on ? ri.items.filter((x) => x !== r) : [...ri.items, r] } })}>${r}</button>`; })}</div></fieldset>
<label style="display:flex;flex-direction:column;gap:6px;font-size:13px;font-weight:600">Message to applicant<textarea class="field" rows="4" value=${ri.msg} onInput=${(e) => this.setState({ ri: { ...ri, msg: e.target.value } })} style="font-weight:400"></textarea></label>
<p class="muted small" style="margin:0">Sent in the app and by email, SMS and WhatsApp. The 24-hour review clock pauses until they reply.</p>
<div style="display:flex;gap:8px;justify-content:flex-end"><button class="btn btn-ghost" onClick=${closeModal}>Cancel</button><button class="btn btn-primary" onClick=${() => !disabled && confirm()} aria-disabled=${disabled}>Send request</button></div>
</div>`;
    } else if (s.modal === 'doc') {
      body = html`<div style="padding:12px 22px 22px;display:flex;flex-direction:column;gap:14px">
<div role="img" aria-label="Profile photo preview" style="position:relative;overflow:hidden;height:280px;border-radius:12px;background:repeating-linear-gradient(135deg,#F7F6FC 0 10px,#F0EEF9 10px 20px);display:flex;align-items:center;justify-content:center;color:#5B6475;font-size:12px;font-family:ui-monospace,Menlo,monospace">${a.photo ? 'Photo preview' : 'No photo uploaded'}${a.photo ? html`<img src=${a.photo} alt="" style="position:absolute;inset:0;width:100%;height:100%;object-fit:contain;background:#F7F6FC" />` : null}</div>
<div style="display:flex;gap:8px;justify-content:flex-end"><button class="btn btn-ghost" onClick=${closeModal}>Close</button>${a.photo && a.status !== 'approved' ? html`<button class="btn btn-primary" onClick=${() => { const next = { ...(a.review.checks || {}), photo: true }; this.patchRaw('adminReviews', a.id, { ...a.review, checks: next }); fb.saveReview(a.id, { checks: next }).catch(() => this.flash('Couldn’t save the checklist')); this.setState({ modal: null }); this.flash('Photo marked as checked'); }}>Mark as checked</button>` : null}</div>
</div>`;
    }
    const t = titles[s.modal];
    return html`<div style="position:fixed;inset:0;background:rgba(20,16,58,.45);z-index:50;display:flex;align-items:center;justify-content:center;padding:20px">
<div role="dialog" aria-modal="true" aria-label=${t[0]} style="width:min(520px,100%);max-height:92vh;overflow-y:auto;background:#fff;border-radius:18px;box-shadow:0 30px 60px -20px rgba(20,16,58,.5)">
<div style="display:flex;align-items:flex-start;justify-content:space-between;gap:12px;padding:20px 22px 6px"><div><p class="h2" style="font-size:18px">${t[0]}</p><p class="muted" style="margin:3px 0 0;font-size:13px">${t[1]}</p></div><button onClick=${closeModal} aria-label="Close" style="width:36px;height:36px;border-radius:50%;border:0;background:#F1F1F6;display:flex;align-items:center;justify-content:center;flex:none">${ICON.close}</button></div>
${body}
</div>
</div>`;
  }
}

document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && window.__app) window.__app.setState({ modal: null, drawer: null }); });
render(html`<${App} ref=${(c) => { window.__app = c; }} />`, document.getElementById('app'));
