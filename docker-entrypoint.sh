#!/bin/bash
set -e

# ── Resolve Railway MYSQL* env vars (fallback to generic DB_* vars) ───────────
DB_HOST="${MYSQLHOST:-${DB_HOST:-localhost}}"
DB_PORT="${MYSQLPORT:-${DB_PORT:-3306}}"
DB_USER="${MYSQLUSER:-${DB_USER:-root}}"
DB_PASS="${MYSQLPASSWORD:-${DB_PASS:-}}"
DB_NAME="${MYSQLDATABASE:-${DB_NAME:-shopphp}}"

export DB_HOST DB_PORT DB_USER DB_PASS DB_NAME

# ── Wait for MySQL to be ready ────────────────────────────────────────────────
echo "[entrypoint] Waiting for database at ${DB_HOST}:${DB_PORT}…"
MAX_TRIES=30
TRIES=0
until mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASS}" \
      -e "SELECT 1" > /dev/null 2>&1; do
    TRIES=$((TRIES+1))
    if [ $TRIES -ge $MAX_TRIES ]; then
        echo "[entrypoint] ERROR: Could not connect to database after ${MAX_TRIES} attempts."
        exit 1
    fi
    echo "[entrypoint] Attempt $TRIES/$MAX_TRIES – retrying in 2s…"
    sleep 2
done
echo "[entrypoint] Database is reachable."

# ── Auto-initialise database if empty ────────────────────────────────────────
TABLE_COUNT=$(mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASS}" \
    -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${DB_NAME}';" \
    2>/dev/null | tail -1)

if [ "${TABLE_COUNT:-0}" -eq "0" ]; then
    echo "[entrypoint] Database is empty – importing database.sql…"
    mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASS}" \
          "${DB_NAME}" < /var/www/html/database.sql
    echo "[entrypoint] Database initialised successfully."
else
    echo "[entrypoint] Database already has ${TABLE_COUNT} tables – skipping import."
fi

# ── Ensure admin user exists (idempotent upsert) ──────────────────────────────
ADMIN_EXISTS=$(mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASS}" \
    "${DB_NAME}" -e "SELECT COUNT(*) FROM users WHERE email='admin@shopphp.com' AND role='admin';" \
    2>/dev/null | tail -1)

if [ "${ADMIN_EXISTS:-0}" -eq "0" ]; then
    echo "[entrypoint] Creating default admin user…"
    # bcrypt hash for 'admin123' (cost 12)
    ADMIN_HASH='$2y$12$13P9rdwDuLwb5TEXtLnBNOvsKgOJr/kyFsDeOZbj5OzGbmlUlXfbi'
    mysql -h"${DB_HOST}" -P"${DB_PORT}" -u"${DB_USER}" -p"${DB_PASS}" "${DB_NAME}" \
        -e "INSERT IGNORE INTO users (name, email, password, role) VALUES ('Admin User', 'admin@shopphp.com', '${ADMIN_HASH}', 'admin');"
    echo "[entrypoint] Admin user created (admin@shopphp.com / admin123)."
else
    echo "[entrypoint] Admin user already exists – skipping."
fi

# ── Hand off to Apache ────────────────────────────────────────────────────────
echo "[entrypoint] Starting Apache…"
exec "$@"
