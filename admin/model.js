// Turns the raw Firestore collections into what each admin screen shows.

export const TINTS = [['#EEEAFE', '#4C3DB8'], ['#FDE68A', '#7A4A00'], ['#BBF7D0', '#166534'], ['#FBCFE8', '#9D174D'], ['#BAE6FD', '#075985'], ['#FED7AA', '#9A3412'], ['#E2E8F0', '#334155']];
export const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
export const H = 3600 * 1000;
const IST = 5.5 * H;

export const tintOf = (id) => { let h = 0; for (const c of String(id)) h = (h * 31 + c.charCodeAt(0)) >>> 0; return h % TINTS.length; };
export const initialsOf = (n) => (n || '?').replace('Dr. ', '').split(/\s+/).filter(Boolean).map((w) => w[0]).join('').slice(0, 2).toUpperCase() || '?';
export const photoSrc = (p) => !p ? '' : (p.startsWith('data:') || p.startsWith('http')) ? p : 'data:image/jpeg;base64,' + p;
export const rupee = (n) => (Math.round(n || 0) < 0 ? '−' : '') + '₹' + Math.abs(Math.round(n || 0)).toLocaleString('en-IN');
export const short = (n) => n >= 100000 ? '₹' + (n / 100000).toFixed(n >= 1000000 ? 1 : 2).replace(/\.?0+$/, '') + 'L' : n >= 1000 ? '₹' + Math.round(n / 1000) + 'k' : '₹' + Math.round(n);
export const pctChange = (a, b) => b ? Math.round((a - b) / b * 100) : null;
export const fmtWhen = (t) => { if (!t) return '—'; const h = Math.round((Date.now() - t) / H); return h < 1 ? 'just now' : h < 24 ? h + 'h ago' : Math.round(h / 24) + 'd ago'; };
export const fmtDate = (t) => t ? new Date(t).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kolkata' }) : '—';
/** { y, m, d } of a time in India. */
export const ist = (t) => { const d = new Date((Number(t) || 0) + IST); return { y: d.getUTCFullYear(), m: d.getUTCMonth(), day: d.toISOString().slice(0, 10) }; };

export const ST = {
  pending: ['Pending review', '#FFF7D6', '#7A5A00', '#D4A106'],
  info: ['Awaiting info', '#EAF2FD', '#0F3F82', '#1D6FE0'],
  approved: ['Approved', '#ECFDF5', '#15803D', '#16A34A'],
  rejected: ['Rejected', '#FEF3F2', '#B42318', '#D92D20'],
};

/** Applications are the experts/ docs; the admin's decision and notes live in adminReviews/. */
export function derive(d) {
  const share = Math.min(100, Math.max(0, Number(d.config.expertSharePercent) || 75));
  const cut = (100 - share) / 100;
  const defaultRate = Number(d.config.expertRatePerMin) || 5;
  const users = new Map(d.users.map((u) => [u.id, u]));
  const reviews = new Map(d.adminReviews.map((r) => [r.id, r]));
  const flags = new Map(d.adminFlags.map((f) => [f.id, f]));
  const wallets = new Map(d.wallets.map((w) => [w.id, w]));
  const earnings = new Map(d.expertEarnings.map((e) => [e.id, e]));
  const stats = new Map(d.expertStats.map((s) => [s.id, s]));
  const sessions = d.billingSessions.filter((s) => (s.minutes || 0) > 0);
  const expertSessions = sessions.filter((s) => s.kind === 'expert');

  const apps = d.experts.map((e) => {
    const u = users.get(e.id) || {}, r = reviews.get(e.id) || {};
    const status = e.pendingReview === true ? (r.status === 'rejected' || r.status === 'info' ? r.status : 'pending') : 'approved';
    const specs = String(e.specialty || '').split(',').map((s) => s.trim()).filter(Boolean);
    return {
      id: e.id, appId: 'A-' + e.id.slice(0, 6).toUpperCase(), name: e.name || u.name || 'Unnamed', city: e.city || '—', exp: Number(e.experienceYears) || 0,
      specs: specs.length ? specs : ['Vastu'], feeChat: Number(e.chatRatePerMin) || defaultRate, feeVideo: Number(e.videoRatePerMin) || defaultRate,
      ownFee: !!(e.chatRatePerMin || e.videoRatePerMin),
      phone: u.phone || '', email: e.email || u.email || '', langs: '', bio: e.bio || '', photo: photoSrc(e.photo || u.photo),
      at: Number(e.createdAtMillis) || Number(u.createdAtMillis) || 0, status, review: r, tint: tintOf(e.id),
      eid: e.expertId || r.expertId || '', suspended: !!e.suspended, online: !!e.online,
      sessions: Math.max(Number(e.consultationsCompleted) || 0, expertSessions.filter((s) => s.targetId === e.id).length),
      earned: ((earnings.get(e.id) || {}).totalPaise || 0) / 100,
      rating: (() => { const s = stats.get(e.id); return s && s.ratingCount ? Math.round(s.ratingSum / s.ratingCount * 10) / 10 : 0; })(),
      ratingCount: (stats.get(e.id) || {}).ratingCount || 0,
    };
  });

  const people = d.users.filter((u) => u.role !== 'VASTU_EXPERT').map((u) => {
    const mine = sessions.filter((s) => s.uid === u.id);
    return {
      id: u.id, name: u.name || 'Unnamed', email: u.email || '—', phone: u.phone || '—', photo: photoSrc(u.photo), at: Number(u.createdAtMillis) || 0,
      consults: mine.filter((s) => s.kind === 'expert').length, scans: mine.filter((s) => s.kind === 'agent').length,
      wallet: (wallets.get(u.id) || {}).balance || 0, blocked: !!(flags.get(u.id) || {}).blocked, tint: tintOf(u.id),
      spent: mine.reduce((t, s) => t + (s.cost || 0), 0),
    };
  });

  // Money, bucketed by month (India time) for the current year and the one before.
  const now = ist(Date.now());
  const blank = () => Array.from({ length: 24 }, () => 0);
  const FIN = { fee: blank(), gmv: blank(), ai: blank(), store: blank(), refund: blank(), topups: blank() };
  const payers = Array.from({ length: 24 }, () => new Set());
  const aiUsers = Array.from({ length: 24 }, () => new Set()), aiPayers = Array.from({ length: 24 }, () => new Set());
  const slot = (t) => { if (!t) return -1; const x = ist(t); const k = (x.y - now.y + 1) * 12 + x.m; return k >= 0 && k < 24 ? k : -1; };
  for (const s of sessions) {
    const k = slot(s.at); if (k < 0) continue;
    const cost = s.cost || 0;
    if (s.kind === 'expert') { FIN.gmv[k] += cost; FIN.fee[k] += cost * cut; }
    else { FIN.ai[k] += cost; aiUsers[k].add(s.uid); if (cost > 0) aiPayers[k].add(s.uid); }
    if (cost > 0) payers[k].add(s.uid);
  }
  for (const p of [...d.playPurchases, ...d.applePurchases]) { const k = slot(p.at); if (k >= 0) FIN.topups[k] += p.amount || 0; }

  return { share, cut, defaultRate, apps, people, sessions, expertSessions, FIN, payers, aiUsers, aiPayers, year: now.y, month: now.m, wallets: d.wallets, earnings: d.expertEarnings, payouts: d.payoutRequests, purchases: [...d.playPurchases, ...d.applePurchases] };
}

// The design's policy rules, used for the AI profile score.
export const ruleScore = (a, chk) => {
  let score = 45; const strengths = [], concerns = [];
  const exp = Math.min(a.exp, 25); score += Math.round(exp * 1.2);
  if (a.exp >= 10) strengths.push(a.exp + ' years of experience'); else if (a.exp < 5) concerns.push('Only ' + a.exp + ' years of experience');
  if (chk.phone) { score += 5; strengths.push('Phone number verified by OTP'); }
  if (chk.photo) { score += 8; strengths.push('Clear profile photo'); } else { score -= 10; concerns.push('Profile photo not checked yet (mandatory)'); }
  const feeOk = a.feeChat >= 20 && a.feeChat <= 50 && a.feeVideo <= 80;
  if (feeOk) { score += 8; strengths.push('Fee (₹' + a.feeChat + '/₹' + a.feeVideo + ' per min) is within the usual range'); } else { score -= 18; concerns.push('Fee ₹' + a.feeChat + '/₹' + a.feeVideo + ' per min is outside the usual ₹20–₹50 range' + (a.exp < 5 ? ' for ' + a.exp + ' years’ experience' : '')); }
  if (a.specs.length >= 2) { score += 4; strengths.push('Covers ' + a.specs.join(', ')); }
  if ((a.bio || '').length > 90) { score += 4; strengths.push('Bio is specific about how they work'); } else concerns.push('Bio is short; ask for more detail about their approach');
  if (chk.call) { score += 8; strengths.push('Passed the test consultation'); } else concerns.push('Test consultation not done yet');
  score = Math.max(5, Math.min(98, score));
  const rec = !feeOk && a.exp < 5 ? 'reject' : score >= 75 ? 'approve' : score >= 55 ? 'review' : 'reject';
  const next = rec === 'approve' ? (chk.call ? 'Approve and create their login.' : 'Run the test consultation, then approve.') : rec === 'review' ? (feeOk ? 'Ask for more detail about their experience before deciding.' : 'Request a revised fee before deciding.') : 'Reject with a clear reason, or ask them to revise their fee and re-apply.';
  return { score, rec, summary: rec === 'approve' ? 'Strong profile that meets the policy.' : rec === 'review' ? 'Promising, but a few points need checking.' : 'Does not meet the policy yet.', strengths, concerns, next };
};
