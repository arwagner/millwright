#!/bin/bash
# millwright: deliver one chessalyzer commit (chg-013). Runs as root on the box, only as the forced command
# of the chessalyzer repo's deploy key (root's authorized_keys):
#
#   command="/srv/millwright/scripts/chessalyzer-deploy.sh",restrict ssh-ed25519 AAAA... chessalyzer-deploy
#
# The chessalyzer repo's .github/workflows/deploy.yml runs, on every push to main:
#
#   git archive --format=tar <sha> | ssh -i key root@187.124.159.132 deploy <sha>
#
# A copy of gandalf-deploy.sh (chg-011) with chessalyzer's root, services and health checks; keep the two
# in step. Under one lock: unpack the tar into /opt/chessalyzer/releases/<sha> (reused if already there),
# point /opt/chessalyzer/app at it, `docker compose up -d --build chessalyzer-api chessalyzer-web`, then
# wait up to ~60 s for a search from the api and the page from the web container. If the build or the
# health check fails, /opt/chessalyzer/app goes back to the previous release, which is rebuilt and
# started, and the deploy exits 1. Each deploy appends `<UTC time> <sha> ok|failed|rolled back` to
# /opt/chessalyzer/deploys.log. The 5 newest releases are kept, and never the current or previous one is
# removed. Progress goes to stdout (it is the workflow's log); nothing here prints env or secrets.
#
# CHESSALYZER_ROOT and MILLWRIGHT_DIR exist only for local rehearsals (sshd's `restrict` passes no client env).
set -euo pipefail

ROOT="${CHESSALYZER_ROOT:-/opt/chessalyzer}"
MILLWRIGHT="${MILLWRIGHT_DIR:-/srv/millwright}"
RELEASES="$ROOT/releases"
APP="$ROOT/app"
LOG="$ROOT/deploys.log"
KEEP=5

say() { echo "chessalyzer-deploy: $*"; }
die() { echo "chessalyzer-deploy: $*" >&2; exit 1; }

REQ="${SSH_ORIGINAL_COMMAND:-}"
if ! [[ "$REQ" =~ ^deploy\ ([0-9a-f]{40})$ ]]; then
  echo "chessalyzer-deploy: refused: expected 'deploy <40-hex sha>'" >&2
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

# 2. Switch /opt/chessalyzer/app, remembering where it pointed.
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
  docker compose -f "$MILLWRIGHT/compose.yaml" up -d --build chessalyzer-api chessalyzer-web
}

SEARCH="fetch('http://127.0.0.1:3001/api/search',{method:'QUERY',headers:{'content-type':'application/json'},body:JSON.stringify({fen:'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',algorithm:'random',budgetMs:1})}).then(r=>process.exit(r.ok?0:1),()=>process.exit(1))"

healthy() { # up to ~60 s
  local _
  for _ in $(seq 1 30); do
    # A real (1 ms) search, then the page through the internal network, as caddy would fetch it.
    if docker exec chessalyzer-api node -e "$SEARCH" > /dev/null 2>&1 \
      && docker exec chessalyzer-api node -e "fetch('http://chessalyzer-web:8080/').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))" > /dev/null 2>&1; then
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
say "building and starting chessalyzer-api and chessalyzer-web"
if ! up; then
  problem="build or start failed"
else
  say "waiting for a search and the page"
  healthy || problem="health check failed (no ok search from the api, or no page from web, within ~60 s)"
fi

if [ -n "$problem" ]; then
  echo "chessalyzer-deploy: $SHA: $problem" >&2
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
