#!/bin/bash
# =============================================================================
# deploy.sh — Build admin panel and push price-server to GitHub
#
# Mirrors the recom workflow exactly:
#   1. Build admin panel (Vite writes directly to price-server/admin-dist)
#   2. Stage admin-dist in the price-server git repo
#   3. Commit + push to GitHub
#
# On the VPS, pull the latest commit and restart:
#   cd /path/to/stock_server && git pull && pm2 restart stockara-price
#
# Usage:
#   ./deploy.sh
#   ./deploy.sh "feat: my commit message"   (custom commit message)
# =============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ADMIN_DIR="$SCRIPT_DIR/admin-panel"
PRICE_SERVER_DIR="$SCRIPT_DIR/price-server"

COMMIT_MSG="${1:-"deploy: update admin panel $(date '+%Y-%m-%d %H:%M')"}"

# ── Step 1: Build admin panel ─────────────────────────────────────────────────
# Vite is configured (vite.config.ts) to output directly to
# price-server/admin-dist, so no manual copy is needed.
echo ""
echo "▶  Building admin panel..."
cd "$ADMIN_DIR"
npm run build
echo "✅  Build complete → $PRICE_SERVER_DIR/admin-dist"

# ── Step 2: Commit admin-dist to price-server repo ────────────────────────────
echo ""
echo "▶  Staging admin-dist in price-server..."
cd "$PRICE_SERVER_DIR"
git add admin-dist
git commit -m "$COMMIT_MSG" || echo "   (nothing new to commit)"

# ── Step 3: Push to GitHub ────────────────────────────────────────────────────
echo ""
echo "▶  Pushing to GitHub (origin main)..."
git push

echo ""
echo "✅  Done! Admin panel pushed to GitHub."
echo ""
echo "On the VPS (Windows CMD / PowerShell):"
echo "  cd C:\\projects\\stock_server"
echo "  git pull"
echo "  pm2 restart stockara-price"
echo ""
echo "Admin panel will be live at: http://31.172.87.141:3002/admin"
