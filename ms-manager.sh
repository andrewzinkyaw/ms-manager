#!/bin/bash
# ============================================================================
#  MS Manager v1.0.0 — VPS Manager (SSH + SlowDNS + V2Ray/3X-UI)
#  by Andrew (MS Net / MS VPN) — https://t.me/andrew_ms_7
#
#  License keys are checked against YOUR OWN database file:
#    https://raw.githubusercontent.com/andrewzinkyaw/ms-manager/main/database.txt
#  Format per line:  KEY|EXPIRY_DATE|ALLOWED_IP
#    e.g.  MS-ANDREW-001|2027-12-31|ANY
#          MS-CUSTOMER-01|2026-06-30|45.1.2.3
#  Add a line = new key. Delete a line = revoke that key.
#  ALLOWED_IP = ANY (any VPS) or one VPS public IP (key only works there).
#
#  Override the database URL (for testing / a private mirror):
#    MS_MANAGER_DB_URL="https://example.com/database.txt" menu
#  Override the repo used by install.sh:
#    MS_MANAGER_REPO="andrewzinkyaw/ms-manager"
# ============================================================================
set -u

VERSION="1.3.0"
REPO="${MS_MANAGER_REPO:-andrewzinkyaw/ms-manager}"
BRANCH="${MS_MANAGER_BRANCH:-main}"
DB_URL="${MS_MANAGER_DB_URL:-https://raw.githubusercontent.com/$REPO/$BRANCH/database.txt}"

CONFIG_DIR="/etc/msmanager"
KEY_FILE="$CONFIG_DIR/.key"
LICENSE_CACHE="$CONFIG_DIR/.license"   # KEY|EXPIRY_DATE  (offline fallback only)
USERS_DB="$CONFIG_DIR/users.db"        # username|expiry|created|limit_sessions|quota_gb (limit/quota 0 = unlimited; old 3-field lines still work)
DNSTT_DIR="$CONFIG_DIR/dnstt"
DNSTT_INFO="$DNSTT_DIR/dnstt_info.conf"  # nameserver + pubkey
TELEGRAM="t.me/andrew_ms_7"

# --- colours ---
C_RESET="\033[0m"; C_BOLD="\033[1m"
C_GREEN="\033[1;32m"; C_RED="\033[1;31m"; C_YELLOW="\033[1;33m"
C_CYAN="\033[1;36m"; C_BLUE="\033[1;34m"; C_DIM="\033[2m"; C_GOLD="\033[1;33m"; C_PURPLE="\033[1;35m"

info()  { echo -e "${C_CYAN}[i]${C_RESET} $*"; }
ok()    { echo -e "${C_GREEN}[OK]${C_RESET} $*"; }
warn()  { echo -e "${C_YELLOW}[!]${C_RESET} $*"; }
err()   { echo -e "${C_RED}[x]${C_RESET} $*" >&2; }
press_enter() { echo; read -r -p "Enter နှိပ်ပြီး ဆက်ပါ... " _dummy || true; }

require_root() {
    [[ $EUID -eq 0 ]] || { err "Run as root (sudo -i first)."; exit 1; }
}

today_epoch() { date -d "$(date +%F)" +%s; }
date_to_epoch() { date -d "$1" +%s 2>/dev/null || echo 0; }

vps_ip() {
    local ip=""
    ip="$(curl -fsSL --max-time 5 https://icanhazip.com 2>/dev/null | tr -d ' \r\n')"
    [[ -z "$ip" ]] && ip="$(curl -fsSL --max-time 5 https://ipwho.is/ 2>/dev/null | grep -o '"ip":"[^"]*"' | cut -d'"' -f4)"
    echo "$ip"
}

# ============================================================================
#  LICENSE
# ============================================================================
# fetch_db <outfile> — returns 0 on success with a non-empty file
fetch_db() {
    local out="$1"
    curl -fsSL --max-time 10 "$DB_URL" -o "$out" 2>/dev/null || return 1
    [[ -s "$out" ]] || return 1
    return 0
}

# lookup_key <key> <dbfile> — prints "EXPIRY|ALLOWED_IP" or nothing
lookup_key() {
    local key="$1" db="$2"
    awk -F'|' -v k="$key" '$1 == k && $1 != "" && $1 !~ /^#/ { print $2"|"$3; exit }' "$db"
}

# verify_key <key> <dbfile> — 0 = valid, prints reason on failure
# Checks: key exists, not expired, IP is ANY or this VPS IP.
verify_key() {
    local key="$1" db="$2" rec expiry allowed ip now exp_epoch
    rec="$(lookup_key "$key" "$db")"
    [[ -n "$rec" ]] || { err "Invalid Serial Key! Contact $TELEGRAM."; return 1; }
    expiry="${rec%%|*}"; allowed="${rec##*|}"
    exp_epoch="$(date_to_epoch "$expiry")"
    now="$(today_epoch)"
    [[ "$exp_epoch" -gt 0 ]] || { err "License database: bad expiry date for this key."; return 1; }
    if [[ "$exp_epoch" -lt "$now" ]]; then
        err "YOUR LICENSE EXPIRED ON: $expiry"
        return 1
    fi
    if [[ "$allowed" != "ANY" && -n "$allowed" ]]; then
        ip="$(vps_ip)"
        if [[ "$ip" != "$allowed" ]]; then
            err "This key is locked to IP $allowed (this VPS: ${ip:-unknown})."
            return 1
        fi
    fi
    echo "$expiry"
    return 0
}

save_license() {
    local key="$1" expiry="$2"
    mkdir -p "$CONFIG_DIR"
    printf '%s\n' "$key" > "$KEY_FILE"
    printf '%s|%s\n' "$key" "$expiry" > "$LICENSE_CACHE"
    chmod 600 "$KEY_FILE" "$LICENSE_CACHE" 2>/dev/null || true
}

activate_license() {
    local key="" tmp="" expiry="" tries=0
    tmp="$(mktemp)" || { err "Cannot create temp file."; return 1; }
    trap 'rm -f "$tmp"' RETURN
    echo
    echo -e "${C_BOLD}  MS MANAGER — ACTIVATION${C_RESET}"
    echo -e "  ${C_DIM}License key ကို ထည့်ပါ။ Key ရဖို့: $TELEGRAM${C_RESET}"
    echo
    while [[ $tries -lt 3 ]]; do
        read -r -p "  Serial Key: " key
        key="$(echo "$key" | tr -d ' \r\n')"
        [[ -n "$key" ]] || { warn "No Serial Key entered."; tries=$((tries+1)); continue; }
        echo "  Key entered: $key"
        if ! fetch_db "$tmp"; then
            err "License server is unreachable (cannot fetch database)."
            err "Internet စစ်ပြီး ပြန်ကြိုးစားပါ။"
            return 1
        fi
        if expiry="$(verify_key "$key" "$tmp")"; then
            save_license "$key" "$expiry"
            echo
            ok "License Verified! Valid until: $expiry"
            return 0
        fi
        tries=$((tries+1))
    done
    err "Too many failed attempts. Exiting."
    return 1
}

# check_license — 0 = OK. Verifies against the remote DB every run so a
# revoked key stops working. If the DB cannot be fetched, falls back to the
# cached key+expiry (offline), but never past its expiry date.
check_license() {
    local key="" tmp="" expiry="" cached_key="" cached_exp=""
    if [[ ! -f "$KEY_FILE" ]]; then
        activate_license || exit 1
        return 0
    fi
    key="$(head -n1 "$KEY_FILE" | tr -d ' \r\n')"
    [[ -n "$key" ]] || { activate_license || exit 1; return 0; }
    tmp="$(mktemp)" || { err "Cannot create temp file."; exit 1; }
    trap 'rm -f "$tmp"' RETURN
    if fetch_db "$tmp"; then
        if expiry="$(verify_key "$key" "$tmp")"; then
            # refresh cache with the live expiry (admin may have extended it)
            save_license "$key" "$expiry"
            return 0
        fi
        err "Saved key '$key' is not in the database — it was typed wrong or revoked. Contact $TELEGRAM."
        rm -f "$KEY_FILE" "$LICENSE_CACHE"
        exit 1
    fi
    # DB unreachable — offline fallback from cache
    if [[ -f "$LICENSE_CACHE" ]]; then
        cached_key="$(cut -d'|' -f1 "$LICENSE_CACHE" | tr -d ' \r\n')"
        cached_exp="$(cut -d'|' -f2 "$LICENSE_CACHE" | tr -d ' \r\n')"
        if [[ "$cached_key" == "$key" && -n "$cached_exp" ]] && [[ "$(date_to_epoch "$cached_exp")" -ge "$(today_epoch)" ]]; then
            warn "License DB unreachable — using cached license (valid until $cached_exp)."
            return 0
        fi
    fi
    err "License server is unreachable and no valid cached license."
    exit 1
}

license_info() {
    local key="" exp=""
    echo -e "${C_BOLD}--- License ---${C_RESET}"
    if [[ -f "$KEY_FILE" ]]; then
        key="$(head -n1 "$KEY_FILE")"
        exp="$(cut -d'|' -f2 "$LICENSE_CACHE" 2>/dev/null)"
        echo "Key    : $key"
        echo "Expiry : ${exp:-(unknown — will re-check on next run)}"
        echo "DB URL : $DB_URL"
    else
        echo "No license saved."
    fi
    echo "Support: $TELEGRAM"
}

change_key() {
    rm -f "$KEY_FILE" "$LICENSE_CACHE"
    activate_license
}

# ============================================================================
#  SHARED HELPERS
# ============================================================================
ensure_dirs() {
    mkdir -p "$CONFIG_DIR" "$DNSTT_DIR"
    touch "$USERS_DB" 2>/dev/null || true
}

# db_get <username> — prints the users.db line or nothing
db_get() { grep -E "^$1\\|" "$USERS_DB" 2>/dev/null | head -n1; }
db_remove() {
    local tmp
    tmp="$(mktemp)" || return 1
    grep -v -E "^$1\\|" "$USERS_DB" > "$tmp" 2>/dev/null || true
    mv "$tmp" "$USERS_DB"
}
db_field() { # db_field <username> <field-number> — prints field or empty
    local line
    line="$(db_get "$1")"
    [[ -n "$line" ]] || return 0
    echo "$line" | cut -d'|' -f"$2"
}
db_update() { # db_update <username> <expiry> [limit] [quota_gb]
    # keeps the old limit/quota when the new ones are not given
    local old limit quota created
    old="$(db_get "$1")"
    limit="${3:-$(echo "$old" | cut -d'|' -f4)}"
    quota="${4:-$(echo "$old" | cut -d'|' -f5)}"
    limit="${limit:-0}"; quota="${quota:-0}"
    db_remove "$1"
    created="$(date +%F)"
    echo "$1|$2|$created|$limit|$quota" >> "$USERS_DB"
}
# remove per-user extras (limits.conf line, iptables counting rule, quota lock)
remove_user_extras() {
    local user="$1"
    sed -i "/^$user[[:space:]]\+-[[:space:]]\+maxlogins/d" /etc/security/limits.conf 2>/dev/null || true
    iptables -D OUTPUT -m owner --uid-owner "$user" -m comment --comment "msm-$user" -j ACCEPT 2>/dev/null || true
    sed -i "/^$user$/d" "$CONFIG_DIR/quota-locked" 2>/dev/null || true
}
session_count() { # session_count <username> — active sshd sessions (0 if none)
    # NOTE: pgrep -c prints 0 AND exits 1 when nothing matches, so never
    # use `$(pgrep -c ... || echo 0)` — it captures "0\n0" and breaks $(( )).
    local n w
    n="$(pgrep -fc "sshd: $1@" 2>/dev/null | tr -d ' \n\r')"
    w="$(who -u 2>/dev/null | awk -v u="$1" '$1 == u' | wc -l | tr -d ' ')"
    n="${n:-0}"; w="${w:-0}"
    [[ "$w" -gt "$n" ]] && n="$w"
    echo "$n"
}
traffic_used_bytes() { # traffic_used_bytes <username> — iptables OUTPUT counter bytes (0 if unavailable)
    iptables -L OUTPUT -v -n -x 2>/dev/null | awk -v tag="msm-$1" '$0 ~ tag { print $2; exit }' | grep -E '^[0-9]+$' || echo 0
}
fmt_gb() { # fmt_gb <bytes> — e.g. 1.23
    awk -v b="${1:-0}" 'BEGIN { printf "%.2f", b / 1073741824 }'
}

days_left() { # days_left <YYYY-MM-DD> — may be negative
    local exp now
    exp="$(date_to_epoch "$1")"; now="$(today_epoch)"
    echo $(( (exp - now) / 86400 ))
}

# select_user <prompt> — prints chosen username to STDOUT only.
# The numbered list goes to STDERR, so $(select_user ...) captures just the name.
select_user() {
    local prompt="$1" i=0 line user choice count
    mapfile -t _ms_users < <(cut -d'|' -f1 "$USERS_DB" 2>/dev/null | grep -v '^$')
    count="${#_ms_users[@]}"
    [[ "$count" -gt 0 ]] || { warn "No users found in database."; return 1; }
    echo >&2
    i=0
    for user in "${_ms_users[@]}"; do
        i=$((i+1))
        line="$(db_get "$user")"
        printf "  [%d] %s  (exp %s)\n" "$i" "$user" "$(echo "$line" | cut -d'|' -f2)" >&2
    done
    echo "  [0] Cancel" >&2
    read -r -p "$prompt (number): " choice
    [[ "$choice" =~ ^[0-9]+$ ]] || { err "Invalid number."; return 1; }
    [[ "$choice" -eq 0 ]] && return 1
    [[ "$choice" -ge 1 && "$choice" -le "$count" ]] || { err "Out of range."; return 1; }
    echo "${_ms_users[$((choice-1))]}"
    return 0
}

# ============================================================================
#  SSH USER MANAGEMENT
#  users.db format: username|expiry_date|created_date
#  System account: no home (-M), no shell (/usr/sbin/nologin) — tunnel only.
# ============================================================================
ssh_create_user() {
    local user="" pass="" pass2="" days="" expiry="" pw_choice="" limit="" quota=""
    echo -e "${C_BOLD}--- Create SSH User ---${C_RESET}"
    read -r -p "Username (a-z, 3-32 chars): " user
    user="$(echo "$user" | tr -d ' \r\n')"
    [[ "$user" =~ ^[a-z_][a-z0-9_-]{2,31}$ ]] || { err "Bad username. Use lowercase letters/numbers, start with a letter."; return 1; }
    if id "$user" >/dev/null 2>&1; then err "User '$user' already exists on the system."; return 1; fi
    if [[ -n "$(db_get "$user")" ]]; then err "User '$user' is already in the database."; return 1; fi
    echo "Password ဘယ်လိုပေးမလဲ?"
    echo "  [1] ကိုယ်တိုင်ရိုက်မယ်"
    echo "  [2] Random ထုတ်ပေးမယ်"
    read -r -p "Choose [1]: " pw_choice
    pw_choice="${pw_choice:-1}"
    if [[ "$pw_choice" == "2" ]]; then
        pass="$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 10)"
        info "Random password generated."
    else
        # Visible entry (not silent): a typo in a hidden prompt + backspace
        # is the usual cause of "passwords do not match". Show it, confirm it.
        while true; do
            read -r -p "Password (မြင်ရအောင် ရိုက်ပါ): " pass
            [[ -n "$pass" ]] || { err "Password is empty."; continue; }
            echo "  Password: $pass"
            read -r -p "ဒီ password မှန်လား? (Y/n): " _ans
            [[ "$_ans" == "n" || "$_ans" == "N" ]] && continue
            break
        done
    fi
    read -r -p "Days valid [30]: " days
    days="${days:-30}"
    [[ "$days" =~ ^[0-9]+$ ]] && [[ "$days" -ge 1 && "$days" -le 365 ]] || { err "Days must be 1-365."; return 1; }
    read -r -p "Max sessions at once [1] (0 = unlimited): " limit
    limit="${limit:-1}"
    [[ "$limit" =~ ^[0-9]+$ ]] || { err "Limit must be a number (0 = unlimited)."; return 1; }
    read -r -p "Traffic quota GB [0 = unlimited]: " quota
    quota="${quota:-0}"
    [[ "$quota" =~ ^[0-9]+$ ]] || { err "Quota must be a number of GB (0 = unlimited)."; return 1; }
    expiry="$(date -d "+$days days" +%F)"
    useradd -M -s /usr/sbin/nologin "$user" || { err "useradd failed."; return 1; }
    echo "$user:$pass" | chpasswd || { err "Setting password failed."; userdel "$user" 2>/dev/null; return 1; }
    chage -E "$expiry" "$user" || warn "chage failed — expiry may not be enforced."
    db_update "$user" "$expiry" "$limit" "$quota"
    apply_session_limit "$user" "$limit"
    [[ "$quota" != "0" ]] && ensure_traffic_checker "$user"
    echo
    echo -e "${C_GREEN}  SSH account created${C_RESET}"
    echo "  Server  : $(vps_ip) : 22"
    echo "  Username: $user"
    echo "  Password: $pass"
    echo "  Expiry  : $expiry ($days days)"
    echo "  Sessions: $([[ "$limit" == "0" ]] && echo unlimited || echo "$limit")"
    echo "  Quota   : $([[ "$quota" == "0" ]] && echo unlimited || echo "${quota} GB")"
    echo
    warn "Password ကို တစ်ခါတည်း မှတ်ထားပါ — script မှာ password သိမ်းမထားဘူး။"
}

ssh_list_users() {
    local count=0 line user exp created left status limit quota used sess
    echo -e "${C_BOLD}--- SSH Users ---${C_RESET}"
    printf "  %-14s %-11s %-5s %-5s %-5s %-14s %s\n" "USERNAME" "EXPIRY" "DAYS" "SESS" "LIMIT" "TRAFFIC (USED/LIMIT)" "STATUS"
    while IFS='|' read -r user exp created limit quota; do
        [[ -z "$user" || "$user" == \#* ]] && continue
        count=$((count+1))
        limit="${limit:-0}"; quota="${quota:-0}"
        left="$(days_left "$exp")"
        sess="$(session_count "$user")"
        if ! id "$user" >/dev/null 2>&1; then status="NOT ON SYSTEM";
        elif grep -qx "$user" "$CONFIG_DIR/quota-locked" 2>/dev/null; then status="QUOTA-EXCEEDED";
        elif passwd -S "$user" 2>/dev/null | grep -q " L "; then status="LOCKED";
        elif [[ "$left" -lt 0 ]]; then status="EXPIRED";
        elif [[ "$sess" -gt 0 ]]; then status="ONLINE";
        else status="ACTIVE"; fi
        if [[ "$quota" == "0" ]]; then
            printf "  %-14s %-11s %-5s %-5s %-5s %-14s %s\n" "$user" "$exp" "$left" "$sess" "$([[ "$limit" == "0" ]] && echo "∞" || echo "$limit")" "unlimited" "$status"
        else
            used="$(traffic_used_bytes "$user")"
            printf "  %-14s %-11s %-5s %-5s %-5s %-14s %s\n" "$user" "$exp" "$left" "$sess" "$([[ "$limit" == "0" ]] && echo "∞" || echo "$limit")" "$(fmt_gb "$used")/${quota} GB" "$status"
        fi
    done < "$USERS_DB"
    [[ "$count" -eq 0 ]] && echo "  (no users yet)"
    echo "  Total: $count   (Traffic counts reset on reboot / iptables flush)"
}

ssh_online_users() {
    local count=0 online=0 user sess line
    echo -e "${C_BOLD}--- Online Users (active SSH sessions) ---${C_RESET}"
    while IFS='|' read -r user _rest; do
        [[ -z "$user" || "$user" == \#* ]] && continue
        count=$((count+1))
        sess="$(session_count "$user")"
        if [[ "$sess" -gt 0 ]]; then
            online=$((online+1))
            line="$(who -u 2>/dev/null | awk -v u="$user" '$1 == u { print $3, $4, $5; exit }')"
            printf "  %-16s sessions: %-3s %s\n" "$user" "$sess" "${line:-}"
        fi
    done < "$USERS_DB"
    echo "  Online: $online / $count users"
    [[ "$online" -eq 0 ]] && echo "  (nobody online right now)"
}

ssh_change_password() {
    local user="" pass="" pass2=""
    echo -e "${C_BOLD}--- Change User Password ---${C_RESET}"
    user="$(select_user "Which user")" || return 0
    user="$(echo "$user" | tr -d ' \r\n')"
    [[ -n "$user" ]] || return 0
    id "$user" >/dev/null 2>&1 || { err "User '$user' is not on the system."; return 1; }
    while true; do
        read -r -p "New password (မြင်ရအောင် ရိုက်ပါ): " pass
        [[ -n "$pass" ]] || { err "Password is empty."; continue; }
        echo "  Password: $pass"
        read -r -p "ဒီ password မှန်လား? (Y/n): " _ans
        [[ "$_ans" == "n" || "$_ans" == "N" ]] && continue
        break
    done
    echo "$user:$pass" | chpasswd && ok "Password for '$user' changed." || err "chpasswd failed."
}

# apply_session_limit <user> <limit> — writes /etc/security/limits.conf (maxlogins).
# Needs UsePAM yes in sshd (default on Ubuntu). 0 = remove the limit.
apply_session_limit() {
    local user="$1" limit="$2"
    remove_user_extras_limit_only "$user" 2>/dev/null || true
    if [[ "$limit" != "0" && -n "$limit" ]]; then
        echo "$user - maxlogins $limit" >> /etc/security/limits.conf
    fi
}
remove_user_extras_limit_only() {
    sed -i "/^$1[[:space:]]\+-[[:space:]]\+maxlogins/d" /etc/security/limits.conf 2>/dev/null || true
}

ssh_set_limit() {
    local user="" limit="" cur=""
    echo -e "${C_BOLD}--- Set Connection Limit (max sessions at once) ---${C_RESET}"
    user="$(select_user "Which user")" || return 0
    user="$(echo "$user" | tr -d ' \r\n')"
    [[ -n "$user" ]] || return 0
    cur="$(db_field "$user" 4)"; cur="${cur:-0}"
    echo "Current limit: $([[ "$cur" == "0" ]] && echo unlimited || echo "$cur")"
    read -r -p "New limit [1] (0 = unlimited): " limit
    limit="${limit:-1}"
    [[ "$limit" =~ ^[0-9]+$ ]] || { err "Limit must be a number (0 = unlimited)."; return 1; }
    db_update "$user" "$(db_field "$user" 2)" "$limit"
    apply_session_limit "$user" "$limit"
    ok "User '$user': max sessions = $([[ "$limit" == "0" ]] && echo unlimited || echo "$limit")."
    info "Note: maxlogins works through PAM — sshd needs UsePAM yes (Ubuntu default)."
}

# ensure_traffic_checker [user] — installs the 5-min quota checker + cron once,
# and adds an iptables counting rule for the user (skipped if iptables is unusable).
ensure_traffic_checker() {
    local checker="/usr/local/bin/msmanager-traffic.sh"
    if [[ ! -x "$checker" ]]; then
        cat > "$checker" <<'TRAFFIC_EOF'
#!/bin/bash
# MS Manager traffic-quota checker (runs every 5 min from cron).
# Locks users whose iptables OUTPUT bytes exceed their quota in users.db.
CONFIG_DIR="/etc/msmanager"
USERS_DB="$CONFIG_DIR/users.db"
LOG="/var/log/msmanager-traffic.log"
[[ -f "$USERS_DB" ]] || exit 0
command -v iptables >/dev/null 2>&1 || exit 0
iptables -L OUTPUT -v -n -x >/dev/null 2>&1 || exit 0
while IFS='|' read -r user _exp _created _limit quota; do
    [[ -z "$user" || "$user" == \#* ]] && continue
    [[ "${quota:-0}" == "0" || -z "$quota" ]] && continue
    id "$user" >/dev/null 2>&1 || continue
    # make sure the counting rule exists (idempotent)
    iptables -C OUTPUT -m owner --uid-owner "$user" -m comment --comment "msm-$user" -j ACCEPT 2>/dev/null \
        || iptables -I OUTPUT -m owner --uid-owner "$user" -m comment --comment "msm-$user" -j ACCEPT 2>/dev/null || continue
    used="$(iptables -L OUTPUT -v -n -x 2>/dev/null | awk -v tag="msm-$user" '$0 ~ tag { print $2; exit }')"
    [[ "$used" =~ ^[0-9]+$ ]] || continue
    limit_bytes=$(( quota * 1073741824 ))
    if [[ "$used" -ge "$limit_bytes" ]]; then
        if ! grep -qx "$user" "$CONFIG_DIR/quota-locked" 2>/dev/null; then
            usermod -L "$user" 2>/dev/null
            pkill -u "$user" 2>/dev/null || true
            echo "$user" >> "$CONFIG_DIR/quota-locked"
            echo "$(date '+%F %T') quota exceeded: $user used ${used}B / ${quota}GB — locked" >> "$LOG"
        fi
    fi
done < "$USERS_DB"
TRAFFIC_EOF
        chmod +x "$checker"
        if ! command -v crontab >/dev/null 2>&1; then
            info "Installing cron..."
            apt-get update -qq >/dev/null 2>&1 || true
            apt-get install -y -qq cron >/dev/null 2>&1 || true
        fi
        (crontab -l 2>/dev/null | grep -v "msmanager-traffic.sh"; echo "*/5 * * * * $checker >/dev/null 2>&1") | crontab - 2>/dev/null || warn "Could not install cron — quota checker will not run automatically."
    fi
    if [[ -n "${1:-}" ]]; then
        iptables -C OUTPUT -m owner --uid-owner "$1" -m comment --comment "msm-$1" -j ACCEPT 2>/dev/null \
            || iptables -I OUTPUT -m owner --uid-owner "$1" -m comment --comment "msm-$1" -j ACCEPT 2>/dev/null \
            || warn "iptables counting rule could not be added (iptables may be blocked on this VPS) — quota is saved and will be enforced when iptables works."
    fi
}

ssh_set_quota() {
    local user="" quota="" cur=""
    echo -e "${C_BOLD}--- Set Traffic Quota ---${C_RESET}"
    user="$(select_user "Which user")" || return 0
    user="$(echo "$user" | tr -d ' \r\n')"
    [[ -n "$user" ]] || return 0
    cur="$(db_field "$user" 5)"; cur="${cur:-0}"
    echo "Current quota: $([[ "$cur" == "0" ]] && echo unlimited || echo "${cur} GB")"
    read -r -p "New quota GB [0 = unlimited]: " quota
    quota="${quota:-0}"
    [[ "$quota" =~ ^[0-9]+$ ]] || { err "Quota must be a number of GB (0 = unlimited)."; return 1; }
    db_update "$user" "$(db_field "$user" 2)" "" "$quota"
    if [[ "$quota" == "0" ]]; then
        # remove only the traffic parts (keep the session limit)
        iptables -D OUTPUT -m owner --uid-owner "$user" -m comment --comment "msm-$user" -j ACCEPT 2>/dev/null || true
        sed -i "/^$user$/d" "$CONFIG_DIR/quota-locked" 2>/dev/null || true
        ok "User '$user': quota removed (unlimited)."
    else
        ensure_traffic_checker "$user"
        ok "User '$user': quota = ${quota} GB. Checked every 5 min — user is locked when exceeded."
        info "Note: traffic counts reset on reboot / iptables flush."
    fi
}

ssh_delete_user() {
    local user="" ans=""
    echo -e "${C_BOLD}--- Delete SSH User ---${C_RESET}"
    user="$(select_user "Delete which user")" || return 0
    user="$(echo "$user" | tr -d ' \r\n')"
    [[ -n "$user" ]] || return 0
    read -r -p "Delete '$user' permanently? (y/N): " ans
    [[ "$ans" == "y" || "$ans" == "Y" ]] || { info "Cancelled."; return 0; }
    pkill -u "$user" 2>/dev/null || true
    userdel -f "$user" 2>/dev/null || warn "userdel reported a problem (user may already be gone)."
    remove_user_extras "$user"
    db_remove "$user"
    ok "User '$user' deleted."
}

ssh_renew_user() {
    local user="" days="" old_exp="" new_base="" new_exp=""
    echo -e "${C_BOLD}--- Renew SSH User ---${C_RESET}"
    user="$(select_user "Renew which user")" || return 0
    user="$(echo "$user" | tr -d ' \r\n')"
    [[ -n "$user" ]] || return 0
    old_exp="$(db_get "$user" | cut -d'|' -f2)"
    read -r -p "Add how many days? [30]: " days
    days="${days:-30}"
    [[ "$days" =~ ^[0-9]+$ ]] && [[ "$days" -ge 1 && "$days" -le 365 ]] || { err "Days must be 1-365."; return 1; }
    # extend from max(today, old expiry) so an expired user restarts from today
    if [[ "$(date_to_epoch "$old_exp")" -gt "$(today_epoch)" ]]; then new_base="$old_exp"; else new_base="$(date +%F)"; fi
    new_exp="$(date -d "$new_base +$days days" +%F)"
    if id "$user" >/dev/null 2>&1; then
        chage -E "$new_exp" "$user" || warn "chage failed."
    else
        warn "User not on system — only database updated."
    fi
    db_update "$user" "$new_exp"
    ok "User '$user' renewed until $new_exp."
}

ssh_lock_unlock() {
    local user="" action="" ans=""
    echo -e "${C_BOLD}--- Lock / Unlock SSH User ---${C_RESET}"
    echo "  [1] Lock    (login ပိတ်မယ်)"
    echo "  [2] Unlock  (ပြန်ဖွင့်မယ်)"
    echo "  [0] Back"
    read -r -p "Choose: " action
    case "$action" in
        1|2) ;;
        0) return 0 ;;
        *) err "Invalid option."; return 1 ;;
    esac
    user="$(select_user "Which user")" || return 0
    user="$(echo "$user" | tr -d ' \r\n')"
    [[ -n "$user" ]] || return 0
    if [[ "$action" == "1" ]]; then
        usermod -L "$user" 2>/dev/null && ok "User '$user' locked." || err "Lock failed."
    else
        usermod -U "$user" 2>/dev/null && ok "User '$user' unlocked." || err "Unlock failed."
    fi
}

ssh_cleanup_expired() {
    local line user exp left removed=0
    echo -e "${C_BOLD}--- Cleanup Expired Users ---${C_RESET}"
    while IFS='|' read -r user exp _created; do
        [[ -z "$user" || "$user" == \#* ]] && continue
        left="$(days_left "$exp")"
        if [[ "$left" -lt 0 ]]; then
            pkill -u "$user" 2>/dev/null || true
            userdel -f "$user" 2>/dev/null || true
            remove_user_extras "$user"
            db_remove "$user"
            echo "  removed: $user (expired $exp)"
            removed=$((removed+1))
        fi
    done < "$USERS_DB"
    ok "Cleanup done — $removed expired user(s) removed."
}

# ============================================================================
#  SSH BANNER — 3 modes: default / custom / none
#  default: dynamic per-user ACCOUNT STATUS banner (HTML colours, like
#    Channel404) shown at login through PAM (pam_exec stdout). Values come
#    from users.db + iptables counters + live sessions.
#  custom:  a static banner the admin pastes (sshd Banner directive).
#  none:    no banner at all.
#  Mode is stored in /etc/msmanager/banner_mode.
# ============================================================================
BANNER_MODE_FILE="$CONFIG_DIR/banner_mode"
BANNER_CUSTOM_FILE="$CONFIG_DIR/banner-custom.txt"
BANNER_SCRIPT="/usr/local/bin/msmanager-banner.sh"
PAM_SSHD="/etc/pam.d/sshd"

banner_mode() {
    [[ -f "$BANNER_MODE_FILE" ]] && cat "$BANNER_MODE_FILE" || echo "none"
}

ensure_sshd() {
    if ! command -v sshd >/dev/null 2>&1; then
        info "Installing openssh-server..."
        apt-get update -qq >/dev/null 2>&1 || true
        apt-get install -y -qq openssh-server >/dev/null 2>&1 || { err "Could not install openssh-server."; return 1; }
    fi
    mkdir -p /etc/ssh/sshd_config.d "$CONFIG_DIR"
    if [[ -f /etc/ssh/sshd_config ]] && ! grep -q "^Include /etc/ssh/sshd_config.d" /etc/ssh/sshd_config; then
        printf 'Include /etc/ssh/sshd_config.d/*.conf\n' | cat - /etc/ssh/sshd_config > /tmp/msm-sshd_config && mv /tmp/msm-sshd_config /etc/ssh/sshd_config
    fi
    return 0
}

restart_sshd() {
    sshd -t 2>/dev/null || { err "sshd config check failed (sshd -t). Banner NOT changed."; return 1; }
    systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || service ssh restart 2>/dev/null || warn "Could not restart sshd — restart it manually."
    return 0
}

# ensure_banner_script — writes the standalone per-user banner printer.
# Run by PAM (PAM_USER set) and by the Preview menu (PAM_USER=<user>).
ensure_banner_script() {
    cat > "$BANNER_SCRIPT" <<'BANNER_SCRIPT_EOF'
#!/bin/bash
# MS Manager — dynamic account-status banner (run by PAM at SSH login).
# Prints HTML-coloured ACCOUNT STATUS for $PAM_USER, like Channel404.
USER_DB="/etc/msmanager/users.db"
U="${PAM_USER:-$USER}"
[ -z "$U" ] && U="$(logname 2>/dev/null)"
[ -z "$U" ] && exit 0
[ -f "$USER_DB" ] || exit 0
line="$(grep -E "^${U}\|" "$USER_DB" 2>/dev/null | head -n1)"
[ -n "$line" ] || exit 0
exp="$(echo "$line" | cut -d'|' -f2)"
limit="$(echo "$line" | cut -d'|' -f4)"
quota="$(echo "$line" | cut -d'|' -f5)"
limit="${limit:-0}"; quota="${quota:-0}"
# expiry remaining as "(5d 19h)" — to the end of the expiry day
now="$(date +%s)"
exp_end="$(date -d "$exp 23:59:59" +%s 2>/dev/null || echo 0)"
if [ "$exp_end" -gt "$now" ]; then
    diff=$((exp_end - now)); d=$((diff / 86400)); h=$(((diff % 86400) / 3600))
    remain=" (${d}d ${h}h)"
else
    remain=" (expired)"
fi
# bandwidth used (iptables OUTPUT counter, bytes -> GB)
used=0
if command -v iptables >/dev/null 2>&1; then
    used="$(iptables -L OUTPUT -v -n -x 2>/dev/null | awk -v tag="msm-$U" '$0 ~ tag { print $2; exit }')"
    case "$used" in ''|*[!0-9]*) used=0 ;; esac
fi
used_gb="$(awk -v b="$used" 'BEGIN { printf "%.2f", b / 1073741824 }')"
if [ "$quota" = "0" ]; then
    bw="$used_gb GB used | unlimited"
else
    left="$(awk -v q="$quota" -v u="$used_gb" 'BEGIN { l = q - u; if (l < 0) l = 0; printf "%.2f", l }')"
    bw="$used_gb/$quota GB used | $left GB left"
fi
# sessions current/limit
sess=0
if command -v pgrep >/dev/null 2>&1; then
    sess="$(pgrep -fc "sshd: $U@" 2>/dev/null | tr -d ' \n\r')"
    case "$sess" in ''|*[!0-9]*) sess=0 ;; esac
fi
if [ "$limit" = "0" ]; then lim="∞"; else lim="$limit"; fi
printf '<br><font color="yellow"><b>    ✨ ACCOUNT STATUS ✨    </b></font><br><br>\n'
printf '<font color="white">👤 <b>Username   :</b> %s</font><br>\n' "$U"
printf '<font color="white">📅 <b>Expiration :</b> %s%s</font><br>\n' "$exp" "$remain"
printf '<font color="white">📊 <b>Bandwidth  :</b> %s</font><br>\n' "$bw"
printf '<font color="white">🔌 <b>Sessions   :</b> %s/%s</font><br><br>\n' "$sess" "$lim"
BANNER_SCRIPT_EOF
    chmod +x "$BANNER_SCRIPT"
}

banner_set_mode() { # banner_set_mode <default|custom|none>
    local mode="$1"
    ensure_sshd || return 1
    ensure_banner_script
    # clear both mechanisms first, then enable the chosen one
    sed -i '/msmanager-banner.sh/d' "$PAM_SSHD" 2>/dev/null || true
    rm -f /etc/ssh/sshd_config.d/msmanager.conf
    case "$mode" in
        default)
            # dynamic banner through PAM, before the password check
            if ! grep -q "msmanager-banner.sh" "$PAM_SSHD" 2>/dev/null; then
                if grep -q "common-auth" "$PAM_SSHD" 2>/dev/null; then
                    sed -i '\|common-auth|i auth optional pam_exec.so stdout /usr/local/bin/msmanager-banner.sh' "$PAM_SSHD"
                else
                    printf 'auth optional pam_exec.so stdout /usr/local/bin/msmanager-banner.sh\n' >> "$PAM_SSHD"
                fi
            fi
            ;;
        custom)
            if [[ ! -s "$BANNER_CUSTOM_FILE" ]]; then
                err "No custom banner text yet — use Set/Edit Custom Banner first."
                return 1
            fi
            printf 'Banner %s\n' "$BANNER_CUSTOM_FILE" > /etc/ssh/sshd_config.d/msmanager.conf
            ;;
        none)
            ;;
        *) err "Unknown banner mode: $mode"; return 1 ;;
    esac
    echo "$mode" > "$BANNER_MODE_FILE"
    restart_sshd || return 1
    ok "Banner mode: $mode."
}

banner_set_custom() {
    local line tmp _ans
    echo -e "${C_BOLD}--- Set/Edit Custom Banner ---${C_RESET}"
    echo "Paste your banner text, then type a single . on its own line to finish."
    echo "Current text (if any):"
    [[ -s "$BANNER_CUSTOM_FILE" ]] && cat "$BANNER_CUSTOM_FILE" || echo "(none yet)"
    echo "--- paste below ---"
    tmp="$(mktemp)" || return 1
    while IFS= read -r line; do
        [[ "$line" == "." ]] && break
        printf '%s\n' "$line" >> "$tmp"
    done
    if [[ -s "$tmp" ]]; then
        mkdir -p "$CONFIG_DIR"
        mv "$tmp" "$BANNER_CUSTOM_FILE"
        ok "Custom banner saved ($(wc -l < "$BANNER_CUSTOM_FILE" | tr -d ' ') lines)."
        read -r -p "Use it now (switch mode to custom)? (Y/n): " _ans
        [[ "$_ans" == "n" || "$_ans" == "N" ]] || banner_set_mode custom
    else
        rm -f "$tmp"
        info "Empty — nothing saved."
    fi
}

banner_preview() {
    local user=""
    echo -e "${C_BOLD}--- Preview Default Banner (per user) ---${C_RESET}"
    user="$(select_user "Preview for which user")" || return 0
    user="$(echo "$user" | tr -d ' \r\n')"
    [[ -n "$user" ]] || return 0
    ensure_banner_script
    echo "--- Banner Preview for '$user' ---"
    PAM_USER="$user" "$BANNER_SCRIPT"
    echo "--- end preview ---"
    info "This is the raw text the SSH client renders (HTTP Injector shows it coloured)."
}

banner_menu() {
    local c="" mode=""
    while true; do
        mode="$(banner_mode)"
        echo
        echo -e "${C_BOLD}=== SSH Banner ===${C_RESET}"
        echo "  Current mode: $mode"
        echo "    default = Account Status (username, expiration, bandwidth, sessions)"
        echo "    custom  = your pasted banner text"
        echo "    none    = no banner"
        echo "  [1] Default Banner (Account Status)"
        echo "  [2] Custom Banner — Set/Edit (paste text)"
        echo "  [3] No Banner"
        echo "  [4] Preview Default Banner (per user)"
        echo "  [5] View Custom Banner"
        echo "  [0] Back"
        read -r -p "Choose: " c
        case "$c" in
            1) banner_set_mode default; press_enter ;;
            2) banner_set_custom; press_enter ;;
            3) banner_set_mode none; press_enter ;;
            4) banner_preview; press_enter ;;
            5) [[ -s "$BANNER_CUSTOM_FILE" ]] && cat "$BANNER_CUSTOM_FILE" || echo "(no custom banner saved yet)"; press_enter ;;
            0) return 0 ;;
            *) err "Invalid option." ;;
        esac
    done
}


# ============================================================================
#  SlowDNS (DNSTT)
#  Upstream: dnstt by David Fifield (bamsoftware.com/git/dnstt.git).
#  Binary: cbeuw/dnstt release v20220206 (dnstt-server-linux-amd64/arm64).
#  If the binary download fails, builds from source with Go.
#  Server command: dnstt-server -udp :53 -privkey-file server.key <NS> 127.0.0.1:22
#  The <NS> domain must have an NS record pointing at this VPS IP.
# ============================================================================
dnstt_arch() {
    case "$(uname -m)" in
        x86_64|amd64) echo "amd64" ;;
        aarch64|arm64) echo "arm64" ;;
        *) echo "" ;;
    esac
}

dnstt_free_port53() {
    # systemd-resolved often holds UDP 53. Turn off its stub listener.
    if ss -ulnp 2>/dev/null | grep -q ":53 "; then
        warn "Something is already listening on UDP 53."
        if systemctl is-active --quiet systemd-resolved 2>/dev/null; then
            info "systemd-resolved ကို ပြင်နေတယ် (DNSStubListener=no)..."
            mkdir -p /etc/systemd/resolved.conf.d
            printf '[Resolve]\nDNSStubListener=no\n' > /etc/systemd/resolved.conf.d/msmanager.conf
            ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf 2>/dev/null || true
            systemctl restart systemd-resolved 2>/dev/null || true
            sleep 1
        fi
        if ss -ulnp 2>/dev/null | grep -q ":53 "; then
            err "UDP 53 is still busy. Check: ss -ulnp | grep ':53'"
            return 1
        fi
    fi
    return 0
}

dnstt_install() {
    local arch="" ns="" bin=""
    echo -e "${C_BOLD}--- Install SlowDNS (DNSTT) ---${C_RESET}"
    if [[ -f /usr/local/bin/dnstt-server && -f "$DNSTT_INFO" ]]; then
        warn "SlowDNS is already installed. Use Status / Uninstall first to reinstall."
        dnstt_status
        return 0
    fi
    arch="$(dnstt_arch)"
    [[ -n "$arch" ]] || { err "Unsupported architecture: $(uname -m) (amd64/arm64 only)."; return 1; }
    read -r -p "Nameserver domain (e.g. ns.trenzych.online): " ns
    ns="$(echo "$ns" | tr -d ' \r\n')"
    [[ -n "$ns" ]] || { err "Nameserver domain is required."; return 1; }
    info "Installing dependencies (curl, git)..."
    apt-get update -qq >/dev/null 2>&1 || warn "apt update had errors — continuing anyway."
    apt-get install -y -qq curl git >/dev/null 2>&1 || warn "Could not install curl/git — continuing anyway."
    dnstt_free_port53 || return 1
    mkdir -p "$DNSTT_DIR"
    bin="/usr/local/bin/dnstt-server"
    info "Downloading dnstt-server ($arch)..."
    if ! curl -fsSL -o "$bin" "https://github.com/cbeuw/dnstt/releases/download/v20220206/dnstt-server-linux-$arch"; then
        warn "Binary download failed — building from source with Go..."
        apt-get install -y -qq golang-go >/dev/null 2>&1 || { err "Go install failed. Install Go manually and retry."; return 1; }
        rm -rf /tmp/dnstt-src
        git clone -q https://www.bamsoftware.com/git/dnstt.git /tmp/dnstt-src || { err "git clone failed."; return 1; }
        (cd /tmp/dnstt-src/dnstt-server && go build -o "$bin" .) || { err "go build failed."; return 1; }
        rm -rf /tmp/dnstt-src
    fi
    chmod +x "$bin"
    "$bin" -help >/dev/null 2>&1 || warn "dnstt-server binary check gave a warning — continuing."
    info "Generating keypair..."
    (cd "$DNSTT_DIR" && "$bin" -gen-key -privkey-file server.key -pubkey-file server.pub) || { err "Key generation failed."; return 1; }
    chmod 600 "$DNSTT_DIR/server.key"
    cat > /etc/systemd/system/dnstt.service <<EOF
[Unit]
Description=MS Manager SlowDNS (DNSTT)
After=network.target
[Service]
Type=simple
WorkingDirectory=$DNSTT_DIR
ExecStart=$bin -udp :53 -privkey-file server.key $ns 127.0.0.1:22
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
EOF
    {
        echo "nameserver=$ns"
        echo "pubkey=$(cat "$DNSTT_DIR/server.pub" 2>/dev/null)"
        echo "ssh_port=22"
        echo "installed=$(date +%F)"
    } > "$DNSTT_INFO"
    systemctl daemon-reload
    systemctl enable --now dnstt.service || { err "Failed to start dnstt.service — check: journalctl -u dnstt -n 50"; return 1; }
    sleep 1
    if systemctl is-active --quiet dnstt.service; then
        ok "SlowDNS installed and running."
    else
        err "dnstt.service did not stay up. Check: journalctl -u dnstt -n 50"
        return 1
    fi
    echo
    echo -e "${C_GREEN}  SlowDNS info (MS VPN / MS Net မှာ ထည့်ရမယ့် တန်ဖိုး)${C_RESET}"
    echo "  Nameserver : $ns"
    echo "  Public key : $(cat "$DNSTT_DIR/server.pub" 2>/dev/null)"
    echo "  SSH host   : $(vps_ip):22"
    echo "  DNS IP     : $(vps_ip) (port 53)"
    echo
    warn "DNS မှာ NS record ထည့်ဖို့ မမေ့နဲ့ — $ns → $(vps_ip) ကို NS အနေနဲ့ ညွှန်ထားရမယ်။"
}

dnstt_status() {
    echo -e "${C_BOLD}--- SlowDNS Status ---${C_RESET}"
    if [[ -f "$DNSTT_INFO" ]]; then
        grep -E '^(nameserver|pubkey|installed)=' "$DNSTT_INFO" || true
    else
        echo "SlowDNS is not installed (no info file)."
    fi
    if systemctl is-active --quiet dnstt.service 2>/dev/null; then
        ok "dnstt.service: running"
    else
        echo "dnstt.service: not running"
    fi
    ss -ulnp 2>/dev/null | grep ":53 " | head -n 3 || true
}

dnstt_uninstall() {
    local ans=""
    echo -e "${C_BOLD}--- Uninstall SlowDNS ---${C_RESET}"
    read -r -p "Remove SlowDNS + keys? (y/N): " ans
    [[ "$ans" == "y" || "$ans" == "Y" ]] || { info "Cancelled."; return 0; }
    systemctl disable --now dnstt.service 2>/dev/null || true
    rm -f /etc/systemd/system/dnstt.service
    systemctl daemon-reload 2>/dev/null || true
    rm -rf "$DNSTT_DIR"
    ok "SlowDNS uninstalled. (Old public key is now useless — users must use the new key after reinstall.)"
}

dnstt_menu() {
    local c=""
    while true; do
        echo
        echo -e "${C_BOLD}=== SlowDNS (DNSTT) ===${C_RESET}"
        echo "  [1] Install SlowDNS"
        echo "  [2] Status / Show Public Key"
        echo "  [3] Restart SlowDNS"
        echo "  [4] Uninstall SlowDNS"
        echo "  [0] Back"
        read -r -p "Choose: " c
        case "$c" in
            1) dnstt_install; press_enter ;;
            2) dnstt_status; press_enter ;;
            3) systemctl restart dnstt.service 2>/dev/null && ok "dnstt restarted." || err "Restart failed."; press_enter ;;
            4) dnstt_uninstall; press_enter ;;
            0) return 0 ;;
            *) err "Invalid option." ;;
        esac
    done
}

# ============================================================================
#  V2Ray / 3X-UI PANEL
#  Installers are the official upstream scripts — MS Manager only launches
#  them and shows the panel status afterwards.
# ============================================================================
xui_install_3xui() {
    echo -e "${C_BOLD}--- Install 3X-UI ---${C_RESET}"
    info "Running the official 3X-UI installer (MHSanaei/3x-ui)..."
    bash <(curl -Ls https://raw.githubusercontent.com/MHSanaei/3x-ui/master/install.sh)
    echo
    info "Panel info: run '3x-ui' in the terminal to see port / login, or check below."
    xui_status
}

xui_install_xui() {
    echo -e "${C_BOLD}--- Install X-UI (legacy) ---${C_RESET}"
    info "Running the official X-UI installer (alireza0/x-ui)..."
    bash <(curl -Ls https://raw.githubusercontent.com/alireza0/x-ui/master/install.sh)
    echo
    xui_status
}

xui_status() {
    echo -e "${C_BOLD}--- Panel Status ---${C_RESET}"
    if systemctl list-unit-files 2>/dev/null | grep -q "^x-ui.service"; then
        systemctl is-active --quiet x-ui.service && ok "x-ui.service: running" || echo "x-ui.service: not running"
        systemctl status x-ui.service --no-pager -l 2>/dev/null | head -n 12 || true
    else
        echo "x-ui is not installed."
    fi
    echo "Listening ports (x-ui usually 2053):"
    ss -tlnp 2>/dev/null | grep -E ':(2053|54321|2096)\b' | head -n 5 || echo "  (panel port not listening)"
    echo "Tip: type '3x-ui' (or 'x-ui') in the terminal for the panel menu."
}

xui_menu() {
    local c=""
    while true; do
        echo
        echo -e "${C_BOLD}=== V2Ray / Panel ===${C_RESET}"
        echo "  [1] Install 3X-UI (recommended)"
        echo "  [2] Install X-UI (legacy)"
        echo "  [3] Panel Status"
        echo "  [0] Back"
        read -r -p "Choose: " c
        case "$c" in
            1) xui_install_3xui; press_enter ;;
            2) xui_install_xui; press_enter ;;
            3) xui_status; press_enter ;;
            0) return 0 ;;
            *) err "Invalid option." ;;
        esac
    done
}

# ============================================================================
#  SYSTEM / BACKUP
# ============================================================================
show_system() {
    local os="" ip="" users=0
    os="$(grep -E '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d'"' -f2)"
    ip="$(vps_ip)"
    users="$(grep -c -v '^$' "$USERS_DB" 2>/dev/null | tr -d ' \n\r')"; users="${users:-0}"
    echo -e "${C_BOLD}--- System ---${C_RESET}"
    echo "OS       : ${os:-unknown}"
    echo "VPS IP   : ${ip:-unknown}"
    echo "Uptime   : $(uptime -p 2>/dev/null || uptime)"
    echo "SSH users: $users (in database)"
    echo "SlowDNS  : $(systemctl is-active dnstt.service 2>/dev/null || echo "not installed")"
    echo "x-ui     : $(systemctl is-active x-ui.service 2>/dev/null || echo "not installed")"
}

backup_users() {
    local file=""
    file="/root/msmanager-backup-$(date +%Y%m%d-%H%M).tar.gz"
    tar -czf "$file" -C /etc msmanager 2>/dev/null || { err "Backup failed."; return 1; }
    ok "Backup saved: $file"
    echo "  (users.db + license cache + SlowDNS keys inside — keep it safe, do not share.)"
}

# ============================================================================
#  BANDWIDTH / TRAFFIC MONITOR / IMPORT / UNINSTALL
# ============================================================================
view_bandwidth() {
    local user quota used total=0
    echo -e "${C_BOLD}--- User Bandwidth (iptables OUTPUT counters) ---${C_RESET}"
    printf "  %-16s %-14s %-10s %s\n" "USERNAME" "USED" "QUOTA" "STATUS"
    while IFS='|' read -r user _exp _created _limit quota; do
        [[ -z "$user" || "$user" == \#* ]] && continue
        quota="${quota:-0}"
        used="$(traffic_used_bytes "$user")"
        total=$((total + used))
        if [[ "$quota" == "0" ]]; then
            printf "  %-16s %-14s %-10s %s\n" "$user" "$(fmt_gb "$used") GB" "unlimited" ""
        else
            printf "  %-16s %-14s %-10s %s\n" "$user" "$(fmt_gb "$used") GB" "${quota} GB" "$([ "$used" -ge $((quota * 1073741824)) ] && echo "EXCEEDED" || echo "")"
        fi
    done < "$USERS_DB"
    echo "  Total used (all users): $(fmt_gb "$total") GB"
    echo "  (Counts reset on reboot / iptables flush)"
}

traffic_monitor_lite() {
    local iface rx tx
    echo -e "${C_BOLD}--- Traffic Monitor (Lite) ---${C_RESET}"
    iface="$(ip route 2>/dev/null | awk '/^default/ { print $5; exit }')"
    if [[ -n "$iface" && -f /proc/net/dev ]]; then
        rx="$(awk -v i="$iface" '$1 == i":" { print $2 }' /proc/net/dev)"
        tx="$(awk -v i="$iface" '$1 == i":" { print $10 }' /proc/net/dev)"
        echo "Interface $iface — RX: $(fmt_gb "${rx:-0}") GB, TX: $(fmt_gb "${tx:-0}") GB (since boot)"
    fi
    if command -v vnstat >/dev/null 2>&1; then
        vnstat -s 2>/dev/null | head -n 12
    fi
    echo
    view_bandwidth
}

import_users() {
    local candidates=() u uid ans days expiry
    echo -e "${C_BOLD}--- Import Existing System Users ---${C_RESET}"
    echo "  (For VPSs that already have SSH users, e.g. from Channel404.)"
    while IFS=':' read -r u _x uid _rest; do
        [[ "$uid" -ge 1000 && "$uid" -le 60000 ]] || continue
        [[ "$u" == "nobody" || "$u" == "ubuntu" ]] && continue
        id "$u" >/dev/null 2>&1 || continue
        [[ -n "$(db_get "$u")" ]] && continue
        candidates+=("$u")
    done < /etc/passwd
    [[ "${#candidates[@]}" -gt 0 ]] || { info "No importable system users found (all already in the database)."; return 0; }
    echo "  Found: ${candidates[*]}"
    read -r -p "Days valid for imported users [30]: " days
    days="${days:-30}"
    [[ "$days" =~ ^[0-9]+$ ]] && [[ "$days" -ge 1 && "$days" -le 365 ]] || { err "Days must be 1-365."; return 1; }
    expiry="$(date -d "+$days days" +%F)"
    for u in "${candidates[@]}"; do
        chage -E "$expiry" "$u" 2>/dev/null || true
        db_update "$u" "$expiry" 1 0
        apply_session_limit "$u" 1
        echo "  imported: $u (exp $expiry, limit 1)"
    done
    ok "Imported ${#candidates[@]} user(s). Their passwords stay as they were."
}

uninstall_manager() {
    local ans=""
    echo -e "${C_RED}${C_BOLD}--- Uninstall MS Manager ---${C_RESET}"
    echo "  This removes: menu command, /etc/msmanager, cron quota checker,"
    echo "  SSH banner, iptables counting rules. System SSH users are KEPT."
    read -r -p "Really uninstall? (y/N): " ans
    [[ "$ans" == "y" || "$ans" == "Y" ]] || { info "Cancelled."; return 0; }
    (crontab -l 2>/dev/null | grep -v "msmanager-traffic.sh") | crontab - 2>/dev/null || true
    rm -f /usr/local/bin/msmanager-traffic.sh /usr/local/bin/menu /usr/local/bin/msmanager /usr/local/bin/msmanager-banner.sh
    rm -f /etc/ssh/sshd_config.d/msmanager.conf /etc/update-motd.d/99-msmanager
    sed -i '/msmanager-banner.sh/d' /etc/pam.d/sshd 2>/dev/null || true
    systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || true
    while IFS='|' read -r u _rest; do
        [[ -z "$u" || "$u" == \#* ]] && continue
        iptables -D OUTPUT -m owner --uid-owner "$u" -m comment --comment "msm-$u" -j ACCEPT 2>/dev/null || true
    done < "$USERS_DB" 2>/dev/null
    rm -rf "$CONFIG_DIR"
    echo "MS Manager uninstalled. Bye."
    exit 0
}

# ============================================================================
#  BANNER + MAIN MENU
# ============================================================================
show_banner() {
    local os up mem online users load lic_exp
    os="$(grep -E '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d'"' -f2)"
    up="$(uptime -p 2>/dev/null | sed 's/^up //')"
    mem="$(free 2>/dev/null | awk '/^Mem:/ { if ($2>0) printf "%.2f%% Used", $3/$2*100; else print "-"}')"
    online=0; users=0
    while IFS='|' read -r _u _rest; do
        [[ -z "$_u" || "$_u" == \#* ]] && continue
        users=$((users+1)); online=$((online + $(session_count "$_u")))
    done < "$USERS_DB" 2>/dev/null
    load="$(cut -d' ' -f1 /proc/loadavg 2>/dev/null)"
    lic_exp="$(cut -d'|' -f2 "$LICENSE_CACHE" 2>/dev/null)"
    clear
    echo -e "${C_PURPLE}${C_BOLD}"
    echo " __  __ ____    __  __    _    _   _    _    ____ _____ ____  "
    echo "|  \/  / ___|  |  \/  |  / \  | \ | |  / \  / ___| ____|  _ \ "
    echo "| |\/| \___ \  | |\/| | / _ \ |  \| | / _ \| |  _|  _| | |_) |"
    echo "| |  | |___) | | |  | |/ ___ \| |\  |/ ___ \ |_| | |___|  _ < "
    echo "|_|  |_|____/  |_|  |_/_/   \_\_| \_/_/   \_\____|_____|_| \_\ "
    echo -e "${C_RESET}"
    echo -e "           ${C_CYAN}${C_BOLD}PREMIUM SSH & VPN SERVICES${C_RESET}"
    echo -e "           ${C_GOLD}Developed by: MS (t.me/andrew_ms_7)${C_RESET}"
    echo -e "  ${C_DIM}----------------------------------------------------------------${C_RESET}"
    echo -e "  ${C_GOLD}System License Expiry : ${C_RESET}${lic_exp:-unknown} ${C_GREEN}(Verified)${C_RESET}"
    echo -e "  ${C_DIM}----------------------------------------------------------------${C_RESET}"
    printf "  %-10s %-22s | %-10s %s\n" "OS" "${os:-unknown}" "Uptime:" "${up:-unknown}"
    printf "  %-10s %-22s | %-10s %s\n" "Memory" "$mem" "Online Sessions:" "$online"
    printf "  %-10s %-22s | %-10s %s\n" "Users" "$users Managed Accounts" "Sys Load (1m):" "$load"
    echo -e "  ${C_BLUE}________________________________________________________________${C_RESET}"
}

menu_row() { # menu_row <n1> <label1> <n2> <label2> — second pair optional
    if [[ -z "${3:-}" ]]; then
        printf "   ${C_GREEN}[%2s]${C_RESET} %s\n" "$1" "$2"
    else
        printf "   ${C_GREEN}[%2s]${C_RESET} %-26s ${C_GREEN}[%2s]${C_RESET} %s\n" "$1" "$2" "$3" "$4"
    fi
}

main_menu() {
    local c=""
    while true; do
        show_banner
        echo -e "  ${C_PURPLE}═══════[ ${C_RESET}${C_BOLD}👤 USER MANAGEMENT${C_RESET} ${C_PURPLE}]═══════${C_RESET}"
        menu_row 1 "Create New User" 7 "Lock / Unlock User"
        menu_row 2 "List Managed Users" 8 "Set Connection Limit"
        menu_row 3 "Online Users" 9 "Set Traffic Quota"
        menu_row 4 "Delete User" 10 "View User Bandwidth"
        menu_row 5 "Renew User Account" 11 "Import Existing Users"
        menu_row 6 "Change Password" 12 "Cleanup Expired Users"
        echo -e "  ${C_PURPLE}═══════[ ${C_RESET}${C_BOLD}🌐 VPN & PROTOCOLS${C_RESET} ${C_PURPLE}]═══════${C_RESET}"
        menu_row 13 "SlowDNS (DNSTT) Manager" 15 "Traffic Monitor (Lite)"
        menu_row 14 "V2Ray / 3X-UI Panel" "" ""
        echo -e "  ${C_PURPLE}═══════[ ${C_RESET}${C_BOLD}⚙️  SYSTEM SETTINGS${C_RESET} ${C_PURPLE}]═══════${C_RESET}"
        menu_row 16 "SSH Banner Config" 19 "Change License Key"
        menu_row 17 "Backup User Data" 20 "System Info"
        menu_row 18 "License Info" "" ""
        echo -e "  ${C_RED}═══════[ ${C_RESET}${C_BOLD}🔥 DANGER ZONE${C_RESET} ${C_RED}]═══════${C_RESET}"
        menu_row 99 "Uninstall MS Manager" 0 "Exit"
        echo
        read -r -p "👉 Select an option: " c
        case "$c" in
            1) ssh_create_user; press_enter ;;
            2) ssh_list_users; press_enter ;;
            3) ssh_online_users; press_enter ;;
            4) ssh_delete_user; press_enter ;;
            5) ssh_renew_user; press_enter ;;
            6) ssh_change_password; press_enter ;;
            7) ssh_lock_unlock; press_enter ;;
            8) ssh_set_limit; press_enter ;;
            9) ssh_set_quota; press_enter ;;
            10) view_bandwidth; press_enter ;;
            11) import_users; press_enter ;;
            12) ssh_cleanup_expired; press_enter ;;
            13) dnstt_menu ;;
            14) xui_menu ;;
            15) traffic_monitor_lite; press_enter ;;
            16) banner_menu ;;
            17) backup_users; press_enter ;;
            18) license_info; press_enter ;;
            19) change_key; press_enter ;;
            20) show_system; press_enter ;;
            99) uninstall_manager; press_enter ;;
            0) echo "Bye."; exit 0 ;;
            *) err "Invalid option."; sleep 1 ;;
        esac
    done
}

# ============================================================================
#  ENTRY
# ============================================================================
case "${1:-}" in
    --version|-v) echo "MS Manager v$VERSION"; exit 0 ;;
    --help|-h)
        echo "MS Manager v$VERSION — usage: menu | msmanager [--version|--help|--install-setup]"
        exit 0 ;;
    --install-setup)
        require_root
        ensure_dirs
        info "Initializing MS Manager setup..."
        check_license
        ok "MS Manager ready. Run: menu"
        exit 0 ;;
    "")
        require_root
        ensure_dirs
        check_license
        main_menu
        ;;
    *)
        err "Unknown option: $1 (try --help)"
        exit 1 ;;
esac
