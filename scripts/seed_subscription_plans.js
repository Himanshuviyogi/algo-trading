// ─────────────────────────────────────────────────────────────────────────────
// Seed subscription plans into Firestore from algoedge_subscription_plans.json
//
// Usage:
//   1) Get a service account key (Firebase console → Project settings →
//      Service accounts → Generate new private key) and save it as
//      `firebase/functions/seed/service-account.json` (gitignored), OR run
//      `gcloud auth application-default login`.
//   2) Set your project id below (or pass it as an env var).
//   3) Run from firebase/functions:
//        node seed/seed_subscription_plans.js
// ─────────────────────────────────────────────────────────────────────────────
const admin = require("firebase-admin");
const fs = require("fs");
const path = require("path");

const PROJECT_ID = process.env.FIREBASE_PROJECT_ID || "algo-stockara";

const serviceAccountPath = path.join(__dirname, "algo-trading-service-account.json");
if (fs.existsSync(serviceAccountPath)) {
  admin.initializeApp({ credential: admin.credential.cert(require(serviceAccountPath)), projectId: PROJECT_ID });
} else {
  // Falls back to GOOGLE_APPLICATION_CREDENTIALS / gcloud ADC
  admin.initializeApp({ projectId: PROJECT_ID });
}

const raw = JSON.parse(fs.readFileSync(path.join(__dirname, "algoedge_subscription_plans.json"), "utf8"));
const db = admin.firestore();

const FEATURE_LABELS = {
  stockStrategies: "Stock strategies",
  optionsStrategies: "Options strategies",
  multiLegOptions: "Multi-leg options",
  autoExecution: "Auto execution",
  stopLoss: "Stop loss",
  targets: "Targets",
  trailingStopLoss: "Trailing stop loss",
  customIndicatorConditions: "Custom indicator conditions",
  strategyCloning: "Strategy cloning",
  advancedReports: "Advanced reports",
  livePnlMonitoring: "Live P&L monitoring",
  riskManagement: "Risk management",
  personalOnboarding: "Personal onboarding",
};

const DURATION_KEY_MAP = {
  oneMonth: "1_month",
  threeMonth: "3_month",
  sixMonth: "6_month",
  oneYear: "1_year",
};

async function main() {
  console.log(`Seeding ${raw.plans.length} plans into subscription_plans …`);

  for (const plan of raw.plans) {
    // Pricing: stored in RUPEES (integers) under numeric duration keys —
    // the same convention the Flutter app reads (1_month/3_month/6_month/1_year).
    const pricing = {};
    for (const [camel, numeric] of Object.entries(DURATION_KEY_MAP)) {
      if (plan.pricing[camel] != null) {
        pricing[numeric] = plan.pricing[camel];
      }
    }

    const featureLabels = Object.entries(plan.features || {})
      .filter(([, v]) => v === true)
      .map(([k]) => FEATURE_LABELS[k] ?? k);

    const doc = {
      name: plan.name,
      category: "algo",
      fcm_topic: `algo_${plan.id}`,
      is_active: plan.isActive === true,
      is_recommended: plan.isRecommended === true,
      sort_order: plan.sortOrder ?? 0,
      support_level: plan.supportLevel ?? "standard",
      pricing,
      limits: plan.limits,
      features: featureLabels,          // List<String> — used by existing app UI
      feature_flags: plan.features,     // Map<String,bool> — used for gating
      created_at: admin.firestore.FieldValue.serverTimestamp(),
    };

    await db.collection("subscription_plans").doc(plan.id).set(doc, { merge: true });
    console.log(`  ✓ ${plan.id} (${plan.name})`);
  }

  // Global config: billing durations + add-ons
  await db.collection("app_config").doc("subscription_config").set({
    schema_version: raw.schemaVersion,
    currency: raw.currency,
    tax_included: raw.taxIncluded === true,
    billing_durations: raw.billingDurations,
    add_ons: raw.addOns,
    updated_at: admin.firestore.FieldValue.serverTimestamp(),
  });
  console.log("  ✓ app_config/subscription_config (durations + add-ons)");

  console.log("Done.");
}

main().then(() => process.exit(0)).catch((e) => { console.error(e); process.exit(1); });
