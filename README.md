# Free Session Community server (session-pysogs)

**Cost:** free, no credit card. **Stack:** Render (runs the server) + Supabase (database) + UptimeRobot (keeps it awake).

## Why not Koyeb + Neon?
- **Koyeb:** new accounts need a paid plan since February 2026, and its free instance sleeps after 1 hour without traffic.
- **Neon:** the server queries the database every 10 seconds, so Neon never sleeps. Running all month at 0.25 CU is about 180 CU-hours; the free plan gives 100.

## What survives a restart
| Data | Survives? |
|---|---|
| Rooms, users, messages, admins, bans | Yes (database) |
| Server address and public key | Yes (`SOGS_PRIVATE_KEY`) |
| **Uploaded files, images, room icon** | **No** (stored on the server's temporary disk) |

Because of this, uploads are turned **off** in the room created for you.

## Files
```
Dockerfile          builds the server
entrypoint.sh       reads your settings and starts it
sogs.ini.example    reference only; do not edit or add passwords
README.md           this guide
.gitignore          keeps secrets out of GitHub
.gitattributes      keeps Linux line endings on Windows
```

## Step 1: Make your server key
Open **PowerShell** and paste:
```powershell
$b = New-Object byte[] 32
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
-join ($b | ForEach-Object { $_.ToString('x2') })
```
Save the 64 characters in a password manager. **If you lose or change this key, your community link changes and members must rejoin.**

## Step 2: Database (Supabase)
1. Sign up at https://supabase.com and click **New project**.
2. Region: the closest to you (for India, **Singapore** or **Mumbai**).
3. Database password: use a long one with **letters and numbers only**. Save it.
4. When the project is ready, click **Connect** (top of the page) and choose **Session pooler**. Do not use "Direct connection" or "Transaction pooler".
5. Copy the URL and replace `[YOUR-PASSWORD]` with your password. It looks like:
   `postgresql://postgres.abcd:PASSWORD@aws-0-REGION.pooler.supabase.com:5432/postgres`
6. **Important:** in the project settings, find **Data API** and turn it **off**. This server does not use it, and leaving it on could expose its tables to anyone holding your project's public API key.

## Step 3: Put the files on GitHub (no Git needed)
1. Unzip `sogs-deploy.zip`.
2. Sign in at https://github.com, click **+** > **New repository**, name it `sogs-server`, choose **Private**, click **Create repository**.
3. Click **uploading an existing file**.
4. Open the unzipped folder, select **all files** (Ctrl+A), drag them into the page, click **Commit changes**.
5. Check that `Dockerfile` is at the top level, not inside a folder.

## Step 4: Deploy on Render
1. Sign up at https://render.com with GitHub.
2. **New** > **Web Service** > pick `sogs-server`.
3. Set:
   - Language: **Docker**
   - Region: **Singapore** if your database is in Asia
   - Instance type: **Free**
   - Health Check Path (under Advanced): `/`
4. Add these **Environment Variables**:

| Name | Value | Secret? | Required |
|---|---|---|---|
| `DATABASE_URL` | URL from Step 2 | **SECRET** | Yes |
| `SOGS_PRIVATE_KEY` | 64 characters from Step 1 | **SECRET** | Yes |
| `ROOM_TOKEN` | e.g. `lobby` (letters, numbers, `-`, `_`) | No | Yes, for your first room |
| `ROOM_NAME` | e.g. `My Community` | No | No |
| `ADMIN_SESSION_ID` | your Session Account ID (starts with `05`, 66 characters) | Keep private | No |

Optional:

| Name | Default | Meaning |
|---|---|---|
| `BASE_URL` | Render's address | Set only for a custom domain |
| `ALLOW_UPLOADS` | `no` | `yes` allows files (they vanish on restart). Applies only when a room is first created |
| `UPLOAD_EXPIRY_DAYS` | `15` | How long uploads are kept |
| `LOG_LEVEL` | `WARNING` | Avoid `DEBUG`: it can log your database password |
| `WEB_PROCESSES` | `2` | Use `1` if Render reports out of memory |
| `DB_SSLMODE` | `require` | Used if the URL has no `sslmode` |

`PORT` is set by Render automatically. Never put secrets in GitHub.

5. Click **Deploy** and watch **Logs**. Success looks like:
```
Created room lobby
Admin set for lobby
URL: https://sogs-server-xxxx.onrender.com/lobby?public_key=....
Starting SOGS on port 10000
```

## Step 5: Verify and join
1. Open `https://YOUR-APP.onrender.com/` in a browser. You should see your room.
2. Open `https://YOUR-APP.onrender.com/r/lobby/` for the join link and **QR code**.
3. In Session: start a new conversation > **Join Community** > paste the full link (including `?public_key=`) or scan the QR.
4. Send a message. In Render click **Manual Deploy** > **Deploy latest commit**, then check the message is still there.

## Step 6: Keep it awake
Render's free service sleeps after 15 idle minutes and takes about a minute to wake.
1. Sign up at https://uptimerobot.com (free).
2. Add an **HTTP(s)** monitor for `https://YOUR-APP.onrender.com/` every **5 minutes**.

Limits: 750 free hours a month covers **one** service all month. Render can still restart it at any time, and it has monthly bandwidth limits. Render says free instances are not for production use.

## Managing rooms later
Render's free plan has no shell, so:
- **Add a room:** change `ROOM_TOKEN` and `ROOM_NAME`, save, redeploy. Old rooms stay.
- **Moderate:** use the Session app with your admin account.
- Renaming via `ROOM_NAME` does not change an existing room. Removing `ADMIN_SESSION_ID` does not remove the admin.

If you have a shell (paid plan or your own Docker host):
```sh
export SOGS_CONFIG=/data/sogs.ini
python3 -m sogs --add-room TOKEN --name "Room name"
python3 -m sogs --rooms TOKEN --admin --add-moderators 05...
python3 -m sogs -L -v
```

## Using Koyeb instead (only if you already have access, or pay)
Create a **Web Service** from this repo with the **Dockerfile** builder. Set exposed port `8000` (HTTP), env var `PORT=8000`, HTTP health check on `/`, and the same variables as above. Set `BASE_URL=https://YOUR-APP.koyeb.app` after you know the address, then redeploy.

## Troubleshooting

**Database**
| Message | Fix |
|---|---|
| `password authentication failed` | Retype the password. Symbols must be URL-encoded (`@` = `%40`, `#` = `%23`), so letters and numbers are easiest |
| `Network is unreachable` or an IPv6 address | You used the direct connection. Use **Session pooler** |
| `SSL` errors | End the URL with `?sslmode=require` |
| `DATABASE_URL must start with postgresql://` | Paste only the URL, not a `psql` command |
| Worked before, now fails | Supabase project paused (happens after a week idle): resume it in the dashboard |
| Too many connections | Set `WEB_PROCESSES=1`; use the session pooler |

**Address / HTTPS**
| Problem | Fix |
|---|---|
| Join link shows the wrong domain or `http://` | Set `BASE_URL=https://exact-domain` (no room name) and redeploy. `sogs.ini` is rebuilt on every start |
| Session says it cannot join | Paste the whole link; open the site in a browser first to wake it |
| Link stopped working | `SOGS_PRIVATE_KEY` or the domain changed |

**Start-up**
| Problem | Fix |
|---|---|
| "No open ports detected" | Read the log line above it; usually a missing variable or database error. Do not hardcode a port |
| Build fails at `apt-get` | The Session package server is unreachable or renamed a package. Retry, then check https://deb.oxen.io |
| First visit takes a minute | It was asleep: check the UptimeRobot monitor |
| `exec format error` / `not found` for entrypoint | Re-upload the original files |

## Verify these if something does not match
- **Not tested:** the Docker image build itself. The start script was tested on Ubuntu with stand-ins for the Session libraries (no real Session app connection).
- Session apt packages for Debian trixie, especially `python3-session-util`.
- The pinned `session-pysogs` commit (`SOGS_REF` in the Dockerfile) is from the development branch.
- Menu names on Supabase, Render, UptimeRobot, Koyeb and Session, and free-plan limits, can change.
- Koyeb port and health-check settings have not been tried.
