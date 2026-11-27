# Proposal: vps-rebuild / chg-012 — give Gandalf a route out

**Trigger:** the new Gandalf (chg-011) is an AI assistant for running tabletop games and will call an AI
provider's API. Its only network, `gandalf`, is internal: no route out. That was right for the old app,
whose AI ran on the GM's machine and connected in; it is wrong for this one. An approved capability change.

**Summary:** a new network, `gandalf-out` (not internal), attached to gandalf only. Gandalf can reach the
internet; no other service shares the network, so it still can't reach todo, aint-farm, practice or the
others. Caddy keeps reaching it on the internal `gandalf` network. No new secret yet (the API key arrives
with the app's first AI feature).

## Blast radius
- Requirements affected: AC-19 (gandalf's networks). product-global: the gandalf hostname line.
- Live effects when applied: `git pull` on the box, `docker compose up -d gandalf` (recreates the gandalf
  container; a few seconds of 502 on gandalf.vawagners.cloud). No other service restarts.

## Status
- [x] implemented & verified offline (verify.sh)
- [x] live: pull, recreate gandalf, check it reaches the internet (2026-11-27: api.anthropic.com answers; todo does not resolve)
- [ ] folded into the feature's spec.md (after review)
