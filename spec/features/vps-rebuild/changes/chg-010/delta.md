# Delta: vps-rebuild / chg-010 — serve Empirica

## ADDED
- **AC-28.** The Caddyfile's `empirica.vawagners.cloud` block serves `/srv/sites/empirica` as static files
  with an `index.html` fallback; `/assets/*` is cached immutable, everything else `no-cache`.
  `sites/empirica/` is git-ignored (the empirica repo delivers it).
- Terraform record `empirica` (A → 187.124.159.132).

## MODIFIED
- **AC-2** — Was: nine records. Now: ten, adding `empirica`.
- **AC-5** — Was: eight hostnames. Now: nine, adding empirica.vawagners.cloud.
- **product-global** — DNS set and hostname map gain empirica.

## REMOVED
- Nothing.
