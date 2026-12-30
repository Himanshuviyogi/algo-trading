import { initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp, FieldValue } from "firebase-admin/firestore";
import { getMessaging, Message } from "firebase-admin/messaging";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import axios from "axios";

initializeApp();

// ── Environment ───────────────────────────────────────────────────────────────

const PRICE_SERVER_URL =
  process.env.PRICE_SERVER_URL || "http://31.172.87.141:3002";

// ─────────────────────────────────────────────────────────────────────────────
// Types
// ─────────────────────────────────────────────────────────────────────────────

/**
 * User strategy status lifecycle (new architecture):
 *
 *   watching    → entry condition not yet met, engine is polling price
 *   in_position → entry order placed, waiting for target or SL
 *   target_hit  → exit order placed because price reached target
 *   sl_hit      → exit order placed because price hit stop-loss
 *   closed      → manually closed by user from the app
 *   live        → legacy value (admin algo_signals only)
 */
type StrategyStatus =
  | "watching"
  | "in_position"
  | "target_hit"
  | "sl_hit"
  | "closed"
  | "live"
  | "order_rejected";  // entry order was rejected — engine skips this until user redeploys

interface UserStrategy {
  status: StrategyStatus;
  stock?: { symbol?: string; name?: string; exchange?: string };
  trade?: {
    action?: string;
    entry_price?: number;
    order_type?: string;         // LIMIT | MARKET | SL | SL-M
    trigger_price?: number;      // Required for SL / SL-M order types
  };
  analysis?: { target?: number; target2?: number; stoploss?: number };
  quantity?: number;
  lot_size?: number;
  // Execution mode: immediate | conditional | bracket
  execution_mode?: "immediate" | "conditional" | "bracket";
  // Entry condition fields
  entry_condition_type?: "above" | "below" | "at_market";
  entry_condition_price?: number;
  // Bracket order fields
  bracket_order?: boolean;
  bracket_sl?: number;
  bracket_target?: number;
  // Trailing stop-loss
  trailing_sl_enabled?: boolean;
  trailing_sl_mode?: "points" | "pct";
  trailing_sl_value?: number;
  trailing_sl_current?: number;  // runtime: current trailing SL level
  // Position sizing
  position_size_mode?: "qty" | "capitalPct" | "fixedRs";
  // New fields written by the Flutter strategy wizard (create_strategy_screen.dart)
  // position_sizing: 'Fixed Lots' | '% of Capital'
  position_sizing?: string;
  lots?: number;            // number of lots (Fixed Lots mode)
  capital_pct?: number;     // % of capital per trade (% of Capital mode)
  capital_amount?: number;  // user-entered total capital (% of Capital mode)
  // Per-strategy paper trading — user sets this at strategy creation time
  paper_trade?: boolean;    // true = simulate only, no real order sent to Angel One
  // Auto-execute flag (user-controlled — false = manual tracking only)
  auto_execute?: boolean;
  // Product type: CNC (delivery) | MIS (intraday margin) | NRML (carry-forward F&O)
  product_type?: "CNC" | "MIS" | "NRML";
  // Order validity: DAY | IOC | GTC
  validity?: "DAY" | "IOC" | "GTC";
  // Conditional strategy expiry — engine auto-cancels watching strategies after this date
  valid_till?: FirebaseFirestore.Timestamp;
  // Runtime — written by the engine when an order is placed
  entry_order_id?: string;
  entry_ltp?: number;
  entry_qty?: number;       // actual filled quantity — written at entry, read at exit
  entered_at?: FirebaseFirestore.Timestamp;
  // User identifier — stored on the doc for easy access inside collectionGroup
  user_id?: string;

  // ── Fields written by create_strategy_screen.dart ───────────────────────────

  // Indicator-based entry/exit conditions arrays (Section 2 of the wizard)
  entry_conditions?: StrategyCondition[];
  exit_conditions?:  StrategyCondition[];

  // Custom trading schedule (Section 4 of the wizard)
  // start_time / end_time: "09:30 AM" or "15:00 PM" in IST
  start_time?:    string;
  end_time?:      string;
  // trading_days: day names written by Flutter e.g. ["Mon","Tue","Wed","Thu","Fri"]
  // Older docs may contain number[] (1=Mon…5=Fri) — engine handles both.
  trading_days?:  (number | string)[];

  // Per-strategy maximum loss cap — engine exits the position if floating P&L
  // drops below -max_loss_rs (₹) regardless of the static SL level.
  // The Flutter wizard writes this as 'max_loss' — both names are accepted.
  max_loss_rs?:   number;
  max_loss?:      number;   // alias written by create_strategy_screen.dart

  // Locked profit floor — once floating profit reaches locked_profit_trigger_rs,
  // the engine will not exit below a locked_profit_floor_rs profit.
  // Implemented by dynamically raising the effective SL to floor.
  // Flutter wizard writes 'locked_profit_at' (trigger) and 'locked_profit_min' (floor).
  locked_profit_trigger_rs?: number;   // P&L ₹ threshold to activate the lock
  locked_profit_at?:         number;   // alias written by create_strategy_screen.dart
  locked_profit_floor_rs?:   number;   // minimum ₹ profit to protect once locked
  locked_profit_min?:        number;   // alias written by create_strategy_screen.dart
  locked_profit_active?:     boolean;  // runtime flag — written by engine when triggered

  // Re-entry after SL/target hit
  re_entry?:          boolean;    // true = engine should re-arm the strategy
  // re_entry_mode canonical values: "time" | "signal"
  // Flutter wizard writes "Time-based" | "Signal-based" — normalised at read time.
  re_entry_mode?:     string;
  re_entry_wait_min?: number;     // minutes to wait before re-arming (mode='time')
  re_entry_count?:    number;     // max number of re-entries (0 = unlimited)
  re_entry_used?:     number;     // runtime: how many re-entries have fired so far
  re_entry_not_before?: FirebaseFirestore.Timestamp; // runtime: earliest re-entry time

  // Shares field (stocks strategies) — set by Flutter as 'shares' not 'quantity'
  shares?: number;

  // ── Additional fields written by create_strategy_screen.dart ──────────────

  // User-configured time-based exit time for MIS / intraday strategies.
  // Flutter values: "Square off at 3:15 PM" | "Square off at 3:00 PM" |
  //                 "Square off at 2:30 PM" | "No time-based exit"
  // Engine uses this to determine the intraday squareoff time instead of the
  // hardcoded 15:15 IST default.  CNC/NRML strategies ignore this field.
  time_exit?: string;

  // Move SL to cost (breakeven stop) — once the position reaches a profit of
  // at least one full ATR (approximated as 0.5% of entry price) the engine
  // adjusts the effective SL to the entry price so the trade cannot lose.
  move_sl_to_cost?: boolean;

  // Square-off behaviour when multiple legs are running.
  // Currently stored but not acted on (single-leg engine).
  sqoff_behaviour?: "complete" | "partial";

  // ── SL / Target percentage fields — written by create_strategy_screen.dart ──
  // These are the raw user inputs (% values).  The wizard also pre-computes
  // analysis.stoploss / analysis.target in ₹ at save time, but only when
  // a live price was available.  The engine falls back to these pct fields
  // (using entry_ltp as the base) so positions entered when no price was
  // prefilled still have working SL / Target exits.
  sl_pct?:     number;   // stop-loss percentage of entry price
  target_pct?: number;   // target profit percentage of entry price
  // sl_mode / tgt_mode: '%' | '₹'
  // When '₹', sl_pct/target_pct are actually raw ₹ amounts, not percentages.
  sl_mode?:    string;
  tgt_mode?:   string;
}

// ── Condition object shape saved by create_strategy_screen.dart ──────────────
interface StrategyCondition {
  // snake_case fields (from Dart toMap())
  lhs_type?:          string;    // 'Indicator' | 'Price'
  indicator?:         string;    // 'EMA' | 'RSI' | 'MACD' | etc.
  lhs_price?:         string;    // 'Close' | 'Open' | 'High' | 'Low' | 'Volume' | 'LTP'
  param_a?:           string;    // primary period (e.g. '14')
  param_b?:           string;    // secondary period (e.g. '26' for MACD slow)
  param_c?:           string;    // signal period  (e.g. '9' for MACD signal)
  operator?:          string;    // '>' | '<' | '>=' | '<=' | '==' | 'Crosses Above' | 'Crosses Below'
  rhs_none?:          boolean;   // true = compare to zero/direction only
  rhs_is_indicator?:  boolean;   // true = RHS is another indicator
  value_a?:           string;    // numeric threshold (RHS when rhs_is_indicator=false)
  value_b?:           string;    // RHS indicator name (when rhs_is_indicator=true)
  rhs_period?:        string;    // period for RHS indicator
  logic?:             string;    // 'AND' | 'OR' (gates with the NEXT condition)
  candle_src?:        string;    // 'Current Candle' | 'Previous Candle'
  // timeframe: stored by the Flutter wizard (e.g. '1min', '5min', '15min', '1D').
  // V1 engine evaluates all conditions against 1-minute LTP ticks regardless
  // of this field. Multi-timeframe OHLCV buffering is not yet implemented.
  // TODO(v2): route each condition's evaluation to a per-timeframe price buffer.
  timeframe?:         string;
  // camelCase aliases (kept for forward compat)
  lhsType?:           string;
  lhsPrice?:          string;
  paramA?:            string;
  paramB?:            string;
  paramC?:            string;
  rhsNone?:           boolean;
  rhsIsInd?:          boolean;
  valueA?:            string;
  valueB?:            string;
  rhsPeriod?:         string;
  candleSrc?:         string;
}

interface AlgoSignal {
  is_published: boolean;
  auto_execute: boolean;
  plan_ids: string[];
  title: string;
  stock?: { name?: string; symbol?: string; logo_url?: string | null };
  trade?: {
    action?: string;
    entry_price?: number;
    order_type?: string;
    lot_size?: number | null;
  };
  analysis?: { target?: number; stoploss?: number };
}

interface UserDoc {
  uid?: string;
  name?: string | null;
  fcm_token?: string | null;
  algo_fcm_token?: string | null;
}

interface BrokerCredentials {
  broker_id: string;
  client_id: string;
  // api_key removed — platform uses its own API key (ANGEL_API_KEY env var).
  // Users no longer need a SmartAPI app.
  totp_secret: string;
  is_connected: boolean;
}

interface PlaceOrderPayload {
  userId:       string;
  strategyId:   string;   // was signalId — now the strategy doc ID
  symbol:       string;
  exchange:     string;
  action:       string;
  orderType:    string;
  quantity:     number;
  price:        number;
  triggerPrice?: number;  // required for SL / SL-M order types
  productType?:  string;   // CNC | MIS | NRML
  validity?:     string;   // DAY | IOC | GTC
  paperTrade?:   boolean;  // when true, price server skips Angel One
}

interface PlaceOrderResult {
  firestoreOrderId: string;
  angelOrderId: string | null;
  status: "pending" | "open" | "complete" | "rejected" | "cancelled";
}

interface ActiveSubscription {
  user_id: string;
  plan_id: string;
}

// ─────────────────────────────────────────────────────────────────────────────
// FCM helpers
// ─────────────────────────────────────────────────────────────────────────────

/** Send a high-priority data+alert message to a specific device token. */
async function sendToDevice(
  token: string,
  title: string,
  body: string,
  data: Record<string, string>
): Promise<void> {
  const message: Message = {
    token,
    notification: { title, body },
    data: { ...data, title, body },
    android: {
      priority: "high",
    },
    apns: {
      headers: { "apns-priority": "10" },
      payload: {
        aps: {
          contentAvailable: true,
          sound: "default",
          badge: 1,
          alert: { title, body },
        },
      },
    },
  };
  try {
    await getMessaging().send(message);
  } catch (err) {
    console.error("[FCM] sendToDevice failed:", err instanceof Error ? err.message : err);
  }
}

/** Send to a Firestore topic and persist to notifications collection. */
async function sendToTopic(
  topic: string,
  title: string,
  body: string,
  data: Record<string, string>
): Promise<void> {
  const messaging = getMessaging();
  const db = getFirestore();

  const message: Message = {
    topic,
    // notification block ensures Android/iOS show a system notification
    // even when the app is fully killed — no reliance on background isolate.
    notification: { title, body },
    data: { ...data, title, body },
    android: { priority: "high" },
    apns: {
      headers: { "apns-priority": "10" },
      payload: {
        aps: {
          contentAvailable: true,
          sound: "default",
          badge: 1,
          alert: { title, body },
        },
      },
    },
  };

  await messaging.send(message);

  await db.collection("notifications").add({
    title,
    body,
    type: data.type ?? "order_placed",
    topic,
    // Broadcast docs have no owner; per-user read state lives in read_by.
    user_id:     null,
    signal_id:   data.signal_id   ?? null,
    strategy_id: data.strategy_id ?? null,
    order_id:    data.order_id    ?? null,
    symbol:      data.symbol      ?? null,
    broker_id:   data.broker_id   ?? null,
    broker_name: data.broker_name ?? null,
    plan_id:   data.plan_id   ?? null,
    is_read:   false,
    read_by:   [],
    sent_at:   Timestamp.now(),
    created_at: Timestamp.now(),
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// Firestore helpers
// ─────────────────────────────────────────────────────────────────────────────

async function getBrokerCredentials(uid: string): Promise<BrokerCredentials | null> {
  // Read all broker_connections docs and pick the best connected one.
  //
  // Priority:
  //   1. The user's explicit active_broker_id preference (from users/{uid})
  //      if that broker doc is connected.
  //   2. Connected angel_one doc  (legacy backward-compat default).
  //   3. Any other connected broker doc (e.g. upstox).
  //   4. Any angel_one doc (even disconnected — preserves old behaviour).
  //   5. Any remaining doc as a last resort.
  const db = getFirestore();

  const [userSnap, colSnap] = await Promise.all([
    db.collection("users").doc(uid).get(),
    db.collection("users").doc(uid).collection("broker_connections").get(),
  ]);

  if (colSnap.empty) return null;

  const preferredId: string | undefined =
    (userSnap.data() as any)?.active_broker_id as string | undefined;

  type BrokerDoc = { brokerId: string; data: Partial<BrokerCredentials> & { pin?: string } };
  const docs: BrokerDoc[] = colSnap.docs.map((d) => ({
    brokerId: d.id,
    data:     d.data() as Partial<BrokerCredentials> & { pin?: string },
  }));

  // Pick the best available connection.
  let pick: BrokerDoc | undefined;

  // 1. Explicit preference (must be connected)
  if (preferredId) {
    pick = docs.find((b) => b.brokerId === preferredId && b.data.is_connected === true);
    if (!pick) {
      console.warn(`[getBrokerCredentials] active_broker_id="${preferredId}" for ${uid} not connected — fallback`);
    }
  }

  // 2–5. Fallback priority chain
  if (!pick) {
    pick =
      docs.find((b) => b.brokerId === "angel_one" && b.data.is_connected === true) ??
      docs.find((b) => b.brokerId !== "angel_one" && b.data.is_connected === true) ??
      docs.find((b) => b.brokerId === "angel_one") ??
      docs[0];
  }

  if (!pick) return null;

  const d = pick.data;

  // Credential completeness check varies by broker:
  //   Angel One : totp_secret + client_id required.
  //   Upstox    : totp_secret + pin required (client_id is derived server-side).
  const isUpstox   = pick.brokerId === "upstox";
  const hasCredsAO = !!(d.totp_secret && d.client_id);
  const hasCredsUX = !!(d.totp_secret && d.pin);

  if (isUpstox ? !hasCredsUX : !hasCredsAO) return null;

  return {
    broker_id:    d.broker_id    ?? pick.brokerId,
    client_id:    d.client_id    ?? "",
    totp_secret:  d.totp_secret  ?? "",
    is_connected: d.is_connected ?? false,
  };
}

async function getUserFcmToken(uid: string): Promise<string | null> {
  try {
    const snap = await getFirestore().collection("users").doc(uid).get();
    return (snap.data()?.algo_fcm_token as string | null) ?? null;
  } catch {
    return null;
  }
}
// ── Broker attribution for trade/order notifications ─────────────────────────
const BROKER_LABEL_NAMES: Record<string, string> = {
  angel_one:  "Angel One",
  upstox:     "Upstox",
  dhan:       "Dhan",
  alice_blue: "Alice Blue",
  kotak_neo:  "Kotak Neo",
  mstock:     "mStock",
  shoonya:    "Shoonya",
  zerodha:    "Zerodha",
  fyers:      "Fyers",
  groww:      "Groww",
  paper:      "Paper",
};
function brokerName(brokerId: string | null | undefined): string | null {
  if (!brokerId) return null;
  return BROKER_LABEL_NAMES[brokerId] ?? brokerId;
}
// Per-invocation cache so position-monitor loops don't re-read broker docs
// for every strategy of the same user.
const _brokerIdCache = new Map<string, string | null>();
/** Resolves the broker that executes this user's orders ("paper" for paper trades). */
async function brokerIdForUser(userId: string, paper?: boolean): Promise<string | null> {
  if (paper) return "paper";
  if (_brokerIdCache.has(userId)) return _brokerIdCache.get(userId) ?? null;
  let id: string | null = null;
  try {
    const creds = await getBrokerCredentials(userId);
    id = creds?.broker_id ?? null;
  } catch {
    id = null;
  }
  _brokerIdCache.set(userId, id);
  return id;
}
/** Appends "· via <Broker>" to a notification body when a broker is known. */
function withBrokerSuffix(body: string, brokerId: string | null | undefined): string {
  const name = brokerName(brokerId);
  if (!name || brokerId === "paper") return body; // paper bodies already say so
  return `${body} · via ${name}`;
}

async function callPlaceOrder(payload: PlaceOrderPayload): Promise<PlaceOrderResult> {
  const serviceSecret = process.env.PRICE_SERVER_SECRET ?? "";
  console.log("[callPlaceOrder] Sending payload:", JSON.stringify(payload));
  let response;
  try {
    response = await axios.post<PlaceOrderResult>(
      `${PRICE_SERVER_URL}/place-order`,
      payload,
      {
        headers: {
          "Content-Type": "application/json",
          ...(serviceSecret && { "x-service-secret": serviceSecret }),
        },
        timeout: 15_000,
        // Don't let axios throw on 4xx/5xx — we read the body ourselves
        // so the actual broker error message is preserved.
        validateStatus: () => true,
      }
    );
  } catch (networkErr) {
    // True network failure (timeout, DNS, etc.)
    throw networkErr;
  }

  const data = response.data as any;

  // Log the full response on any error for diagnostics
  if (response.status >= 400 || data?.success === false) {
    console.error(
      `[callPlaceOrder] HTTP ${response.status} from price server:`,
      JSON.stringify(data).slice(0, 500)
    );
    const serverMsg =
      data?.error ??
      data?.message ??
      data?.reason ??
      `HTTP ${response.status}`;
    throw new Error(serverMsg);
  }

  return data as PlaceOrderResult;
}

async function writeOrderDoc(
  orderId: string,
  params: {
    strategyId: string;
    userId: string;
    symbol: string;
    exchange: string;
    action: string;
    orderType: string;
    quantity: number;
    price: number;
    angelOrderId: string | null;
    status: "pending" | "open" | "complete" | "rejected" | "cancelled";
    rejectionReason?: string;
    orderRole?: "entry" | "exit" | "bracket_sl" | "bracket_target";
    triggerPrice?: number;
    productType?: string;
    validity?: string;
    paperTrade?: boolean;
    brokerId?: string;
  }
): Promise<void> {
  const db = getFirestore();
  const now = Timestamp.now();
  // Use merge:true so we don't wipe the paper_trade:true field that
  // orderExecutor.js already wrote via update() on the same doc.
  await db.collection("orders").doc(orderId).set({
    // strategy_id replaces signal_id for user-created orders
    strategy_id:      params.strategyId,
    signal_id:        params.strategyId, // keep for backward-compat with OrderBookScreen
    user_id:          params.userId,
    symbol:           params.symbol,
    exchange:         params.exchange,
    action:           params.action,
    order_type:       params.orderType,
    quantity:         params.quantity,
    price:            params.price,
    trigger_price:    params.triggerPrice ?? null,
    product_type:     params.productType  ?? "CNC",
    validity:         params.validity     ?? "DAY",
    angel_order_id:   params.angelOrderId,
    status:           params.status,
    rejection_reason: params.rejectionReason ?? null,
    order_role:       params.orderRole ?? "entry",
    paper_trade:      params.paperTrade ?? false,
    // Executing broker — only written when known, so merge:true never wipes
    // the broker field the price server already stamped on this order doc.
    ...(params.brokerId ? { broker: params.brokerId } : {}),
    placed_at:        now,
    updated_at:       now,
  }, { merge: true });
}

async function getRiskConfig(): Promise<{
  algo_enabled:        boolean;
  max_open_positions:  number;
  max_order_value:     number;
  daily_loss_limit:    number;       // raw ₹ — written by AlgoConfigScreen
  daily_loss_limit_pct: number;      // % of capital — for display only
  total_capital:       number;
  paper_trading:       boolean;      // when true, no real orders hit Angel One
}> {
  const snap = await getFirestore().collection("app_config").doc("algo_risk").get();
  const d = snap.data() ?? {};
  const capital          = (d.total_capital        as number) ?? 100_000;
  const dailyLossPct     = (d.daily_loss_limit_pct as number) ?? 3;
  // Prefer the pre-computed ₹ value if present; fall back to deriving it
  const dailyLossLimit   = (d.daily_loss_limit     as number) ?? (capital * dailyLossPct / 100);
  return {
    algo_enabled:         (d.algo_enabled       as boolean) ?? true,
    max_open_positions:   (d.max_open_positions  as number)  ?? 5,
    max_order_value:      (d.max_order_value     as number)  ?? 50_000,
    daily_loss_limit:     dailyLossLimit,
    daily_loss_limit_pct: dailyLossPct,
    total_capital:        capital,
    paper_trading:        (d.paper_trading       as boolean) ?? false,
  };
}

// ─────────────────────────────────────────────────────────────────────────────
// Subscription plan limits
// ─────────────────────────────────────────────────────────────────────────────
// Resolves the user's active subscription → plan doc → `limits` map.
// Falls back to conservative defaults when the user has no active plan.

interface PlanLimits {
  customStrategies:   number;
  adminStrategies:    number;
  liveDeployments:    number;
  paperDeployments:   number;
  monthlyBacktests:   number;
  maxBacktestMonths:  number;
  brokerConnections:  number;
}

const DEFAULT_LIMITS: PlanLimits = {
  customStrategies:   1,
  adminStrategies:    0,
  liveDeployments:    0,
  paperDeployments:   1,
  monthlyBacktests:   3,
  maxBacktestMonths:  1,
  brokerConnections:  1,
};

async function getUserPlanLimits(userId: string): Promise<PlanLimits> {
  try {
    const db = getFirestore();
    const subsSnap = await db
      .collection("subscriptions")
      .where("user_id", "==", userId)
      .where("is_active", "==", true)
      .get();

    // Pick the active sub with the furthest expiry.
    let bestPlanId: string | null = null;
    let bestExpiry = 0;
    for (const doc of subsSnap.docs) {
      const d = doc.data();
      const exp = (d.expiry_date as Timestamp | undefined)?.toMillis?.() ?? 0;
      if (exp && exp < Date.now()) continue;
      if (exp > bestExpiry) { bestExpiry = exp; bestPlanId = d.plan_id as string; }
    }
    if (!bestPlanId) return DEFAULT_LIMITS;

    const planSnap = await db.collection("subscription_plans").doc(bestPlanId).get();
    const raw = (planSnap.data()?.limits ?? {}) as Record<string, unknown>;
    return {
      customStrategies:   (raw.customStrategies   as number) ?? DEFAULT_LIMITS.customStrategies,
      adminStrategies:    (raw.adminStrategies    as number) ?? DEFAULT_LIMITS.adminStrategies,
      liveDeployments:    (raw.liveDeployments    as number) ?? DEFAULT_LIMITS.liveDeployments,
      paperDeployments:   (raw.paperDeployments   as number) ?? DEFAULT_LIMITS.paperDeployments,
      monthlyBacktests:   (raw.monthlyBacktests   as number) ?? DEFAULT_LIMITS.monthlyBacktests,
      maxBacktestMonths:  (raw.maxBacktestMonths  as number) ?? DEFAULT_LIMITS.maxBacktestMonths,
      brokerConnections:  (raw.brokerConnections  as number) ?? DEFAULT_LIMITS.brokerConnections,
    };
  } catch (err) {
    console.error("[PlanLimits] Failed for", userId, err instanceof Error ? err.message : err);
    return DEFAULT_LIMITS;
  }
}

// Counts the user's strategies currently deployed (watching / in_position).
async function countUserDeployments(db: ReturnType<typeof getFirestore>, userId: string): Promise<number> {
  const [watching, inPosition] = await Promise.all([
    db.collection("users").doc(userId).collection("strategies")
      .where("status", "==", "watching").count().get(),
    db.collection("users").doc(userId).collection("strategies")
      .where("status", "==", "in_position").count().get(),
  ]);
  return (watching.data().count ?? 0) + (inPosition.data().count ?? 0);
}

// Counts how many custom (source=='user') strategies the user has created.
async function countUserCustomStrategies(db: ReturnType<typeof getFirestore>, userId: string): Promise<number> {
  const snap = await db.collection("users").doc(userId).collection("strategies")
    .where("source", "==", "user").count().get();
  return snap.data().count ?? 0;
}

// Counts how many admin-sourced strategies the user has in their collection.
async function countUserAdminStrategies(db: ReturnType<typeof getFirestore>, userId: string): Promise<number> {
  const snap = await db.collection("users").doc(userId).collection("strategies")
    .where("source", "==", "admin").count().get();
  return snap.data().count ?? 0;
}

// ─────────────────────────────────────────────────────────────────────────────
// createStrategy — callable that enforces subscription limits server-side
// before writing a new strategy doc to users/{uid}/strategies.
// The Flutter app should call this instead of writing directly when creating
// (not editing) a strategy, so limits cannot be bypassed client-side.
// ─────────────────────────────────────────────────────────────────────────────

export const createStrategy = onCall(
  { region: "us-central1" },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Sign in required.");

    const { strategyData = {}, source = "user" } = request.data ?? {};

    if (typeof strategyData !== "object" || Array.isArray(strategyData)) {
      throw new HttpsError("invalid-argument", "strategyData must be an object.");
    }

    const db     = getFirestore();
    const limits = await getUserPlanLimits(uid);

    // ── Quota enforcement ──────────────────────────────────────────────────
    if (source === "admin") {
      const adminCount = await countUserAdminStrategies(db, uid);
      if (adminCount >= limits.adminStrategies) {
        throw new HttpsError(
          "resource-exhausted",
          `Admin strategy limit reached (${limits.adminStrategies} on your plan). Upgrade to apply more.`
        );
      }
    } else {
      const customCount = await countUserCustomStrategies(db, uid);
      if (customCount >= limits.customStrategies) {
        throw new HttpsError(
          "resource-exhausted",
          `Strategy limit reached (${limits.customStrategies} on your plan). Upgrade to create more.`
        );
      }
    }

    // If being deployed immediately (status=watching), check deployment limits too.
    const status = (strategyData as Record<string, unknown>).status as string | undefined;
    if (status === "watching") {
      const isPaper = (strategyData as Record<string, unknown>).paper_trade as boolean ?? false;
      const deployCount = await countUserDeployments(db, uid);
      const deployLimit = isPaper ? limits.paperDeployments : limits.liveDeployments;
      if (deployCount >= deployLimit) {
        throw new HttpsError(
          "resource-exhausted",
          `Deployment limit reached (${deployLimit} on your plan). Cancel a running strategy or upgrade.`
        );
      }
    }

    // ── Write the strategy doc ─────────────────────────────────────────────
    const payload = {
      ...(strategyData as Record<string, unknown>),
      source,
      user_id: uid,
      created_at: FieldValue.serverTimestamp(),
      "meta.created_at": FieldValue.serverTimestamp(),
    };

    const ref = await db
      .collection("users").doc(uid).collection("strategies").add(payload);

    console.log(`[createStrategy] uid=${uid} source=${source} docId=${ref.id}`);
    return { success: true, docId: ref.id };
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// submitActivationRequest — callable used by the app's activation-request flow.
// Right now activation is direct; this callable is kept so the admin-approval
// flow can be turned on later without a client update.
// ─────────────────────────────────────────────────────────────────────────────

export const submitActivationRequest = onCall(
  { region: "us-central1" },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Sign in required.");

    const {
      type = "subscription",
      planId = "",
      planName = "",
      durationMonths = 1,
      amount = 0,
      paymentMethod = "request",
      userName = "",
      userPhone = "",
      note = "",
    } = request.data ?? {};

    if (!planId) throw new HttpsError("invalid-argument", "planId is required.");
    if (amount < 0) throw new HttpsError("invalid-argument", "Invalid amount.");

    const db = getFirestore();
    const payload = {
      type,
      user_id: uid,
      user_name: userName,
      user_phone: userPhone,
      plan_id: planId,
      plan_name: planName,
      duration_months: Number(durationMonths) || 1,
      amount: Number(amount) || 0,
      payment_method: paymentMethod,
      note,
      status: "pending",
      created_at: FieldValue.serverTimestamp(),
      updated_at: FieldValue.serverTimestamp(),
    };

    const ref = await db.collection("activation_requests").add(payload);
    return { success: true, requestId: ref.id };
  }
);

// ── Helper: compute today's total realised loss for a user ────────────────────
//
// Queries users/{uid}/strategies where:
//   - status is 'sl_hit' or 'stoploss_hit'
//   - exited_at >= today midnight IST
//   - realised_pnl_rs < 0
//
// Returns the absolute sum of losses in ₹ (positive number).
// Returns 0 on any error so a query failure never blocks trading.

async function getDailyLossRs(uid: string): Promise<number> {
  try {
    const db = getFirestore();

    // Midnight IST = midnight UTC+5:30
    const now     = new Date();
    const istMs   = now.getTime() + 5.5 * 60 * 60 * 1000;
    const istDate = new Date(istMs);
    istDate.setUTCHours(0, 0, 0, 0);
    const midnightIST = new Date(istDate.getTime() - 5.5 * 60 * 60 * 1000); // back to UTC

    const snap = await db
      .collection("users").doc(uid)
      .collection("strategies")
      .where("status", "in", ["sl_hit", "stoploss_hit"])
      .where("exited_at", ">=", Timestamp.fromDate(midnightIST))
      .get();

    let totalLoss = 0;
    for (const doc of snap.docs) {
      const pnl = (doc.data().realised_pnl_rs as number | undefined) ?? 0;
      if (pnl < 0) totalLoss += Math.abs(pnl);
    }

    return totalLoss;
  } catch (err) {
    console.error(`[RiskMgr] getDailyLossRs for ${uid} failed — defaulting to 0:`, err instanceof Error ? err.message : err);
    return 0;
  }
}

// ── Fetch LTP from price server ───────────────────────────────────────────────
// Tries plain symbol first, then with -EQ suffix (NSE equities).
async function fetchLtp(symbol: string): Promise<number | null> {
  const candidates = [symbol];
  if (!symbol.endsWith("-EQ")) candidates.push(`${symbol}-EQ`);
  for (const candidate of candidates) {
    try {
      const url = `${PRICE_SERVER_URL}/price/${encodeURIComponent(candidate)}`;
      const res = await axios.get<{ ltp?: number }>(url, { timeout: 8_000 });
      if (res.status === 200 && typeof res.data?.ltp === "number") {
        return res.data.ltp;
      }
    } catch { /* try next */ }
  }
  return null;
}

// ── Persist a notification to Firestore notifications collection ──────────────
// Called alongside sendToDevice so personal trade alerts appear in the
// notification history screen (which reads from this collection).

async function _persistNotification(params: {
  userId:     string;
  title:      string;
  body:       string;
  type:       string;
  strategyId?: string;
  signalId?:   string;
  orderId?:    string;
  symbol?:    string;
  pnl?:       number;
  brokerId?:  string;
  planId?:    string;
}): Promise<void> {
  try {
    const body = withBrokerSuffix(params.body, params.brokerId);
    await getFirestore().collection("notifications").add({
      user_id:     params.userId,
      title:       params.title,
      body,
      type:        params.type,
      strategy_id: params.strategyId ?? null,
      signal_id:   params.signalId   ?? null,
      order_id:    params.orderId    ?? null,
      symbol:      params.symbol     ?? null,
      pnl:         params.pnl        ?? null,
      broker_id:   params.brokerId   ?? null,
      broker_name: brokerName(params.brokerId),
      plan_id:     params.planId     ?? null,   // null for personal trade alerts (not plan-broadcast)
      is_read:     false,  // unread by default; Flutter can flip to true on view
      sent_at:     Timestamp.now(),
      created_at:  Timestamp.now(),
    });
  } catch (err) {
    // Non-fatal — don't let a Firestore write failure block the trade flow
    console.warn("[Notify] Failed to persist notification:", err instanceof Error ? err.message : err);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Subscriber helpers (kept for onAlgoSignalWritten — admin signal path)
// ─────────────────────────────────────────────────────────────────────────────

async function getTopicsForPlanIds(
  planIds: string[]
): Promise<{ planId: string; topic: string }[]> {
  const db = getFirestore();
  const results: { planId: string; topic: string }[] = [];
  for (const planId of planIds) {
    const snap = await db.collection("subscription_plans").doc(planId).get();
    if (!snap.exists) {
      // Plan doc missing — use the planId itself as the topic so the
      // notification still fires if the app subscribed to that topic name.
      console.warn(`[getTopicsForPlanIds] subscription_plans/${planId} not found — using planId as topic fallback`);
      results.push({ planId, topic: planId });
      continue;
    }
    const topic: string = snap.data()?.fcm_topic ?? planId;
    if (!topic) continue;
    results.push({ planId, topic });
  }
  return results;
}

async function getActiveSubscribersForPlans(
  planIds: string[]
): Promise<ActiveSubscription[]> {
  const db = getFirestore();
  const results: ActiveSubscription[] = [];
  for (let i = 0; i < planIds.length; i += 10) {
    const chunk = planIds.slice(i, i + 10);
    const snap = await db
      .collection("subscriptions")
      .where("plan_id", "in", chunk)
      .where("is_active", "==", true)
      .get();
    for (const doc of snap.docs) {
      const data = doc.data();
      const expiry = data.expiry_date as Timestamp | undefined;
      if (expiry && expiry.toMillis() < Date.now()) continue;
      results.push({ user_id: data.user_id as string, plan_id: data.plan_id as string });
    }
  }
  const seen = new Set<string>();
  return results.filter((s) => { if (seen.has(s.user_id)) return false; seen.add(s.user_id); return true; });
}

// ─────────────────────────────────────────────────────────────────────────────
// onAlgoSignalWritten
//
// KEPT for admin-created algo_signals (the curated recommendation path).
// This path is still valid — admins can still publish signals that auto-execute
// for all subscribers of a plan.
//
// The NEW user self-service path goes through onStrategyEntryCheck instead.
// ─────────────────────────────────────────────────────────────────────────────

export const onAlgoSignalWritten = onDocumentWritten(
  { document: "algo_signals/{docId}", region: "us-central1", timeoutSeconds: 540 },
  async (event) => {
    const before = event.data?.before?.data() as AlgoSignal | undefined;
    const after  = event.data?.after?.data()  as AlgoSignal | undefined;
    if (!after) return;

    const docId       = event.params.docId;
    const wasPublished = before?.is_published === true;
    const isPublished  = after.is_published   === true;

    if (!isPublished || wasPublished) return;

    if (!after.auto_execute) {
      await _sendPublishNotification(docId, after);
      return;
    }

    const planIds: string[] = after.plan_ids ?? [];
    if (planIds.length === 0) return;

    const symbol    = after.stock?.symbol ?? "";
    const exchange  = "NSE";
    const action    = (after.trade?.action    ?? "BUY").toUpperCase();
    const orderType = (after.trade?.order_type ?? "LIMIT").toUpperCase();
    const entryPrice = after.trade?.entry_price ?? 0;
    const lotSize    = after.trade?.lot_size    ?? 1;

    if (!symbol) { console.error(`[AlgoSignal] ${docId}: no symbol`); return; }

    const subscribers = await getActiveSubscribersForPlans(planIds);
    if (subscribers.length === 0) { await _sendPublishNotification(docId, after); return; }

    const risk = await getRiskConfig();
    if (!risk.algo_enabled) { await _sendPublishNotification(docId, after); return; }

    const db = getFirestore();
    let successCount = 0;
    let failCount = 0;

    for (const sub of subscribers) {
      const userId = sub.user_id;
      try {
        const brokerCreds = await getBrokerCredentials(userId);
        if (!brokerCreds?.is_connected) { failCount++; continue; }

        const openCount = (await db.collection("positions")
          .where("user_id", "==", userId).where("status", "==", "open")
          .count().get()).data().count ?? 0;
        if (openCount >= risk.max_open_positions) { failCount++; continue; }

        let result: PlaceOrderResult;
        try {
          result = await callPlaceOrder({ userId, strategyId: docId, symbol, exchange, action, orderType, quantity: lotSize, price: entryPrice });
        } catch (err) {
          const reason = err instanceof Error ? err.message : String(err);
          await writeOrderDoc(`${docId}_${userId}_${Date.now()}`, {
            strategyId: docId, userId, symbol, exchange, action, orderType,
            quantity: lotSize, price: entryPrice, angelOrderId: null,
            status: "rejected", rejectionReason: `Auto-execute failed: ${reason}`,
            brokerId: brokerCreds?.broker_id,
          });
          failCount++;
          continue;
        }

        await writeOrderDoc(result.firestoreOrderId, {
          strategyId: docId, userId, symbol, exchange, action, orderType,
          quantity: lotSize, price: entryPrice,
          angelOrderId: result.angelOrderId, status: result.status ?? "complete",
          brokerId: brokerCreds?.broker_id,
        });

        const signalBrokerId = brokerCreds?.broker_id ?? null;
        const placedTitle = `📈 Order Placed: ${action} ${symbol}`;
        const placedBody   = withBrokerSuffix(
          `${lotSize} × ${symbol} @ ₹${entryPrice} — order ${result.status}`,
          signalBrokerId
        );
        const token = await getUserFcmToken(userId);
        if (token) {
          await sendToDevice(token, placedTitle, placedBody, {
            type: "order_placed", strategy_id: docId, signal_id: docId, symbol,
            ...(signalBrokerId && { broker_id: signalBrokerId }),
            ...(signalBrokerId && { broker_name: brokerName(signalBrokerId) ?? signalBrokerId }),
          });
        }
        // Persist a per-user "order placed" record so the notification history
        // screen can show and deep-link the auto-executed entry.
        await _persistNotification({
          userId,
          title:      placedTitle,
          body:       placedBody,
          type:       "order_placed",
          strategyId: docId,
          signalId:   docId,
          symbol,
          ...(signalBrokerId && { brokerId: signalBrokerId }),
        });
        successCount++;
      } catch (err) {
        console.error(`[AlgoSignal] ${docId}: user ${userId} error:`, err instanceof Error ? err.message : err);
        failCount++;
      }
    }

    console.log(`[AlgoSignal] ${docId}: ${successCount} succeeded, ${failCount} failed.`);
    await _sendPublishNotification(docId, after);
  }
);

async function _sendPublishNotification(docId: string, signal: AlgoSignal): Promise<void> {
  const planIds = signal.plan_ids ?? [];
  if (!planIds.length) return;
  const topics = await getTopicsForPlanIds(planIds);
  if (!topics.length) return;
  const stockName  = signal.stock?.name ?? signal.title ?? signal.stock?.symbol ?? "Trade";
  const action     = (signal.trade?.action ?? "BUY").toUpperCase();
  const entryPrice = signal.trade?.entry_price ?? 0;
  const title = `📈 New ${action} Call: ${stockName}`;
  const body  = signal.auto_execute
    ? `Order placed @ ₹${entryPrice} · Tap to view details`
    : `Entry ₹${entryPrice} · Tap to view details`;
  for (const { planId, topic } of topics) {
    try {
      await sendToTopic(topic, title, body, { type: "trade", signal_id: docId, plan_id: planId });
    } catch (err) {
      console.error(`[AlgoSignal] FCM failed for plan ${planId}:`, err instanceof Error ? err.message : err);
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// onOrderStatusChanged
//
// Fires when an order transitions to 'complete' or 'rejected'.
// Sends a device-targeted push notification to the user.
// ─────────────────────────────────────────────────────────────────────────────

export const onOrderStatusChanged = onDocumentWritten(
  { document: "orders/{orderId}", region: "us-central1" },
  async (event) => {
    const before = event.data?.before?.data() as Record<string, unknown> | undefined;
    const after  = event.data?.after?.data()  as Record<string, unknown> | undefined;
    if (!after) return;

    const newStatus  = after.status  as string | undefined;
    const prevStatus = before?.status as string | undefined;
    if (newStatus === prevStatus) return;
    if (newStatus !== "complete" && newStatus !== "rejected") return;

    const orderId = event.params.orderId;
    const userId  = after.user_id as string | undefined;
    const symbol  = (after.symbol  as string | undefined) ?? "Trade";
    const action  = ((after.action as string | undefined) ?? "BUY").toUpperCase();
    const qty     = (after.quantity as number | undefined) ?? 0;
    const price   = (after.price   as number | undefined) ?? 0;
    const role    = (after.order_role as string | undefined) ?? "entry";

    if (!userId) return;

    const isFilled    = newStatus === "complete";
    const isExit      = role === "exit";
    const isRejected  = newStatus === "rejected";
    const strategyId  = (after.strategy_id ?? after.signal_id) as string | undefined;
    const rejReason   = (after.rejection_reason as string | undefined) ?? "";

    const title = isFilled
      ? (isExit
          ? `🏁 Position Closed: ${symbol}`
          : `✅ Order Filled: ${action} ${symbol}`)
      : `❌ Order Rejected: ${action} ${symbol}`;

    const body = isFilled
      ? (isExit
          ? `${qty} × ${symbol} sold @ ₹${price.toFixed(2)}`
          : `${qty} × ${symbol} ${action === "BUY" ? "bought" : "sold"} @ ₹${price.toFixed(2)}`)
      : `Your ${action} order for ${qty} × ${symbol} was rejected.${rejReason ? " " + rejReason : ""}`;

    const notifType = isFilled
      ? (isExit ? "position_closed" : "order_filled")
      : "order_rejected";

    // Executing broker, stamped on the order doc by the price server.
    const brokerId = (after.broker ?? before?.broker) as string | undefined;
    const notifBody = withBrokerSuffix(body, brokerId);

    // ── 1. Persist to notifications collection ───────────────────────────
    // Always write to Firestore first — this is what the notification history
    // screen reads. FCM is best-effort on top of this durable record.
    await _persistNotification({
      userId,
      title,
      body:       notifBody,
      type:       notifType,
      strategyId: strategyId ?? undefined,
      orderId,
      symbol,
      ...(brokerId && { brokerId }),
    });

    // ── 2a. Entry order rejected → pause the strategy ───────────────────
    if (isRejected && role === "entry" && strategyId) {
      try {
        const db = getFirestore();
        const stratRef = db.collection("users").doc(userId)
          .collection("strategies").doc(strategyId);
        const stratSnap = await stratRef.get();
        // Only pause if still watching (entry_order_id was written but status
        // not yet flipped — the new flow leaves it watching until confirmed).
        if (stratSnap.exists &&
            (stratSnap.data()?.status === "watching" ||
             stratSnap.data()?.status === "order_rejected")) {
          await stratRef.update({
            status:                   "order_rejected",
            last_rejection_reason:    rejReason,
            last_rejected_order_id:   orderId,
            last_rejected_at:         FieldValue.serverTimestamp(),
            broker_session_expired:   /token.*expir|expir.*token|session.*expir|access token.*invalid|invalid.*access token/i.test(rejReason),
            "meta.updated_at":        FieldValue.serverTimestamp(),
          });
          console.log(
            `[onOrderStatusChanged] ⏸ Strategy ${strategyId} paused (order_rejected) for user ${userId}: ${rejReason}`
          );
        }
      } catch (stratErr) {
        console.warn(
          `[onOrderStatusChanged] Failed to pause strategy ${strategyId}:`,
          stratErr instanceof Error ? stratErr.message : stratErr
        );
      }
    }

    // ── 2b. Entry order confirmed → flip strategy to in_position ────────
    // The engine no longer sets in_position immediately after callPlaceOrder.
    // We do it here so the strategy only enters position when the broker
    // actually accepted and executed the order — not on receipt alone.
    if (isFilled && role === "entry" && strategyId) {
      try {
        const db = getFirestore();
        const stratRef = db.collection("users").doc(userId)
          .collection("strategies").doc(strategyId);
        const stratSnap = await stratRef.get();
        const stratData = stratSnap.data();
        if (stratSnap.exists && stratData?.status === "watching") {
          const avgFill = (after.avg_price as number | undefined) ?? price;
          await stratRef.update({
            status:                "in_position",
            entered_at:            FieldValue.serverTimestamp(),
            dropped_at:            FieldValue.serverTimestamp(),
            "meta.updated_at":     FieldValue.serverTimestamp(),
            // Update entry_ltp with the actual average fill price if available
            ...(avgFill > 0 && { entry_ltp: avgFill }),
          });
          console.log(
            `[onOrderStatusChanged] ✅ Strategy ${strategyId} confirmed in_position for user ${userId} @ ₹${avgFill}`
          );
        }
      } catch (stratErr) {
        console.warn(
          `[onOrderStatusChanged] Failed to confirm in_position for strategy ${strategyId}:`,
          stratErr instanceof Error ? stratErr.message : stratErr
        );
      }
    }

    // ── 3. Send FCM push — best-effort on top of the durable Firestore write ──
    const token = await getUserFcmToken(userId);
    if (token) {
      await sendToDevice(token, title, notifBody, {
        type:        notifType,
        order_id:    orderId,
        symbol,
        action,
        ...(strategyId && { strategy_id: strategyId }),
        ...(brokerId && { broker_id: brokerId }),
        ...(brokerId && { broker_name: brokerName(brokerId) ?? brokerId }),
      });
    }

    // ── 4. Auto-sync positions on entry order fill ───────────────────────
    // When an entry order fills, call the price server /sync-positions so the
    // positions collection is updated immediately — users don't have to tap
    // "Sync", and the max_open_positions risk check sees the correct count on
    // the next minute tick.
    if (isFilled && !isExit) {
      try {
        const serviceSecret = process.env.PRICE_SERVER_SECRET ?? "";
        await axios.post(
          `${PRICE_SERVER_URL}/sync-positions/${userId}`,
          {},
          {
            headers: {
              "Content-Type": "application/json",
              ...(serviceSecret && { "x-service-secret": serviceSecret }),
            },
            timeout: 20_000,
          }
        );
        console.log(`[onOrderStatusChanged] ✅ Auto-synced positions for user ${userId} after entry fill.`);
      } catch (syncErr) {
        console.warn(
          `[onOrderStatusChanged] Position auto-sync failed for ${userId}:`,
          syncErr instanceof Error ? syncErr.message : syncErr
        );
      }
    }
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// onStrategyEntryCheck  (was: onDropTriggerCheck)
//
// THE CORE ALGO ENGINE — runs every minute during market hours.
//
// Scans all user strategies with status == 'watching'.
// For each strategy:
//   1. Fetch current LTP for the strategy's symbol.
//   2. Evaluate entry condition:
//        'above'     → ltp >= entry_condition_price
//        'below'     → ltp <= entry_condition_price
//        'at_market' → always true (place immediately at market price)
//   3. On condition met:
//        a. Risk checks (algo enabled, max positions, max order value)
//        b. Broker credentials check
//        c. Call price-server POST /place-order
//        d. Write order to orders/{id}
//        e. Update strategy status: 'watching' → 'in_position'
//        f. Write entered_at, entry_ltp, entry_order_id onto the strategy
//        g. Send FCM push notification to user
//
// ALSO handles old drop_trigger format (drop_enabled: true, is_published: false)
// for backward-compatibility with any strategies created before this update.
// ─────────────────────────────────────────────────────────────────────────────

export const onStrategyEntryCheck = onSchedule(
  {
    schedule:       "every 1 minutes",
    region:         "us-central1",
    timeoutSeconds: 540,
  },
  async (_context) => {
    // ── Market hours gate (UTC) ───────────────────────────────────────────
    const now       = new Date();
    const dayOfWeek = now.getUTCDay();
    if (dayOfWeek === 0 || dayOfWeek === 6) {
      console.log("[EntryCheck] Weekend — skipping.");
      return;
    }
    const utcMins = now.getUTCHours() * 60 + now.getUTCMinutes();
    const MARKET_OPEN  = 3 * 60 + 40;  // 09:10 IST → 03:40 UTC
    const MARKET_CLOSE = 10 * 60 + 5;  // 15:35 IST → 10:05 UTC
    if (utcMins < MARKET_OPEN || utcMins > MARKET_CLOSE) {
      console.log(`[EntryCheck] Outside market hours — skipping.`);
      return;
    }

    const db   = getFirestore();
    const risk = await getRiskConfig();
    if (!risk.algo_enabled) {
      console.log("[EntryCheck] algo_enabled=false — skipping.");
      return;
    }

    // ── 1. Collect all watching strategies ───────────────────────────────
    // collectionGroup query across all users/{uid}/strategies
    // Requires Firestore composite index: (status ASC, stock.symbol ASC)
    interface WatchingStrategy {
      docRef:    FirebaseFirestore.DocumentReference;
      userId:    string;
      strategy:  UserStrategy;
      conditionType: "above" | "below" | "at_market";
      conditionPrice: number;
    }

    const watching: WatchingStrategy[] = [];

    try {
      // New architecture: status == 'watching'
      const newSnap = await db
        .collectionGroup("strategies")
        .where("status", "==", "watching")
        .get();

      for (const doc of newSnap.docs) {
        const d    = doc.data() as UserStrategy;
        const uid  = _extractUidFromPath(doc.ref.path);
        if (!uid) continue;
        const symbol = d.stock?.symbol ?? "";
        if (!symbol) continue;
        const condType  = d.entry_condition_type  ?? "above";
        const condPrice = d.entry_condition_price ?? d.trade?.entry_price ?? 0;
        watching.push({
          docRef:         doc.ref,
          userId:         uid,
          strategy:       d,
          conditionType:  condType,
          conditionPrice: condPrice,
        });
      }

      console.log(`[EntryCheck] Found ${watching.length} watching strategy/ies.`);
    } catch (err) {
      console.error("[EntryCheck] Failed to query strategies:", err instanceof Error ? err.message : err);
      return;
    }

    // Backward-compat: also handle old drop_enabled strategies
    try {
      const oldSnap = await db
        .collectionGroup("strategies")
        .where("drop_enabled", "==", true)
        .where("is_published", "==", false)
        .get();

      for (const doc of oldSnap.docs) {
        const d   = doc.data() as UserStrategy & {
          drop_enabled?: boolean;
          drop_trigger_type?: "above" | "below" | "in_range";
          drop_trigger_price?: number;
        };
        const uid = _extractUidFromPath(doc.ref.path);
        if (!uid) continue;
        const symbol = d.stock?.symbol ?? "";
        if (!symbol) continue;
        // Map old drop_trigger fields to new entry_condition fields
        const condType: "above" | "below" | "at_market" =
          d.drop_trigger_type === "below" ? "below" : "above";
        const condPrice = (d as any).drop_trigger_price ?? d.trade?.entry_price ?? 0;
        watching.push({
          docRef: doc.ref, userId: uid, strategy: d,
          conditionType: condType, conditionPrice: condPrice,
        });
      }
    } catch (err) {
      console.error("[EntryCheck] Failed to query legacy drop strategies:", err instanceof Error ? err.message : err);
    }

    if (watching.length === 0) {
      console.log("[EntryCheck] No strategies to check — done.");
      return;
    }

    // ── 2. Deduplicate symbols → fetch each LTP once ──────────────────────
    const symbolSet = new Set(watching.map((w) => w.strategy.stock?.symbol ?? ""));
    symbolSet.delete("");
    const ltpMap = new Map<string, number>();
    await Promise.all(
      Array.from(symbolSet).map(async (sym) => {
        const ltp = await fetchLtp(sym);
        if (ltp !== null) ltpMap.set(sym, ltp);
        else console.warn(`[EntryCheck] ${sym}: price unavailable.`);
      })
    );

    // ── 3. Evaluate & place orders ────────────────────────────────────────
    let enteredCount = 0;
    let skippedCount = 0;

    // Per-invocation cache: userId → plan deployment limit / current count,
    // so the subscription check costs one query per user per minute, not per
    // strategy.
    const deployLimitCache = new Map<string, { limit: number; ok: boolean }>();

    for (const w of watching) {
      const symbol = w.strategy.stock?.symbol ?? "";
      const ltp    = ltpMap.get(symbol);
      if (ltp == null) { skippedCount++; continue; }

      // ── Subscription deployment-limit enforcement (server-side) ──────────
      // A strategy may only enter if the user's active plan allows more
      // deployed strategies. Over-limit strategies keep watching silently.
      let cached = deployLimitCache.get(w.userId);
      if (!cached) {
        const limits = await getUserPlanLimits(w.userId);
        const cap = w.strategy.paper_trade === true
          ? limits.paperDeployments
          : limits.liveDeployments;
        const deployed = await countUserDeployments(db, w.userId);
        // Allow entry only if current deployments are still under the cap.
        cached = { limit: cap, ok: deployed <= cap };
        deployLimitCache.set(w.userId, cached);
        if (!cached.ok) {
          console.warn(
            `[EntryCheck] ${w.userId}: deployment limit ${deployed}/${cap} ` +
            `(plan) — no new entries until a strategy is cancelled.`
          );
        }
      }
      if (!cached.ok) {
        skippedCount++;
        continue;
      }

      // ── Valid-till expiry check ───────────────────────────────────────────
      // ── Expiry check ─────────────────────────────────────────────────────────
      // Auto-expire watching strategies whose valid_till date has passed.
      const validTill = w.strategy.valid_till;
      if (validTill && validTill.toMillis() < Date.now()) {
        console.log(
          `[EntryCheck] ⏰ ${w.docRef.path}: valid_till expired (${validTill.toDate().toISOString()}) — expiring strategy.`
        );
        await w.docRef.update({
          status:            "closed",
          "meta.updated_at": FieldValue.serverTimestamp(),
          expired_at:        FieldValue.serverTimestamp(),
          expiry_reason:     "valid_till_exceeded",
        });
        // Notify the user
        const expToken = await getUserFcmToken(w.userId);
        if (expToken) {
          const expSym = w.strategy.stock?.name ?? w.strategy.stock?.symbol ?? "Strategy";
          await sendToDevice(expToken,
            `⏰ Strategy Expired: ${expSym}`,
            "Entry condition was not triggered before the expiry date you set.",
            { type: "strategy_expired", strategy_id: w.docRef.id }
          );
        }
        skippedCount++;
        continue;
      }

      // ── Re-entry wait check ───────────────────────────────────────────────
      // If this strategy was re-armed after a previous exit, it may have a
      // re_entry_not_before timestamp. Skip until that time has passed.
      const reEntryNotBefore = (w.strategy as any).re_entry_not_before as FirebaseFirestore.Timestamp | undefined;
      if (reEntryNotBefore && reEntryNotBefore.toMillis() > Date.now()) {
        console.log(
          `[EntryCheck] ${w.docRef.id}: re-entry wait active until ` +
          `${reEntryNotBefore.toDate().toISOString()} — skipping.`
        );
        skippedCount++;
        continue;
      }

      // ── Custom trading schedule check ─────────────────────────────────────
      // Honour the user's start_time, end_time, and trading_days settings.
      // If the current time is outside the configured window, skip this tick.
      if (!_isWithinTradingSchedule(w.strategy, utcMins, now.getUTCDay())) {
        console.log(
          `[EntryCheck] ${w.docRef.id}: outside trading schedule ` +
          `(start=${w.strategy.start_time ?? "default"} end=${w.strategy.end_time ?? "default"} ` +
          `days=${JSON.stringify(w.strategy.trading_days ?? [])}) — skipping.`
        );
        skippedCount++;
        continue;
      }

      // ── Entry condition check ─────────────────────────────────────────────
      // Step 1: Price-level trigger (above / below / at_market)
      const tol = ltp * 0.0005; // 0.05% tolerance
      let conditionMet = false;
      switch (w.conditionType) {
        case "above":     conditionMet = ltp >= w.conditionPrice - tol; break;
        case "below":     conditionMet = ltp <= w.conditionPrice + tol; break;
        case "at_market": conditionMet = true;                          break;
      }
      if (!conditionMet) { skippedCount++; continue; }

      // Step 2: Indicator-based entry conditions (Section 2 of the wizard).
      // Update the rolling state for this strategy, then evaluate all conditions.
      const indState = _getIndState(w.docRef.id);
      const prevLtp  = indState.prevClose;
      _pushPrice(indState, ltp);

      const entryConds = w.strategy.entry_conditions ?? [];
      if (entryConds.length > 0) {
        const indicatorsMet = _evalConditionsLive(entryConds, indState, ltp, prevLtp);
        if (!indicatorsMet) {
          console.log(
            `[EntryCheck] ${w.docRef.id}: price trigger met but indicator conditions not satisfied at ₹${ltp} — waiting.`
          );
          skippedCount++;
          continue;
        }
        console.log(`[EntryCheck] ${w.docRef.id}: price trigger AND indicator conditions met at ₹${ltp} ✅`);
      } else {
        console.log(
          `[EntryCheck] ✅ ${symbol} @ ₹${ltp} meets ${w.conditionType} ₹${w.conditionPrice} ` +
          `for user ${w.userId} (${w.docRef.path})`
        );
      }

      // ── Subscription limit enforcement ───────────────────────────────────
      // Double-check server-side that placing this order won't exceed the
      // user's plan limits. This catches any client-side bypass.
      try {
        const planLimits = await getUserPlanLimits(w.userId);
        const stratSource = (w.strategy as any).source as string | undefined ?? "user";
        if (stratSource === "admin") {
          const adminCount = await countUserAdminStrategies(db, w.userId);
          if (adminCount > planLimits.adminStrategies) {
            console.warn(`[EntryCheck] ${w.userId}: admin strategy limit exceeded (${adminCount}/${planLimits.adminStrategies}) — skip.`);
            skippedCount++;
            continue;
          }
        }
        const deployCount = await countUserDeployments(db, w.userId);
        const isPaper = (w.strategy.paper_trade === true);
        const deployLimit = isPaper ? planLimits.paperDeployments : planLimits.liveDeployments;
        if (deployCount > deployLimit) {
          console.warn(`[EntryCheck] ${w.userId}: deployment limit exceeded (${deployCount}/${deployLimit}) — skip.`);
          skippedCount++;
          continue;
        }
      } catch (limitErr) {
        console.warn(`[EntryCheck] ${w.userId}: could not verify subscription limits, proceeding:`, limitErr instanceof Error ? limitErr.message : limitErr);
      }

      // ── Risk checks ──────────────────────────────────────────────────────
      try {
        // Check max open positions for this user
        const openCount = (await db.collection("positions")
          .where("user_id", "==", w.userId)
          .where("status", "==", "open")
          .count().get()).data().count ?? 0;
        if (openCount >= risk.max_open_positions) {
          console.warn(`[EntryCheck] ${w.userId}: max positions (${openCount}/${risk.max_open_positions}) — skip.`);
          skippedCount++;
          continue;
        }

        // ── Compute quantity from position sizing mode ──────────────────────
        // Resolves 'Fixed Lots', '% of Capital', or legacy quantity × lot_size.
        // Must be called AFTER we have the current LTP so % of Capital can
        // compute how many lots fit within the allocated capital.
        const finalQtyCheck = await _computeQuantity(w.strategy, ltp, risk);

        // Check max order value
        const orderVal = ltp * finalQtyCheck;
        if (orderVal > risk.max_order_value) {
          console.warn(`[EntryCheck] ${w.userId}: order value ₹${orderVal.toFixed(0)} > max ₹${risk.max_order_value} — skip.`);
          skippedCount++;
          continue;
        }

        // Check daily loss limit — halt new entries if today's loss already exceeded
        const dailyLoss = await getDailyLossRs(w.userId);
        if (dailyLoss >= risk.daily_loss_limit && risk.daily_loss_limit > 0) {
          console.warn(
            `[EntryCheck] ${w.userId}: daily loss ₹${dailyLoss.toFixed(0)} >= limit ₹${risk.daily_loss_limit.toFixed(0)} — halting new entries.`
          );
          skippedCount++;
          continue;
        }

        // ── MIS entry cutoff — no new intraday positions after user's configured time ──
        // Default: 15:00 IST (09:30 UTC). The user can set an earlier squareoff via
        // time_exit, so we derive the entry cutoff from that (squareoff - 15 min).
        // Opening MIS past this point risks broker auto-squareoff before the user's
        // target/SL is reached.
        const MIS_ENTRY_CUTOFF_UTC = (() => {
          const timeExit = (w.strategy.time_exit ?? "").toLowerCase();
          if (timeExit.includes("2:30") || timeExit.includes("14:30")) return 8 * 60 + 45;  // 14:15 IST → 08:45 UTC
          if (timeExit.includes("3:00") || timeExit.includes("15:00")) return 9 * 60 + 15;  // 14:45 IST → 09:15 UTC
          return 9 * 60 + 30; // default: 15:00 IST → 09:30 UTC
        })();
        const isMISEntry = (w.strategy.product_type ?? "CNC").toUpperCase() === "MIS";
        if (isMISEntry && utcMins >= MIS_ENTRY_CUTOFF_UTC) {
          console.log(
            `[EntryCheck] ${w.userId}/${w.docRef.id}: MIS strategy — past entry cutoff ` +
            `(time_exit="${w.strategy.time_exit ?? "default"}"). ` +
            `Strategy will not enter today; resetting to watching for tomorrow.`
          );
          skippedCount++;
          continue;
        }

        // Check broker credentials
        // In paper trading mode, skip broker credential check entirely —
        // the price server will simulate the order without needing a session.
        // Paper mode is active when EITHER the global flag OR the per-strategy flag is set.
        const isStrategyPaper = risk.paper_trading || (w.strategy.paper_trade === true);
        if (!isStrategyPaper) {
          const creds = await getBrokerCredentials(w.userId);
          if (!creds) {
            console.warn(`[EntryCheck] ${w.userId}: no broker credentials — skip.`);
            skippedCount++;
            continue;
          }
          if (!creds.is_connected) {
            console.warn(`[EntryCheck] ${w.userId}: broker not connected — skip.`);
            skippedCount++;
            continue;
          }
        } else {
          console.log(`[EntryCheck] 📄 Paper trading ON — skipping broker credential check for ${w.userId}`);
        }

        // ── Place the entry order ────────────────────────────────────────

        // ── Place the entry order ────────────────────────────────────────
        const strategyDocId  = w.docRef.id;
        const action         = (w.strategy.trade?.action ?? "BUY").toUpperCase();
        const rawOrderType   = (w.strategy.trade?.order_type ?? "LIMIT").toUpperCase();
        const exchange       = w.strategy.stock?.exchange ?? "NSE";
        const isBracket      = w.strategy.bracket_order === true;
        const autoExecute    = w.strategy.auto_execute !== false; // default true

        // If auto_execute is disabled, just arm the strategy as watched but
        // skip actual order placement — it's a manual-tracking strategy.
        if (!autoExecute) {
          console.log(
            `[EntryCheck] ${w.userId}/${strategyDocId}: auto_execute=false — condition met, marking for manual entry.`
          );
          await w.docRef.update({
            status:           "in_position",
            entry_ltp:        ltp,
            entered_at:       FieldValue.serverTimestamp(),
            drop_enabled:     false,
            is_published:     true,
            "meta.updated_at": FieldValue.serverTimestamp(),
            "trade.current_price": ltp,
            manual_entry_required: true,
          });
          const manualBrokerId = await brokerIdForUser(w.userId);
          const manualTitle = `📋 Entry Condition Met: ${symbol}`;
          const manualBody   = withBrokerSuffix(
            `${w.strategy.stock?.name ?? symbol} has crossed your entry level at ₹${ltp.toFixed(2)} — manual order required`,
            manualBrokerId
          );
          const token = await getUserFcmToken(w.userId);
          if (token) {
            await sendToDevice(token, manualTitle, manualBody, {
              type: "manual_entry_required", strategy_id: strategyDocId, symbol,
              ...(manualBrokerId && { broker_id: manualBrokerId }),
              ...(manualBrokerId && { broker_name: brokerName(manualBrokerId) ?? manualBrokerId }),
            });
          }
          // Persist too — this is the highest-urgency personal alert and the
          // notification history screen must surface it with a deep link.
          await _persistNotification({
            userId:     w.userId,
            title:      manualTitle,
            body:       manualBody,
            type:       "manual_entry_required",
            strategyId: strategyDocId,
            symbol,
            ...(manualBrokerId && { brokerId: manualBrokerId }),
          });
          enteredCount++;
          continue;
        }

        // Determine effective entry price and order type
        // MARKET orders always execute at LTP; LIMIT uses the condition price.
        const isMarketOrder = rawOrderType === "MARKET";
        const isSLOrder     = rawOrderType === "SL" || rawOrderType === "SL-M";
        const entryPrice    = (isMarketOrder || w.conditionType === "at_market")
            ? ltp
            : w.conditionPrice;

        // For SL / SL-M orders the trigger_price is used as the stop-trigger.
        const triggerPrice = isSLOrder
            ? (w.strategy.trade?.trigger_price ?? entryPrice)
            : undefined;
        // Broker attribution for the entry + bracket order docs/notifications.
        const entryBrokerId = await brokerIdForUser(w.userId, isStrategyPaper);

        // Product type and validity — forwarded to the broker via price-server
        const productType = (w.strategy.product_type ?? "CNC").toUpperCase();
        const validity    = (w.strategy.validity     ?? "DAY").toUpperCase();

        // qty is already computed above as finalQtyCheck — reuse it
        const finalQty = finalQtyCheck;

        let result: PlaceOrderResult;
        try {
          result = await callPlaceOrder({
            userId:       w.userId,
            strategyId:   strategyDocId,
            symbol,
            exchange,
            action,
            orderType:    rawOrderType,
            quantity:     finalQty,
            price:        entryPrice,
            productType,
            validity,
            paperTrade:   isStrategyPaper,
            ...(triggerPrice !== undefined && { triggerPrice }),
          });
        } catch (orderErr) {
          const reason = orderErr instanceof Error ? orderErr.message : String(orderErr);
          console.error(`[EntryCheck] Price-server error for ${w.userId}/${strategyDocId}: ${reason}`);
          await writeOrderDoc(`${strategyDocId}_${w.userId}_${Date.now()}`, {
            strategyId: strategyDocId, userId: w.userId, symbol, exchange,
            action, orderType: rawOrderType, quantity: finalQty, price: entryPrice,
            angelOrderId: null, status: "rejected",
            rejectionReason: `Entry order failed: ${reason}`,
            orderRole: "entry",
            productType,
            validity,
            brokerId: entryBrokerId ?? undefined,
          });
          skippedCount++;
          continue;
        }

        // Write the entry order doc — status starts as 'pending'.
        // The price-server runs a deferred syncOrderBook ~4s after placement
        // which will update this doc with the real Angel One status
        // (complete / open / rejected). onOrderStatusChanged will then fire
        // and either confirm the entry (setting strategy to in_position) or
        // reject it (pausing the strategy). Never default to 'complete' here —
        // that caused fake "Order Filled" notifications for rejected orders.
        await writeOrderDoc(result.firestoreOrderId, {
          strategyId: strategyDocId, userId: w.userId, symbol, exchange,
          action, orderType: rawOrderType, quantity: finalQty, price: entryPrice,
          angelOrderId: result.angelOrderId, status: "pending",
          orderRole: "entry",
          productType,
          validity,
          paperTrade: isStrategyPaper,
          brokerId: entryBrokerId ?? undefined,
          ...(triggerPrice !== undefined && { triggerPrice }),
        });

        // For bracket orders: also place the linked SL and target orders
        if (isBracket) {
          const slPrice     = w.strategy.bracket_sl     ?? w.strategy.analysis?.stoploss     ?? 0;
          const targetPrice = w.strategy.bracket_target ?? w.strategy.analysis?.target ?? 0;
          const exitAction  = action === "BUY" ? "SELL" : "BUY";

          if (slPrice > 0) {
            try {
              const slResult = await callPlaceOrder({
                userId: w.userId, strategyId: strategyDocId, symbol, exchange,
                action: exitAction, orderType: "SL-M",
                quantity: finalQty, price: slPrice, triggerPrice: slPrice,
                productType, validity,
              });
              await writeOrderDoc(slResult.firestoreOrderId, {
                strategyId: strategyDocId, userId: w.userId, symbol, exchange,
                action: exitAction, orderType: "SL-M", quantity: finalQty,
                price: slPrice, angelOrderId: slResult.angelOrderId,
                status: slResult.status ?? "complete", orderRole: "bracket_sl",
                productType, validity,
                brokerId: entryBrokerId ?? undefined,
              });
              console.log(`[EntryCheck] Bracket SL order placed for ${strategyDocId}: ${slResult.firestoreOrderId}`);
            } catch (err) {
              console.error(`[EntryCheck] Bracket SL order failed for ${strategyDocId}:`, err instanceof Error ? err.message : err);
            }
          }

          if (targetPrice > 0) {
            try {
              const tgtResult = await callPlaceOrder({
                userId: w.userId, strategyId: strategyDocId, symbol, exchange,
                action: exitAction, orderType: "LIMIT",
                quantity: finalQty, price: targetPrice,
                productType, validity,
              });
              await writeOrderDoc(tgtResult.firestoreOrderId, {
                strategyId: strategyDocId, userId: w.userId, symbol, exchange,
                action: exitAction, orderType: "LIMIT", quantity: finalQty,
                price: targetPrice, angelOrderId: tgtResult.angelOrderId,
                status: tgtResult.status ?? "complete", orderRole: "bracket_target",
                productType, validity,
                brokerId: entryBrokerId ?? undefined,
              });
              console.log(`[EntryCheck] Bracket target order placed for ${strategyDocId}: ${tgtResult.firestoreOrderId}`);
            } catch (err) {
              console.error(`[EntryCheck] Bracket target order failed for ${strategyDocId}:`, err instanceof Error ? err.message : err);
            }
          }
        }

        // For trailing SL: seed the initial trailing_sl_current value
        const trailEnabled = w.strategy.trailing_sl_enabled === true;
        const trailValue   = w.strategy.trailing_sl_value ?? 0;
        const trailMode    = w.strategy.trailing_sl_mode ?? "points";
        let trailSlCurrent: number | null = null;
        if (trailEnabled && trailValue > 0) {
          const sl = w.strategy.analysis?.stoploss ?? 0;
          trailSlCurrent = sl > 0 ? sl : (
            trailMode === "pct"
              ? entryPrice * (1 - trailValue / 100)
              : entryPrice - trailValue
          );
        }

        // ── Strategy status: stay in 'watching' until order is confirmed ──
        // We no longer flip to 'in_position' here. The deferred syncOrderBook
        // in the price server (~4s) will update the order doc with Angel One's
        // real status. onOrderStatusChanged then fires:
        //   • order complete  → sets strategy to 'in_position' (see that trigger)
        //   • order rejected  → sets strategy to 'order_rejected'
        // This prevents the app showing "In Position" for orders that Angel One
        // has rejected (e.g. insufficient funds).
        //
        // We DO write the metadata fields needed by onOrderStatusChanged so it
        // can flip the strategy correctly when the order confirms.
        await w.docRef.update({
          entry_order_id:        result.firestoreOrderId,
          entry_ltp:             ltp,
          entry_qty:             finalQty,
          drop_enabled:          false,
          is_published:          true,
          "meta.updated_at":     FieldValue.serverTimestamp(),
          "trade.current_price": ltp,
          ...(trailSlCurrent !== null && { trailing_sl_current: trailSlCurrent }),
        });

        // Clean up in-memory indicator state — no longer needed after entry
        _indStateMap.delete(w.docRef.id);

        enteredCount++;
        console.log(
          `[EntryCheck] Order placed for ${w.userId}/${strategyDocId}: ` +
          `${action} ${finalQty}×${symbol} @ ₹${entryPrice} → orderId=${result.firestoreOrderId}`
        );

        // Persist "Order Placed" notification — the order has been submitted to
        // the broker but not yet confirmed. onOrderStatusChanged will fire the
        // "Order Filled" or "Order Rejected" notification once confirmed.
        const isPaper     = isStrategyPaper;
        const entryTitle  = isPaper
          ? `📄 Paper Trade: ${action} ${symbol}`
          : `🚀 Order Placed: ${action} ${symbol}`;
        const entryBody   = isPaper
          ? `Paper trade entry at ₹${ltp.toFixed(2)} · ${finalQty} × ${(w.strategy.stock?.name ?? symbol)} · no real money moved`
          : `Order submitted at ₹${ltp.toFixed(2)} · ${finalQty} × ${(w.strategy.stock?.name ?? symbol)} · awaiting broker confirmation`;

        const token = await getUserFcmToken(w.userId);
        if (token) {
          const stockName = w.strategy.stock?.name ?? symbol;
          await sendToDevice(token,
            entryTitle,
            isPaper
              ? `Paper trade entry at ₹${ltp.toFixed(2)} · ${finalQty} × ${stockName} · no real money moved`
              : withBrokerSuffix(`Entry at ₹${ltp.toFixed(2)} · ${finalQty} × ${stockName} · Target & SL are being monitored`, entryBrokerId),
            {
              type: isPaper ? "paper_order_placed" : "order_placed",
              strategy_id: strategyDocId, symbol,
              ...(entryBrokerId && { broker_id: entryBrokerId }),
              ...(entryBrokerId && { broker_name: brokerName(entryBrokerId) ?? entryBrokerId }),
            }
          );
        }
        // Persist to notifications collection regardless of FCM token presence
        await _persistNotification({
          userId:     w.userId,
          title:      entryTitle,
          body:       entryBody,
          type:       isPaper ? "paper_order_placed" : "order_placed",
          strategyId: strategyDocId,
          symbol,
          ...(entryBrokerId && { brokerId: entryBrokerId }),
        });
      } catch (err) {
        console.error(
          `[EntryCheck] Unexpected error for ${w.userId}/${w.docRef.id}:`,
          err instanceof Error ? err.message : err
        );
        skippedCount++;
      }
    }

    console.log(
      `[EntryCheck] Done — ${enteredCount} entered, ${skippedCount} skipped out of ${watching.length} strategies.`
    );
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// onPositionMonitor
//
// NEW — runs every minute during market hours.
//
// Scans all user strategies with status == 'in_position'.
// For each:
//   1. Fetch current LTP.
//   2. Check if LTP >= target (for BUY) or <= target (for SELL).
//      → Place exit (SELL/BUY) order, update strategy status: 'target_hit'
//   3. Check if LTP <= stoploss (for BUY) or >= stoploss (for SELL).
//      → Place exit order, update strategy status: 'sl_hit'
//   4. Calculate realised P&L and write to the strategy doc.
//   5. Send FCM push notification to user.
// ─────────────────────────────────────────────────────────────────────────────

export const onPositionMonitor = onSchedule(
  {
    schedule:       "every 1 minutes",
    region:         "us-central1",
    timeoutSeconds: 540,
  },
  async (_context) => {
    // ── Market hours gate ─────────────────────────────────────────────────
    const now       = new Date();
    const dayOfWeek = now.getUTCDay();
    if (dayOfWeek === 0 || dayOfWeek === 6) return;
    const utcMins = now.getUTCHours() * 60 + now.getUTCMinutes();
    if (utcMins < 3 * 60 + 40 || utcMins > 10 * 60 + 5) return;

    const db   = getFirestore();
    const risk = await getRiskConfig();
    if (!risk.algo_enabled) return;

    // ── 1. Collect all in_position strategies ─────────────────────────────
    interface ActivePosition {
      docRef:  FirebaseFirestore.DocumentReference;
      userId:  string;
      data:    UserStrategy;
    }

    const positions: ActivePosition[] = [];

    try {
      const snap = await db
        .collectionGroup("strategies")
        .where("status", "==", "in_position")
        .get();

      for (const doc of snap.docs) {
        const d   = doc.data() as UserStrategy;
        const uid = _extractUidFromPath(doc.ref.path);
        if (!uid) continue;
        positions.push({ docRef: doc.ref, userId: uid, data: d });
      }

      console.log(`[PositionMonitor] Monitoring ${positions.length} active position(s).`);
    } catch (err) {
      console.error("[PositionMonitor] Query failed:", err instanceof Error ? err.message : err);
      return;
    }

    if (positions.length === 0) return;

    // ── 2. Deduplicate symbols → fetch each LTP once ──────────────────────
    const symbolSet = new Set(positions.map((p) => p.data.stock?.symbol ?? ""));
    symbolSet.delete("");
    const ltpMap = new Map<string, number>();
    await Promise.all(
      Array.from(symbolSet).map(async (sym) => {
        const ltp = await fetchLtp(sym);
        if (ltp !== null) ltpMap.set(sym, ltp);
      })
    );

    // ── 3. Check each position ────────────────────────────────────────────
    let closedCount  = 0;
    let monitorCount = 0;

    for (const pos of positions) {
      const symbol = pos.data.stock?.symbol ?? "";
      const ltp    = ltpMap.get(symbol);
      if (ltp == null) { monitorCount++; continue; }

      const isBuy    = (pos.data.trade?.action ?? "BUY").toUpperCase() === "BUY";
      // Use entry_qty (stamped by onStrategyEntryCheck) so the exit quantity
      // exactly matches what was entered — critical for % of Capital strategies
      // where the lot count was computed from LTP at entry time, not from a
      // fixed field. Fall back to legacy quantity field for older strategies.
      const qty      = pos.data.entry_qty ?? pos.data.quantity ?? 1;
      const entryLtp = pos.data.entry_ltp ?? pos.data.trade?.entry_price ?? ltp;

      // ── Resolve target / stoploss in ₹ ───────────────────────────────────
      // Primary:  analysis.target / analysis.stoploss (pre-computed ₹ at save time).
      // Fallback: sl_pct / target_pct + entryLtp (covers strategies saved when
      //           no live price was available, so the ₹ values were never written).
      //           sl_mode / tgt_mode == '₹' means the user typed a raw ₹ amount.
      const _resolveRs = (
        absVal: number | undefined,
        pctField: number | undefined,
        modeField: string | undefined,
        isSl: boolean
      ): number => {
        if (absVal && absVal > 0) return absVal;
        if (!pctField || pctField <= 0) return 0;
        if (modeField === "₹") return pctField; // raw ₹ amount
        // percentage of entry price
        return isSl
          ? entryLtp * (1 - pctField / 100)
          : entryLtp * (1 + pctField / 100);
      };

      const target   = _resolveRs(
        pos.data.analysis?.target,
        pos.data.target_pct,
        pos.data.tgt_mode,
        false
      );
      const stoploss = _resolveRs(
        pos.data.analysis?.stoploss,
        pos.data.sl_pct,
        pos.data.sl_mode,
        true
      );

      // ── Trailing SL: ratchet up the SL as price moves in favour ─────────
      let effectiveSL = stoploss;
      const trailEnabled = pos.data.trailing_sl_enabled === true;
      const trailValue   = pos.data.trailing_sl_value ?? 0;
      const trailMode    = pos.data.trailing_sl_mode ?? "points";
      const currentTrailSL = pos.data.trailing_sl_current ?? stoploss;

      if (trailEnabled && trailValue > 0) {
        // Compute where the trailing SL should be based on current LTP
        let newTrailSL: number;
        if (trailMode === "pct") {
          newTrailSL = isBuy
            ? ltp * (1 - trailValue / 100)
            : ltp * (1 + trailValue / 100);
        } else {
          newTrailSL = isBuy
            ? ltp - trailValue
            : ltp + trailValue;
        }

        // Only ratchet in the favourable direction (never loosen the SL)
        if (isBuy && newTrailSL > currentTrailSL) {
          await pos.docRef.update({ trailing_sl_current: newTrailSL });
          effectiveSL = newTrailSL;
        } else if (!isBuy && newTrailSL < currentTrailSL) {
          await pos.docRef.update({ trailing_sl_current: newTrailSL });
          effectiveSL = newTrailSL;
        } else {
          effectiveSL = currentTrailSL;
        }
      }

      // ── Locked Profit Floor ───────────────────────────────────────────────
      // Once floating profit reaches locked_profit_trigger_rs, we dynamically
      // raise the effective SL so the position cannot close below
      // locked_profit_floor_rs profit.
      // Field aliases: Flutter wizard writes 'locked_profit_at' (trigger) and
      // 'locked_profit_min' (floor); canonical names end in _rs.
      const lockedTrigger = pos.data.locked_profit_trigger_rs ?? pos.data.locked_profit_at ?? 0;
      const lockedFloor   = pos.data.locked_profit_floor_rs   ?? pos.data.locked_profit_min ?? 0;
      const lockedAlready = pos.data.locked_profit_active     === true;

      if (lockedTrigger > 0 && lockedFloor >= 0) {
        const floatingPnl = isBuy
          ? (ltp - entryLtp) * qty
          : (entryLtp - ltp) * qty;

        if (floatingPnl >= lockedTrigger || lockedAlready) {
          // Compute the SL price that corresponds to locking in lockedFloor ₹
          // For BUY:  SL_price = entryLtp + lockedFloor / qty
          // For SELL: SL_price = entryLtp - lockedFloor / qty
          const lockSlPrice = qty > 0
            ? (isBuy
                ? entryLtp + lockedFloor / qty
                : entryLtp - lockedFloor / qty)
            : effectiveSL;

          // Raise the effective SL to lock the floor (never lower it)
          if (isBuy  && lockSlPrice > effectiveSL) effectiveSL = lockSlPrice;
          if (!isBuy && lockSlPrice < effectiveSL) effectiveSL = lockSlPrice;

          if (!lockedAlready) {
            // First time locking — write the flag to Firestore
            await pos.docRef.update({ locked_profit_active: true });
            console.log(
              `[PositionMonitor] 🔒 Locked profit for ${pos.userId}/${pos.docRef.id}: ` +
              `floatingPnl=₹${floatingPnl.toFixed(0)} >= trigger=₹${lockedTrigger} → lockSL=₹${lockSlPrice.toFixed(2)}`
            );
          }
        }
      }

      // ── Move SL to Cost (breakeven stop) ─────────────────────────────────
      // If the user enabled move_sl_to_cost and the position is currently in
      // profit (floating P&L > 0), raise the effective SL to the entry price
      // so the trade can no longer end in a loss.
      // We require the profit to be at least 0.3% of entry value before moving
      // the SL — this avoids whipsawing the SL to cost on a tiny tick above entry.
      if (pos.data.move_sl_to_cost === true && entryLtp > 0) {
        const floatPnl = isBuy
          ? (ltp - entryLtp) * qty
          : (entryLtp - ltp) * qty;
        const minProfitForBreakeven = entryLtp * qty * 0.003; // 0.3% of position value
        if (floatPnl >= minProfitForBreakeven) {
          const breakevenSL = entryLtp;
          if (isBuy  && breakevenSL > effectiveSL) {
            effectiveSL = breakevenSL;
            console.log(
              `[PositionMonitor] 🔄 Move SL to cost for ${pos.userId}/${pos.docRef.id}: ` +
              `SL raised to entry ₹${breakevenSL.toFixed(2)} (floatPnl=₹${floatPnl.toFixed(0)})`
            );
          } else if (!isBuy && breakevenSL < effectiveSL) {
            effectiveSL = breakevenSL;
            console.log(
              `[PositionMonitor] 🔄 Move SL to cost for ${pos.userId}/${pos.docRef.id}: ` +
              `SL lowered to entry ₹${breakevenSL.toFixed(2)} (floatPnl=₹${floatPnl.toFixed(0)})`
            );
          }
        }
      }

      // ── MIS auto-squareoff check ──────────────────────────────────────
      // Angel One auto-squares MIS positions at ~15:20 IST (09:50 UTC).
      // We proactively exit before that time. The user can configure when via
      // the time_exit field. Supported values and their UTC equivalents:
      //   "Square off at 2:30 PM" → 09:00 UTC (14:30 IST)
      //   "Square off at 3:00 PM" → 09:30 UTC (15:00 IST)
      //   "Square off at 3:15 PM" or absent → 09:45 UTC (15:15 IST, default)
      //   "No time-based exit"    → 10:05 UTC (let normal market-close gate handle it)
      //
      // We always enforce a hard ceiling of 09:45 UTC (15:15 IST) so we never
      // expose ourselves to Angel One's 15:20 IST auto-squareoff.
      const MIS_SQUAREOFF_UTC = (() => {
        const timeExit = (pos.data.time_exit ?? "").toLowerCase();
        if (timeExit.includes("2:30") || timeExit.includes("14:30")) return 9 * 60 + 0;   // 09:00 UTC
        if (timeExit.includes("3:00") || timeExit.includes("15:00")) return 9 * 60 + 30;  // 09:30 UTC
        if (timeExit.includes("no time"))                             return 9 * 60 + 45;  // fall through to default
        return 9 * 60 + 45; // default: 15:15 IST → 09:45 UTC
      })();
      const isMIS = (pos.data.product_type ?? "CNC").toUpperCase() === "MIS";
      if (isMIS && utcMins >= MIS_SQUAREOFF_UTC) {
        console.log(
          `[PositionMonitor] MIS squareoff triggered for ${pos.userId}/${pos.docRef.id} ` +
          `(${symbol} @ ₹${ltp}) — past ${pos.data.time_exit ?? "15:15 IST"} cutoff.`
        );

        try {
          const isPosStrategyPaper = risk.paper_trading || (pos.data.paper_trade === true);
          let brokerReady = isPosStrategyPaper;
          if (!brokerReady) {
            const creds = await getBrokerCredentials(pos.userId);
            brokerReady = !!(creds?.is_connected);
          }

          const exitAction      = isBuy ? "SELL" : "BUY";
          const exchange        = pos.data.stock?.exchange ?? "NSE";
          const strategyId      = pos.docRef.id;
          const qty             = pos.data.entry_qty ?? pos.data.quantity ?? 1;
          const entryLtp        = pos.data.entry_ltp ?? pos.data.trade?.entry_price ?? ltp;

          if (brokerReady) {
            const misResult = await callPlaceOrder({
              userId:      pos.userId,
              strategyId,
              symbol,
              exchange,
              action:      exitAction,
              orderType:   "MARKET",
              quantity:    qty,
              price:       ltp,
              productType: "MIS",
              validity:    "DAY",
              paperTrade:  isPosStrategyPaper,
            });

            await writeOrderDoc(misResult.firestoreOrderId, {
              strategyId, userId: pos.userId, symbol, exchange,
              action: exitAction, orderType: "MARKET", quantity: qty, price: ltp,
              angelOrderId: misResult.angelOrderId, status: misResult.status ?? "complete",
              orderRole:   "exit",
              productType: "MIS",
              validity:    "DAY",
              paperTrade:  isPosStrategyPaper,
              brokerId:    (await brokerIdForUser(pos.userId, isPosStrategyPaper)) ?? undefined,
            });
          }

          // P&L calculation
          const pnlRs  = isBuy
            ? (ltp - entryLtp) * qty
            : (entryLtp - ltp) * qty;
          const pnlPct = entryLtp > 0 ? (pnlRs / (entryLtp * qty)) * 100 : 0;

          await pos.docRef.update({
            status:                "closed",
            exit_reason:           "mis_squareoff",
            exit_ltp:              ltp,
            exited_at:             FieldValue.serverTimestamp(),
            realised_pnl_rs:       pnlRs,
            realised_pnl_pct:      pnlPct,
            "trade.exit_price":    ltp,
            "trade.current_price": ltp,
            "meta.updated_at":     FieldValue.serverTimestamp(),
          });

          // FCM notification
          const stockName = pos.data.stock?.name ?? symbol;
          const isProfit  = pnlRs >= 0;
          const sqTitle   = `${isPosStrategyPaper ? "📄 Paper " : "🕐 "}Intraday Closed: ${symbol}`;
          const sqBody    = `MIS position squared off before market close · ${qty} × ${stockName} @ ₹${ltp.toFixed(2)} · P&L: ${isProfit ? "+" : ""}₹${pnlRs.toFixed(2)} (${pnlPct.toFixed(2)}%)`;

          const token = await getUserFcmToken(pos.userId);
          const sqBrokerId = await brokerIdForUser(pos.userId, isPosStrategyPaper);
          if (token) {
            await sendToDevice(token, sqTitle, withBrokerSuffix(sqBody, sqBrokerId), {
              type:        "mis_squareoff",
              strategy_id: strategyId,
              symbol,
              pnl:         pnlRs.toFixed(2),
              ...(sqBrokerId && { broker_id: sqBrokerId }),
              ...(sqBrokerId && { broker_name: brokerName(sqBrokerId) ?? sqBrokerId }),
            });
          }
          await _persistNotification({
            userId:     pos.userId,
            title:      sqTitle,
            body:       sqBody,
            type:       "mis_squareoff",
            strategyId,
            symbol,
            pnl:        pnlRs,
            ...(sqBrokerId && { brokerId: sqBrokerId }),
          });

          closedCount++;
        } catch (err) {
          console.error(
            `[PositionMonitor] MIS squareoff error for ${pos.userId}/${pos.docRef.id}:`,
            err instanceof Error ? err.message : err
          );
          // Mark closed anyway — broker will auto-squareoff, don't keep retrying
          await pos.docRef.update({
            status:            "closed",
            exit_reason:       "mis_squareoff",
            exit_ltp:          ltp,
            exited_at:         FieldValue.serverTimestamp(),
            "meta.updated_at": FieldValue.serverTimestamp(),
          });
          closedCount++;
        }
        continue;
      }

      // Determine exit condition
      let exitReason: "target_hit" | "sl_hit" | null = null;
      if (target > 0) {
        const targetHit = isBuy ? ltp >= target : ltp <= target;
        if (targetHit) exitReason = "target_hit";
      }
      if (!exitReason && effectiveSL > 0) {
        const slHit = isBuy ? ltp <= effectiveSL : ltp >= effectiveSL;
        if (slHit) exitReason = "sl_hit";
      }

      // ── Per-strategy Max Loss cap ─────────────────────────────────────────
      // Exit immediately if the per-strategy max_loss_rs threshold is breached.
      // This fires regardless of the static SL level — a safety hard-stop.
      // Field aliases: Flutter wizard writes 'max_loss'; canonical name is 'max_loss_rs'.
      if (!exitReason) {
        const maxLossRs = pos.data.max_loss_rs ?? pos.data.max_loss ?? 0;
        if (maxLossRs > 0) {
          const floatingPnl = isBuy
            ? (ltp - entryLtp) * qty
            : (entryLtp - ltp) * qty;
          if (floatingPnl <= -maxLossRs) {
            console.log(
              `[PositionMonitor] 🛑 Max loss hit for ${pos.userId}/${pos.docRef.id}: ` +
              `floatingPnl=₹${floatingPnl.toFixed(0)} <= -maxLoss=₹${maxLossRs} — force exit as sl_hit.`
            );
            exitReason = "sl_hit";
          }
        }
      }

      // ── Indicator-based exit conditions (Section 2, Exit tab) ────────────
      // Evaluate exit_conditions array — if any condition is met, exit as
      // target_hit (graceful exit when user's exit signal fires).
      if (!exitReason) {
        const exitConds = pos.data.exit_conditions ?? [];
        if (exitConds.length > 0) {
          const posIndState = _getIndState(`${pos.docRef.id}_exit`);
          const prevLtp     = posIndState.prevClose;
          _pushPrice(posIndState, ltp);
          const exitSignal = _evalConditionsLive(exitConds, posIndState, ltp, prevLtp);
          if (exitSignal) {
            console.log(
              `[PositionMonitor] 📊 Exit conditions met for ${pos.userId}/${pos.docRef.id} ` +
              `at ₹${ltp} — closing as target_hit.`
            );
            exitReason = "target_hit";
          }
        }
      }

      if (!exitReason) { monitorCount++; continue; }

      console.log(
        `[PositionMonitor] ${symbol} @ ₹${ltp}: ${exitReason} for user ${pos.userId} ` +
        `(target=${target}, sl=${stoploss})`
      );

      // ── Place exit order ──────────────────────────────────────────────
      // Note: we ALWAYS exit on SL hit regardless of daily loss limit.
      // We skip target exits when daily loss limit is breached so the
      // user is still protected, but not locked out of closing losing trades.
      if (exitReason === "target_hit" && risk.daily_loss_limit > 0) {
        const dailyLoss = await getDailyLossRs(pos.userId);
        if (dailyLoss >= risk.daily_loss_limit) {
          console.log(
            `[PositionMonitor] ${pos.userId}: daily loss ₹${dailyLoss.toFixed(0)} >= limit — ` +
            `target exit deferred (SL exits still active).`
          );
          monitorCount++;
          continue;
        }
      }

      try {
        // In paper trading mode, skip broker credentials — the price server
        // will simulate the exit order with no real Angel One call.
        // Check BOTH the global flag and the per-strategy flag.
        const isPosStrategyPaper = risk.paper_trading || (pos.data.paper_trade === true);
        let brokerReady = isPosStrategyPaper;
        if (!brokerReady) {
          const creds = await getBrokerCredentials(pos.userId);
          brokerReady = !!(creds?.is_connected);
        }

        if (!brokerReady) {
          // Broker not connected in live mode — update status anyway so we don't keep retrying
          console.warn(`[PositionMonitor] ${pos.userId}: no broker — marking ${exitReason} without exit order.`);
          await pos.docRef.update({
            status:              exitReason,
            exit_ltp:            ltp,
            exited_at:           FieldValue.serverTimestamp(),
            "meta.updated_at":   FieldValue.serverTimestamp(),
            "trade.current_price": ltp,
            "trade.exit_price":  ltp,
          });
          closedCount++;
          continue;
        }

        const exitAction       = isBuy ? "SELL" : "BUY";
        const exchange         = pos.data.stock?.exchange ?? "NSE";
        const strategyId       = pos.docRef.id;
        const orderType        = "MARKET"; // exit orders are always market
        // Mirror the product type from the original strategy so the broker
        // routes the exit correctly (MIS exits must stay MIS, NRML → NRML, etc.)
        const exitProductType  = (pos.data.product_type ?? "CNC").toUpperCase();
        const exitValidity     = "DAY";

        let result: PlaceOrderResult;
        try {
          result = await callPlaceOrder({
            userId:      pos.userId,
            strategyId,
            symbol,
            exchange,
            action:      exitAction,
            orderType,
            quantity:    qty,
            price:       ltp,
            productType: exitProductType,
            validity:    exitValidity,
            paperTrade:  isPosStrategyPaper,
          });
        } catch (orderErr) {
          const reason = orderErr instanceof Error ? orderErr.message : String(orderErr);
          console.error(`[PositionMonitor] Exit order failed for ${pos.userId}/${strategyId}: ${reason}`);
          // Still update strategy status so we don't re-trigger next minute
          await pos.docRef.update({
            status:            exitReason,
            exit_ltp:          ltp,
            exited_at:         FieldValue.serverTimestamp(),
            "meta.updated_at": FieldValue.serverTimestamp(),
          });
          closedCount++;
          continue;
        }

        // Write exit order doc
        await writeOrderDoc(result.firestoreOrderId, {
          strategyId, userId: pos.userId, symbol, exchange,
          action: exitAction, orderType, quantity: qty, price: ltp,
          angelOrderId: result.angelOrderId, status: result.status ?? "complete",
          orderRole: "exit",
          productType: exitProductType,
          validity:    exitValidity,
          paperTrade:  isPosStrategyPaper,
          brokerId:    (await brokerIdForUser(pos.userId, isPosStrategyPaper)) ?? undefined,
        });

        // Calculate realised P&L
        const pnlRs  = isBuy
          ? (ltp - entryLtp) * qty
          : (entryLtp - ltp) * qty;
        const pnlPct = entryLtp > 0 ? (pnlRs / (entryLtp * qty)) * 100 : 0;

        // ── Cancel surviving bracket leg ────────────────────────────────────
        // If this was a bracket strategy, one of the bracket_sl / bracket_target
        // orders is now dangling open on Angel One. Cancel it before writing closed.
        if (pos.data.bracket_order === true) {
          try {
            const db = getFirestore();
            const danglingSnap = await db.collection("orders")
              .where("strategy_id", "==", strategyId)
              .where("status", "in", ["open", "pending"])
              .where("order_role", "in", ["bracket_sl", "bracket_target"])
              .get();
            for (const dDoc of danglingSnap.docs) {
              const angelId = dDoc.data().angel_order_id as string | null;
              if (angelId) {
                await axios.post(`${PRICE_SERVER_URL}/cancel-order`,
                  { angelOrderId: angelId, userId: pos.userId },
                  { headers: { "Content-Type": "application/json", ...(process.env.PRICE_SERVER_SECRET && { "x-service-secret": process.env.PRICE_SERVER_SECRET }) }, timeout: 10_000 }
                ).catch(e => console.warn(`[PositionMonitor] Cancel bracket leg ${angelId} failed: ${e.message}`));
              }
            }
          } catch (cancelErr) {
            console.warn(`[PositionMonitor] Bracket leg cancel error for ${strategyId}:`,
              cancelErr instanceof Error ? cancelErr.message : cancelErr);
          }
        }

        // Update strategy doc
        await pos.docRef.update({
          status:              exitReason,
          exit_order_id:       result.firestoreOrderId,
          exit_ltp:            ltp,
          exited_at:           FieldValue.serverTimestamp(),
          realised_pnl_rs:     pnlRs,
          realised_pnl_pct:    pnlPct,
          "trade.exit_price":  ltp,
          "trade.current_price": ltp,
          "meta.updated_at":   FieldValue.serverTimestamp(),
        });

        closedCount++;
        console.log(
          `[PositionMonitor] ${exitReason} for ${pos.userId}/${strategyId}: ` +
          `exit @ ₹${ltp}, P&L = ₹${pnlRs.toFixed(2)} (${pnlPct.toFixed(2)}%)`
        );

        // Send push notification + persist to notifications collection
        const isPaperExit = isPosStrategyPaper;
        const stockName   = pos.data.stock?.name ?? symbol;
        const isProfit    = pnlRs >= 0;
        const exitTitle   = exitReason === "target_hit"
          ? `${isPaperExit ? "📄 Paper " : "🎯 "}Target Hit: ${symbol} +₹${Math.abs(pnlRs).toFixed(0)}`
          : `${isPaperExit ? "📄 Paper " : "🛡 "}Stop-Loss Hit: ${symbol} -₹${Math.abs(pnlRs).toFixed(0)}`;
        const exitBody    = `${qty} × ${stockName} closed @ ₹${ltp.toFixed(2)} · P&L: ${isProfit ? "+" : ""}₹${pnlRs.toFixed(2)} (${pnlPct.toFixed(2)}%)${isPaperExit ? " · paper trade" : ""}`;

        const token = await getUserFcmToken(pos.userId);
        const exitBrokerId = await brokerIdForUser(pos.userId, isPosStrategyPaper);
        if (token) {
          await sendToDevice(token, exitTitle, withBrokerSuffix(exitBody, exitBrokerId), {
            type:        exitReason,
            strategy_id: strategyId,
            symbol,
            pnl:         pnlRs.toFixed(2),
            ...(exitBrokerId && { broker_id: exitBrokerId }),
            ...(exitBrokerId && { broker_name: brokerName(exitBrokerId) ?? exitBrokerId }),
          });
        }
        // Persist trade result to notifications collection
        await _persistNotification({
          userId:     pos.userId,
          title:      exitTitle,
          body:       exitBody,
          type:       exitReason,
          strategyId,
          symbol,
          pnl:        pnlRs,
          ...(exitBrokerId && { brokerId: exitBrokerId }),
        });

        // ── Re-entry logic ─────────────────────────────────────────────────
        // If the user enabled re-entry and hasn't exceeded max re-entries,
        // reset the strategy back to 'watching' after the configured delay.
        // The delay is implemented via a simple timestamp on the strategy doc —
        // the entry check engine respects re_entry_not_before and skips the
        // strategy until the time has passed.
        const reEntryEnabled = pos.data.re_entry === true;
        const reEntryCount   = pos.data.re_entry_count  ?? 0;  // 0 = unlimited
        const reEntryUsed    = pos.data.re_entry_used   ?? 0;
        // Normalise re_entry_mode: Flutter wizard writes "Time-based" / "Signal-based";
        // canonical engine values are "time" / "signal".
        const rawReEntryMode = pos.data.re_entry_mode ?? "time";
        const reEntryMode    = rawReEntryMode.toLowerCase().startsWith("time") ? "time" : "signal";
        const reEntryWaitMin = pos.data.re_entry_wait_min ?? 5;

        const withinReEntryLimit = reEntryCount === 0 || reEntryUsed < reEntryCount;

        if (reEntryEnabled && withinReEntryLimit) {
          const waitMs     = reEntryMode === "time" ? reEntryWaitMin * 60 * 1000 : 0;
          const notBefore  = new Date(Date.now() + waitMs);

          // Reset strategy to 'watching' — engine will re-enter when conditions are met again
          await pos.docRef.update({
            status:                 "watching",
            re_entry_used:          reEntryUsed + 1,
            re_entry_not_before:    Timestamp.fromDate(notBefore),
            // Clear runtime entry fields so the next entry is fresh
            entry_order_id:         FieldValue.delete(),
            entry_ltp:              FieldValue.delete(),
            entry_qty:              FieldValue.delete(),
            entered_at:             FieldValue.delete(),
            exit_ltp:               FieldValue.delete(),
            exit_order_id:          FieldValue.delete(),
            exited_at:              FieldValue.delete(),
            realised_pnl_rs:        FieldValue.delete(),
            realised_pnl_pct:       FieldValue.delete(),
            trailing_sl_current:    FieldValue.delete(),
            locked_profit_active:   FieldValue.delete(),
            "meta.updated_at":      FieldValue.serverTimestamp(),
          });

          console.log(
            `[PositionMonitor] 🔁 Re-entry armed for ${pos.userId}/${strategyId}: ` +
            `used=${reEntryUsed + 1}/${reEntryCount === 0 ? "∞" : reEntryCount} ` +
            `mode=${reEntryMode} notBefore=${notBefore.toISOString()}`
          );
        }

        // Clean up exit indicator state for this position
        _indStateMap.delete(`${pos.docRef.id}_exit`);
      } catch (err) {
        console.error(
          `[PositionMonitor] Unexpected error for ${pos.userId}/${pos.docRef.id}:`,
          err instanceof Error ? err.message : err
        );
        monitorCount++;
      }
    }

    console.log(
      `[PositionMonitor] Done — ${closedCount} closed, ${monitorCount} still open out of ${positions.length}.`
    );
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// _normCond
//
// Normalise a condition object — handle both snake_case (from Dart toMap())
// and camelCase field names so both work transparently.
// ─────────────────────────────────────────────────────────────────────────────

interface NormCond {
  lhsType:   string;
  indicator: string;
  lhsPrice:  string;
  paramA:    string;
  paramB:    string;
  paramC:    string;
  candleSrc: string;
  op:        string;
  rhsNone:   boolean;
  rhsIsInd:  boolean;
  valueA:    string;
  valueB:    string;
  rhsPeriod: string;
  logic:     string;
}

function _normCond(c: StrategyCondition): NormCond {
  return {
    lhsType:   c.lhs_type        ?? c.lhsType   ?? "Indicator",
    indicator: c.indicator       ?? "",
    lhsPrice:  c.lhs_price       ?? c.lhsPrice  ?? "Close",
    paramA:    c.param_a         ?? c.paramA    ?? "14",
    paramB:    c.param_b         ?? c.paramB    ?? "14",
    paramC:    c.param_c         ?? c.paramC    ?? "9",
    candleSrc: c.candle_src      ?? c.candleSrc ?? "Current Candle",
    op:        c.operator        ?? ">" ,
    rhsNone:   c.rhs_none        ?? c.rhsNone   ?? false,
    rhsIsInd:  c.rhs_is_indicator ?? c.rhsIsInd ?? false,
    valueA:    c.value_a         ?? c.valueA    ?? "0",
    valueB:    c.value_b         ?? c.valueB    ?? "",
    rhsPeriod: c.rhs_period      ?? c.rhsPeriod ?? "14",
    logic:     c.logic           ?? "AND",
  };
}

// ─────────────────────────────────────────────────────────────────────────────
// _emaStep
//
// Incremental single-step EMA calculation using Wilder smoothing factor.
// k = 2 / (period + 1)
// ─────────────────────────────────────────────────────────────────────────────

function _emaStep(prev: number, current: number, period: number): number {
  const k = 2 / (period + 1);
  return current * k + prev * (1 - k);
}

// ─────────────────────────────────────────────────────────────────────────────
// _IndicatorState
//
// Holds rolling state for incremental indicator calculation at runtime.
// Instead of fetching full OHLCV history from Angel One in every tick, we
// maintain a sliding window of the last N LTP values and compute indicator
// values incrementally.
//
// State is stored in memory per strategy, keyed by strategyId.
// It is flushed when a strategy enters a position (no longer needed for entry).
// ─────────────────────────────────────────────────────────────────────────────

interface IndicatorState {
  // Sliding window of recent close prices (up to maxWindow)
  closes:        number[];
  // Incremental EMA state: keyed by period
  emas:          Record<number, number>;
  // Incremental RSI state: keyed by period
  rsiAvgGain:    Record<number, number>;
  rsiAvgLoss:    Record<number, number>;
  rsiCount:      Record<number, number>;
  // Previous close for RSI diff
  prevClose:     number | null;
  // Candle count pushed (for warm-up tracking)
  count:         number;
}

// In-memory state store — reset on cold start, that's fine for a 1-min engine
const _indStateMap = new Map<string, IndicatorState>();

function _getIndState(stratId: string): IndicatorState {
  if (!_indStateMap.has(stratId)) {
    _indStateMap.set(stratId, {
      closes: [], emas: {}, rsiAvgGain: {}, rsiAvgLoss: {}, rsiCount: {},
      prevClose: null, count: 0,
    });
  }
  return _indStateMap.get(stratId)!;
}

function _pushPrice(state: IndicatorState, price: number, maxWindow = 200): void {
  state.closes.push(price);
  if (state.closes.length > maxWindow) state.closes.shift();

  // ── Update RSI states ──────────────────────────────────────────────────────
  if (state.prevClose !== null) {
    const diff = price - state.prevClose;
    const gain = diff > 0 ? diff : 0;
    const loss = diff < 0 ? Math.abs(diff) : 0;

    for (const pStr of Object.keys(state.rsiAvgGain)) {
      const p = parseInt(pStr);
      if (state.rsiCount[p] < p) {
        // Accumulation phase: simple average
        state.rsiAvgGain[p] = (state.rsiAvgGain[p] * state.rsiCount[p] + gain) / (state.rsiCount[p] + 1);
        state.rsiAvgLoss[p] = (state.rsiAvgLoss[p] * state.rsiCount[p] + loss) / (state.rsiCount[p] + 1);
        state.rsiCount[p]++;
      } else {
        // Wilder smooth
        state.rsiAvgGain[p] = (state.rsiAvgGain[p] * (p - 1) + gain) / p;
        state.rsiAvgLoss[p] = (state.rsiAvgLoss[p] * (p - 1) + loss) / p;
      }
    }

    // ── Update EMA states ────────────────────────────────────────────────────
    for (const pStr of Object.keys(state.emas)) {
      const p = parseInt(pStr);
      if (state.closes.length >= p) {
        state.emas[p] = _emaStep(state.emas[p], price, p);
      }
    }
  }

  state.prevClose = price;
  state.count++;
}

/** Seed RSI state for period p if not already present. */
function _ensureRsi(state: IndicatorState, period: number): void {
  if (!(period in state.rsiAvgGain)) {
    state.rsiAvgGain[period] = 0;
    state.rsiAvgLoss[period] = 0;
    state.rsiCount[period]   = 0;
  }
}

/** Seed EMA state for period p if not already present. */
function _ensureEma(state: IndicatorState, period: number, initPrice: number): void {
  if (!(period in state.emas)) {
    // Seed with SMA of available closes or just the current price
    if (state.closes.length >= period) {
      const slice = state.closes.slice(-period);
      state.emas[period] = slice.reduce((a, b) => a + b, 0) / period;
    } else {
      state.emas[period] = initPrice;
    }
  }
}

// ── Compute a single indicator value from current rolling state ───────────────

function _indValueFromState(
  indicator: string,
  paramA: string,
  state: IndicatorState,
  currentPrice: number
): number | null {
  const period = parseInt(paramA) || 14;
  const closes = state.closes;
  const n = closes.length;

  switch (indicator) {
    case "EMA": {
      _ensureEma(state, period, currentPrice);
      if (n < Math.min(period, 3)) return null; // not enough data yet
      return state.emas[period] ?? null;
    }
    case "SMA": {
      if (n < period) return null;
      const slice = closes.slice(-period);
      return slice.reduce((a, b) => a + b, 0) / period;
    }
    case "RSI": {
      _ensureRsi(state, period);
      if (state.rsiCount[period] < period) return null; // still warming up
      const avgGain = state.rsiAvgGain[period];
      const avgLoss = state.rsiAvgLoss[period];
      if (avgLoss === 0) return 100;
      const rs = avgGain / avgLoss;
      return 100 - 100 / (1 + rs);
    }
    case "MACD": {
      // MACD line = EMA(fast=paramA) - EMA(slow=26)
      const fast = period;
      const slow = 26;
      _ensureEma(state, fast, currentPrice);
      _ensureEma(state, slow, currentPrice);
      if (n < Math.min(fast, 3)) return null;
      const emaFast = state.emas[fast];
      const emaSlow = state.emas[slow];
      if (emaFast == null || emaSlow == null) return null;
      return emaFast - emaSlow;
    }
    case "ATR": {
      if (n < 2) return null;
      // Simplified ATR using close-to-close as true-range proxy (no OHLC available)
      const diffs: number[] = [];
      for (let i = Math.max(1, n - period); i < n; i++) {
        diffs.push(Math.abs(closes[i] - closes[i - 1]));
      }
      if (diffs.length === 0) return null;
      return diffs.reduce((a, b) => a + b, 0) / diffs.length;
    }
    case "Bollinger Bands": {
      if (n < period) return null;
      const slice = closes.slice(-period);
      const mean  = slice.reduce((a, b) => a + b, 0) / period;
      const std   = Math.sqrt(slice.reduce((s, v) => s + (v - mean) ** 2, 0) / period);
      return mean + 2 * std; // upper band
    }
    case "Volume":
      // No volume data in the LTP-only feed — return neutral
      return 0;
    case "VWAP":
      // Requires tick volume — approximate with SMA of recent prices
      return closes.length >= 5
        ? closes.slice(-5).reduce((a, b) => a + b, 0) / 5
        : currentPrice;
    case "OI":
    case "PCR":
    case "IV / IV Rank":
    case "Option Premium":
      // Not available via LTP feed — return neutral value (50)
      // so these conditions never block entry unintentionally
      return 50;
    case "Supertrend":
      // Full Supertrend requires OHLC + ATR — not available in the LTP-only
      // feed.  Approximate: treat as bullish (return price above a simple EMA
      // proxy) so the toggle fires when price is above its recent average.
      // rhsNone path will interpret any positive return as "bullish".
      _ensureEma(state, parseInt(paramA) || 7, currentPrice);
      return state.emas[parseInt(paramA) || 7] != null
        ? currentPrice - state.emas[parseInt(paramA) || 7]
        : null;
    case "ADX":
      // ADX requires true-range directional movement — not available in the
      // LTP-only feed.  Return a fixed value (30) so ADX > 25 (rhsNone path)
      // always passes, keeping strategies from being silently blocked.
      // TODO(v2): compute ADX from OHLCV feed when available.
      console.warn(`[Indicator] ADX evaluated from LTP-only feed — using approximation (fixed 30) for strategy.`);
      return 30;
    case "Stochastic": {
      // %K = (currentClose - lowestLow) / (highestHigh - lowestLow) * 100
      // In a close-only feed, min/max of closes approximates the range.
      const kPeriod = parseInt(paramA) || 14;
      if (n < kPeriod) return null;
      const slice = closes.slice(-kPeriod);
      const lo = Math.min(...slice);
      const hi = Math.max(...slice);
      if (hi === lo) return 50;
      return ((currentPrice - lo) / (hi - lo)) * 100;
    }
    case "CCI": {
      // CCI = (close - SMA) / (0.015 × MeanDeviation)
      const cciPeriod = parseInt(paramA) || 14;
      if (n < cciPeriod) return null;
      const slice = closes.slice(-cciPeriod);
      const mean  = slice.reduce((a, b) => a + b, 0) / cciPeriod;
      const md    = slice.reduce((s, v) => s + Math.abs(v - mean), 0) / cciPeriod;
      if (md === 0) return 0;
      return (currentPrice - mean) / (0.015 * md);
    }
    default:
      console.warn(`[Indicator] Unknown indicator "${indicator}" — condition will not fire.`);
      return null;
  }
}

// ── Get LHS value from a condition ────────────────────────────────────────────

function _lhsValueFromState(
  cond: NormCond,
  state: IndicatorState,
  currentPrice: number
): number | null {
  if (cond.lhsType === "Price") {
    // In a tick-only feed, Open/High/Low are all approximated by close
    return currentPrice;
  }
  return _indValueFromState(cond.indicator, cond.paramA, state, currentPrice);
}

// ─────────────────────────────────────────────────────────────────────────────
// _evalConditionsLive
//
// Evaluate a list of StrategyCondition objects against the current LTP and
// rolling indicator state.
//
// Returns true if all/any (AND/OR chain) conditions are met.
// Returns true (pass-through) if the conditions array is empty.
// ─────────────────────────────────────────────────────────────────────────────

function _evalConditionsLive(
  conds: StrategyCondition[],
  state: IndicatorState,
  currentPrice: number,
  prevPrice: number | null
): boolean {
  if (!conds || conds.length === 0) return true;

  let result = _evalSingleCondLive(_normCond(conds[0]), state, currentPrice, prevPrice);

  for (let c = 1; c < conds.length; c++) {
    const gate   = (conds[c - 1].logic ?? conds[c - 1].logic ?? "AND").toUpperCase();
    const thisOk = _evalSingleCondLive(_normCond(conds[c]), state, currentPrice, prevPrice);
    result = gate === "OR" ? (result || thisOk) : (result && thisOk);
  }

  return result;
}

function _evalSingleCondLive(
  cond: NormCond,
  state: IndicatorState,
  currentPrice: number,
  prevPrice: number | null
): boolean {
  const lhs = _lhsValueFromState(cond, state, currentPrice);
  if (lhs === null) return false; // still warming up

  // rhsNone: direction-only check
  if (cond.rhsNone) {
    switch (cond.indicator) {
      case "MACD":       return lhs > 0;
      case "ADX":        return lhs > 25;
      case "Supertrend": return lhs > 0;  // positive = price above trend proxy = bullish
      default:           return lhs > 0;
    }
  }

  let rhs: number;
  if (cond.rhsIsInd) {
    const rhsVal = _indValueFromState(cond.valueB, cond.rhsPeriod, state, currentPrice);
    if (rhsVal === null) return false;
    rhs = rhsVal;
  } else {
    rhs = parseFloat(cond.valueA) || 0;
  }

  // For crossover operators we need the previous value of LHS
  if (cond.op === "Crosses Above" || cond.op === "Crosses Below") {
    if (prevPrice === null) return false;
    // Approximate "previous LHS" by evaluating with prevPrice
    // We do this by temporarily cloning the state window minus the last entry
    const prevLhs = ((): number | null => {
      const prevCloses = state.closes.slice(0, -1);
      if (prevCloses.length === 0) return null;
      // Approximate: use second-to-last SMA/EMA as prev value
      if (cond.lhsType === "Price") return prevPrice;
      if (cond.indicator === "EMA") {
        const p = parseInt(cond.paramA) || 14;
        const s = prevCloses.slice(-p);
        return s.length >= 1 ? s.reduce((a, b) => a + b, 0) / s.length : null;
      }
      if (cond.indicator === "SMA") {
        const p = parseInt(cond.paramA) || 14;
        const s = prevCloses.slice(-p);
        return s.length === p ? s.reduce((a, b) => a + b, 0) / p : null;
      }
      return prevPrice; // fallback
    })();

    if (prevLhs === null) return false;
    const prevRhs = cond.rhsIsInd
      ? (prevLhs) // approximate — same RHS value
      : rhs;

    if (cond.op === "Crosses Above") return prevLhs <= prevRhs && lhs > rhs;
    if (cond.op === "Crosses Below") return prevLhs >= prevRhs && lhs < rhs;
  }

  switch (cond.op) {
    case ">":  return lhs >  rhs;
    case "<":  return lhs <  rhs;
    case ">=": return lhs >= rhs;
    case "<=": return lhs <= rhs;
    case "==": return Math.abs(lhs - rhs) < Math.max(0.001, Math.abs(rhs) * 0.001);
    default:   return false;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _isWithinTradingSchedule
//
// Returns true if the current IST time falls within the user-configured
// trading window for the strategy.
//
// Fields read from strategy:
//   start_time:   "09:15 AM"  — defaults to market open (09:15 IST)
//   end_time:     "15:00 PM"  — defaults to market close (15:00 IST)
//   trading_days: [1,2,3,4,5] — 1=Mon … 5=Fri (Flutter convention)
//
// utcMins: current time expressed as minutes since midnight UTC.
// ─────────────────────────────────────────────────────────────────────────────

function _parseIstTimeToUtcMins(timeStr: string): number | null {
  // Expected format: "09:15 AM" or "03:30 PM" or "15:30 PM"
  // Also tolerates "9:15 AM", "15:00" (no AM/PM)
  if (!timeStr) return null;
  const m = timeStr.trim().match(/^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$/i);
  if (!m) return null;
  let hours   = parseInt(m[1]);
  const mins  = parseInt(m[2]);
  const ampm  = (m[3] ?? "").toUpperCase();
  if (ampm === "PM" && hours !== 12) hours += 12;
  if (ampm === "AM" && hours === 12) hours = 0;
  // Convert IST (UTC+5:30) to UTC: subtract 5h 30m
  const istMins = hours * 60 + mins;
  return ((istMins - 330) + 1440) % 1440; // keep positive
}

function _isWithinTradingSchedule(
  strategy: UserStrategy,
  utcMins: number,
  utcDayOfWeek: number  // 0=Sun,1=Mon...6=Sat
): boolean {
  // ── Day-of-week check ─────────────────────────────────────────────────────
  const tradingDays = strategy.trading_days;
  if (tradingDays && tradingDays.length > 0) {
    // Flutter stores trading_days as string[] day names: ["Mon","Tue","Wed","Thu","Fri"]
    // Older docs may have stored number[] (1=Mon…5=Fri).
    // Handle both formats so existing strategies are never silently skipped.
    const DAY_NAME_TO_NUM: Record<string, number> = {
      sun: 0, mon: 1, tue: 2, wed: 3, thu: 4, fri: 5, sat: 6,
    };
    const normalised = tradingDays.map((d: number | string) => {
      if (typeof d === "number") return d;
      return DAY_NAME_TO_NUM[String(d).toLowerCase().slice(0, 3)] ?? -1;
    });
    if (!normalised.includes(utcDayOfWeek)) {
      return false;
    }
  }

  // ── Time-of-day check ──────────────────────────────────────────────────────
  const startUtc = _parseIstTimeToUtcMins(strategy.start_time ?? "");
  const endUtc   = _parseIstTimeToUtcMins(strategy.end_time   ?? "");

  if (startUtc !== null && utcMins < startUtc) return false;
  if (endUtc   !== null && utcMins > endUtc)   return false;

  return true;
}

// ─────────────────────────────────────────────────────────────────────────────
// _computeQuantity
//
// Resolves the final order quantity from a strategy doc at execution time.
//
// Three modes (driven by strategy.position_sizing):
//
//   'Fixed Lots'   — quantity = lots × lotSize
//                    Fallback: strategy.quantity × strategy.lot_size (legacy)
//
//   '% of Capital' — quantity = floor((capital × pct/100) / (ltp × lotSize))
//                    rounded down to nearest whole lot, minimum 1 lot.
//                    Capital source priority:
//                      1. strategy.capital_amount  (user entered it in the wizard)
//                      2. app_config/algo_risk.total_capital (global setting)
//
//   Any other / missing → fall back to strategy.quantity × strategy.lot_size
//
// Returns at minimum 1 (never 0 or negative).
// ─────────────────────────────────────────────────────────────────────────────

async function _computeQuantity(
  strategy:   UserStrategy,
  ltp:        number,
  riskConfig: { total_capital: number }
): Promise<number> {
  const lotSize = strategy.lot_size ?? 1;

  const mode = strategy.position_sizing ?? "";

  if (mode === "% of Capital") {
    const pct     = strategy.capital_pct ?? 5;              // default 5% if not set
    const capital = strategy.capital_amount               // user's own capital entry
                 ?? riskConfig.total_capital;              // global AlgoConfig fallback

    if (capital > 0 && ltp > 0 && lotSize > 0) {
      // How much ₹ to allocate to this trade
      const allocated = capital * (pct / 100);
      // Cost of one lot at current LTP
      const costPerLot = ltp * lotSize;
      // Floor to whole lots, minimum 1
      const lots = Math.max(1, Math.floor(allocated / costPerLot));
      console.log(
        `[Qty] % of Capital: capital=₹${capital} pct=${pct}% ` +
        `→ allocated=₹${allocated.toFixed(0)} / lotCost=₹${costPerLot.toFixed(0)} ` +
        `= ${lots} lot(s) (qty=${lots * lotSize})`
      );
      return lots * lotSize;
    }
    // Fall through to legacy if values are missing/zero
  }

  if (mode === "Fixed Lots") {
    const lots = strategy.lots ?? strategy.quantity ?? 1;
    const qty  = lots * lotSize;
    console.log(`[Qty] Fixed Lots: ${lots} lot(s) × ${lotSize} = ${qty}`);
    return Math.max(1, qty);
  }

  // Stocks "Fixed Shares" — Flutter writes the field as 'shares', not 'quantity'
  if (mode === "Fixed Shares") {
    const shares = strategy.shares ?? strategy.quantity ?? 1;
    console.log(`[Qty] Fixed Shares: ${shares}`);
    return Math.max(1, shares);
  }

  // Legacy / fallback: raw quantity field × lot_size
  // Also covers stocks where position_sizing is absent/blank
  const rawQty = strategy.shares ?? strategy.quantity ?? 1;
  const qty    = rawQty * lotSize;
  console.log(`[Qty] Legacy fallback: qty=${rawQty} × lotSize=${lotSize} = ${qty}`);
  return Math.max(1, qty);
}

// ─────────────────────────────────────────────────────────────────────────────
// Utility: extract uid from a Firestore document path
//
// Path format: "users/{uid}/strategies/{strategyId}"
// ─────────────────────────────────────────────────────────────────────────────

function _extractUidFromPath(path: string): string | null {
  // e.g. "users/abc123/strategies/xyz456"
  const parts = path.split("/");
  const usersIdx = parts.indexOf("users");
  if (usersIdx === -1 || usersIdx + 1 >= parts.length) return null;
  return parts[usersIdx + 1] ?? null;
}

// ─────────────────────────────────────────────────────────────────────────────
// onAlgoStatsUpdate
//
// Runs every 5 minutes. Aggregates key trading stats across all users and
// writes them to app_config/algo_stats so the HomeDashboardScreen can show
// live metrics without per-user queries.
//
// Fields written to app_config/algo_stats:
//   deployed_strategies  — count of strategies with status != 'closed'
//   active_bots          — count of strategies currently 'in_position'
//   watching_bots        — count of strategies 'watching'
//   today_pnl            — sum of realised_pnl_rs for strategies exited today (IST)
//   overall_pnl          — sum of all realised_pnl_rs ever
//   total_trades_today   — count of trades exited today
//   win_rate_today       — winning trades today / total trades today (0-100)
//   updated_at           — server timestamp
// ─────────────────────────────────────────────────────────────────────────────

export const onAlgoStatsUpdate = onSchedule(
  {
    schedule:       "every 5 minutes",
    region:         "us-central1",
    timeoutSeconds: 120,
  },
  async (_context) => {
    const db = getFirestore();

    // Today midnight IST
    const now     = new Date();
    const istMs   = now.getTime() + 5.5 * 60 * 60 * 1000;
    const istDate = new Date(istMs);
    istDate.setUTCHours(0, 0, 0, 0);
    const midnightIST = new Date(istDate.getTime() - 5.5 * 60 * 60 * 1000);

    try {
      // ── 1. Count deployed (non-closed) and in_position strategies ─────────
      const [deployedSnap, inPositionSnap, watchingSnap] = await Promise.all([
        db.collectionGroup("strategies")
          .where("status", "not-in", ["closed", "target_hit", "sl_hit", "stoploss_hit", "hit_target"])
          .count().get(),
        db.collectionGroup("strategies")
          .where("status", "==", "in_position")
          .count().get(),
        db.collectionGroup("strategies")
          .where("status", "==", "watching")
          .count().get(),
      ]);

      const deployedStrategies = deployedSnap.data().count ?? 0;
      const activeBots         = inPositionSnap.data().count ?? 0;
      const watchingBots       = watchingSnap.data().count ?? 0;

      // ── 2. Today's P&L and overall P&L ────────────────────────────────────
      // Scan all strategies with realised_pnl_rs set (exited trades).
      const exitedTodaySnap = await db
        .collectionGroup("strategies")
        .where("exited_at", ">=", Timestamp.fromDate(midnightIST))
        .get();

      let todayPnl          = 0;
      let totalTradesToday  = 0;
      let winsTodayCount    = 0;

      for (const doc of exitedTodaySnap.docs) {
        const pnl = (doc.data().realised_pnl_rs as number | undefined) ?? 0;
        if (pnl !== 0) {
          todayPnl += pnl;
          totalTradesToday++;
          if (pnl > 0) winsTodayCount++;
        }
      }

      // Overall P&L — scan all strategies that have realised_pnl_rs set.
      // We limit to 500 docs to avoid timeout; for large deployments a
      // running total maintained per trade would be more scalable.
      const allExitedSnap = await db
        .collectionGroup("strategies")
        .where("realised_pnl_rs", "!=", null)
        .limit(500)
        .get();

      let overallPnl = 0;
      for (const doc of allExitedSnap.docs) {
        const pnl = (doc.data().realised_pnl_rs as number | undefined) ?? 0;
        overallPnl += pnl;
      }

      const winRateToday = totalTradesToday > 0
        ? Math.round((winsTodayCount / totalTradesToday) * 100)
        : 0;

      // ── 3. Write to app_config/algo_stats ─────────────────────────────────
      await db.collection("app_config").doc("algo_stats").set({
        deployed_strategies:  deployedStrategies,
        active_bots:          activeBots,
        watching_bots:        watchingBots,
        today_pnl:            parseFloat(todayPnl.toFixed(2)),
        overall_pnl:          parseFloat(overallPnl.toFixed(2)),
        total_trades_today:   totalTradesToday,
        win_rate_today:       winRateToday,
        updated_at:           Timestamp.now(),
      }, { merge: false }); // full overwrite so stale fields don't linger

      console.log(
        `[AlgoStats] deployed=${deployedStrategies} active=${activeBots} ` +
        `watching=${watchingBots} todayPnl=₹${todayPnl.toFixed(0)} ` +
        `overallPnl=₹${overallPnl.toFixed(0)} trades=${totalTradesToday} wr=${winRateToday}%`
      );
    } catch (err) {
      console.error("[AlgoStats] Failed:", err instanceof Error ? err.message : err);
    }
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// onMorningSummary
//
// Runs every weekday at 09:15 IST (03:45 UTC).
// Sends each user a push notification summarising how many strategies are
// actively watching, so they know the engine is armed for the day.
//
// Only notifies users who:
//   - Have at least 1 strategy in 'watching' status
//   - Have a valid algo_fcm_token stored
// ─────────────────────────────────────────────────────────────────────────────

export const onMorningSummary = onSchedule(
  {
    schedule:       "45 3 * * 1-5",   // 03:45 UTC = 09:15 IST, Mon–Fri
    region:         "us-central1",
    timeoutSeconds: 300,
  },
  async (_context) => {
    const db = getFirestore();

    console.log("[MorningSummary] Running morning strategy summary...");

    try {
      // Find all strategies in 'watching' status across all users
      const watchingSnap = await db
        .collectionGroup("strategies")
        .where("status", "==", "watching")
        .get();

      if (watchingSnap.empty) {
        console.log("[MorningSummary] No watching strategies — nothing to notify.");
        return;
      }

      // Group by userId
      const byUser = new Map<string, { count: number; symbols: string[] }>();
      for (const doc of watchingSnap.docs) {
        const uid = _extractUidFromPath(doc.ref.path);
        if (!uid) continue;
        const sym = (doc.data().stock?.symbol as string | undefined) ?? "";
        const existing = byUser.get(uid) ?? { count: 0, symbols: [] };
        existing.count++;
        if (sym && !existing.symbols.includes(sym)) existing.symbols.push(sym);
        byUser.set(uid, existing);
      }

      let notifiedCount = 0;
      for (const [userId, info] of byUser.entries()) {
        const token = await getUserFcmToken(userId);
        if (!token) continue;

        const symList = info.symbols.slice(0, 3).join(", ");
        const more    = info.symbols.length > 3 ? ` +${info.symbols.length - 3} more` : "";
        const title   = `📡 ${info.count} ${info.count === 1 ? "strategy is" : "strategies are"} watching today`;
        const body    = `${symList}${more} — engine is armed and monitoring.`;

        await sendToDevice(token, title, body, {
          type: "morning_summary",
          count: String(info.count),
        });

        await _persistNotification({
          userId,
          title,
          body,
          type:  "morning_summary",
        });

        notifiedCount++;
      }

      console.log(`[MorningSummary] Sent morning summary to ${notifiedCount} users.`);
    } catch (err) {
      console.error("[MorningSummary] Failed:", err instanceof Error ? err.message : err);
    }
  }
);

// ── _getActiveBrokerId ────────────────────────────────────────────────────────
// Returns the user's currently selected broker ID from users/{uid}.active_broker_id.
// Falls back to scanning broker_connections for the first is_connected=true doc
// if the field isn't set (older accounts).
async function _getActiveBrokerId(uid: string): Promise<string | null> {
  try {
    const userSnap = await getFirestore().collection("users").doc(uid).get();
    const explicit = (userSnap.data()?.active_broker_id as string | undefined) ?? null;
    if (explicit) return explicit;

    // Fallback: pick the first connected broker doc
    const connSnap = await getFirestore()
      .collection("users").doc(uid)
      .collection("broker_connections")
      .where("is_connected", "==", true)
      .limit(1)
      .get();
    return connSnap.empty ? null : connSnap.docs[0].id;
  } catch {
    return null;
  }
}

// ── onOAuthBrokerReloginReminder ──────────────────────────────────────────────
// Runs at 05:50 AM IST (00:20 UTC) Mon–Fri.
// Covers all brokers whose tokens expire overnight and cannot auto-refresh:
//   Zerodha    — expires 06:00 AM IST
//   Fyers      — expires 06:30 AM IST
//   Shoonya    — expires 24h after last login (usually before next morning)
//   Dhan       — daily manual token (no login API)
//   AliceBlue  — session expires after ~24h
//
// Only notifies users for whom this broker is their ACTIVE broker.
// If a user has switched to a TOTP broker (e.g. Upstox, AngelOne), we skip
// the notification entirely — their active broker auto-refreshes and they
// don't need to do anything.
export const onOAuthBrokerReloginReminder = onSchedule(
  {
    schedule:       "20 0 * * 1-5",   // 00:20 UTC = 05:50 IST, Mon–Fri
    region:         "us-central1",
    timeoutSeconds: 180,
  },
  async (_context) => {
    const db = getFirestore();
    console.log("[OAuthRelogin] Checking for users who need to re-login...");

    // Check for tokens expiring within the next 2 hours.
    const cutoffMs = Date.now() + 2 * 60 * 60 * 1000;

    const BROKER_LABELS: Record<string, { name: string; expiryNote: string }> = {
      zerodha:    { name: "Zerodha",   expiryNote: "6:00 AM" },
      fyers:      { name: "Fyers",     expiryNote: "6:30 AM" },
      shoonya:    { name: "Shoonya",   expiryNote: "every 24h" },
      dhan:       { name: "Dhan",      expiryNote: "daily" },
      alice_blue: { name: "AliceBlue", expiryNote: "every 24h" },
    };

    let notifiedCount = 0;
    let skippedCount  = 0;

    for (const [brokerId, { name, expiryNote }] of Object.entries(BROKER_LABELS)) {
      const snap = await db
        .collectionGroup("broker_connections")
        .where("broker_id",        "==", brokerId)
        .where("is_connected",     "==", true)
        .where("token_expires_at", "<=", cutoffMs)
        .get();

      for (const doc of snap.docs) {
        const pathParts = doc.ref.path.split("/");
        const uid = pathParts[1];
        if (!uid) continue;

        // ── Active broker check ───────────────────────────────────────────
        // Only notify if this broker is the one the user will actually trade
        // with today. If they've switched to a TOTP broker, skip silently.
        const activeBrokerId = await _getActiveBrokerId(uid);
        if (activeBrokerId && activeBrokerId !== brokerId) {
          console.log(
            `[OAuthRelogin] Skipping ${brokerId} for user ${uid} — ` +
            `active broker is "${activeBrokerId}"`
          );
          skippedCount++;
          continue;
        }
        // ─────────────────────────────────────────────────────────────────

        const fcmToken = await getUserFcmToken(uid);
        if (!fcmToken) continue;

        const title = `Reconnect ${name} for today's trading`;
        const body  = `Your ${name} session expires at ${expiryNote}. Tap to re-login before the market opens.`;

        try {
          const message: Message = {
            token: fcmToken,
            notification: { title, body },
            data: {
              type:         "oauth_relogin",
              broker_id:    brokerId,
              click_action: "FLUTTER_NOTIFICATION_CLICK",
            },
            android: {
              notification: { priority: "high", channelId: "trading_alerts" },
            },
            apns: {
              payload: { aps: { sound: "default", badge: 1 } },
            },
          };
          await getMessaging().send(message);
          notifiedCount++;
          console.log(`[OAuthRelogin] Notified user ${uid} to re-login ${name}`);
        } catch (e) {
          console.warn(`[OAuthRelogin] Failed to notify ${uid} for ${brokerId}:`, e);
        }
      }
    }

    console.log(
      `[OAuthRelogin] Done — ${notifiedCount} notification(s) sent, ` +
      `${skippedCount} skipped (user switched broker).`
    );
  }
);

// ── onBrokerTokenExpiredCleanup ───────────────────────────────────────────────
// Runs at 07:00 AM IST (01:30 UTC) Mon–Fri — after all OAuth tokens have
// expired (Zerodha 06:00, Fyers 06:30, others within 24h window).
//
// For any broker_connection that is still marked is_connected=true but whose
// token_expires_at has already passed, this function:
//   1. Sets is_connected=false in Firestore (shows reconnect banner in app)
//   2. Sends a second push notification for anyone who missed the 05:50 alert
export const onBrokerTokenExpiredCleanup = onSchedule(
  {
    schedule:       "30 1 * * 1-5",   // 01:30 UTC = 07:00 IST, Mon–Fri
    region:         "us-central1",
    timeoutSeconds: 300,
  },
  async (_context) => {
    const db = getFirestore();
    console.log("[BrokerCleanup] Running post-expiry broker token cleanup...");

    const EXPIRING_BROKERS = ["zerodha", "fyers", "shoonya", "dhan", "alice_blue"];
    const BROKER_NAMES: Record<string, string> = {
      zerodha:    "Zerodha",
      fyers:      "Fyers",
      shoonya:    "Shoonya",
      dhan:       "Dhan",
      alice_blue: "AliceBlue",
    };

    const now = Date.now();
    let cleanedCount = 0;
    let notifiedCount = 0;

    for (const brokerId of EXPIRING_BROKERS) {
      // Find connections that are still marked connected but whose token has expired
      const snap = await db
        .collectionGroup("broker_connections")
        .where("broker_id",        "==", brokerId)
        .where("is_connected",     "==", true)
        .where("token_expires_at", "<=", now)
        .get();

      for (const doc of snap.docs) {
        const pathParts = doc.ref.path.split("/");
        const uid = pathParts[1];
        if (!uid) continue;

        // ── Active broker check ───────────────────────────────────────────
        // Always mark the doc disconnected (token is expired regardless of
        // which broker is active) but only send a push notification if this
        // is the user's current active broker. No point waking them up about
        // a broker they switched away from.
        const activeBrokerId = await _getActiveBrokerId(uid);
        const isActiveBroker = !activeBrokerId || activeBrokerId === brokerId;
        // ─────────────────────────────────────────────────────────────────

        // Mark as disconnected so the Flutter app shows the reconnect banner
        try {
          await doc.ref.update({
            is_connected:        false,
            disconnected_reason: "token_expired",
            disconnected_at:     FieldValue.serverTimestamp(),
          });
          cleanedCount++;
          console.log(
            `[BrokerCleanup] Marked ${brokerId} disconnected for user ${uid}` +
            (!isActiveBroker ? ` (inactive — no notification sent)` : "")
          );
        } catch (e) {
          console.warn(`[BrokerCleanup] Failed to update ${brokerId} for ${uid}:`, e);
          continue;
        }

        // Only send push if this is the broker the user will trade with today
        if (!isActiveBroker) continue;

        // Send a follow-up push notification for users who missed the 05:50 reminder
        const fcmToken = await getUserFcmToken(uid);
        if (!fcmToken) continue;

        const name  = BROKER_NAMES[brokerId] ?? brokerId;
        const title = `${name} session expired — reconnect now`;
        const body  = `Your ${name} broker is disconnected. Reconnect before placing orders today.`;

        try {
          const message: Message = {
            token: fcmToken,
            notification: { title, body },
            data: {
              type:         "oauth_relogin",
              broker_id:    brokerId,
              click_action: "FLUTTER_NOTIFICATION_CLICK",
            },
            android: {
              notification: { priority: "max", channelId: "trading_alerts" },
            },
            apns: {
              payload: { aps: { sound: "default", badge: 1 } },
            },
          };
          await getMessaging().send(message);
          notifiedCount++;
        } catch (e) {
          console.warn(`[BrokerCleanup] FCM failed for ${uid} / ${brokerId}:`, e);
        }
      }
    }

    console.log(
      `[BrokerCleanup] Done — ${cleanedCount} connection(s) marked disconnected, ` +
      `${notifiedCount} follow-up notification(s) sent.`
    );
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// Activation Request — admin-approval flow
//
// submitActivationRequest  — already exists above (user-side)
// approveActivationRequest — admin accepts, writes subscription, sends push
// rejectActivationRequest  — admin rejects, sends push with optional reason
// ─────────────────────────────────────────────────────────────────────────────

/** Check admins/{uid} exists in Firestore. */
async function isAdmin(uid: string): Promise<boolean> {
  try {
    const snap = await getFirestore().collection("admins").doc(uid).get();
    return snap.exists;
  } catch {
    return false;
  }
}

/** Send FCM + persist to notifications collection. Non-fatal on any failure. */
async function _sendActivationNotification(params: {
  userId:  string;
  title:   string;
  body:    string;
  type:    string;   // "plan_activated" | "plan_rejected"
  planId?: string;
}): Promise<void> {
  const db = getFirestore();
  // Persist to notifications so it appears in the app's notification history.
  try {
    await db.collection("notifications").add({
      user_id:     params.userId,
      title:       params.title,
      body:        params.body,
      type:        params.type,
      plan_id:     params.planId ?? null,
      signal_id:   null,
      strategy_id: null,
      symbol:      null,
      pnl:         null,
      is_read:     false,
      sent_at:     Timestamp.now(),
      created_at:  Timestamp.now(),
    });
  } catch (e) {
    console.warn("[ActivationNotif] Failed to persist notification:", e instanceof Error ? e.message : e);
  }
  // Send FCM push if the user has a token.
  try {
    const userDoc = await db.collection("users").doc(params.userId).get();
    const fcmToken = userDoc.data()?.algo_fcm_token as string | undefined;
    if (!fcmToken) {
      console.warn(`[ActivationNotif] No FCM token for user ${params.userId} — skipping push`);
      return;
    }
    const message: Message = {
      token: fcmToken,
      notification: { title: params.title, body: params.body },
      data: {
        type:    params.type,
        title:   params.title,
        body:    params.body,
        plan_id: params.planId ?? "",
      },
      android: {
        priority: "high",
      },
      apns: {
        headers: { "apns-priority": "10" },
        payload: {
          aps: {
            contentAvailable: true,
            sound: "default",
            alert: { title: params.title, body: params.body },
          },
        },
      },
    };
    await getMessaging().send(message);
    console.log(`[ActivationNotif] Push sent to user ${params.userId}: ${params.title}`);
  } catch (e) {
    console.error("[ActivationNotif] FCM send failed:", e instanceof Error ? e.message : e);
  }
}

// ── approveActivationRequest ──────────────────────────────────────────────────
interface ApproveActivationData {
  requestId:          string;
  /**
   * Optional admin overrides for subscription duration.
   * Priority: overrideExpiryDate > overrideDays (from overrideStartDate) > duration_months
   */
  overrideStartDate?:  string;  // "YYYY-MM-DD"
  overrideDays?:       number;
  overrideExpiryDate?: string;  // "YYYY-MM-DD" — sets expiry directly
}

export const approveActivationRequest = onCall(
  { region: "us-central1" },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
    if (!(await isAdmin(request.auth.uid))) {
      throw new HttpsError("permission-denied", "Admins only.");
    }

    const {
      requestId,
      overrideStartDate,
      overrideDays,
      overrideExpiryDate,
    } = request.data as ApproveActivationData;

    if (!requestId) throw new HttpsError("invalid-argument", "requestId is required.");

    const db     = getFirestore();
    const reqRef = db.collection("activation_requests").doc(requestId);
    const snap   = await reqRef.get();
    if (!snap.exists) throw new HttpsError("not-found", "Request not found.");

    const req = snap.data()!;
    if (req.status !== "pending") {
      throw new HttpsError("failed-precondition", `Request is already ${req.status}.`);
    }

    const userId:         string = req.user_id;
    const planId:         string = req.plan_id ?? "";
    const durationMonths: number = req.duration_months ?? 1;

    if (!planId) throw new HttpsError("invalid-argument", "plan_id missing on activation request.");

    // ── Resolve start + expiry ────────────────────────────────────────────
    const startDate = overrideStartDate
      ? new Date(overrideStartDate + "T00:00:00")
      : new Date();

    let expiry: Date;
    if (overrideExpiryDate) {
      expiry = new Date(overrideExpiryDate + "T23:59:59");
    } else if (overrideDays != null && overrideDays > 0) {
      expiry = new Date(startDate);
      expiry.setDate(expiry.getDate() + overrideDays);
    } else {
      expiry = new Date(startDate);
      expiry.setMonth(expiry.getMonth() + durationMonths);
    }

    const effectiveDays = Math.round(
      (expiry.getTime() - startDate.getTime()) / (1000 * 60 * 60 * 24)
    );

    // ── Write subscription ────────────────────────────────────────────────
    const subId = `${userId}_${planId}`;
    await db.collection("subscriptions").doc(subId).set(
      {
        user_id:          userId,
        plan_id:          planId,
        is_active:        true,
        start_date:       Timestamp.fromDate(startDate),
        expiry_date:      Timestamp.fromDate(expiry),
        duration_days:    effectiveDays,
        duration_months:  overrideExpiryDate || overrideDays ? null : durationMonths,
        admin_overridden: !!(overrideStartDate || overrideDays || overrideExpiryDate),
      },
      { merge: true }
    );

    console.log(
      `[ApproveActivation] Subscription ${subId} activated` +
      ` from ${startDate.toISOString()} until ${expiry.toISOString()}` +
      ` (${effectiveDays} days)`
    );

    // ── Mark request approved ─────────────────────────────────────────────
    await reqRef.update({ status: "approved", updated_at: FieldValue.serverTimestamp() });

    // ── Notify user ───────────────────────────────────────────────────────
    const planName: string = req.plan_name ?? planId;
    await _sendActivationNotification({
      userId,
      title: `✅ ${planName} Activated!`,
      body:  "Your subscription is now active. Start exploring algo trading signals.",
      type:  "plan_activated",
      planId,
    });

    return { success: true };
  }
);

// ── rejectActivationRequest ───────────────────────────────────────────────────
interface RejectActivationData {
  requestId:        string;
  rejectionReason?: string;
}

export const rejectActivationRequest = onCall(
  { region: "us-central1" },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
    if (!(await isAdmin(request.auth.uid))) {
      throw new HttpsError("permission-denied", "Admins only.");
    }

    const { requestId, rejectionReason } = request.data as RejectActivationData;
    if (!requestId) throw new HttpsError("invalid-argument", "requestId is required.");

    const db     = getFirestore();
    const reqRef = db.collection("activation_requests").doc(requestId);
    const snap   = await reqRef.get();
    if (!snap.exists) throw new HttpsError("not-found", "Request not found.");

    const req = snap.data()!;
    if (req.status !== "pending") {
      throw new HttpsError("failed-precondition", `Request is already ${req.status}.`);
    }

    await reqRef.update({
      status:           "rejected",
      rejection_reason: rejectionReason ?? "",
      updated_at:       FieldValue.serverTimestamp(),
    });

    console.log(`[RejectActivation] Request ${requestId} rejected.`);

    // ── Notify user ───────────────────────────────────────────────────────
    const planName: string = req.plan_name ?? req.plan_id ?? "your plan";
    const reasonSuffix = rejectionReason ? ` Reason: ${rejectionReason}` : "";
    await _sendActivationNotification({
      userId: req.user_id,
      title:  "❌ Subscription Request Rejected",
      body:   `Your request for ${planName} was not approved.${reasonSuffix} Contact support for help.`,
      type:   "plan_rejected",
      planId: req.plan_id ?? "",
    });

    return { success: true };
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// onAdminStrategyWritten
//
// Fires whenever an admin_strategies doc is written.
// When is_published flips from false → true, sends FCM notifications to all
// subscribers of the strategy's plan_ids via FCM topics.
// ─────────────────────────────────────────────────────────────────────────────
export const onAdminStrategyWritten = onDocumentWritten(
  { document: "admin_strategies/{docId}", region: "us-central1" },
  async (event) => {
    const before = event.data?.before?.data() as Record<string, unknown> | undefined;
    const after  = event.data?.after?.data()  as Record<string, unknown> | undefined;
    if (!after) return; // document deleted — nothing to do

    const wasPublished = before?.is_published === true;
    const isPublished  = after.is_published   === true;

    // Only notify on the publish transition (false → true)
    if (!isPublished || wasPublished) return;

    const docId   = event.params.docId;
    const planIds = (after.plan_ids as string[] | undefined) ?? [];
    if (planIds.length === 0) {
      console.log(`[AdminStrategy] ${docId}: published but no plan_ids — skipping notification`);
      return;
    }

    const topics = await getTopicsForPlanIds(planIds);
    if (topics.length === 0) {
      console.log(`[AdminStrategy] ${docId}: no matching FCM topics for plans ${planIds.join(', ')}`);
      return;
    }

    const stock     = after.stock  as { name?: string; symbol?: string } | undefined;
    const trade     = after.trade  as { action?: string; entry_price?: number } | undefined;
    const name      = (after.name  as string | undefined) ?? "New Strategy";
    const symbol    = stock?.symbol ?? stock?.name ?? name;
    const action    = (trade?.action ?? "BUY").toUpperCase();

    const title = `🤖 New Strategy: ${name}`;
    const body  = `${action} · ${symbol} — Tap to view and deploy`;

    for (const { planId, topic } of topics) {
      try {
        await sendToTopic(topic, title, body, {
          type:        "admin_strategy",
          strategy_id: docId,
          plan_id:     planId,
        });
        console.log(`[AdminStrategy] ${docId}: notification sent to topic ${topic}`);
      } catch (err) {
        console.error(`[AdminStrategy] ${docId}: FCM failed for plan ${planId}:`, err instanceof Error ? err.message : err);
      }
    }
  }
);
