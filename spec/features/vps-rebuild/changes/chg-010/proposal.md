# Proposal: vps-rebuild / chg-010 — serve Empirica at empirica.vawagners.cloud

**Trigger:** Empirica (Andrew's virtual science lab, its own repo, a static Vite build) needs a public home.
An approved capability change, not a defect.

**Summary:** One new static hostname, built exactly like fiddlesticks: the empirica repo's deploy workflow (every push to main, `npm run deploy`)
rsyncs `dist/` into `/srv/millwright/sites/empirica` (git-ignored here), which caddy already mounts
read-only via `./sites`. No compose change, no container, no secret, no data to back up.

## Blast radius
- Requirements affected: AC-2 (ten records), AC-5 (nine hostnames). New AC-28.
- product-global: DNS set and hostname map gain empirica (edited on main with this change).
- Live effects when applied (each behind its own approval): one DNS record; `git pull` on the box and a caddy
  restart (a reload would read the old Caddyfile inode): every site pauses a few seconds; first deploy from
  the empirica repo.

## Status
- [x] implemented & verified offline (verify.sh)
- [ ] live: DNS, pull + restart caddy, first deploy
- [ ] folded into the feature's spec.md (after review)
