// ─────────────────────────────────────────────────────────────────────────────
// Set admin custom claim on a Firebase Auth user.
//
// Usage:
//   node set_admin_claim.js <uid>
//
// Requires algo-trading-service-account.json in the same directory.
// ─────────────────────────────────────────────────────────────────────────────
const admin = require("firebase-admin");
const path = require("path");
const fs = require("fs");

const uid = process.argv[2];
if (!uid) {
  console.error("Usage: node set_admin_claim.js <uid>");
  process.exit(1);
}

const PROJECT_ID = process.env.FIREBASE_PROJECT_ID || "algo-stockara";
const serviceAccountPath = path.join(__dirname, "algo-trading-service-account.json");

if (fs.existsSync(serviceAccountPath)) {
  admin.initializeApp({
    credential: admin.credential.cert(require(serviceAccountPath)),
    projectId: PROJECT_ID,
  });
} else {
  admin.initializeApp({ projectId: PROJECT_ID });
}

(async () => {
  try {
    await admin.auth().setCustomUserClaims(uid, { admin: true });
    const user = await admin.auth().getUser(uid);
    console.log(`✅ Admin claim set for user ${uid}`);
    console.log(`   Email : ${user.email || "(no email)"}`);
    console.log(`   Claims: ${JSON.stringify(user.customClaims)}`);
  } catch (err) {
    console.error("❌ Failed to set admin claim:", err.message);
    process.exit(1);
  }
})();
