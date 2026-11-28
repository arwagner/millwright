# Proposal: vps-rebuild / chg-013 — serve chessalyzer at chessalyzer.vawagners.cloud

**Trigger:** Andrew wants chessalyzer (github.com/arwagner/chessalyzer, a TypeScript tool for studying chess
search algorithms: a Node API plus a Vite + React UI) deployed from main on every update. An approved
capability change, not a defect.

**Summary:** One new hostname. Delivery copies Gandalf's (chg-011): the chessalyzer repo's
`.github/workflows/deploy.yml` runs its checks, then pipes `git archive <sha>` over an SSH key whose
`authorized_keys` line forces `scripts/chessalyzer-deploy.sh` (a copy of `gandalf-deploy.sh` with
chessalyzer's root, services and health checks). Two containers build from the repo's one `Dockerfile`:
`chessalyzer-api` (target `api`, port 3001) and `chessalyzer-web` (target `web`, `caddy file-server` on
8080). Caddy sends `/api/*` to the api and the rest to web, both on a new internal-only `chessalyzer`
network. No accounts, no data, no secret on the box, nothing to back up.

## Blast radius
- Requirements affected: AC-2 (eleven records), AC-4 (service set), AC-5 (ten hostnames), AC-13 (caddy's networks), AC-9 (runbook
  steps 6, 8, 9). New AC-30 (services, network, site) and AC-31 (deploy script). Gandalf's ACs unchanged.
- product-global: DNS set and hostname map gain chessalyzer (edited on main with this change).
- Public and unauthenticated: anyone can run searches, at most one CPU's worth (the api's cap).
- Live effects when applied (each behind its own approval): one DNS record (`terraform apply`); `git pull` on
  the box and recreating caddy (it joins the new network; every site pauses a few seconds); the deploy key's
  line in root's `authorized_keys` and the chessalyzer repo's `DEPLOY_SSH_KEY` and `DEPLOY_KNOWN_HOSTS`
  secrets; the first deploy from the chessalyzer repo.

## Status
- [x] implemented & verified offline (verify.sh)
- [x] live: DNS, pull + recreate caddy, deploy key and secrets, first deploy (2026-11-28)
- [ ] folded into the feature's spec.md (after review)
