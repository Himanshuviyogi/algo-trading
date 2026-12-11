// Live security-rule smoke test for the subscription system.
// Run:  node test_rules_live.js   (uses algo-trading-service-account.json)
const fs = require('fs');
const admin = require('firebase-admin');
const k = require('./algo-trading-service-account.json');

admin.initializeApp({ credential: admin.credential.cert(k) });
const API_KEY = 'AIzaSyABB3tS_rTRP-MysWo8jRK-HIBe4zqEASY';
const PID = k.project_id;
const base = `https://firestore.googleapis.com/v1/projects/${PID}/databases/(default)/documents`;

(async () => {
  // 1. Create a throwaway user + custom token
  const uid = 'rulestest_' + Date.now();
  await admin.auth().createUser({ uid, displayName: 'RulesTest' });
  const customToken = await admin.auth().createCustomToken(uid);
  const r = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=${API_KEY}`,
    { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ token: customToken, returnSecureToken: true }) });
  const j = await r.json();
  if (!j.idToken) throw new Error('token exchange failed: ' + JSON.stringify(j));
  const idToken = j.idToken;

  const call = async (method, path, body) => {
    const res = await fetch(base + path, {
      method,
      headers: { 'Authorization': 'Bearer ' + idToken,
                 'Content-Type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined });
    return { status: res.status, json: await res.json().catch(() => ({})) };
  };
  const now = new Date().toISOString();
  const inDays = (d) => new Date(Date.now() + d * 864e5).toISOString();
  const subDoc = { fields: {
    user_id: { stringValue: uid }, plan_id: { stringValue: 'starter' },
    start_date: { timestampValue: now }, expiry_date: { timestampValue: inDays(30) },
    is_active: { booleanValue: true } } };
  const results = [];

  // 1. Direct activation — owner creates own subscription doc
  let x = await call('PATCH', `/subscriptions/${uid}_starter`, subDoc);
  results.push(['owner creates own subscription (activation)', x.status === 200, x.status]);

  // 2. Read own subscription
  x = await call('GET', `/subscriptions/${uid}_starter`);
  results.push(['owner reads own subscription', x.status === 200, x.status]);

  // 3. Cancel — update is_active=false
  x = await call('PATCH', `/subscriptions/${uid}_starter?updateMask.fieldPaths=is_active`,
    { fields: { is_active: { booleanValue: false } } });
  results.push(['owner cancels subscription', x.status === 200, x.status]);

  // 4. Re-activate / renew (full replace)
  x = await call('PATCH', `/subscriptions/${uid}_starter`, subDoc);
  results.push(['owner re-activates / renews', x.status === 200, x.status]);

  // 5. Write usage doc (backtest counter)
  x = await call('PATCH', `/users/${uid}/usage/subscription`,
    { fields: { period: { stringValue: '2026-12' }, backtests: { integerValue: '1' } } });
  results.push(['owner writes usage doc', x.status === 200, x.status]);

  // 6. Read usage doc
  x = await call('GET', `/users/${uid}/usage/subscription`);
  results.push(['owner reads usage doc', x.status === 200, x.status]);

  // 7. Create own strategy
  x = await call('POST', `/users/${uid}/strategies`,
    { fields: { user_id: { stringValue: uid }, status: { stringValue: 'watching' } } });
  results.push(['owner creates strategy', x.status === 200, x.status]);

  // 8. Forged foreign subscription must be blocked
  x = await call('PATCH', '/subscriptions/othr_starter', {
    fields: { user_id: { stringValue: 'othr' }, plan_id: { stringValue: 'starter' },
      start_date: { timestampValue: now }, expiry_date: { timestampValue: now },
      is_active: { booleanValue: true } } });
  results.push(['forged foreign subscription blocked', x.status === 403, x.status]);

  // 9. Read plan doc (limits / pricing / feature flags)
  x = await call('GET', '/subscription_plans/professional');
  results.push(['read plan limits & pricing', x.status === 200, x.status]);

  // 10. Plan write by regular user must be blocked
  x = await call('PATCH', '/subscription_plans/professional?updateMask.fieldPaths=name',
    { fields: { name: { stringValue: 'hack' } } });
  results.push(['plan write by user blocked', x.status === 403, x.status]);

  let fails = 0;
  for (const [name, ok, st] of results) {
    console.log((ok ? '✓' : '✗') + ' ' + name + ' (HTTP ' + st + ')');
    if (!ok) fails++;
  }

  // Cleanup test user + docs
  try {
    await admin.firestore().doc(`subscriptions/${uid}_starter`).delete();
    await admin.firestore().doc(`users/${uid}`).collection('usage').doc('subscription').delete();
    const strats = await admin.firestore().collection(`users/${uid}/strategies`).get();
    for (const d of strats.docs) await d.ref.delete();
    await admin.firestore().doc(`users/${uid}`).delete();
    await admin.auth().deleteUser(uid);
    console.log('cleanup done');
  } catch (e) { console.error('cleanup failed:', e.message); }

  console.log(fails === 0 ? 'ALL LIVE RULES TESTS PASSED' : 'FAILURES: ' + fails);
  process.exit(fails === 0 ? 0 : 1);
})().catch((e) => { console.error(e); process.exit(1); });
