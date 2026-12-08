# MS Manager v1.0.0

VPS manager for SSH + SlowDNS (DNSTT) + V2Ray / 3X-UI — with a **license-key database you control yourself**.

Support: https://t.me/andrew_ms_7

## Install (on a fresh Ubuntu/Debian VPS, as root)

```bash
bash <(curl -Ls https://raw.githubusercontent.com/andrewzinkyaw/ms-manager/main/install.sh)
```

Then type `menu`. On first run it asks for a license key.

## License database — yours

`database.txt` in this repo is the database. One line per key:

```
KEY|EXPIRY_DATE|ALLOWED_IP
MS-ANDREW-001|2027-12-31|ANY
MS-CUSTOMER-01|2026-06-30|45.1.2.3
```

- **Add a key:** add one line on GitHub, commit. No reinstall needed — every `menu` run checks this file live.
- **Revoke a key:** delete its line, commit. It stops working at once.
- **Extend a key:** change its date, commit.
- `ANY` = works on any VPS. An IP = works only on that VPS (use this for paid keys).

> ⚠️ If this repo is **public**, anyone can read the keys. So for paid keys always use an IP lock, never `ANY`. A Bash script's license check can also be bypassed by someone who edits the script — it stops casual sharing, it is not military-grade protection.

## What v1 does

| Menu | Features |
|---|---|
| 1. SSH User Management | Create / List / Delete / Renew / Lock-Unlock / Cleanup expired. Users are tunnel-only (`nologin`, no home). Expiry enforced with `chage`. Stored in `/etc/msmanager/users.db`. |
| 2. SlowDNS (DNSTT) | Install dnstt-server (binary, or builds from Go source if download fails), generates keypair, systemd service on UDP 53, prints nameserver + public key for MS VPN / MS Net. Status / Restart / Uninstall. |
| 3. V2Ray / 3X-UI Panel | One-click install of 3X-UI (recommended) or legacy X-UI via their official installers. Panel status. |
| 4. System Info | OS, VPS IP, uptime, user count, service status. |
| 5. Backup | `users.db` + license cache + SlowDNS keys → `/root/msmanager-backup-*.tar.gz` |
| 6./7. License | Show current key/expiry, change key. |

Files on the VPS: `/etc/msmanager/` (`.key`, `.license`, `users.db`, `dnstt/`), binary at `/usr/local/bin/menu` (+ `msmanager` alias).

## SlowDNS notes

- The nameserver domain (e.g. `ns.trenzych.online`) needs an **NS record pointing at the VPS IP** in your DNS panel, otherwise clients can never reach it.
- The installer frees UDP 53 if `systemd-resolved` holds it (`DNSStubListener=no`).
- After reinstall, the public key changes — update it in the MS VPN / MS Net admin panel.

## Files in this repo

- `install.sh` — installer (downloads `ms-manager.sh`)
- `ms-manager.sh` — the manager itself (Bash, run as `menu`)
- `database.txt` — license-key database (you edit this)
- `README.md` — this file
