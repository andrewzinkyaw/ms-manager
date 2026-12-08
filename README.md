# MS Manager v1.3.0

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
| 1. SSH User Management | Create (password: own — typed visibly + confirmed — or random) / List (sessions, limit, traffic) / Online Users / Delete / Renew / Change Password / Lock-Unlock / Set Connection Limit / Set Traffic Quota / View User Bandwidth / Import Existing Users / Cleanup expired. Users are tunnel-only (`nologin`, no home). Expiry enforced with `chage`. Stored in `/etc/msmanager/users.db` (`username\|expiry\|created\|limit\|quota_gb`). |
| 2. SlowDNS (DNSTT) | Install dnstt-server (binary, or builds from Go source if download fails), generates keypair, systemd service on UDP 53, prints nameserver + public key for MS VPN / MS Net. Status / Restart / Uninstall. |
| 3. V2Ray / 3X-UI Panel | One-click install of 3X-UI (recommended) or legacy X-UI via their official installers. Panel status. |

### v1.3 notes

- **SSH banner — 3 modes (menu 16):** `default` = dynamic per-user ACCOUNT STATUS banner, shown at login through PAM (`pam_exec stdout`, before the password check) with HTML colours like Channel404 — Username, Expiration (with remaining `(Xd Yh)`), Bandwidth (used/limit GB + left, or `unlimited`), Sessions (current/limit). `custom` = banner text you paste (ends with a single `.` line), shown by sshd's `Banner` directive. `none` = no banner. Preview Default Banner shows the raw HTML for any user (HTTP Injector renders it coloured). Only one mode is active at a time; switching removes the other mechanism. Requires openssh-server (installed automatically if missing). `optional` in PAM, so login still works even if the banner script fails.

### v1.2 notes

- **UI (Channel404-style):** big ASCII banner, license expiry line, live header (OS, uptime, memory %, online sessions, managed users, load 1m), flat grouped menu — USER MANAGEMENT / VPN & PROTOCOLS / SYSTEM SETTINGS / DANGER ZONE.
- **Password fix:** own passwords are now typed **visibly** and shown back for a Y/n confirm. The old silent (`read -s`) double-entry failed when a typo/backspace made the two entries differ — that was the "own password always wrong" bug.
- **Import Existing Users:** picks up system users (UID 1000–60000) not yet in the database — for VPSs already running Channel404 — sets 30d expiry + limit 1, keeps their passwords.
- **Uninstall (99):** removes menu binaries, /etc/msmanager, cron checker, banner, iptables rules. System SSH users are kept.

### v1.1 notes

- **Online users:** counts active `sshd:` sessions per user (`pgrep` + `who`). Shown in List as SESS/STATUS=ONLINE and in the Online Users menu.
- **Connection limit:** per-user `maxlogins` in `/etc/security/limits.conf` (needs `UsePAM yes` in sshd — Ubuntu default). Default 1 at creation, 0 = unlimited. Removed automatically when the user is deleted.
- **Traffic quota:** per-user GB. Enforced by `/usr/local/bin/msmanager-traffic.sh` every 5 min via cron, using iptables `owner` + `comment` counting rules on OUTPUT. When exceeded, the user is locked (`usermod -L`) and sessions killed. Counters reset on reboot / iptables flush. If iptables is blocked on the VPS, the quota is saved but cannot be enforced — the script warns about this instead of failing.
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
