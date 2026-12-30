// Stockara broker help content — reviewed 28 December 2026.
// HTML only; provider authorization and credentials are handled by the integration.
import '../models/broker_connection.dart';

String brokerHelpHtml(BrokerType broker) {
  return switch (broker) {
    BrokerType.angelOne => _angelOne,
    BrokerType.upstox => _upstox,
    BrokerType.dhan => _dhan,
    BrokerType.aliceBlue => _aliceBlue,
    BrokerType.kotakNeo => _kotakNeo,
    BrokerType.mstock => _mstock,
    BrokerType.shoonya => _shoonya,
    BrokerType.zerodha => _zerodha,
    BrokerType.fyers => _fyers,
    BrokerType.groww => _groww,
  };
}

const _angelOne = r'''
<ol>
  <li>
    <strong>Find your Client ID</strong><br>
    Open the Angel One app and view your account profile. Note your trading Client ID.
  </li>
  <li>
    <strong>Create a SmartAPI app</strong><br>
    Sign in at <a href="https://smartapi.angelone.in/">Angel One SmartAPI</a>. Open the app dashboard, create an API app for the required trading permissions and retain its API Key securely.
  </li>
  <li>
    <strong>Enable TOTP</strong><br>
    Open <a href="https://smartapi.angelone.in/enable-totp">SmartAPI TOTP registration</a> while signed in. Verify your account, then scan the setup QR with your authenticator app. If a manual setup key is displayed, keep it privately on your own device; it is not the six-digit TOTP. Do not paste or upload the QR or seed to Stockara.
  </li>
  <li>
    <strong>Configure static IP</strong><br>
    In SmartAPI, create or edit the static-IP-enabled API key and register the eligible order-origin IP. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
  <li>
    <strong>Connect and authenticate</strong><br>
    Use the broker-approved connection flow with your Client ID and required API credentials. Complete PIN and current six-digit TOTP authentication on the approved login interface.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> SmartAPI login sessions normally expire at midnight. Authenticate again before the next trading session. For trading, use an active static-IP-enabled key where required.
</div>
<div class="security">
  🔒 Never share your API Key, PIN, TOTP seed or session token with anyone.
</div>
''';

const _upstox = r'''
<ol>
  <li>
    <strong>Open the developer dashboard</strong><br>
    Sign in through <a href="https://upstox.com/developer/">Upstox Developer</a> and open My Apps. Create an app only if your connection is an eligible individual integration.
  </li>
  <li>
    <strong>Register the redirect URI</strong><br>
    For a broker-approved local integration only, use <code>http://localhost/oauth/callback/upstox</code> if this exact URL is accepted by the broker. For a hosted Stockara connection, use the registered provider redirect URL instead. The redirect used during authorization must exactly match the registered URI.
  </li>
  <li>
    <strong>Configure API credentials</strong><br>
    The app details contain the API Key (client ID) and API Secret. Keep the secret in the authorized backend; a public mobile app must not embed it.
  </li>
  <li>
    <strong>Register your static IP</strong><br>
    Open My Apps and its Static IP settings. Upstox manages the primary and optional secondary IP at account level. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
  <li>
    <strong>Authorize Upstox</strong><br>
    Tap Connect in the approved Stockara flow. Sign into the Upstox-hosted login page and complete the requested two-factor authentication. Do not extract or submit your authenticator seed or PIN to Stockara.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> Upstox access tokens expire at 3:30 AM IST; complete a fresh broker login before trading. Changing registered IPs may invalidate existing tokens. Upstox uses OAuth authorization, not third-party password or TOTP-secret login.
</div>
<div class="security">
  🔒 Never share your API Secret, PIN, TOTP seed or access token with anyone.
</div>
''';

const _dhan = r'''
<ol>
  <li>
    <strong>Open DhanHQ APIs</strong><br>
    Sign in at <a href="https://web.dhan.co/">Dhan Web</a>. Go to My Profile → Get Trading &amp; Data APIs (DhanHQ Trading APIs).
  </li>
  <li>
    <strong>Find your Client ID</strong><br>
    Open your account profile and note your Dhan Client ID. Use this exact ID in the approved integration.
  </li>
  <li>
    <strong>Generate an access token</strong><br>
    On the API page, select Generate Access Token. Enter an application name and optional postback URL, then generate and securely retain the token.
  </li>
  <li>
    <strong>Configure static IP for trading</strong><br>
    Open the API static IP settings and save your eligible order-origin IP if using an individual trading API. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
  <li>
    <strong>Connect Dhan</strong><br>
    For the existing manual-token mode, use the Client ID and full access token only in an authorized connection. Check the connection status before enabling strategies.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> Manually generated access tokens are valid for 24 hours, not until market close. Generate a fresh token when it expires. Dhan also documents an API Key &amp; Secret flow for programmatic token generation; use it only if the approved integration supports it.
</div>
<div class="security">
  🔒 Never share your access token, API Secret, password or OTP with anyone.
</div>
''';

const _aliceBlue = r'''
<ol>
  <li>
    <strong>Open Alice Blue A3</strong><br>
    Sign in at <a href="https://a3.aliceblueonline.com/">Alice Blue A3</a>. Go to My Apps → Create New App for an eligible individual integration.
  </li>
  <li>
    <strong>Set the redirect URL</strong><br>
    For a broker-approved local integration only, use <code>http://localhost/oauth/callback/alice_blue</code> if this exact URL is accepted by the broker. For a hosted Stockara connection, use the registered provider redirect URL instead.
  </li>
  <li>
    <strong>Find your app credentials</strong><br>
    After creating the app, note the App Key (App Code) and API Secret shown in the app details. Keep them in the authorized backend.
  </li>
  <li>
    <strong>Configure IP access</strong><br>
    Use the static IP or IP restriction settings available for your approved API access. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
  <li>
    <strong>Authorize the account</strong><br>
    Start the approved Stockara connection and complete the Alice Blue login and authorization. Wait for the connection confirmation before enabling trading.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> Reauthorize the broker session when required, including before trading on a new day if the prior session has expired. Confirm the registered redirect and activation status with Alice Blue if authorization fails.
</div>
<div class="security">
  🔒 Never share your App Code, API Secret, password, OTP or session token with anyone.
</div>
''';

const _kotakNeo = r'''
<ol>
  <li>
    <strong>Create a Neo Trade API application</strong><br>
    Open Kotak Neo → More → Trade API → Your Applications → Create New Application. Copy the application token (consumer key), not a daily trading session token.
  </li>
  <li>
    <strong>Find your UCC and mobile number</strong><br>
    Open your Neo account profile and note your UCC (unique client code) and registered mobile number including country code.
  </li>
  <li>
    <strong>Register TOTP</strong><br>
    Open <a href="https://www.kotakneo.com/platform/kotak-neo-trade-api/totp-registration/">Kotak Neo TOTP registration</a>. Follow the account verification prompts and scan the setup QR in your authenticator. Confirm with the six-digit code.
  </li>
  <li>
    <strong>Keep the setup key private</strong><br>
    If your own eligible local integration needs the TOTP seed, use the copy-key option or a trusted offline QR reader to inspect the <code>secret=</code> value. Never upload the QR to an online decoder or send the seed to another app or person.
  </li>
  <li>
    <strong>Authorize the session</strong><br>
    Use the approved Neo Trade API v2 connection. Authenticate with the current TOTP, then validate your MPIN as requested. The consumer key alone does not establish a trading session.
  </li>
  <li>
    <strong>Configure IP access</strong><br>
    Follow the static IP configuration for your approved API access. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> The application consumer key is distinct from the authenticated trading session. Complete a new session when required before trading. See <a href="https://www.kotakneo.com/support/what-is-the-api-registration-process-in-the-new-version/">Neo API registration help</a> for the current app workflow.
</div>
<div class="security">
  🔒 Never share your consumer key, MPIN, TOTP seed, QR code or session token with anyone.
</div>
''';

const _mstock = r'''
<ol>
  <li>
    <strong>Open m.Stock</strong><br>
    Sign in at <a href="https://trade.mstock.com/">m.Stock trading portal</a>. Open the Trading API section and activate API access if required.
  </li>
  <li>
    <strong>Generate the API Key</strong><br>
    Generate or view the API Key for your eligible integration. The Type A session flow uses an API Key rather than a separate API Secret field. Do not confuse the key with an access token.
  </li>
  <li>
    <strong>Enable authenticator TOTP</strong><br>
    Use the TOTP enrollment option provided by m.Stock and scan the QR in your authenticator app. If a manual setup key is displayed, retain it privately on your own device. The six-digit code is used for TOTP verification; do not provide Stockara your seed or QR.
  </li>
  <li>
    <strong>Configure IP access</strong><br>
    Follow the static IP requirements in the Trading API section. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
  <li>
    <strong>Authenticate the connection</strong><br>
    Use the approved m.Stock Type A login and complete OTP or TOTP verification to establish a session. For the alternative Type B API, follow the credentials shown for that API type rather than mixing the two flows.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> Complete a new broker login when the trading session expires. Confirm your API type before attempting connection; Type A and Type B authentication are not interchangeable.
</div>
<div class="security">
  🔒 Never share your API Key, password, TOTP seed, OTP or session token with anyone.
</div>
''';

const _shoonya = r'''
<ol>
  <li>
    <strong>Open the Shoonya developer guide</strong><br>
    Visit <a href="https://www.shoonya.com/api-documentation">Shoonya API documentation</a>. For an eligible individual integration, sign into your trading account and open Profile → API Key Generation.
  </li>
  <li>
    <strong>Find your Client ID and Secret Code</strong><br>
    Note the Client ID and reveal the Secret Code in API Key Generation. Keep the Secret Code only in the authorized backend.
  </li>
  <li>
    <strong>Configure static IP</strong><br>
    Register your eligible API-origin IP in API Key Generation. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
  <li>
    <strong>Confirm the redirect URL</strong><br>
    Stockara’s local callback is <code>http://localhost/oauth/callback/shoonya</code>. Use it only if Shoonya confirms this redirect for your local integration; the current public OAuth guide does not document a user-editable redirect field. Provider connections use the redirect registered with Shoonya.
  </li>
  <li>
    <strong>Authorize through OAuth</strong><br>
    Tap Connect in the approved flow. On Shoonya’s hosted login page, enter your User ID, password and OTP/TOTP. The integration exchanges the returned authorization code for a session token.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> Shoonya documents a 24-hour session token with no refresh endpoint. Complete a fresh OAuth login each trading day. Legacy PRISM key or TOTP auto-login instructions do not apply to the current OAuth flow.
</div>
<div class="security">
  🔒 Never share your Secret Code, password, TOTP seed, OTP or access token with anyone.
</div>
''';

const _zerodha = r'''
<ol>
  <li>
    <strong>Open Kite Connect</strong><br>
    Sign in at <a href="https://developers.kite.trade/">Kite Connect developer console</a>. Create an eligible app using the required subscription type.
  </li>
  <li>
    <strong>Choose the API plan</strong><br>
    Personal supports order and portfolio APIs without live or historical market data. Connect includes market data and historical data for ₹500 per month per app, subject to the broker’s current pricing.
  </li>
  <li>
    <strong>Register the redirect URL</strong><br>
    For a broker-approved local integration only, use <code>http://localhost/oauth/callback/zerodha</code> if this exact URL is accepted by the broker. For a hosted Stockara connection, use the registered provider redirect URL instead.
  </li>
  <li>
    <strong>Find your API credentials</strong><br>
    Open the app details and note the API Key and API Secret. Keep the secret on the authorized backend and never embed it in a distributed app.
  </li>
  <li>
    <strong>Configure static IP</strong><br>
    Open the developer account static IP settings and register the eligible order-origin IP. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
  <li>
    <strong>Complete Kite login</strong><br>
    Tap Connect in the approved flow, sign into Kite and finish two-factor authentication. The backend exchanges the returned request token for an access token.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> A Kite access token expires at 6 AM IST the following day unless invalidated earlier. Sign in again before trading. Review <a href="https://support.zerodha.com/category/trading-and-markets/general-kite/kite-api/articles/what-are-the-charges-for-kite-apis">current API pricing</a> before subscribing.
</div>
<div class="security">
  🔒 Never share your API Secret, password, TOTP seed or access token with anyone.
</div>
''';

const _fyers = r'''
<ol>
  <li>
    <strong>Open the FYERS API dashboard</strong><br>
    Sign in at <a href="https://myapi.fyers.in/dashboard">FYERS API dashboard</a>. For eligible self-developed API trading, create an individual app; third-party platforms require the approved provider route.
  </li>
  <li>
    <strong>Register the redirect URL</strong><br>
    For a broker-approved local integration only, use <code>http://localhost/oauth/callback/fyers</code> if this exact URL is accepted by the broker. For a hosted Stockara connection, use the registered provider redirect URL instead.
  </li>
  <li>
    <strong>Find your app credentials</strong><br>
    Note the App ID and Secret ID shown for your app and keep the secret only in the authorized backend.
  </li>
  <li>
    <strong>Whitelist IP and activate</strong><br>
    Add your eligible static Primary IP (optional Secondary IP) in the API dashboard, then activate the app for trading. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
  <li>
    <strong>Authorize FYERS</strong><br>
    Tap Connect in the approved workflow and complete the FYERS-hosted login and two-factor verification. The resulting authorization code is exchanged for an access token.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> FYERS access tokens expire daily at 6:30 AM IST. Complete a fresh manual two-factor login after that time before trading. Automated login using stored PIN or TOTP seeds is not approved.
</div>
<div class="security">
  🔒 Never share your Secret ID, password, PIN, TOTP seed or access token with anyone.
</div>
''';

const _groww = r'''
<ol>
  <li>
    <strong>Open Groww Trade API</strong><br>
    Sign in at <a href="https://groww.in/trade-api">Groww Trade API</a>. Activate the API subscription or access required for your account.
  </li>
  <li>
    <strong>Generate API credentials</strong><br>
    Open <a href="https://groww.in/trade-api/api-keys">Groww API Keys</a> and select Generate API Key. For the API Key &amp; Secret flow, retain both values securely.
  </li>
  <li>
    <strong>Configure static IP</strong><br>
    Manage the eligible static IP for trading APIs on the API Keys page. For an eligible self-developed individual API setup, register your own static public IP in the broker portal. Do not use Stockara’s shared server IP <code>31.172.87.141</code> for individual retail API registration. For Stockara-managed strategies, use only the broker-approved provider connection.
  </li>
  <li>
    <strong>Authorize and connect</strong><br>
    For the API Key &amp; Secret flow, approve access on the Groww API Keys page as required. Use the approved connection to generate an access token.
  </li>
  <li>
    <strong>Check the connected session</strong><br>
    Verify the connection status and token validity before deploying a strategy. If the token expires or is revoked, complete the authorization required by the selected Groww authentication method.
  </li>
</ol>
<div class="note">
  <strong>Note:</strong> Subscription auto-renewal is not access-token auto-renewal. The API Key &amp; Secret flow requires daily approval; Groww’s published cURL TOTP flow also specifies daily approval. Do not assume a fully automatic session renewal. See <a href="https://groww.in/trade-api/docs/curl">Groww authentication documentation</a>.
</div>
<div class="security">
  🔒 Never share your API Key, API Secret, TOTP seed, OTP or access token with anyone.
</div>
''';


// // ── broker_help_content.dart ──────────────────────────────────────────────────
// //
// // HTML help strings shown inside _HelpCard on the broker setup screen.
// // One entry per BrokerType. Each string is self-contained HTML rendered by
// // flutter_html — links open via url_launcher, <code> blocks get monospace
// // styling, and <strong> / <em> follow the app's colour palette.
// //
// // HOW TO UPDATE
// // ─────────────
// // To regenerate or improve a broker's guide, copy the HTML block for that
// // broker and paste it into an AI prompt like:
// //
// //   "You are a technical writer for a retail algo-trading app targeting Indian
// //    markets. Rewrite the following HTML setup guide for [BROKER] to be more
// //    accurate, up-to-date, and include the correct portal URL as a clickable
// //    link, the exact redirect/callback URL the user must paste, and any IP
// //    whitelisting steps. Keep the same HTML structure (ol/li, code, a, strong).
// //    Our server IP is 31.172.87.141. Callback URL base is
// //    http://localhost/oauth/callback/[slug].
// //    [PASTE HTML HERE]"
// //
// // Then paste the returned HTML back into the string below.
// //
// // STRUCTURE GUIDE (keep consistent across brokers)
// // ─────────────────────────────────────────────────
// //   <ol>                       numbered steps
// //     <li>
// //       <strong>Step title</strong><br>
// //       Explanation text. Use <code>value</code> for copy-paste strings.
// //       Use <a href="URL">link text</a> for portal links.
// //     </li>
// //   </ol>
// //   <div class="note">         amber security/note box at the bottom
// //     <strong>Note:</strong> text
// //   </div>
// //   <div class="security">    teal security reminder — keep at the very end
// //     🔒 Never share your broker credentials outside a trusted connection flow.
// //   </div>
//
// import '../models/broker_connection.dart';
//
// /// Returns the HTML help string for [broker].
// /// Returns an empty string for brokers with no guide yet.
// String brokerHelpHtml(BrokerType broker) {
//   return switch (broker) {
//     BrokerType.angelOne  => _angelOne,
//     BrokerType.upstox    => _upstox,
//     BrokerType.dhan      => _dhan,
//     BrokerType.aliceBlue => _aliceBlue,
//     BrokerType.kotakNeo  => _kotakNeo,
//     BrokerType.mstock    => _mstock,
//     BrokerType.shoonya   => _shoonya,
//     BrokerType.zerodha   => _zerodha,
//     BrokerType.fyers     => _fyers,
//     BrokerType.groww     => _groww,
//   };
// }
//
// // ── Angel One ─────────────────────────────────────────────────────────────────
//
// const _angelOne = '''
// <ol>
//   <li>
//     <strong>Find your Client ID</strong><br>
//     Open the Angel One app → tap your profile photo (top-left) → your Client ID
//     is shown below your name (e.g. <code>A123456</code>).
//   </li>
//   <li>
//     <strong>Find your MPIN</strong><br>
//     This is the same 4-digit PIN you use to log in to the Angel One app every day.
//   </li>
//   <li>
//     <strong>Get your TOTP Secret — one-time setup</strong><br>
//     Open Angel One app → <em>Profile → Security Settings → Enable TOTP</em>.
//     When the QR code appears, tap <em>Can't scan? Show secret key</em> to reveal
//     the base-32 secret. Copy and save it somewhere safe — this is the value you
//     paste here, <strong>not</strong> the 6-digit live OTP.
//   </li>
//   <li>
//     <strong>Create a SmartAPI app (needed for real order execution)</strong><br>
//     Go to <a href="https://smartapi.angelone.in">smartapi.angelone.in</a> →
//     log in → <em>Create App</em> → copy the <strong>API Key</strong>.<br>
//     Then <em>Edit App → Primary Static IP</em> → add <code>31.172.87.141</code>
//     (our trading server) and save.
//   </li>
// </ol>
// <div class="note">
//   <strong>Note:</strong> The API Key is optional — without it the app can read
//   market data but cannot place orders on your behalf.
// </div>
// <div class="security">
//   🔒 Never share your TOTP secret or MPIN with anyone.
// </div>
// ''';
//
// // ── Upstox ────────────────────────────────────────────────────────────────────
//
// const _upstox = '''
// <ol>
//   <li>
//     <strong>Create an Upstox API app</strong><br>
//     Log in at <a href="https://developer.upstox.com">developer.upstox.com</a> →
//     <em>My Apps → Create New App</em>.<br>
//     Set the <em>Redirect URI</em> to exactly:
//     <code>http://localhost/oauth/callback/upstox</code>
//   </li>
//   <li>
//     <strong>Copy your API Key and API Secret</strong><br>
//     After saving, copy both values from the app details page.
//   </li>
//   <li>
//     <strong>Get your TOTP Secret — one-time setup</strong><br>
//     Upstox app → <em>My Account → Security → 2-Factor Authentication →
//     Enable TOTP</em>. When the QR code appears, tap <em>Show secret key</em>
//     (or decode the QR with any scanner app). Copy the base-32 string — this is
//     the TOTP secret, <strong>not</strong> a live OTP.
//   </li>
//   <li>
//     <strong>Find your 6-digit PIN</strong><br>
//     This is the 6-digit PIN you set when creating your Upstox account
//     (shown as "PIN" in the app login screen).
//   </li>
//   <li>
//     <strong>Whitelist our server IP</strong><br>
//     In <a href="https://developer.upstox.com">developer.upstox.com</a> →
//     <em>Edit App → IP Restriction</em> → add <code>31.172.87.141</code>
//     and save.
//   </li>
// </ol>
// <div class="security">
//   🔒 Never share your TOTP secret or PIN with anyone.
// </div>
// ''';
//
// // ── Dhan ──────────────────────────────────────────────────────────────────────
//
// const _dhan = '''
// <ol>
//   <li>
//     <strong>Open Dhan web portal</strong><br>
//     Go to <a href="https://web.dhan.co">web.dhan.co</a> →
//     <em>Profile (top-right) → DhanHQ APIs → Access Token</em>.
//   </li>
//   <li>
//     <strong>Generate a new Access Token</strong><br>
//     Tap <em>Generate Token</em>. The token is valid until market close (3:30 PM IST)
//     and must be regenerated each trading day.
//   </li>
//   <li>
//     <strong>Copy and paste the token</strong><br>
//     Copy the full token and paste it into the <em>Access Token</em> field above.
//   </li>
//   <li>
//     <strong>Add your Client ID</strong><br>
//     Your Client ID (also called DhanClientId) is shown on the same profile page,
//     e.g. <code>1234567</code>.
//   </li>
//   <li>
//     <strong>Whitelist our server IP</strong><br>
//     In Dhan API settings → <em>Static IP Setting</em> → add
//     <code>31.172.87.141</code> and save.
//   </li>
// </ol>
// <div class="note">
//   <strong>Daily step:</strong> Dhan tokens expire every day. The app will warn
//   you when a fresh token is needed.
// </div>
// <div class="security">
//   🔒 Treat the access token like a password — it grants full trading access.
// </div>
// ''';
//
// // ── Alice Blue ────────────────────────────────────────────────────────────────
//
// const _aliceBlue = '''
// <ol>
//   <li>
//     <strong>Create a developer app</strong><br>
//     Log in at <a href="https://a3.aliceblueonline.com">a3.aliceblueonline.com</a>
//     → <em>Apps → Create New App</em>.
//   </li>
//   <li>
//     <strong>Set the Redirect URL — must be exact</strong><br>
//     <code>http://localhost/oauth/callback/alice_blue</code>
//   </li>
//   <li>
//     <strong>Copy App Code and API Secret</strong><br>
//     From the app details page copy both the <em>App Code</em> and
//     <em>API Secret</em>.
//   </li>
//   <li>
//     <strong>Whitelist our server IP</strong><br>
//     In the app settings add <code>31.172.87.141</code> as the
//     <em>Primary IPv4</em> address and save.
//   </li>
//   <li>
//     <strong>Tap Connect</strong><br>
//     Enter App Code and API Secret above and tap <em>Connect</em>.
//     The Alice Blue login page opens in-app — log in once to authorise.
//   </li>
// </ol>
// <div class="security">
//   🔒 Never share your App Secret with anyone.
// </div>
// ''';
//
// // ── Kotak Neo ─────────────────────────────────────────────────────────────────
//
// const _kotakNeo = '''
// <ol>
//   <li>
//     <strong>Get your Access Token</strong><br>
//     Open the <em>Kotak Neo app</em> → <em>More → Trade API →
//     Your Applications → Create App</em> → copy the token shown.
//     This is a static token that does not expire daily.
//   </li>
//   <li>
//     <strong>Find your UCC (Client Code)</strong><br>
//     Your UCC is your unique client code (e.g. <code>AB1234</code>), visible
//     on the Neo app under your profile.
//   </li>
//   <li>
//     <strong>Extract your TOTP Secret — one-time setup</strong><br>
//     Visit <a href="https://kotaksecurities.com/platform/kotak-neo-trade-api/totp-registration">Kotak Neo TOTP registration</a>
//     → verify with mobile + OTP + client code → a QR code appears.<br>
//     The page does <strong>not</strong> show the secret directly. To get it:<br>
//     • Scan the QR with any QR scanner app or your phone camera.<br>
//     • The decoded text is: <code>otpauth://totp/...?secret=XXXXXX&amp;...</code><br>
//     • Copy the value after <code>secret=</code> — that is your base-32 TOTP secret.<br>
//     Also scan the same QR in Google Authenticator so you can verify live TOTPs.
//   </li>
//   <li>
//     <strong>Note your registered mobile and MPIN</strong><br>
//     Mobile: use the number registered with Kotak, with country code,
//     e.g. <code>+91XXXXXXXXXX</code>.<br>
//     MPIN: the 6-digit PIN you use to log in to the Neo app.
//   </li>
//   <li>
//     <strong>Whitelist our server IP</strong><br>
//     In the API Dashboard whitelist <code>31.172.87.141</code> for your app.
//   </li>
// </ol>
// <div class="security">
//   🔒 Never share your TOTP secret or MPIN with anyone.
// </div>
// ''';
//
// // ── MStock ────────────────────────────────────────────────────────────────────
//
// const _mstock = '''
// <ol>
//   <li>
//     <strong>Create an API key on the MStock portal</strong><br>
//     Log in at <a href="https://trade.mstock.com">trade.mstock.com</a> →
//     <em>Profile → Products → Trading APIs → Generate New API Key</em>.<br>
//     Give the app a name and add <code>31.172.87.141</code> as the
//     whitelisted IP before saving.
//   </li>
//   <li>
//     <strong>Copy API Key</strong><br>
//     After creating the app, copy the <em>API Key</em> from the app details page.
//     MStock issues one key per app — there is no separate secret.
//   </li>
//   <li>
//     <strong>Find your Client ID</strong><br>
//     Your Client ID is shown in the MStock app under your profile
//     (e.g. <code>A123456</code>).
//   </li>
//   <li>
//     <strong>Note your login password</strong><br>
//     The same password you use to log in to MStock — needed for the two-step
//     auth flow.
//   </li>
//   <li>
//     <strong>Enable TOTP and save the secret — recommended</strong><br>
//     MStock app → <em>Security settings → Enable TOTP</em>. When the QR code
//     appears, copy the base-32 secret text shown below the QR.<br>
//     Without TOTP, MStock may require a manual OTP for each session.
//   </li>
// </ol>
// <div class="security">
//   🔒 Never share your API Key or account password with anyone.
// </div>
// ''';
//
// // ── Shoonya ───────────────────────────────────────────────────────────────────
//
// const _shoonya = '''
// <ol>
//   <li>
//     <strong>Create a Shoonya developer app</strong><br>
//     Log in at <a href="https://shoonya.com">shoonya.com</a> →
//     <em>Developer → Create App</em>.
//   </li>
//   <li>
//     <strong>Set the Redirect URL — must be exact</strong><br>
//     <code>http://localhost/oauth/callback/shoonya</code>
//   </li>
//   <li>
//     <strong>Copy App Key and Secret Code</strong><br>
//     From the app details page copy both the <em>App Key</em> and
//     <em>Secret Code</em>.
//   </li>
//   <li>
//     <strong>Tap Connect</strong><br>
//     Enter App Key and Secret Code above and tap <em>Connect</em>.
//     The Shoonya login page opens — you must log in once every trading day
//     before placing orders.
//   </li>
// </ol>
// <div class="note">
//   <strong>Daily step:</strong> Shoonya OAuth tokens are valid for one trading
//   session. Reconnect each morning before trading.
// </div>
// <div class="security">
//   🔒 Never share your App Secret with anyone.
// </div>
// ''';
//
// // ── Zerodha ───────────────────────────────────────────────────────────────────
//
// const _zerodha = '''
// <ol>
//   <li>
//     <strong>Create a Kite Connect app</strong><br>
//     Go to <a href="https://developers.kite.trade">developers.kite.trade</a> →
//     <em>My Apps → Create App</em>. Set <em>App type</em> to <em>Connect</em>.
//   </li>
//   <li>
//     <strong>Set the Redirect URL — must be exact</strong><br>
//     <code>http://localhost/oauth/callback/zerodha</code>
//   </li>
//   <li>
//     <strong>Copy API Key and API Secret</strong><br>
//     From the app details page copy both values.
//   </li>
//   <li>
//     <strong>Whitelist our server IP</strong><br>
//     In app settings add <code>31.172.87.141</code> to the allowed IP list.
//   </li>
//   <li>
//     <strong>Tap Connect — repeat daily</strong><br>
//     Enter API Key and API Secret above and tap <em>Connect</em>.
//     Kite Connect tokens expire at midnight IST — reconnect each day before trading.
//   </li>
// </ol>
// <div class="note">
//   <strong>Pricing:</strong> Kite Connect costs ₹2,000/month. Make sure your
//   subscription is active at <a href="https://developers.kite.trade">developers.kite.trade</a>.
// </div>
// <div class="security">
//   🔒 Never share your API Secret with anyone.
// </div>
// ''';
//
// // ── Fyers ─────────────────────────────────────────────────────────────────────
//
// const _fyers = '''
// <ol>
//   <li>
//     <strong>Create a Fyers API app</strong><br>
//     Go to <a href="https://myapi.fyers.in">myapi.fyers.in</a> →
//     <em>API Dashboard → Create App</em>. Set <em>App Type</em> to
//     <em>Trading</em>.
//   </li>
//   <li>
//     <strong>Set the Redirect URL — must be exact</strong><br>
//     <code>http://localhost/oauth/callback/fyers</code>
//   </li>
//   <li>
//     <strong>Whitelist our server IP</strong><br>
//     In app settings add <code>31.172.87.141</code> as the
//     <em>Primary IP</em> and save.
//   </li>
//   <li>
//     <strong>Copy App ID and Secret ID</strong><br>
//     App ID ends in <code>-200</code> (e.g. <code>CE37BC5HHU-200</code>).
//     Click <em>Reveal</em> next to Secret ID and copy the full value.
//   </li>
//   <li>
//     <strong>Tap Connect — tokens expire at 6:30 AM</strong><br>
//     Enter App ID and Secret ID above and tap <em>Connect</em>.
//     Fyers tokens expire every day at 6:30 AM IST — reconnect each morning.
//   </li>
// </ol>
// <div class="note">
//   <strong>Daily step:</strong> Fyers tokens expire at 6:30 AM IST every day.
//   Reconnect before the market opens at 9:15 AM.
// </div>
// <div class="security">
//   🔒 Never share your Secret ID with anyone.
// </div>
// ''';
//
// // ── Groww ─────────────────────────────────────────────────────────────────────
//
// const _groww = '''
// <ol>
//   <li>
//     <strong>Open the Groww Trade API portal</strong><br>
//     Visit <a href="https://groww.in/trade-api">groww.in/trade-api</a> and
//     log in with your Groww account.
//   </li>
//   <li>
//     <strong>Generate API Keys</strong><br>
//     Click <em>Generate API Keys</em>, enter an app name, and click
//     <em>Continue</em>.
//   </li>
//   <li>
//     <strong>Copy API Key and Secret</strong><br>
//     Copy both values — the Secret is shown only once at creation time.
//     Store it securely.
//   </li>
//   <li>
//     <strong>Whitelist our server IP</strong><br>
//     Click <em>Add / Update Static IP</em> → add <code>31.172.87.141</code>
//     and save.
//   </li>
//   <li>
//     <strong>Save once — auto-renews daily</strong><br>
//     Our server generates a fresh token automatically every day using your
//     API Key and Secret. No daily manual step is needed.
//   </li>
// </ol>
// <div class="security">
//   🔒 Treat the API Secret like a password — store it safely and never share it.
// </div>
// ''';
