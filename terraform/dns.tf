# All DNS for vawagners.cloud lives here (product invariant: Terraform owns every record).
# Record set verified against live DNS 2026-08-17. The recreate endpoint keeps the IP,
# so these never change during a rebuild.

locals {
  zone = "vawagners.cloud"
  ip   = "187.124.159.132"
}

resource "hostinger_dns_record" "apex" {
  zone  = local.zone
  name  = "@"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "www" {
  # Was a CNAME to the apex; declared as an A record here (plan D2) — same answer.
  zone  = local.zone
  name  = "www"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "todo" {
  zone  = local.zone
  name  = "todo"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "exploring_elan" {
  zone  = local.zone
  name  = "exploring-elan"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "fiddlesticks" {
  zone  = local.zone
  name  = "fiddlesticks"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "tiamat" {
  # chg-002: the Tiamat campaign wiki (static, rsync'd from the laptop).
  zone  = local.zone
  name  = "tiamat"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "practice" {
  # chg-003: the piano practice app (Caddy basic auth in front of the practice container).
  zone  = local.zone
  name  = "practice"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "gandalf" {
  # chg-006: Gandalf (proxied to the gandalf container; the app has its own accounts).
  zone  = local.zone
  name  = "gandalf"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "factory" {
  # chg-007: aint-farm, the software factory's orchestrator (proxied to the aint-farm container).
  zone  = local.zone
  name  = "factory"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "empirica" {
  # chg-010: Empirica, the virtual science lab (static, rsync'd by the empirica repo).
  zone  = local.zone
  name  = "empirica"
  type  = "A"
  value = local.ip
  ttl   = 300
}

resource "hostinger_dns_record" "chessalyzer" {
  # chg-013: chessalyzer (proxied to its api and web containers; delivered by the chessalyzer repo's deploy workflow).
  zone  = local.zone
  name  = "chessalyzer"
  type  = "A"
  value = local.ip
  ttl   = 300
}
