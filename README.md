# millwright

Infrastructure as code for srv1491903 (Hostinger VPS, 187.124.159.132, Ubuntu 24.04). A rebuild of
the box is a repeatable procedure: Terraform for DNS, SSH key, and post-install script;
`bootstrap.sh` for the base OS; Docker Compose + Caddy for every service; laptop-side scripts for
rebuild and nightly backup. The repo is public so a blank box can clone its own configuration with
no credentials. Secrets live in Dropbox, never here.

| Hostname | Serves |
|---|---|
| vawagners.cloud | static, `sites/vawagners` |
| www.vawagners.cloud | redirect to the apex |
| todo.vawagners.cloud | reverse proxy to todo:8787 |
| exploring-elan.vawagners.cloud | static client `dist`, `/api/*` to myron-api:3001 |
| fiddlesticks.vawagners.cloud | static, `sites/fiddlesticks` (rsynced by the fiddlesticks repo's deploy workflow on every merge to main; not in this repo) |
| empirica.vawagners.cloud | static, `sites/empirica` (rsynced by the empirica repo's deploy workflow on every push to main; not in this repo) |
| tiamat.vawagners.cloud | static, `/var/www/tiamat` (rsync'd by the Tiamat wiki's `deploy.sh`) |
| practice.vawagners.cloud | basic auth or the sign-in cookie, then proxy to practice:8770 (piano practice app; see [Practice](#practice)) |
| gandalf.vawagners.cloud | proxy to gandalf:3000; the app's own accounts (delivered by the gandalf repo's deploy workflow on every push to main; see [Gandalf](#gandalf)) |
| factory.vawagners.cloud | proxy to aint-farm:3000 (the software factory's orchestrator; see [Aint-farm](#aint-farm)) |
| chessalyzer.vawagners.cloud | `/api/*` to chessalyzer-api:3001, the rest to chessalyzer-web:8080 (delivered by the chessalyzer repo's deploy workflow on every push to main; see [Chessalyzer](#chessalyzer)) |

## Layout

```
terraform/        DNS records, SSH key, post-install script (NEVER the VPS subscription)
bootstrap.sh      blank box -> Compose host (4 GB swap, docker, ufw, sshd hardening, clone)
compose.yaml      caddy, todo, myron-api, myron-bot, practice, practice-convert, gandalf, chessalyzer-api, chessalyzer-web, aint-farm; litellm commented out
caddy/Caddyfile   TLS (ACME), static sites, reverse proxies
caddy/practice-signin/  the practice sign-in page (chg-004), mounted into caddy
sites/            vawagners static content; fiddlesticks and empirica are deployed here by their own repos (git-ignored), tiamat lives in its own repo
litellm/          cold storage; every key comes from env
scripts/          rebuild.sh, backup.sh, verify.sh, launchd plist; practice-{backup,restore,auth}.sh; gandalf-deploy.sh and chessalyzer-deploy.sh (those repos' deploy keys' forced commands)
spec/             spec-flow workspace (specs, plans, gates)
```

## Rebuild runbook

1. `scripts/backup.sh` on the laptop — fresh `todo.db` snapshot + Caddy cert volume + the practice
   app's own verified snapshot (`backup/practice/`) + aint-farm's `factory.db` (`backup/aint-farm/`).
   Gandalf is not backed up.
2. `scripts/rebuild.sh` — calls the Hostinger `recreate` endpoint. Free, keeps the IP,
   **wipes the box and deletes Hostinger snapshots**. Needs `HOSTINGER_API_TOKEN`, `VM_ID`,
   `TEMPLATE_ID` (discover with `--list` / `--templates`).
3. `ssh root@187.124.159.132 'bash -s' < bootstrap.sh` (skip if it ran as the post-install script).
4. Deploy myron: `./deploy.sh` in the myron repo (rsync, `--exclude='*.png'` keeps Books off the
   wire — 9.6 GB down to ~200 MB).
5. Deploy todo: push to the deploy remote. Deploy the Tiamat wiki: `./deploy.sh` in the wiki repo
   (`~/Dropbox/andrew/D&D/sessions/Tiamat/wiki`). Deliver practice without starting it:
   `deploy/deploy.sh --rev <reviewed commit> --no-start` in the practice repo (code, private scores,
   MusicXML sidecars).
   Deploy Empirica: `npm run deploy` in the empirica repo (or let its workflow redeploy on the next push to main).
   Deliver aint-farm (it starts; a fresh one holds no data yet), in the aint-farm repo:
   `deploy/deploy.sh --host root@187.124.159.132 --tag <current release tag>`.
6. Copy secret env files from `~/Dropbox/andrew/secrets/millwright/` to `/srv/secrets/` (this includes
   `practice-auth.env`, which caddy refuses to start without, and aint-farm's `aint-farm.env` and
   `aint-farm-github-app.pem`), then
   `chmod 700 /srv/secrets && chmod 600 /srv/secrets/*.env /srv/secrets/*.pem`, and give aint-farm's key to its
   container user: `chown 1000:1000 /srv/secrets/aint-farm-github-app.pem && chmod 400 /srv/secrets/aint-farm-github-app.pem`.
   Add the gandalf and chessalyzer deploy keys' lines to root's `authorized_keys` (see [Gandalf](#gandalf),
   [Chessalyzer](#chessalyzer)), and update both repos' `DEPLOY_KNOWN_HOSTS` if the box's host key changed.
7. Restore data: copy the `todo.db` snapshot into the `todo-data` volume; untar the cert backup
   into the `caddy-data` volume (skips Let's Encrypt reissue — five duplicate certs/week limit).
   Nothing restores `myron-auth` (exploring-elan's logins) — it is deliberately not backed up, so
   recreate accounts by hand: `docker compose exec myron-api npm run users -- add <name>`.
   Practice: `scripts/practice-restore.sh <newest backup/practice/practice-….sqlite>` (laptop; the
   practice service is not running yet), which verifies the pair, imports it and restores it.
   Gandalf: nothing to restore (not backed up, by decision); it starts with an empty database.
8. Gandalf and chessalyzer first: push to main in each repo, or re-run its last deploy workflow (each builds
   and starts its own containers; until it has run there is no `/opt/gandalf/app` or `/opt/chessalyzer/app`,
   so the next command could not build them).
   Then `cd /srv/millwright && docker compose up -d --build` (this also builds practice-convert, which
   downloads the pinned MuseScore AppImage from GitHub).
9. Check each hostname over HTTPS (practice: 401 without credentials, whose body links `/signin`; `/signin` 200; the app with them; gandalf: the sign-in page; `/api/health` answers 200; chessalyzer: the page, and a `QUERY /api/search` answers 200; factory: `/health` answers 200); on the box,
   `ps axww | grep TODO_TOKEN` must find nothing and `pm2`/`nginx`/`ollama` must not exist.

## Nightly backup

`scripts/backup.sh` runs on the laptop at 02:30 under launchd. Install:

```
cp scripts/com.millwright.backup.plist ~/Library/LaunchAgents/
launchctl load ~/Library/LaunchAgents/com.millwright.backup.plist
```

It takes an **atomic** SQLite snapshot inside the container (`sqlite3 ".backup"` — todo runs WAL
mode; a raw copy can tear) plus the Caddy cert volume, into Dropbox. If the laptop is asleep or
the box is down, the night's run silently skips. Old snapshots are pruned by hand.

Practice is different: its server owns its database exclusively for its whole life, so `sqlite3`
cannot touch it. `scripts/practice-backup.sh` asks the running app for its normal verified backup
(`docker exec practice node src/admin.js backup`, a local socket, no credential), copies that finished
snapshot and manifest home, verifies them again (size, sha256, integrity, foreign keys, every table
count) and publishes them into `backup/practice/`, manifest last. Any failure publishes nothing.

Gandalf is not backed up (chg-011, by decision): a rebuild starts it with an empty database.

## todo MCP adapter

The adapter runs by `docker exec` into the todo container, which inherits the container's env —
no token on any command line. `~/.claude.json` needs (this file can't live in the repo):

```json
"todo": {
  "command": "ssh",
  "args": ["-o", "BatchMode=yes", "root@187.124.159.132",
           "docker exec -i todo node src/adapters/mcp/main.ts"]
}
```

## Adding a service

Two files: a service block in `compose.yaml` (no `ports:` — only caddy publishes) and a site block
in `caddy/Caddyfile` (plus a Terraform DNS record if it gets a new hostname). Nothing else.

## Secrets

Values live only in `~/Dropbox/andrew/secrets/millwright/` and on the box in `/srv/secrets/`.
Names, for the grep in `scripts/verify.sh`:

| File | Variables | Used by |
|---|---|---|
| todo.env | `TODO_TOKEN` | todo + MCP adapter |
| myron-bot.env | `DISCORD_BOT_TOKEN`, `OPENROUTER_API_KEY`, `CHANNEL_WHITELIST`, `DM_WHITELIST` | myron bot |
| myron-api.env | (empty today — confirm at cutover) | myron api |
| litellm.env | `LITELLM_MASTER_KEY` | litellm, if ever resurrected (rotate: the old key is burned) |
| hostinger-api-token | `HOSTINGER_API_TOKEN` | rebuild.sh |
| practice-auth.env | `PRACTICE_AUTH_USER`, `PRACTICE_AUTH_HASH` (bcrypt, single-quoted), `PRACTICE_SESSION_SECRET` (64 hex, the sign-in cookie) | caddy, for practice.vawagners.cloud |
| aint-farm.env | `GITHUB_APP_ID`, `GITHUB_WEBHOOK_SECRET`, `GITHUB_PRIVATE_KEY_PATH` (`/run/secrets/github-app.pem`), `FACTORY_SECRET_KEY` (32 bytes base64; seals what `factory.db` stores, signs run-page login cookies), `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET` (the App's OAuth client, for run-page login), `FACTORY_URL` (`https://factory.vawagners.cloud`), `OPERATOR_ISSUE` (`arwagner/aint-farm#14`, where the factory pings the operator) | aint-farm |
| aint-farm-github-app.pem | the GitHub App's private key (a file, mounted read-only at `/run/secrets/github-app.pem`; owned by uid 1000, mode 400, so the container's `node` user can read it) | aint-farm |
| (none) | — | chessalyzer: no secret on the box. Its deploy key's private half is the chessalyzer repo's `DEPLOY_SSH_KEY` secret (GitHub), not in Dropbox |
| (none) | — | gandalf: needs no secret on the box; its accounts live in `gandalf.db`. Its deploy key's private half is the gandalf repo's `DEPLOY_SSH_KEY` secret (GitHub), not in Dropbox |

## Known risks

- **Dropbox compromise = TLS private-key compromise** — the cert backup contains the domain's
  private keys. Mitigation is revoke + reissue, not encryption at rest.
- **The Hostinger account is the root of trust** — its API token can wipe the box. Keep 2FA on.
- **Base images are tag-pinned, not digest-pinned** — pin by digest before this leaves prototype.
- **Dropbox is sync, not backup** — a local delete propagates everywhere.
- **The myron client ships as `dist` only** — a rebuild depends on the laptop's build toolchain.
- **DNS adoption is manual-first**: the provider can't import or update records. Delete all seven
  records in the Hostinger panel (the five above plus the dead `n8n` and `llm` pointers, dropped
  by decision 2026-08-17), then `terraform apply` recreates exactly the five in `dns.tf`.

## Practice

The piano practice app (code in the practice repo; its `docs/DEPLOY.md` is the app-side contract).
One user, one server-owned SQLite schedule used from every computer.

- **Auth**: Caddy `basic_auth` on every path except the sign-in page, or the sign-in cookie (below); the
  user, bcrypt hash and session secret come from `/srv/secrets/practice-auth.env`. Make that file with
  `scripts/practice-auth.sh <user>` (asks for the password, hashes it with Caddy on stdin, writes it
  single-quoted — Compose mangles an unquoted bcrypt hash — and adds a random session secret). The app also
  admits only `Host: practice.vawagners.cloud` and that Origin, and ignores forwarded headers.
- **Network**: `practice` sits only on the internal `practice` network (with caddy); no host port, no route
  out. Its data is the `practice-data` named volume.
- **Scores**: private. `deploy/deploy.sh` in the practice repo rsyncs the `.mscz` files byte-for-byte to
  `/srv/practice/sources` and the laptop-made MusicXML sidecars to `/srv/practice/exports` (no MuseScore on
  the box). Neither is in this repo or any image.
- **One-off commands** (`docker compose run --rm --no-deps practice node src/cli.js …`) only while the
  service is stopped; while it runs they are refused (`DB_IN_USE`).
- **Day boundaries** follow `TZ: America/New_York` in compose.yaml (the box runs UTC).

### Converter (chg-005)

`practice-convert` turns `.mscz` files uploaded to the practice app into MusicXML with MuseScore Studio 4.6.5
(the app never runs MuseScore itself). Its image is built from `convert/` in the practice repo, which
`deploy/deploy.sh` delivers with the app to `/opt/practice/app/convert`; the build downloads the official
AppImage and refuses any bytes but the pinned sha256, so a build needs GitHub reachable.

- **Boxed in**: `network_mode: none`, read-only root, uid 10001, no capabilities, `no-new-privileges`,
  1.5 GB with no swap, 1 CPU, 64 processes, 120 s per batch. No database, practice home, scores or secrets.
- **Spool**: two named volumes. The app writes jobs to `practice-convert-in` (read-only for the converter)
  and collects answers from `practice-convert-out` (contract `practice-convert/1`, `src/convert.js`). Jobs
  are transient and are not backed up.
- **What it refuses**: the app checks each file first. Files saved in MuseScore 4.0–4.5 formats (and pre-3
  or newer than 4.6) are refused with advice to re-save in MuseScore 4.6; 3.x and 4.6 convert exactly as on
  the laptop (practice slice 11, S0: 1133/1133 and 20/20).
- **Idle cost**: a shell loop polling once a second; MuseScore runs only during a job (peak ~130 MB).
- **The existing books** keep their laptop exports (sidecars); the converter is only for uploads.

### Sign-in page (chg-004)

Some web views never show the browser's Basic prompt: the iPad "Web MIDI" apps render the empty 401 as a
blank page. So the practice site also has a sign-in page. Safari and Chrome still prompt and work as before.

- `GET /signin` is the only public path: a form (`caddy/practice-signin/signin.html`, mounted read-only).
- The form sends the typed user and password as the `Authorization` header of one `POST /signin/check`.
  Caddy's `basic_auth` checks them exactly as the prompt would; only then does Caddy set
  `practice_session=<PRACTICE_SESSION_SECRET>; Secure; HttpOnly; SameSite=Lax`, for a year. The `route` around
  that handler must stay: Caddy's default order would set the cookie before checking the password.
- A request whose cookie equals the secret goes to the app; so does one that passes basic auth. The app sees
  neither the cookie nor the `Authorization` header. Anything else gets 401 with `WWW-Authenticate` (browsers
  prompt) and a body that sends a web view to `/signin`.
- If the secret is missing or not 64 hex, the cookie admits nobody (basic auth still works).
- One secret for every device, so there is no per-device sign-out.
  **Rotating the secret signs out every device** (they get the sign-in page or the prompt again).

Apply (once; then a normal Millwright deploy):
1. Laptop: `scripts/practice-auth.sh --session-secret` adds the secret to
   `~/Dropbox/andrew/secrets/millwright/practice-auth.env`, keeping the user and hash lines.
2. Copy that file to `/srv/secrets/practice-auth.env` on the box, `chmod 600` (as runbook step 6).
3. Push, then on the box `cd /srv/millwright && git pull --ff-only && docker compose up -d caddy`. caddy is
   recreated (new env value and mount): every site pauses for a few seconds. Do it while no practice Session
   is open.
4. Check: no credentials → 401 whose body links `/signin`; `/signin` → 200; a wrong password on
   `/signin/check` → 401 and no `Set-Cookie`; a made-up cookie → 401; the other sites unchanged. Then sign in
   in a browser and in the iPad app.

Rollback: on the box `cd /srv/millwright && git checkout <previous commit> && docker compose up -d caddy`
(basic auth only, as before; the iPad app is blank again), then revert the merge on main, push, and
`git checkout main && git pull --ff-only` on the box. The extra line in `practice-auth.env` is harmless to
the old Caddyfile.

Rotate (sign every device out): `scripts/practice-auth.sh --rotate-session-secret`, copy the file to the
box as in step 2, then `docker compose up -d caddy`.

### Moving the schedule from the laptop (cutover)

The practice service is never started before this: at go-live only caddy is (re)started, so no empty
second database can be created on the server.

1. Laptop: stop the local app (close its window), then
   `node src/cli.js retire --to https://practice.vawagners.cloud` in the practice repo. It refuses while a
   Session is open, takes a final verified backup (`kind: final`) and retires the home: from then on the
   laptop app refuses to open it (`HOME_RETIRED`), so two schedules cannot diverge.
2. `scripts/practice-restore.sh <practice home>/backups/<final snapshot>.sqlite` (service stopped). It
   stages the pair in a fresh folder on the box and the app's `import-backup` publishes it (never over a
   different same-named pair) and restores it.
3. On the box: `docker compose run --rm --no-deps practice node src/cli.js scan` — expect every Exercise
   present, `exported: 0` and no changes (the scores and sidecars match the stored revisions).
4. `docker compose up -d practice`, then sign in at https://practice.vawagners.cloud from each computer.

### Rollback (back to the laptop)

`scripts/practice-rollback.sh` (laptop), at any point after step 1. It first writes a record (revisions of
this checkout, the practice commit on the box and the laptop checkout, the retirement note, whether the
service ran), stops the service, then decides from the data which copy is authoritative:

- the server is provably empty — no pointer, a complete walk of the whole home (every file, any name — SQLite recognised by its header —
  no symlink, special or unreadable entry), no `data/` folder (every first run, selection or restore makes one,
  even for a database kept outside the home), no file but the ownership lock/note files and the laptop's own
  final pair byte-identical, the practice service container never created on the box, and no server snapshot
  made after the retirement in the laptop's backup folder — or its verified backup
  equals the laptop's final backup in history AND music identity (`compare-history`: same) → the laptop: it
  is unretired as it was;
- the server's verified backup extends the final backup (every laptop row, revision and Exercise identity
  unchanged, plus Reviews etc. made there) → the server: its backup is imported into the laptop home and
  restored, then the home is unretired;
- anything else → STOP, nothing on the laptop changes and it stays retired: no (or an unreadable) pointer
  with any evidence that history may exist — a database under any name or path, `data/`, symlinks or
  unreadable parts, a service that has run, a later server snapshot — or diverged histories or music, or
  anything unreadable. Recovery: on the box find the database the service last used and select it with
  `practice use-db <file>` (the server then has a pointer again), and rerun; the rollback never guesses.

The server stays stopped afterwards; it is the record, not a second schedule.

## Gandalf

Gandalf (chg-011), a Fastify + React app (code in the gandalf repo, github.com/arwagner/gandalf). The image
builds on the box from that repo's own multi-stage Dockerfile.

- **Auth**: the app's own email/password accounts, stored in its SQLite database. Caddy adds TLS and HSTS
  only. `NODE_ENV: production` makes the session cookie Secure; `TRUST_PROXY: "1"` makes the client address
  the real one behind caddy (exactly one proxy).
- **Network**: caddy reaches `gandalf` on the internal `gandalf` network; no host port. Its route out (the AI
  provider's API) is its own `gandalf-out` network, which no other service joins, so it can't reach the
  others (chg-012).
- **Data**: the `gandalf-db` volume, mounted at `/data`, holds `gandalf.db` (`DATABASE_PATH`). Not backed
  up, by decision: a rebuild or a lost volume starts it empty.
- **Memory**: 512 MB with no swap, one CPU.

### Delivery

The gandalf repo's `.github/workflows/deploy.yml` deploys every push to main:

```
git archive --format=tar <sha> | ssh -i key root@187.124.159.132 deploy <sha>
```

The key is locked to one command, `scripts/gandalf-deploy.sh` in this repo, which accepts only
`deploy <40-hex sha>` and reads the tar on stdin. Under a lock (`/opt/gandalf/deploy.lock`) it unpacks the
tar into `/opt/gandalf/releases/<sha>` (reusing it if it is already there), points `/opt/gandalf/app` at
it, runs `docker compose up -d --build gandalf` and waits up to about 60 s for `/api/health`. If the build
or the health check fails it points `app` back at the previous release, rebuilds and starts that, and the
workflow fails. Every deploy is a line in `/opt/gandalf/deploys.log` (`ok`, `failed` or `rolled back`); the
5 newest releases are kept. To redeploy, re-run the workflow; to go back by hand, revert on main and push.

Install the key (once, and again after a rebuild):

- `DEPLOY_SSH_KEY`: the private half of the deploy key, a secret in the gandalf repo. Its public half is in
  root's `~/.ssh/authorized_keys` on the box, locked to the deploy script:
  `command="/srv/millwright/scripts/gandalf-deploy.sh",restrict ssh-ed25519 ... gandalf-deploy`.
- `DEPLOY_KNOWN_HOSTS`: the box's host keys, from `ssh-keyscan 187.124.159.132`.

## Chessalyzer

Chessalyzer (chg-013), a tool for studying chess search algorithms (code in the chessalyzer repo,
github.com/arwagner/chessalyzer). Two images build on the box from that repo's one `Dockerfile`: target
`api` (the Node server, which runs searches) and target `web` (the built Vite UI behind `caddy file-server`).

- **Auth**: none; the site is public. Caddy adds TLS and HSTS only.
- **Routing**: one origin for the browser: Caddy sends `/api/*` to `chessalyzer-api:3001` and everything else
  to `chessalyzer-web:8080`.
- **Network**: both containers are on the internal `chessalyzer` network only (with caddy): no host port,
  no route out. Neither needs one.
- **Data**: none. Nothing to back up.
- **Limits**: a search can use one CPU for up to its 5 s budget, so the api is capped at one CPU and
  256 MB (no swap); web at a quarter CPU and 64 MB.

### Delivery

The chessalyzer repo's `.github/workflows/deploy.yml` runs its checks and then deploys every push to main,
exactly as gandalf's does:

```
git archive --format=tar <sha> | ssh -i key root@187.124.159.132 deploy <sha>
```

The key is locked to `scripts/chessalyzer-deploy.sh`, a copy of `gandalf-deploy.sh` (keep the two in step)
with its own root, `/opt/chessalyzer` (`releases/<sha>`, the `app` symlink, `deploy.lock`, `deploys.log`).
It runs `docker compose up -d --build chessalyzer-api chessalyzer-web` and is healthy when the api answers a
1 ms search and the page loads from web; otherwise it rolls back to the previous release. To redeploy, re-run
the workflow; to go back by hand, revert on main and push.

Install the key (once, and again after a rebuild):

- `DEPLOY_SSH_KEY`: the private half of the deploy key, a secret in the chessalyzer repo. Its public half is
  in root's `~/.ssh/authorized_keys` on the box, locked to the deploy script:
  `command="/srv/millwright/scripts/chessalyzer-deploy.sh",restrict ssh-ed25519 ... chessalyzer-deploy`.
- `DEPLOY_KNOWN_HOSTS`: the box's host keys, from `ssh-keyscan 187.124.159.132`.

## Aint-farm

The software factory's orchestrator (code in the aint-farm repo; delivered by its `deploy/deploy.sh`).
GitHub App webhooks arrive at https://factory.vawagners.cloud.

- **Network**: the default network, because it calls GitHub's API. No host port.
- **Data**: the `aint-farm-data` volume holds `factory.db` (SQLite, WAL): the installation allowlist, runs,
  and agent credentials and project secrets sealed with `FACTORY_SECRET_KEY`. Backed up nightly through the
  app (chg-009): `scripts/aint-farm-backup.sh` asks it for an online snapshot, streams it home and checks
  it into `backup/aint-farm/`. The key is in `aint-farm.env` in the same Dropbox folder, so the backup is
  only as private as that folder.
- **Secrets** (chg-008): the GitHub App's id, webhook secret and key path come from
  `/srv/secrets/aint-farm.env`; the App's private key is `/srv/secrets/aint-farm-github-app.pem`, mounted
  read-only at `/run/secrets/github-app.pem`. Both must exist before `docker compose up`: the env file is
  required, and a missing bind source turns into an empty directory. Agent credentials and project secrets
  are stored encrypted in `factory.db`, under `FACTORY_SECRET_KEY` (chg-009) from the same env file.
- **Runs** (chg-009): each agent run is its own `docker run --rm` container, started through the host's
  Docker socket (mounted into aint-farm, with the docker group, gid 988): 1 CPU / 2.5 GB each, at most 2 at
  once, nothing mounted, labelled `aint-farm.run`. They are jobs, not services: Compose doesn't manage them,
  and aint-farm removes any left over when it starts. The socket is root-equivalent, an accepted risk in
  aint-farm's design.
- **Memory**: the orchestrator 512 MB, half a CPU; runs as above.
- **Admin**: `ssh root@187.124.159.132 docker exec aint-farm factory <command>` (`factory help` lists them).

### Delivery and rollback

Only tagged releases are deployed. In the aint-farm repo, after tagging and pushing:

```
deploy/deploy.sh --host root@187.124.159.132 --tag v0.1.0
```

It unpacks `git archive <tag>` into `/opt/aint-farm/releases/<tag>`, takes an online snapshot of
`factory.db` (`factory backup`, into `/data/backups/`), points `/opt/aint-farm/app` at the release, logs it in
`/opt/aint-farm/deploys.log`, then `docker compose up -d --build aint-farm` and waits for `/health`.

Rollback undoes the last deploy, one step only:

```
deploy/deploy.sh --host root@187.124.159.132 --rollback
```

It stops the service, puts the snapshot taken before that deploy back as `factory.db` (the replaced one is
kept beside it as `factory.db.rolled-back-<UTC>`), points `app` at the previous release and starts it.
Anything written since that deploy is in the kept file, not the live database.
`deploy/rehearse.sh` in the aint-farm repo runs deploy, deploy and rollback against local Docker.

## Swap (chg-007)

`bootstrap.sh` makes a 4 GB `/swapfile` (once, and in `/etc/fstab`). Every capped container sets
`memswap_limit` equal to `mem_limit`, so none of them swaps; the swap is for the uncapped services and the
box itself, so a burst slows down instead of being killed. On the live box, apply it once by running
`bootstrap.sh` again over SSH (it is idempotent), or the swap block alone.
