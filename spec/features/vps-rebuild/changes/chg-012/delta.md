# Delta: vps-rebuild / chg-012 — give Gandalf a route out

## ADDED
- Network `gandalf-out` (not internal), attached to gandalf and no other service.

## MODIFIED
- **AC-19** — Was: gandalf is on the internal `gandalf` network only. Now: on `gandalf` (internal, shared
  with caddy) and `gandalf-out` (its own route out, shared with nobody).
- **product-global** — gandalf's hostname line notes its route out.
- **README** — Gandalf's Network line.

## REMOVED
- Nothing.
