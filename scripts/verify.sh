#!/bin/bash
# millwright offline verification — one labeled check per acceptance criterion
# of feat-001 (spec/features/vps-rebuild/spec.md). Runs on the laptop, touches
# nothing live. AC-10 is the manual post-cutover check and is not here.
set -uo pipefail
cd "$(dirname "$0")/.."

fail=0
ok()   { echo "PASS $1 — $2"; }
bad()  { echo "FAIL $1 — $2"; fail=1; }
check(){ # check <token> <description> <command...>
  local t="$1" d="$2"; shift 2
  if "$@" >/dev/null 2>&1; then ok "$t" "$d"; else bad "$t" "$d"; fi
}

# ---- feat-001/AC-1: terraform valid, provider pinned, no vps resource, .pub only
check feat-001/AC-1 "terraform validate"            terraform -chdir=terraform validate
check feat-001/AC-1 "provider pinned = 0.1.22"      grep -q 'version = "= 0.1.22"' terraform/main.tf
check feat-001/AC-1 "no hostinger_vps resource"     bash -c '! grep -q "resource \"hostinger_vps\"" terraform/*.tf'
check feat-001/AC-1 "ssh key ref ends in .pub"      bash -c 'grep -q "file(\"~/.ssh/id_ed25519.pub\")" terraform/ssh.tf && ! grep -E "file\(.*id_ed25519\"\)" terraform/ssh.tf'

# ---- feat-001/AC-2: exactly the eleven records (chg-002 tiamat, chg-003 practice, chg-006 gandalf, chg-007 factory, chg-010 empirica, chg-013 chessalyzer), all -> the box IP
check feat-001/AC-2 "exactly 11 dns records"        bash -c '[ "$(grep -c "resource \"hostinger_dns_record\"" terraform/dns.tf)" = 11 ]'
for n in '"@"' '"www"' '"todo"' '"exploring-elan"' '"fiddlesticks"' '"tiamat"' '"practice"' '"gandalf"' '"factory"' '"empirica"' '"chessalyzer"'; do
  check feat-001/AC-2 "record name $n"              grep -q "name  = $n" terraform/dns.tf
done
check feat-001/AC-2 "all records -> 187.124.159.132" bash -c '[ "$(grep -c "value = local.ip" terraform/dns.tf)" = 11 ] && grep -q "ip   = \"187.124.159.132\"" terraform/dns.tf'

# ---- feat-001/AC-3: bootstrap syntax + docker, ufw, keys, clone, sshd
check feat-001/AC-3 "bash -n bootstrap.sh"          bash -n bootstrap.sh
check feat-001/AC-3 "installs docker"               grep -q docker-compose-plugin bootstrap.sh
check feat-001/AC-3 "ufw allow only 22/80/443"      bash -c 'grep -q "ufw default deny incoming" bootstrap.sh && grep -q "ufw allow 22/tcp" bootstrap.sh && grep -q "ufw allow 80/tcp" bootstrap.sh && grep -q "ufw allow 443/tcp" bootstrap.sh && [ "$(grep -c "ufw allow" bootstrap.sh)" = 3 ]'
check feat-001/AC-3 "writes authorized_keys"        grep -q authorized_keys bootstrap.sh
check feat-001/AC-3 "credential-free https clone"   bash -c 'grep -q "https://github.com/arwagner/millwright.git" bootstrap.sh && ! grep -E "https://[^\"]*@" bootstrap.sh'
check feat-001/AC-3 "PasswordAuthentication no"     grep -q "PasswordAuthentication no" bootstrap.sh

# ---- feat-001/AC-4: compose valid, four services + restart, ports only on caddy
S=$(mktemp -d); touch "$S/todo.env" "$S/myron-api.env" "$S/myron-bot.env" "$S/practice-auth.env" "$S/aint-farm.env"
CJSON=$(docker run --rm -v "$PWD":/w -w /w -v "$S":/srv/secrets docker:cli docker compose config --format json 2>/dev/null)
# The same, with env files left as references (the resolved form merges them into environment).
CJSON_REFS=$(docker run --rm -v "$PWD":/w -w /w -v "$S":/srv/secrets docker:cli docker compose config --no-env-resolution --format json 2>/dev/null)
rm -rf "$S"
check feat-001/AC-4 "compose config valid"          test -n "$CJSON"
check feat-001/AC-4 "services + restart + ports only on caddy" bash -c "echo \"\$1\" | python3 -c '
import json,sys
s=json.load(sys.stdin)[\"services\"]
assert set(s) == {\"caddy\",\"todo\",\"myron-api\",\"myron-bot\",\"practice\",\"practice-convert\",\"gandalf\",\"chessalyzer-api\",\"chessalyzer-web\",\"aint-farm\"}, set(s)
assert all(v.get(\"restart\")==\"unless-stopped\" for v in s.values())
assert [k for k,v in s.items() if v.get(\"ports\")] == [\"caddy\"]
'" _ "$CJSON"
check feat-001/AC-4 "litellm only in comments"      bash -c 'grep -q "# litellm:" compose.yaml && ! echo "$CJSON" | grep -q litellm'

# ---- feat-001/AC-11 (chg-001): myron-api keeps accounts in a named volume, runs as production
check feat-001/AC-11 "account db in a named volume, outside the image" bash -c "echo \"\$1\" | python3 -c '
import json,sys
api=json.load(sys.stdin)[\"services\"][\"myron-api\"]
mounts=api.get(\"volumes\",[])
auth=[m for m in mounts if m.get(\"type\")==\"volume\" and m.get(\"source\")==\"myron-auth\"]
assert len(auth)==1, mounts
target=auth[0][\"target\"].rstrip(\"/\")
env=api.get(\"environment\",{})
path=env.get(\"AUTH_DB_PATH\",\"\")
assert path.startswith(target+\"/\"), (path, target)
assert env.get(\"NODE_ENV\")==\"production\", env.get(\"NODE_ENV\")
assert not api.get(\"ports\"), api.get(\"ports\")
'" _ "$CJSON"
check feat-001/AC-11 "myron-auth declared as a volume"  bash -c "echo \"\$1\" | python3 -c '
import json,sys
assert \"myron-auth\" in json.load(sys.stdin).get(\"volumes\",{})
'" _ "$CJSON"

# ---- feat-001/AC-5: caddyfile valid, five hostnames + www redirect
check feat-001/AC-5 "caddy validate"                docker run --rm -v "$PWD/caddy/Caddyfile":/etc/caddy/Caddyfile:ro caddy:2 caddy validate --config /etc/caddy/Caddyfile
for h in vawagners.cloud todo.vawagners.cloud exploring-elan.vawagners.cloud fiddlesticks.vawagners.cloud tiamat.vawagners.cloud practice.vawagners.cloud gandalf.vawagners.cloud factory.vawagners.cloud empirica.vawagners.cloud chessalyzer.vawagners.cloud; do
  check feat-001/AC-5 "site $h"                     grep -q "^$h" caddy/Caddyfile
done
check feat-001/AC-5 "www redirects to apex"         bash -c 'grep -A1 "^www.vawagners.cloud" caddy/Caddyfile | grep -q "redir https://vawagners.cloud"'

# ---- feat-001/AC-12 (chg-002): tiamat wiki served read-only from a host path
check feat-001/AC-12 "caddy mounts /var/www/tiamat read-only" bash -c "echo \"\$1\" | python3 -c '
import json,sys
m=[v for v in json.load(sys.stdin)[\"services\"][\"caddy\"][\"volumes\"] if v.get(\"source\")==\"/var/www/tiamat\"]
assert len(m)==1 and m[0][\"target\"]==\"/srv/tiamat\" and m[0].get(\"read_only\"), m
'" _ "$CJSON"
check feat-001/AC-12 "tiamat site serves /srv/tiamat" bash -c 'grep -A2 "^tiamat.vawagners.cloud" caddy/Caddyfile | grep -q "root \* /srv/tiamat"'

# ---- feat-001/AC-13 (chg-003): practice service — internal-only, private read-only sources, local volume, pinned
check feat-001/AC-13 "practice service shape" bash -c "echo \"\$1\" | python3 -c '
import json,sys
c=json.load(sys.stdin); p=c[\"services\"][\"practice\"]
assert p.get(\"container_name\")==\"practice\" and p.get(\"restart\")==\"unless-stopped\"
assert not p.get(\"ports\"), p.get(\"ports\")
assert list(p[\"networks\"])==[\"practice\"], p[\"networks\"]
assert c[\"networks\"][\"practice\"].get(\"internal\") is True
assert set(c[\"services\"][\"caddy\"][\"networks\"])=={\"default\",\"practice\",\"gandalf\",\"chessalyzer\"}
for k,v in c[\"services\"].items():
    if k not in (\"caddy\",\"practice\"): assert \"practice\" not in (v.get(\"networks\") or {}), k
e=p[\"environment\"]
assert e[\"PRACTICE_PUBLIC_ORIGIN\"]==\"https://practice.vawagners.cloud\" and e[\"PRACTICE_BIND\"]==\"0.0.0.0\"
assert e[\"PRACTICE_EXPORTER\"]==\"sidecar\" and e[\"TZ\"]==\"America/New_York\"
assert not any(\"AUTH\" in k or \"PASS\" in k or \"TOKEN\" in k for k in e), sorted(e)
assert not p.get(\"env_file\"), \"practice needs no secret\"
vols=p[\"volumes\"]
data=[v for v in vols if v[\"type\"]==\"volume\" and not v[\"source\"].startswith(\"practice-convert-\")]
assert len(data)==1 and data[0][\"source\"]==\"practice-data\" and data[0][\"target\"]==e[\"PRACTICE_HOME\"]
binds={v[\"source\"]:v for v in vols if v[\"type\"]==\"bind\"}
assert set(binds)=={\"/srv/practice/sources\",\"/srv/practice/exports\"}, set(binds)
assert all(b.get(\"read_only\") and b.get(\"bind\",{}).get(\"create_host_path\") is False for b in binds.values())
assert any(t.startswith(\"/run/practice:\") and \"mode=0700\" in t for t in p.get(\"tmpfs\",[]))
d=p[\"build\"][\"dockerfile_inline\"]
assert \"FROM node:24.16.0-bookworm-slim@sha256:\" in d and \"USER node\" in d and \"npm ci --omit=dev\" in d
assert p[\"build\"][\"context\"]==\"/opt/practice/app\"
assert p.get(\"mem_limit\") and p.get(\"cpus\")
'" _ "$CJSON"
check feat-001/AC-13 "practice-data declared as a volume" bash -c "echo \"\$1\" | python3 -c '
import json,sys
assert \"practice-data\" in json.load(sys.stdin).get(\"volumes\",{})
'" _ "$CJSON"

# ---- feat-001/AC-18 (chg-005): practice-convert boxed in; shares only the spool with practice
check feat-001/AC-18 "practice-convert isolation" bash -c "echo \"\$1\" | python3 -c '
import json,sys
c=json.load(sys.stdin); v=c[\"services\"][\"practice-convert\"]
assert v.get(\"container_name\")==\"practice-convert\" and v.get(\"restart\")==\"unless-stopped\"
assert v[\"build\"][\"context\"]==\"/opt/practice/app/convert\"
assert v.get(\"network_mode\")==\"none\" and not v.get(\"networks\") and not v.get(\"ports\") and not v.get(\"expose\")
assert v.get(\"read_only\") is True and v.get(\"cap_drop\")==[\"ALL\"] and \"no-new-privileges:true\" in v.get(\"security_opt\",[])
assert int(v[\"mem_limit\"])==1536*2**20 and int(v[\"memswap_limit\"])==int(v[\"mem_limit\"]) and float(v[\"cpus\"])==1.0 and v.get(\"pids_limit\")==64
assert not v.get(\"env_file\") and not v.get(\"environment\")
vols={x[\"target\"]:x for x in v[\"volumes\"]}
assert set(vols)=={\"/spool/in\",\"/spool/out\"}, set(vols)
assert vols[\"/spool/in\"][\"type\"]==\"volume\" and vols[\"/spool/in\"][\"source\"]==\"practice-convert-in\" and vols[\"/spool/in\"].get(\"read_only\") is True
assert vols[\"/spool/out\"][\"type\"]==\"volume\" and vols[\"/spool/out\"][\"source\"]==\"practice-convert-out\" and not vols[\"/spool/out\"].get(\"read_only\")
assert any(t.startswith(\"/tmp:\") for t in v.get(\"tmpfs\",[]))
for k,s in c[\"services\"].items():
    if k not in (\"practice\",\"practice-convert\"):
        assert not any(str(x.get(\"source\",\"\")).startswith(\"practice-convert-\") for x in s.get(\"volumes\",[]) if isinstance(x,dict)), k
p=c[\"services\"][\"practice\"]; e=p[\"environment\"]
pv={x[\"source\"]:x for x in p[\"volumes\"] if x[\"type\"]==\"volume\"}
assert pv[\"practice-convert-in\"][\"target\"]==e[\"PRACTICE_CONVERT_IN\"] and pv[\"practice-convert-out\"][\"target\"]==e[\"PRACTICE_CONVERT_OUT\"]
assert \"chmod 0777 /spool/convert/in /spool/convert/out\" in p[\"build\"][\"dockerfile_inline\"]
assert {\"practice-convert-in\",\"practice-convert-out\"} <= set(c[\"volumes\"])
'" _ "$CJSON"
check feat-001/AC-18 "README: converter section" bash -c 'grep -q "^### Converter (chg-005)" README.md && grep -q "practice-convert" README.md'

# ---- feat-001/AC-19 (chg-006, chg-011, chg-012): gandalf service — internal network to caddy plus its own route out, one volume, exact non-secret env, capped
check feat-001/AC-19 "gandalf service shape" bash -c "echo \"\$1\" | python3 -c '
import json,sys
c=json.load(sys.stdin); g=c[\"services\"][\"gandalf\"]
assert g.get(\"container_name\")==\"gandalf\" and g.get(\"restart\")==\"unless-stopped\" and g.get(\"init\") is True
assert g[\"build\"][\"context\"]==\"/opt/gandalf/app\" and not g[\"build\"].get(\"dockerfile_inline\")
assert not g.get(\"ports\"), g.get(\"ports\")
assert [str(x) for x in g.get(\"expose\",[])]==[\"3000\"], g.get(\"expose\")
assert sorted(g[\"networks\"])==[\"gandalf\",\"gandalf-out\"], g[\"networks\"]
assert c[\"networks\"][\"gandalf\"].get(\"internal\") is True
assert not c[\"networks\"][\"gandalf-out\"].get(\"internal\")
for k,v in c[\"services\"].items():
    if k not in (\"caddy\",\"gandalf\"): assert \"gandalf\" not in (v.get(\"networks\") or {}), k
    if k != \"gandalf\": assert \"gandalf-out\" not in (v.get(\"networks\") or {}), k
assert g[\"environment\"]=={\"NODE_ENV\":\"production\",\"HOST\":\"0.0.0.0\",\"PORT\":\"3000\",\"DATABASE_PATH\":\"/data/gandalf.db\",\"TRUST_PROXY\":\"1\"}, g[\"environment\"]
assert not g.get(\"env_file\"), \"gandalf needs no secret\"
v=g[\"volumes\"]
assert len(v)==1 and v[0][\"type\"]==\"volume\" and v[0][\"source\"]==\"gandalf-db\" and v[0][\"target\"]==\"/data\", v
assert int(g[\"mem_limit\"])==512*2**20 and int(g[\"memswap_limit\"])==int(g[\"mem_limit\"]) and float(g[\"cpus\"])==1.0
assert \"gandalf-db\" in c[\"volumes\"] and \"gandalf-data\" not in c[\"volumes\"]
'" _ "$CJSON"

# ---- feat-001/AC-20 (chg-006): gandalf site — HSTS, one plain proxy, no auth, no header rewriting
check feat-001/AC-20 "gandalf block" bash -c 'b=$(sed -n "/^gandalf.vawagners.cloud {/,/^}/p" caddy/Caddyfile); grep -q "Strict-Transport-Security \"max-age=31536000\"" <<<"$b" && grep -q "reverse_proxy gandalf:3000" <<<"$b" && [ "$(grep -c reverse_proxy <<<"$b")" = 1 ] && ! grep -qE "basic_auth|header_up|trusted_proxies" <<<"$b"'

# ---- feat-001/AC-21 (chg-006, chg-011): Gandalf is not backed up, by decision
check feat-001/AC-21 "no gandalf backup or restore script" bash -c '! test -e scripts/gandalf-backup.sh && ! test -e scripts/gandalf-restore.sh'
check feat-001/AC-21 "backup.sh no longer mentions gandalf" bash -c '! grep -qi gandalf scripts/backup.sh'

# ---- feat-001/AC-22 (chg-006, chg-011): README covers Gandalf auth, network, data, delivery and the deploy key
check feat-001/AC-22 "README gandalf section" bash -c 'grep -q "^## Gandalf" README.md && grep -q "gandalf-db" README.md && grep -q "\.github/workflows/deploy.yml" README.md && grep -qF "command=\"/srv/millwright/scripts/gandalf-deploy.sh\",restrict ssh-ed25519" README.md && grep -q "DEPLOY_SSH_KEY" README.md && grep -q "DEPLOY_KNOWN_HOSTS" README.md'
check feat-001/AC-22 "README: no old Gandalf backup, restore or cutover" bash -c '! grep -qE "gandalf-(backup|restore)|back to the Mac|re-pair" README.md'

# ---- feat-001/AC-29 (chg-011): gandalf-deploy.sh, the forced command of the gandalf repo's deploy key
check feat-001/AC-29 "deploy script exists, executable, bash -n" bash -c 'test -x scripts/gandalf-deploy.sh && bash -n scripts/gandalf-deploy.sh'
check feat-001/AC-29 "shellcheck clean (skipped when shellcheck is absent)" bash -c '! command -v shellcheck || shellcheck scripts/gandalf-deploy.sh'
check feat-001/AC-29 "refuses anything but deploy <40 hex> with exit 2, touching nothing" bash -c 'T=$(mktemp -d); h=0123456789abcdef0123456789abcdef01234567; for c in "" "deploy" "deploy abc" "deploy ${h}0" "deploy 0123456789ABCDEF0123456789ABCDEF01234567" "deploy $h; ls" "deploy $h " " deploy $h" "rollback $h" "deploy
$h"; do SSH_ORIGINAL_COMMAND="$c" GANDALF_ROOT="$T/g" MILLWRIGHT_DIR="$T" scripts/gandalf-deploy.sh </dev/null >/dev/null 2>&1; [ $? = 2 ] || exit 1; done; ! test -e "$T/g"'
check feat-001/AC-29 "lock, temp dir + mv, atomic switch, compose up, health, rollback, log, prune 5" bash -c 'f=scripts/gandalf-deploy.sh; grep -q "flock" $f && grep -q "deploy.lock" $f && grep -q "mktemp -d \"\$RELEASES/" $f && grep -q "mv -T \"\$INCOMING\" \"\$REL\"" $f && grep -q "ln -sfn" $f && grep -q "mv -T \"\$ROOT/.app.new\" \"\$APP\"" $f && grep -qF "docker compose -f \"\$MILLWRIGHT/compose.yaml\" up -d --build gandalf" $f && grep -qF "http://127.0.0.1:3000/api/health" $f && grep -q "record \"rolled back\"" $f && grep -q "record ok" $f && grep -q "^KEEP=5" $f && grep -q "deploys.log" $f'

# ---- feat-001/AC-30 (chg-013): chessalyzer services — internal-only, no data, no secret, exact env, capped; site; README
check feat-001/AC-30 "chessalyzer services shape" bash -c "echo \"\$1\" | python3 -c '
import json,sys
c=json.load(sys.stdin); s=c[\"services\"]
assert c[\"networks\"][\"chessalyzer\"].get(\"internal\") is True
for k,v in s.items():
    if k not in (\"caddy\",\"chessalyzer-api\",\"chessalyzer-web\"): assert \"chessalyzer\" not in (v.get(\"networks\") or {}), k
for name,target,port,mem,cpu in ((\"chessalyzer-api\",\"api\",\"3001\",256,1.0),(\"chessalyzer-web\",\"web\",\"8080\",64,0.25)):
    g=s[name]
    assert g.get(\"container_name\")==name and g.get(\"restart\")==\"unless-stopped\", name
    assert g[\"build\"][\"context\"]==\"/opt/chessalyzer/app\" and g[\"build\"].get(\"target\")==target, g[\"build\"]
    assert not g.get(\"ports\") and not g.get(\"env_file\") and not g.get(\"volumes\"), name
    assert list(g[\"networks\"])==[\"chessalyzer\"], g[\"networks\"]
    assert [str(x) for x in g.get(\"expose\",[])]==[port], g.get(\"expose\")
    assert int(g[\"mem_limit\"])==mem*2**20 and int(g[\"memswap_limit\"])==int(g[\"mem_limit\"]) and float(g[\"cpus\"])==cpu, name
a=s[\"chessalyzer-api\"]
assert a.get(\"init\") is True
assert a[\"environment\"]=={\"NODE_ENV\":\"production\",\"HOST\":\"0.0.0.0\",\"PORT\":\"3001\"}, a[\"environment\"]
'" _ "$CJSON"
check feat-001/AC-30 "chessalyzer block" bash -c 'b=$(sed -n "/^chessalyzer.vawagners.cloud {/,/^}/p" caddy/Caddyfile); grep -q "Strict-Transport-Security \"max-age=31536000\"" <<<"$b" && grep -q "handle /api/\* {" <<<"$b" && grep -q "reverse_proxy chessalyzer-api:3001" <<<"$b" && grep -q "reverse_proxy chessalyzer-web:8080" <<<"$b" && [ "$(grep -c reverse_proxy <<<"$b")" = 2 ] && ! grep -qE "basic_auth|header_up|trusted_proxies" <<<"$b"'
check feat-001/AC-30 "README chessalyzer section" bash -c 'grep -q "^## Chessalyzer" README.md && grep -qF "command=\"/srv/millwright/scripts/chessalyzer-deploy.sh\",restrict ssh-ed25519" README.md && grep -q "chessalyzer-api:3001" README.md'

# ---- feat-001/AC-31 (chg-013): chessalyzer-deploy.sh, the forced command of the chessalyzer repo's deploy key
check feat-001/AC-31 "deploy script exists, executable, bash -n" bash -c 'test -x scripts/chessalyzer-deploy.sh && bash -n scripts/chessalyzer-deploy.sh'
check feat-001/AC-31 "shellcheck clean (skipped when shellcheck is absent)" bash -c '! command -v shellcheck || shellcheck scripts/chessalyzer-deploy.sh'
check feat-001/AC-31 "refuses anything but deploy <40 hex> with exit 2, touching nothing" bash -c 'T=$(mktemp -d); h=0123456789abcdef0123456789abcdef01234567; for c in "" "deploy" "deploy abc" "deploy ${h}0" "deploy 0123456789ABCDEF0123456789ABCDEF01234567" "deploy $h; ls" "deploy $h " " deploy $h" "rollback $h" "deploy
$h"; do SSH_ORIGINAL_COMMAND="$c" CHESSALYZER_ROOT="$T/c" MILLWRIGHT_DIR="$T" scripts/chessalyzer-deploy.sh </dev/null >/dev/null 2>&1; [ $? = 2 ] || exit 1; done; ! test -e "$T/c"'
check feat-001/AC-31 "lock, temp dir + mv, atomic switch, compose up, health, rollback, log, prune 5" bash -c 'f=scripts/chessalyzer-deploy.sh; grep -q "flock" $f && grep -q "deploy.lock" $f && grep -q "/opt/chessalyzer" $f && grep -q "mktemp -d \"\$RELEASES/" $f && grep -q "mv -T \"\$INCOMING\" \"\$REL\"" $f && grep -q "ln -sfn" $f && grep -q "mv -T \"\$ROOT/.app.new\" \"\$APP\"" $f && grep -qF "docker compose -f \"\$MILLWRIGHT/compose.yaml\" up -d --build chessalyzer-api chessalyzer-web" $f && grep -qF "http://127.0.0.1:3001/api/search" $f && grep -qF "http://chessalyzer-web:8080/" $f && grep -q "record \"rolled back\"" $f && grep -q "record ok" $f && grep -q "^KEEP=5" $f && grep -q "deploys.log" $f'

# ---- feat-001/AC-23 (chg-007, chg-008, chg-009): aint-farm service — default network (it calls GitHub), one volume,
# its secrets from /srv/secrets only (env file + read-only key mount), the Docker socket with the docker group, capped
check feat-001/AC-23 "aint-farm service shape" bash -c "echo \"\$1\" | python3 -c '
import json,sys
c=json.load(sys.stdin); a=c[\"services\"][\"aint-farm\"]
assert a.get(\"container_name\")==\"aint-farm\" and a.get(\"restart\")==\"unless-stopped\" and a.get(\"init\") is True
assert a[\"build\"][\"context\"]==\"/opt/aint-farm/app\" and not a[\"build\"].get(\"dockerfile_inline\")
assert not a.get(\"ports\"), a.get(\"ports\")
assert list(a.get(\"networks\") or {\"default\":None})==[\"default\"], a.get(\"networks\")
ef=a.get(\"env_file\") or []
assert len(ef)==1 and ef[0][\"path\"]==\"/srv/secrets/aint-farm.env\" and ef[0].get(\"required\",True) is not False, ef
assert not a.get(\"environment\"), \"aint-farm settings come only from its env file\"
v=a[\"volumes\"]
assert len(v)==3, v
assert v[0][\"type\"]==\"volume\" and v[0][\"source\"]==\"aint-farm-data\" and v[0][\"target\"]==\"/data\", v
assert v[1][\"type\"]==\"bind\" and v[1][\"source\"]==\"/srv/secrets/aint-farm-github-app.pem\" and v[1][\"target\"]==\"/run/secrets/github-app.pem\" and v[1].get(\"read_only\") is True, v
assert v[2][\"type\"]==\"bind\" and v[2][\"source\"]==\"/var/run/docker.sock\" and v[2][\"target\"]==\"/var/run/docker.sock\", v
assert [str(g) for g in a.get(\"group_add\",[])]==[\"988\"], a.get(\"group_add\")
for k,o in c[\"services\"].items():
    if k!=\"aint-farm\": assert not any(\"docker.sock\" in str(x.get(\"source\",\"\")) for x in o.get(\"volumes\",[]) if isinstance(x,dict)), k
assert int(a[\"mem_limit\"])==512*2**20 and int(a[\"memswap_limit\"])==int(a[\"mem_limit\"]) and float(a[\"cpus\"])==0.5
assert \"aint-farm-data\" in c[\"volumes\"]
'" _ "$CJSON_REFS"

# ---- feat-001/AC-24 (chg-007): factory site — HSTS, one plain proxy, no auth, no header rewriting
check feat-001/AC-24 "factory block" bash -c 'b=$(sed -n "/^factory.vawagners.cloud {/,/^}/p" caddy/Caddyfile); grep -q "Strict-Transport-Security \"max-age=31536000\"" <<<"$b" && grep -q "reverse_proxy aint-farm:3000" <<<"$b" && [ "$(grep -c reverse_proxy <<<"$b")" = 1 ] && ! grep -qE "basic_auth|header_up|trusted_proxies" <<<"$b"'

# ---- feat-001/AC-25 (chg-007): a 4 GB swapfile, idempotent and in fstab; no capped container may swap
check feat-001/AC-25 "bootstrap makes a 4 GB swapfile once" bash -c 'grep -q "fallocate -l 4G /swapfile" bootstrap.sh && grep -q "swapon --show=NAME --noheadings | grep -qx /swapfile" bootstrap.sh && grep -q "/swapfile none swap sw 0 0" bootstrap.sh'
check feat-001/AC-25 "every mem_limit has an equal memswap_limit" bash -c "echo \"\$1\" | python3 -c '
import json,sys
for k,v in json.load(sys.stdin)[\"services\"].items():
    if v.get(\"mem_limit\"): assert int(v.get(\"memswap_limit\",0))==int(v[\"mem_limit\"]), k
'" _ "$CJSON"

# ---- feat-001/AC-26 (chg-007): README covers aint-farm delivery, rollback, admin CLI and the backup gap
check feat-001/AC-26 "README aint-farm section" bash -c 'grep -q "^## Aint-farm" README.md && grep -q "deploy/deploy.sh --host root@187.124.159.132 --tag" README.md && grep -q -- "--rollback" README.md && grep -q "docker exec aint-farm factory" README.md && grep -q "aint-farm-backup" README.md'

# ---- feat-001/AC-27 (chg-009): aint-farm's database backed up nightly through the app, never the live file
check feat-001/AC-27 "aint-farm backup script" bash -c 'bash -n scripts/aint-farm-backup.sh && test -x scripts/aint-farm-backup.sh && grep -q "docker exec aint-farm sh -c .*factory backup" scripts/aint-farm-backup.sh && grep -q "PRAGMA integrity_check" scripts/aint-farm-backup.sh && ! grep -E "^[^#]*(cat|cp|rsync)[^#]*/data/factory\.db" scripts/aint-farm-backup.sh | grep .'
check feat-001/AC-27 "backup.sh runs it after practice, both always" bash -c 'p=$(grep -n "practice-backup.sh\" \"\$DEST/practice\" || rc=1" scripts/backup.sh | cut -d: -f1); a=$(grep -n "aint-farm-backup.sh\" \"\$DEST/aint-farm\" || rc=1" scripts/backup.sh | cut -d: -f1); [ -n "$p" ] && [ -n "$a" ] && [ "$p" -lt "$a" ] && grep -q "^exit \$rc" scripts/backup.sh'
check feat-001/AC-8 "no aint-farm data tracked" bash -c '! git ls-files | grep -E "(^|/)factory[^/]*\.db$|\.pem$" | grep .'

# ---- feat-001/AC-14 (chg-003): practice site behind basic auth; credentials only from /srv/secrets
check feat-001/AC-14 "caddy reads practice-auth.env (required)" bash -c "echo \"\$1\" | python3 -c '
import json,sys
ef=json.load(sys.stdin)[\"services\"][\"caddy\"][\"env_file\"]
m=[f for f in ef if f[\"path\"]==\"/srv/secrets/practice-auth.env\"]
assert len(m)==1 and m[0].get(\"required\",True) is not False, ef
'" _ "$CJSON_REFS"
check feat-001/AC-14 "practice block: basic_auth placeholders, proxy, no Authorization upstream (chg-004: two basic_auth, two proxies)" bash -c 'b=$(sed -n "/^practice.vawagners.cloud {/,/^}/p" caddy/Caddyfile); grep -q "basic_auth {" <<<"$b" && grep -q "{\$PRACTICE_AUTH_USER} {\$PRACTICE_AUTH_HASH}" <<<"$b" && grep -q "reverse_proxy practice:8770" <<<"$b" && grep -q "header_up -Authorization" <<<"$b" && ! grep -qi "permissions-policy" <<<"$b"'
check feat-001/AC-14 "no bcrypt hash or practice password in tracked files" bash -c '! git ls-files -z | xargs -0 grep -lE "\\\$2[aby]\\\$[0-9]{2}\\\$[./A-Za-z0-9]{53}|PRACTICE_AUTH_(HASH|USER)=['"'"'\"]?[^ <%'"'"'\"]" 2>/dev/null | grep .'

# ---- feat-001/AC-17 (chg-004): practice sign-in page + cookie beside basic auth; secret only from /srv/secrets
PB='b=$(sed -n "/^practice.vawagners.cloud {/,/^}/p" caddy/Caddyfile)'
check feat-001/AC-17 "sign-in page tracked and mounted read-only into caddy" bash -c "test -f caddy/practice-signin/signin.html && echo \"\$1\" | python3 -c '
import json,sys
v=json.load(sys.stdin)[\"services\"][\"caddy\"][\"volumes\"]
m=[x for x in v if x.get(\"target\")==\"/srv/practice-signin\"]
assert len(m)==1 and m[0][\"source\"].endswith(\"/caddy/practice-signin\") and m[0].get(\"read_only\") is True, m
'" _ "$CJSON"
check feat-001/AC-17 "only /signin is public; it serves signin.html from the mount" bash -c "$PB"'; grep -q "handle /signin {" <<<"$b" && grep -A4 "handle /signin {" <<<"$b" | grep -q "root \* /srv/practice-signin" && grep -A4 "handle /signin {" <<<"$b" | grep -q "rewrite \* /signin.html" && [ "$(grep -c "^	handle" <<<"$b")" = 5 ]'
check feat-001/AC-17 "/signin/check: route keeps basic_auth before Set-Cookie" bash -c "$PB"'; c=$(sed -n "/handle \/signin\/check {/,/^	}/p" <<<"$b"); grep -q "route {" <<<"$c" && [ "$(grep -n basic_auth <<<"$c" | cut -d: -f1)" -lt "$(grep -n "Set-Cookie" <<<"$c" | cut -d: -f1)" ] && grep -q "practice_session={\$PRACTICE_SESSION_SECRET}; Path=/; Secure; HttpOnly; SameSite=Lax" <<<"$c"'
check feat-001/AC-17 "cookie matcher anchored to the secret, refused when the secret is missing" bash -c "$PB"'; grep -qF "header_regexp Cookie (^|;\s*)practice_session={\$PRACTICE_SESSION_SECRET}(;|\$)" <<<"$b" && grep -qF "expression \`\"{\$PRACTICE_SESSION_SECRET}\".matches(\"^[0-9a-f]{64}\$\")\`" <<<"$b"'
check feat-001/AC-17 "neither cookie nor Authorization reaches the app" bash -c "$PB"'; [ "$(grep -c "reverse_proxy practice:8770" <<<"$b")" = 2 ] && [ "$(grep -c "header_up -Cookie" <<<"$b")" = 2 ] && [ "$(grep -c "header_up -Authorization" <<<"$b")" = 2 ]'
check feat-001/AC-17 "no credentials: 401 keeps WWW-Authenticate, body leads to /signin" bash -c "$PB"'; grep -qF "header WWW-Authenticate \"Basic realm=\\\"restricted\\\"\"" <<<"$b" && grep -q "url=/signin" <<<"$b" && grep -qE "</p>\` 401$" <<<"$b"'
check feat-001/AC-17 "practice-auth.sh makes and rotates a 64-hex secret, never printed" bash -c 'grep -q "openssl rand -hex 32" scripts/practice-auth.sh && grep -q -- "--session-secret" scripts/practice-auth.sh && grep -q -- "--rotate-session-secret" scripts/practice-auth.sh && ! grep -E "echo[^#]*\\\$SECRET|printf[^>]*\\\$SECRET[^>]*$" scripts/practice-auth.sh | grep .'
check feat-001/AC-17 "no session secret value in tracked files" bash -c '! git ls-files -z | xargs -0 grep -lE "PRACTICE_SESSION_SECRET=['"'"'\"]?[0-9a-fA-F]{8}" 2>/dev/null | grep .'
check feat-001/AC-17 "README: sign-in apply, rollback, rotation" bash -c 'grep -q "^### Sign-in page" README.md && grep -q -- "--rotate-session-secret" README.md && grep -q "signs out every device" README.md && grep -q "PRACTICE_SESSION_SECRET" README.md'

# ---- feat-001/AC-15 (chg-003): practice backup through the app; verified; restore script
check feat-001/AC-15 "bash -n practice scripts"     bash -c 'for s in practice-backup practice-restore practice-rollback practice-auth; do bash -n scripts/$s.sh && test -x scripts/$s.sh || exit 1; done'
check feat-001/AC-15 "backup asks the running app (admin socket), never sqlite3 or the live file" bash -c 'grep -q "docker exec \"\$CONTAINER\" node src/admin.js backup" scripts/practice-backup.sh && ! grep -E "sqlite3 [^.]|\.backup|data/practice\.sqlite|restored-" scripts/practice-backup.sh | grep -v "^#" | grep -v "import sqlite3" | grep .'
check feat-001/AC-15 "backup re-verifies sha256, integrity, counts; manifest published last" bash -c 'grep -q "hashlib.sha256" scripts/practice-backup.sh && grep -q "PRAGMA integrity_check" scripts/practice-backup.sh && grep -q "PRAGMA foreign_key_check" scripts/practice-backup.sh && grep -q "table_counts" scripts/practice-backup.sh && [ "$(grep -n "^mv -n" scripts/practice-backup.sh | tail -1 | grep -c MAN)" = 1 ]'
check feat-001/AC-15 "backup.sh runs the practice backup" grep -q 'practice-backup.sh' scripts/backup.sh
check feat-001/AC-15 "restore refuses a running service" grep -q 'ps --status running -q practice' scripts/practice-restore.sh
check feat-001/AC-15 "restore goes through the app's import-backup (no overwrite), fresh staging" bash -c 'grep -q "node src/cli.js import-backup" scripts/practice-restore.sh && grep -q "IMPORT_ROOT/\$ID" <(sed "s/\"//g" scripts/practice-restore.sh) && ! grep -qE "^[^#]*mv -n" scripts/practice-restore.sh'
check feat-001/AC-15 "rollback decides authority from the data and records first" bash -c 'grep -q "compare-history" scripts/practice-rollback.sh && grep -q "src/cli.js inventory" scripts/practice-rollback.sh && grep -q "ambiguous" scripts/practice-rollback.sh && ! grep -q "NO_POINTER_EXISTING_STATE" scripts/practice-rollback.sh && [ "$(grep -n "^note started_at" scripts/practice-rollback.sh | cut -d: -f1)" -lt "$(grep -n "COMPOSE stop practice" scripts/practice-rollback.sh | cut -d: -f1)" ]'

# ---- feat-001/AC-16 (chg-003): runbook covers practice delivery, cutover and rollback
check feat-001/AC-16 "README practice section" bash -c 'grep -q "^## Practice" README.md && grep -q "src/cli.js retire --to https://practice.vawagners.cloud" README.md && grep -q "unretired" README.md && grep -q "scripts/practice-rollback.sh" README.md && grep -q "never started before this" README.md && grep -q "practice-restore.sh" README.md && grep -q "practice-auth.env" README.md'

# ---- feat-001/AC-6: rebuild.sh uses recreate, never touches the subscription
check feat-001/AC-6 "bash -n rebuild.sh"            bash -n scripts/rebuild.sh
check feat-001/AC-6 "calls recreate endpoint"       grep -q '/recreate' scripts/rebuild.sh
check feat-001/AC-6 "no subscription mutation"      bash -c '! grep -iE "curl.*(cancel|purchase|subscription|-X *DELETE)" scripts/rebuild.sh'
check feat-001/AC-6 "token in header, not URL"      bash -c 'grep -q "Authorization: Bearer" scripts/rebuild.sh && ! grep -iE "curl.*[?&]token=" scripts/rebuild.sh && ! grep -E "^[[:space:]]*set -x" scripts/rebuild.sh'

# ---- feat-001/AC-7: backup.sh atomic snapshot + launchd documented
check feat-001/AC-7 "bash -n backup.sh"             bash -n scripts/backup.sh
check feat-001/AC-7 "atomic sqlite .backup in container" bash -c 'grep -q "docker exec todo sqlite3" scripts/backup.sh && grep -q "\.backup" scripts/backup.sh'
check feat-001/AC-7 "copies caddy cert volume"      grep -q caddy-data scripts/backup.sh
check feat-001/AC-7 "README documents launchd"      bash -c 'grep -q launchctl README.md && grep -q com.millwright.backup README.md'

# ---- feat-001/AC-8: no secret can enter the public repo
check feat-001/AC-8 "gitignore covers secret files" bash -c '[ "$(git check-ignore backend.hcl terraform/backend.hcl terraform.tfstate probe.env sub/dir/probe.env | wc -l)" -eq 5 ]'
check feat-001/AC-8 "pre-commit hook active"        bash -c 'test -x .githooks/pre-commit && [ "$(git config core.hooksPath)" = ".githooks" ]'
check feat-001/AC-8 "hook rejects a staged .env"    bash -c 'touch probe.env && git add -f probe.env && ! .githooks/pre-commit; r=$?; git rm --cached -q probe.env; rm -f probe.env; exit $r'
check feat-001/AC-8 "no key material in files"      bash -c '! grep -rInE "sk-[A-Za-z0-9_-]{20,}|ghp_[A-Za-z0-9]{20,}|AAAA[A-Za-z0-9+/]{60,}==?[^ ]|BEGIN (RSA|OPENSSH|EC) PRIVATE KEY" --exclude-dir=.git --exclude-dir=.terraform --exclude-dir=.scratchpad --exclude-dir=node_modules .'
check feat-001/AC-8 "litellm keys via env only"     bash -c '[ "$(grep -c "os.environ/" litellm/config.yaml)" -ge 8 ] && ! grep -E "(master_key|api_key): *[^o[:space:]]" litellm/config.yaml'
check feat-001/AC-8 "no practice data or private notation tracked" bash -c '! git ls-files | grep -E "\.(sqlite|sqlite-journal|mscz|musicxml)$|(^|/)retired\.json$" | grep .'
check feat-001/AC-8 "no gandalf data tracked"       bash -c '! git ls-files | grep -E "(^|/)gandalf[^/]*\.db$|\.db\.manifest\.json$|\.db-(wal|shm)$" | grep .'
check feat-001/AC-8 "no secret VALUES assigned in tracked files" bash -c '! git ls-files -z 2>/dev/null | xargs -0 grep -lE "(TODO_TOKEN|DISCORD_BOT_TOKEN|OPENROUTER_API_KEY|LITELLM_MASTER_KEY|CHANNEL_WHITELIST|DM_WHITELIST)=[A-Za-z0-9]" 2>/dev/null | grep .'

# ---- feat-001/AC-28 (chg-010): empirica, static from sites/empirica, delivered by its own repo
check feat-001/AC-28 "empirica block" bash -c 'b=$(sed -n "/^empirica.vawagners.cloud {/,/^}/p" caddy/Caddyfile); echo "$b" | grep -q "root \* /srv/sites/empirica" && echo "$b" | grep -q "try_files {path} /index.html" && echo "$b" | grep -q immutable'
check feat-001/AC-28 "sites/empirica git-ignored" bash -c 'grep -qx "sites/empirica/" .gitignore'

# ---- feat-001/AC-9: README runbook + MCP snippet + two-file note
check feat-001/AC-9 "nine-step runbook"             bash -c 'grep -q "^9\. " README.md && grep -q "Rebuild runbook" README.md'
check feat-001/AC-9 "claude.json MCP snippet"       bash -c 'grep -q "docker exec -i todo" README.md && grep -q "\.claude\.json" README.md'
check feat-001/AC-9 "two-file new-service note"     grep -q "Adding a service" README.md

echo
if [ "$fail" = 0 ]; then echo "verify: ALL GREEN"; else echo "verify: FAILURES ABOVE"; exit 1; fi
