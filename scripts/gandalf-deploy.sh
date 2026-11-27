#!/bin/bash
# millwright: deliver one Gandalf commit (chg-011). Runs as root on the box, only as the forced command of
# the gandalf repo's deploy key (root's authorized_keys):
#
#   command="/srv/millwright/scripts/gandalf-deploy.sh",restrict ssh-ed25519 AAAA... gandalf-deploy
#
# The gandalf repo's .github/workflows/deploy.yml runs, on every push to main:
#
#   git archive --format=tar <sha> | ssh -i key root@187.124.159.132 deploy <sha>
#
# so the request arrives in $SSH_ORIGINAL_COMMAND and the tar on stdin. Steps, under one lock so deploys
# never overlap: unpack the tar into /opt/gandalf/releases/<sha> (reused if it is already there), point
# /opt/gandalf/app at it, `docker compose up -d --build gandalf`, then wait up to ~60 s for /api/health.
# If the build or the health check fails, /opt/gandalf/app goes back to the previous release, which is
# rebuilt and started, and the deploy exits 1. Each deploy appends `<UTC time> <sha> ok|failed|rolled back`
# to /opt/gandalf/deploys.log. The 5 newest releases are kept, and never the current or previous one is
# removed. Progress goes to stdout (it is the workflow's log); nothing here prints env or secrets.
#
# GANDALF_ROOT and MILLWRIGHT_DIR exist only for local rehearsals (sshd's `restrict` passes no client env).
set -euo pipefail

ROOT="${GANDALF_ROOT:-/opt/gandalf}"
MILLWRIGHT="${MILLWRIGHT_DIR:-/srv/millwright}"
RELEASES="$ROOT/releases"
APP="$ROOT/app"
LOG="$ROOT/deploys.log"
KEEP=5

say() { echo "gandalf-deploy: $*"; }
die() { echo "gandalf-deploy: $*" >&2; exit 1; }

REQ="${SSH_ORIGINAL_COMMAND:-}"
if ! [[ "$REQ" =~ ^deploy\ ([0-9a-f]{40})$ ]]; then
  echo "gandalf-deploy: refused: expected 'deploy <40-hex sha>'" >&2
  exit 2
fi
SHA="${BASH_REMATCH[1]}"
REL="$RELEASES/$SHA"

mkdir -p "$RELEASES"
exec 9>"$ROOT/deploy.lock"
if ! flock -n 9; then
  say "another deploy is running; waiting for it"
  flock 9
fi

record() { echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $SHA $1" >> "$LOG"; }

# 1. The release tree.
if [ -d "$REL" ]; then
  say "release $SHA already unpacked; reusing it"
  cat > /dev/null
else
  say "unpacking $SHA"
  INCOMING=$(mktemp -d "$RELEASES/.incoming-$SHA.XXXXXX")
  trap 'rm -rf "$INCOMING"' EXIT
  tar -x --no-same-owner -f - -C "$INCOMING" || { record failed; die "could not unpack the archive"; }
  chmod 755 "$INCOMING"
  mv -T "$INCOMING" "$REL"
  trap - EXIT
fi
[ -f "$REL/Dockerfile" ] || { record failed; die "release $SHA has no Dockerfile at its root"; }
# The newest by mtime is the one just delivered, even when it was reused (pruning keeps the newest).
touch "$REL"

# 2. Switch /opt/gandalf/app, remembering where it pointed.
PREV=""
if [ -L "$APP" ]; then
  PREV=$(readlink "$APP")
  case "$PREV" in /*) ;; *) PREV="$ROOT/$PREV" ;; esac
elif [ -e "$APP" ]; then
  record failed
  die "$APP exists and is not a symlink; leaving it alone"
fi

point_app() { # point_app <release dir>: atomic switch of the symlink
  ln -sfn "$1" "$ROOT/.app.new"
  mv -T "$ROOT/.app.new" "$APP"
}

up() {
  cd "$MILLWRIGHT"
  docker compose -f "$MILLWRIGHT/compose.yaml" up -d --build gandalf
}

healthy() { # up to ~60 s
  local _
  for _ in $(seq 1 30); do
    if docker exec gandalf node -e "fetch('http://127.0.0.1:3000/api/health').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))" > /dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

say "pointing $APP at $SHA (was: ${PREV:-nothing})"
point_app "$REL"

# 3. Build, start, check.
problem=""
say "building and starting gandalf"
if ! up; then
  problem="build or start failed"
else
  say "waiting for /api/health"
  healthy || problem="health check failed (no ok answer from /api/health within ~60 s)"
fi

if [ -n "$problem" ]; then
  echo "gandalf-deploy: $SHA: $problem" >&2
  if [ -n "$PREV" ] && [ "$PREV" != "$REL" ] && [ -d "$PREV" ]; then
    say "rolling back to $(basename "$PREV")"
    point_app "$PREV"
    if up && healthy; then
      record "rolled back"
      die "deploy of $SHA failed ($problem); rolled back to $(basename "$PREV"), which is healthy"
    fi
    record failed
    die "deploy of $SHA failed ($problem), and the rollback to $(basename "$PREV") is not healthy either"
  fi
  record failed
  die "deploy of $SHA failed ($problem); no previous release to roll back to"
fi

record ok
say "$SHA is live and healthy"

# 4. Prune: keep the $KEEP newest releases by mtime; never the current or the previous one.
n=0
while read -r dir; do
  n=$((n + 1))
  [ "$n" -le "$KEEP" ] && continue
  if [ "$dir" = "$REL" ] || [ "$dir" = "$PREV" ]; then continue; fi
  say "pruning release $(basename "$dir")"
  rm -rf -- "$dir"
done < <(find "$RELEASES" -mindepth 1 -maxdepth 1 -type d -regextype posix-extended -regex '.*/[0-9a-f]{40}' -printf '%T@ %p\n' | sort -rn | cut -d' ' -f2-)

say "done"
