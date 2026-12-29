#!/bin/sh
# Builds config from environment variables, prepares the database, then starts the server.
set -eu

DATA_DIR="${DATA_DIR:-/data}"
PORT="${PORT:-8000}"
cd "$DATA_DIR"

fail() { echo "ERROR: $*" >&2; exit 1; }

[ -n "${DATABASE_URL:-}" ] || fail "DATABASE_URL is not set."
[ -n "${SOGS_PRIVATE_KEY:-}" ] || fail "SOGS_PRIVATE_KEY is not set (64 hex characters, see README)."

# Public address: explicit BASE_URL wins, otherwise use what the host provides.
if [ -z "${BASE_URL:-}" ]; then
    if [ -n "${RENDER_EXTERNAL_URL:-}" ]; then
        BASE_URL="$RENDER_EXTERNAL_URL"
    elif [ -n "${KOYEB_PUBLIC_DOMAIN:-}" ]; then
        BASE_URL="https://$KOYEB_PUBLIC_DOMAIN"
    else
        fail "BASE_URL is not set, e.g. https://your-app.onrender.com"
    fi
fi
export BASE_URL="${BASE_URL%/}"

# Write the server key file and sogs.ini. Secrets are never printed.
python3 - <<'PY'
import os, re, sys

def die(msg):
    sys.exit("ERROR: " + msg)

key = os.environ["SOGS_PRIVATE_KEY"].strip()
if not re.fullmatch(r"[0-9a-fA-F]{64}", key):
    die("SOGS_PRIVATE_KEY must be exactly 64 hex characters.")

url = os.environ["DATABASE_URL"].strip().strip("'\"")
if url.startswith("postgres://"):
    url = "postgresql://" + url[len("postgres://"):]
if not url.startswith("postgresql"):
    die("DATABASE_URL must start with postgresql:// (copy only the URL, not a psql command).")
if "sslmode=" not in url:
    url += ("&" if "?" in url else "?") + "sslmode=" + os.environ.get("DB_SSLMODE", "require")

base = os.environ["BASE_URL"]
if not re.match(r"https?://.", base):
    die("BASE_URL must start with https:// or http://")

if os.path.exists("key_x25519"):
    os.remove("key_x25519")
with os.fdopen(os.open("key_x25519", os.O_CREAT | os.O_WRONLY, 0o400), "wb") as f:
    f.write(bytes.fromhex(key))

esc = lambda v: v.replace("%", "%%")  # "%" is special in .ini files
ini = f"""[db]
url = {esc(url)}

[crypto]
key_file = key_x25519

[net]
base_url = {esc(base)}
omq_listen =
omq_internal = ipc://./omq.sock

[files]
expiry = {os.environ.get('UPLOAD_EXPIRY_DAYS', '15')}

[log]
level = {os.environ.get('LOG_LEVEL', 'WARNING')}
"""
with os.fdopen(os.open("sogs.ini", os.O_CREAT | os.O_WRONLY | os.O_TRUNC, 0o600), "w") as f:
    f.write(ini)
PY

export SOGS_CONFIG="$DATA_DIR/sogs.ini"
mkdir -p uploads

# Create the tables if the database is empty, apply upgrades otherwise.
echo "Preparing database..."
python3 -c 'from sogs import db; db.init_engine()'

# Optional first room and admin. Safe to run on every start.
if [ -n "${ROOM_TOKEN:-}" ]; then
    perms=""
    [ "${ALLOW_UPLOADS:-no}" = "yes" ] || perms="--remove-perms=u"
    if out=$(python3 -m sogs --add-room "$ROOM_TOKEN" --name "${ROOM_NAME:-$ROOM_TOKEN}" $perms 2>&1); then
        echo "Created room $ROOM_TOKEN"
    else
        case "$out" in
            *"already exists"*) echo "Room $ROOM_TOKEN already exists" ;;
            *) fail "could not create room: $(printf '%s' "$out" | sed -E 's#(postgresql[^:]*://)[^ ]*@#\1***@#g')" ;;
        esac
    fi
    if [ -n "${ADMIN_SESSION_ID:-}" ]; then
        # A typo in the ID should not take the whole server down.
        python3 -m sogs --rooms "$ROOM_TOKEN" --admin --add-moderators "$ADMIN_SESSION_ID" >/dev/null \
            && echo "Admin set for $ROOM_TOKEN" \
            || echo "WARNING: could not set admin, check ADMIN_SESSION_ID" >&2
    fi
fi

# Print the join URL(s). These are public information.
python3 -m sogs -L | grep '^URL:' || echo "No rooms yet: set ROOM_TOKEN and redeploy."

cat > uwsgi.ini <<INI
[uwsgi]
plugins = python3
chdir = $DATA_DIR
http-socket = 0.0.0.0:$PORT
master = true
processes = ${WEB_PROCESSES:-2}
enable-threads = true
manage-script-name = true
mount = /=sogs.web:app
mule = sogs.mule:run
die-on-term = true
need-app = true
log-4xx = true
log-5xx = true
disable-logging = true
INI

echo "Starting SOGS on port $PORT"
exec uwsgi --ini uwsgi.ini
