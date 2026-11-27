# Proposal: vps-rebuild / chg-011 — replace Gandalf with the new app, delivered by the gandalf repo's deploy workflow

**Trigger:** Andrew is retiring the old Gandalf app (chg-006: GM/Player app, AI runner pairing, ~6 GB of
image files) for a new one in the same repo (github.com/arwagner/gandalf): a Fastify + React app with its
own email/password accounts in SQLite. He decided that its data needs no backup. An approved capability
change, not a defect.

**Summary:** Same hostname, same container name, same internal-only network and Caddy block. The gandalf
service gets the new app's environment (`NODE_ENV`, `HOST`, `PORT`, `DATABASE_PATH`, `TRUST_PROXY`), a new
`gandalf-db` volume at `/data`, and 512 MB. Delivery moves to the gandalf repo's
`.github/workflows/deploy.yml`, which on every push to main pipes `git archive <sha>` over an SSH key whose
`authorized_keys` line forces `scripts/gandalf-deploy.sh`. That script accepts only `deploy <40-hex sha>`,
unpacks the release, switches `/opt/gandalf/app`, rebuilds, health-checks and rolls back on failure.
Gandalf leaves the nightly backup; `gandalf-backup.sh`, `gandalf-restore.sh` and the cutover and
rollback-to-the-Mac runbook are removed.

## Blast radius
- Requirements affected: AC-7 (backup no longer covers Gandalf), AC-9 (runbook steps 1, 5, 6, 7, 8, 9),
  AC-19 (service shape), AC-21 (no Gandalf backup), AC-22 (README section), AC-27 (aint-farm runs after
  practice). New AC-29. AC-2, AC-4, AC-5, AC-8, AC-13 and AC-20 unchanged.
- product-global: the privacy line (Gandalf not backed up) and the hostname map (delivery) change; edited
  on main with this change.
- Data: the new app starts with an empty database. Nothing of the old app's data is kept.
- Memory: gandalf's cap drops from 2560m to 512m.
- Live effects when applied (each behind its own approval): `git pull` on the box; the deploy key's line in
  root's `authorized_keys` and the gandalf repo's `DEPLOY_SSH_KEY` and `DEPLOY_KNOWN_HOSTS` secrets; the
  first deploy from the gandalf repo (creates the `gandalf-db` volume and starts the new container).
  Caddy is not recreated (its block and networks are unchanged).

## Status
- [x] implemented & verified offline (verify.sh)
- [x] live: old gandalf container stopped and removed, `millwright_gandalf-data` volume deleted (2026-11-27)
- [ ] live: pull on the box, install the deploy key and the gandalf repo's secrets, first deploy
- [ ] folded into the feature's spec.md (after review)
