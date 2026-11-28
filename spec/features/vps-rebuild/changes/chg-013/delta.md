# Delta: vps-rebuild / chg-013 — serve chessalyzer at chessalyzer.vawagners.cloud

## ADDED
- **AC-30.** Services `chessalyzer-api` and `chessalyzer-web`, both built from `/opt/chessalyzer/app` (targets
  `api` and `web`), container names equal to the service names, `restart: unless-stopped`, no ports, no
  `env_file`, no volumes, attached only to the network `chessalyzer` (internal: true), which no service but
  caddy and these two joins. The api: `init`, environment exactly `NODE_ENV=production`, `HOST=0.0.0.0`,
  `PORT=3001`, `expose: ["3001"]`, 256m with equal `memswap_limit`, `cpus` 1.0. Web: `expose: ["8080"]`,
  64m with equal `memswap_limit`, `cpus` 0.25. The Caddy block `chessalyzer.vawagners.cloud` sets HSTS,
  sends `/api/*` to `chessalyzer-api:3001` and everything else to `chessalyzer-web:8080`, with no auth and
  no header rewriting. README has a `## Chessalyzer` section covering auth, routing, network, data, limits,
  delivery and the deploy key.
- **AC-31.** `scripts/chessalyzer-deploy.sh` (executable, passes `bash -n` and shellcheck) behaves as AC-29's
  script does, with root `/opt/chessalyzer`, `docker compose -f /srv/millwright/compose.yaml up -d --build
  chessalyzer-api chessalyzer-web`, and health = a `QUERY /api/search` (1 ms, random) answered ok inside
  chessalyzer-api and `GET /` from `chessalyzer-web:8080` answered ok from it. It is the forced command of the
  chessalyzer repo's deploy key
  (`command="/srv/millwright/scripts/chessalyzer-deploy.sh",restrict ssh-ed25519 ... chessalyzer-deploy`).

## MODIFIED
- **AC-2** — Was: ten records. Now: eleven, adding `chessalyzer`.
- **AC-4** — Was: eight services. Now: ten, adding `chessalyzer-api` and `chessalyzer-web`.
- **AC-5** — Was: nine hostnames. Now: ten, adding `chessalyzer.vawagners.cloud`.
- **AC-13** — caddy's networks gain `chessalyzer`.
- **AC-9** — Still nine steps. Step 6 also installs chessalyzer's deploy key, step 8 also delivers chessalyzer
  before `docker compose up -d --build`, step 9 also checks the page and a search.
- **product-global** — the DNS set and the hostname map gain chessalyzer.

## REMOVED
- Nothing.
