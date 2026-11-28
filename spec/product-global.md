# Product-global — millwright

## Vision
One public repository rebuilds the whole VPS: Terraform for DNS/SSH/post-install, `bootstrap.sh`
for the base box, Docker Compose + Caddy for every service, laptop-side scripts for rebuild and
nightly backup.

## Glossary
- **rebuild** — the full procedure: laptop backup, Hostinger `recreate` call, `bootstrap.sh`,
  source deploys, secret copy, data restore, `docker compose up -d --build`, hostname checks.
- **recreate endpoint** — the Hostinger API call that reinstalls the existing VPS subscription from
  a template. Free, keeps the subscription and the IP address, deletes Hostinger snapshots.
- **cold storage** — configuration kept in the repo for a service that does not run (litellm).
- **the box** — srv1491903, Hostinger VPS at 187.124.159.132, Ubuntu 24.04.

## Global non-functional requirements
- Performance: none (prototype).
- Security: only ports 80/443 (Caddy) and SSH answer from the internet; no secret appears in the
  repository, in an image, or on a process command line.
- Accessibility: none (prototype).
- Reliability / availability: every service returns after a reboot without manual steps; a rebuild
  restores every service on the same IP; downtime during a scheduled rebuild is acceptable.
- Privacy / data handling: `todo.db` is backed up nightly via an atomic SQLite `.backup` inside the
  container (never a raw copy of a live WAL database), landing in Dropbox with the Caddy
  certificate volume. The practice app's database (chg-003) is owned exclusively by its running
  server, so it is backed up nightly by that server's own verified backup, requested over its
  in-container socket, copied home and verified again before it lands in Dropbox (never `sqlite3`,
  never a copy of the live file). Practice scores and their MusicXML are private: delivered to the
  box over SSH, never in this repository or an image.
  Gandalf's database (chg-011) is deliberately not backed up: a rebuild or a lost volume starts it
  empty.

## Product invariants
- The IP address 187.124.159.132 does not change across rebuilds.
- Terraform owns every DNS record for vawagners.cloud; nothing else creates or edits them. The
  record set (reconciled against the Hostinger panel 2026-08-17): A records at the apex, todo,
  exploring-elan, fiddlesticks, tiamat (chg-002), practice (chg-003), gandalf (chg-006), factory (chg-007), empirica (chg-010) and chessalyzer (chg-013), plus www (currently a
  CNAME to the apex). The panel's two
  extra records, n8n and llm, point at the box with nothing behind them — Andrew approved dropping
  both at the DNS adoption, so they are deleted and not recreated.
- Docker Compose is the only process manager on the box — no systemd app units, no PM2. The one
  exception is jobs, not services: aint-farm's agent runs, each a `docker run --rm` container it starts
  through the Docker socket and removes when the run ends (chg-009).
- Each hostname serves exactly its assigned target: vawagners.cloud (static), todo.vawagners.cloud
  (proxy to todo:8787), exploring-elan.vawagners.cloud (static client + /api/* to myron-api:3001),
  fiddlesticks.vawagners.cloud (static), tiamat.vawagners.cloud (static, from the host path
  `/var/www/tiamat`, delivered by the Tiamat wiki's `deploy.sh`), practice.vawagners.cloud (Caddy
  basic auth, then proxy to practice:8770 on an internal-only network; chg-003), gandalf.vawagners.cloud
  (proxy to gandalf:3000 on an internal-only network, with its own route out on `gandalf-out` (chg-012); the app's own accounts; delivered by the gandalf
  repo's deploy workflow through a forced-command key; chg-006, chg-011),
  factory.vawagners.cloud (proxy to aint-farm:3000; GitHub App webhooks verified by the app; chg-007),
  empirica.vawagners.cloud (static, `sites/empirica`, delivered by the empirica repo's deploy; chg-010),
  chessalyzer.vawagners.cloud (`/api/*` to chessalyzer-api:3001, the rest to chessalyzer-web:8080, both on
  an internal-only network; no accounts, no data; delivered by the chessalyzer repo's deploy workflow
  through a forced-command key; chg-013).
- A blank box can clone millwright without any credential.

## Cross-cutting constraints
- Provider `hostinger/hostinger = 0.1.22` limits on `hostinger_dns_record`: no import, no in-place
  update (every field ForceNew), `overwrite: false` hardcoded — adopting existing records requires
  deleting them in the panel first.
- Let's Encrypt issues at most five duplicate certificates per week — the certificate volume backup
  exists to keep rebuild tests under this limit.
- Box hardware: 2 cores, 7.8 GB RAM, 96 GB disk, 4 GB swap (chg-007) that no capped container may use
  (memswap_limit = mem_limit). Nothing scheduled on the box may assume more.
- Billing is annual; destroying the subscription forfeits prepaid months and the IP address.
