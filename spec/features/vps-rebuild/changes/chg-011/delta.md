# Delta: vps-rebuild / chg-011 — replace Gandalf with the new app

## ADDED
- **AC-29.** `scripts/gandalf-deploy.sh` (executable, passes `bash -n` and shellcheck) is the forced
  command of the gandalf repo's deploy key
  (`command="/srv/millwright/scripts/gandalf-deploy.sh",restrict ssh-ed25519 ... gandalf-deploy`). It
  accepts only `SSH_ORIGINAL_COMMAND` matching `^deploy [0-9a-f]{40}$` and exits 2 on anything else,
  before touching any file. Under `flock` on `/opt/gandalf/deploy.lock` it unpacks the tar on stdin into
  `/opt/gandalf/releases/<sha>` through a temp dir and `mv` (an existing release is reused after stdin is
  drained), remembers the previous `/opt/gandalf/app` target, switches the symlink atomically
  (`ln -sfn` to a temp name, `mv -T`), runs `docker compose -f /srv/millwright/compose.yaml up -d --build
  gandalf` and waits up to ~60 s for `/api/health` inside the container. On a build or health failure it
  points `app` back at the previous release, rebuilds and starts it, and exits 1 (exits 1 also when there is
  none). Each deploy appends `<UTC time> <sha> ok|failed|rolled back` to `/opt/gandalf/deploys.log`; after a
  success it keeps the 5 newest releases by mtime, never removing the current or previous one. Progress
  goes to stdout; it prints no env or secret.

## MODIFIED
- **AC-19** — Was: the old app's environment (`PUBLIC_ORIGIN`, `COOKIE_SECURE`, `TRUST_PROXY`,
  `GANDALF_AI_PROVIDER`, `IMPORT_RUNNING`), volume `gandalf-data`, 2560m. Now: exactly `NODE_ENV=production`,
  `HOST=0.0.0.0`, `PORT=3000`, `DATABASE_PATH=/data/gandalf.db`, `TRUST_PROXY=1`; the only mount is the named
  volume `gandalf-db` at `/data` (`gandalf-data` is no longer declared); `expose: ["3000"]`; `mem_limit`
  512m with `memswap_limit` equal, `cpus` 1.0. Container name, build context, restart, init, no ports, the
  internal-only `gandalf` network and no `env_file` are unchanged.
- **AC-21** — Was: Gandalf's backup through the app and its restore script. Now: Gandalf is not backed up,
  by decision. `scripts/gandalf-backup.sh` and `scripts/gandalf-restore.sh` do not exist and
  `scripts/backup.sh` does not mention Gandalf.
- **AC-22** — Was: README covers delivery by `deploy/deploy.sh`, backup, restore, the cutover from the Mac,
  the runner re-pair and the rollback. Now: README's Gandalf section covers auth (the app's own accounts),
  network, data (`gandalf-db`, not backed up), delivery by the gandalf repo's deploy workflow through
  `gandalf-deploy.sh`, and installing the key (the `authorized_keys` line, `DEPLOY_SSH_KEY`,
  `DEPLOY_KNOWN_HOSTS`). No backup, restore, cutover or re-pair material remains.
- **AC-27** — Was: `backup.sh` runs aint-farm's backup after Gandalf's. Now: after practice's.
- **AC-7** — Was: also Gandalf (AC-21). Now: todo, caddy certs, practice and aint-farm only.
- **AC-9** — Still nine steps. Step 1 no longer backs Gandalf up, step 5 no longer delivers it, step 6
  installs its deploy key, step 7 restores nothing for it, step 8 delivers it (push to main in the gandalf
  repo, or re-run its last deploy workflow) before `docker compose up -d --build`, step 9 checks the
  sign-in page and `/api/health`.
- **Nightly backup scenario** — loses the Gandalf snapshot and image copy.
- **product-global** — the privacy line says Gandalf is not backed up; the hostname map names its delivery.

## REMOVED
- `scripts/gandalf-backup.sh`, `scripts/gandalf-restore.sh`, and the README's Gandalf backup, cutover and
  rollback-to-the-Mac sections.
- The `gandalf-data` volume from `compose.yaml` (deleted on the box, 2026-11-27).
