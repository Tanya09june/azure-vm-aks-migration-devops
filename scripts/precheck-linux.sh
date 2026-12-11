#!/usr/bin/env bash
# Pre-migration readiness check for Linux workloads moving to Azure IaaS.
# Checks disk/inode headroom, fstab UUIDs, Hyper-V drivers, time sync,
# critical services, and connectivity to AD/DNS and Zabbix.

set -euo pipefail

ZABBIX_SERVER="${ZABBIX_SERVER:-10.10.50.10}"
DNS_SERVER="${DNS_SERVER:-10.10.1.10}"
SERVICES="${SERVICES:-sshd,zabbix-agent2}"
WARN_DISK_PCT=80
FAIL_DISK_PCT=90

PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]
  --zabbix-server <ip/host>   Zabbix server/proxy to test on TCP 10051 (default: $ZABBIX_SERVER)
  --dns-server <ip>           AD/DNS server to test on TCP/UDP 53 (default: $DNS_SERVER)
  --services <csv>            Comma-separated systemd services to verify (default: $SERVICES)
  -h, --help                  Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --zabbix-server) ZABBIX_SERVER="$2"; shift 2 ;;
    --dns-server)    DNS_SERVER="$2"; shift 2 ;;
    --services)      SERVICES="$2"; shift 2 ;;
    -h|--help)       usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done

log_pass() { printf "[PASS] %s\n" "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
log_warn() { printf "[WARN] %s\n" "$1"; WARN_COUNT=$((WARN_COUNT + 1)); }
log_fail() { printf "[FAIL] %s\n" "$1"; FAIL_COUNT=$((FAIL_COUNT + 1)); }

echo "=== Linux Pre-Migration Check: $(hostname -f 2>/dev/null || hostname) ($(date -u +%Y-%m-%dT%H:%M:%SZ)) ==="

# 1. OS & Kernel
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  source /etc/os-release
  log_pass "OS detected: ${PRETTY_NAME:-unknown} (kernel $(uname -r), arch $(uname -m))"
else
  log_warn "/etc/os-release missing; cannot verify OS compatibility."
fi

# 2. Disk Space & Inodes
while read -r fs size used avail pct mount; do
  pct_num="${pct%\%}"
  if (( pct_num >= FAIL_DISK_PCT )); then
    log_fail "Filesystem $mount ($fs) at ${pct} usage (>= ${FAIL_DISK_PCT}%)"
  elif (( pct_num >= WARN_DISK_PCT )); then
    log_warn "Filesystem $mount ($fs) at ${pct} usage (>= ${WARN_DISK_PCT}%)"
  else
    log_pass "Filesystem $mount usage ${pct} ($avail free)"
  fi
done < <(df -Ph -x tmpfs -x devtmpfs -x squashfs | awk 'NR>1 {print $1, $2, $3, $4, $5, $6}')

while read -r fs ipct mount; do
  [[ "$ipct" == "-" ]] && continue
  ipct_num="${ipct%\%}"
  if (( ipct_num >= FAIL_DISK_PCT )); then
    log_fail "Inode usage on $mount at ${ipct}"
  fi
done < <(df -Pi -x tmpfs -x devtmpfs -x squashfs | awk 'NR>1 {print $1, $5, $6}')

# 3. /etc/fstab UUID check (Azure disk enumeration can reorder /dev/sdX)
if grep -E '^/dev/sd[a-z]' /etc/fstab >/dev/null 2>&1; then
  log_fail "/etc/fstab references non-persistent /dev/sd* device names; convert to UUID= before capture."
else
  log_pass "/etc/fstab uses persistent identifiers (UUID/LVM/LABEL)."
fi

# 4. Hyper-V / Azure kernel modules
KERNEL_MOD_DIR="/lib/modules/$(uname -r)"
if [[ -d "$KERNEL_MOD_DIR" ]]; then
  if find "$KERNEL_MOD_DIR" -name 'hv_vmbus*' -o -name 'hv_storvsc*' -o -name 'hv_netvsc*' | grep -q .; then
    log_pass "Hyper-V LIS modules present in $KERNEL_MOD_DIR."
  else
    log_fail "Hyper-V kernel modules (hv_vmbus/hv_storvsc/hv_netvsc) not found for $(uname -r)."
  fi
fi

# 5. Time Synchronization
if command -v chronyc >/dev/null 2>&1 && chronyc tracking >/dev/null 2>&1; then
  offset=$(chronyc tracking | awk -F: '/System time/ {print $2}' | xargs)
  log_pass "chrony active (offset: ${offset})"
elif command -v timedatectl >/dev/null 2>&1; then
  synced=$(timedatectl show -p NTPSynchronized --value 2>/dev/null || echo "unknown")
  if [[ "$synced" == "yes" ]]; then
    log_pass "systemd-timesyncd reports NTP synchronized."
  else
    log_warn "NTP synchronized state is '$synced' (verify chrony/ntpd before AD/Kerberos cutover)."
  fi
else
  log_warn "Neither chronyc nor timedatectl found to verify NTP sync."
fi

# 6. Required Services
IFS=',' read -ra SVC_LIST <<< "$SERVICES"
for svc in "${SVC_LIST[@]}"; do
  svc="$(echo "$svc" | xargs)"
  [[ -z "$svc" ]] && continue
  if systemctl is-active --quiet "$svc"; then
    log_pass "Service '$svc' is active."
  else
    log_fail "Service '$svc' is NOT active."
  fi
done

# 7. Network / Port Reachability
check_tcp() {
  local host="$1" port="$2" label="$3"
  if timeout 3 bash -c ">/dev/tcp/${host}/${port}" 2>/dev/null; then
    log_pass "TCP reachability OK: ${label} (${host}:${port})"
  else
    log_fail "TCP reachability FAILED: ${label} (${host}:${port})"
  fi
}

check_tcp "$DNS_SERVER" 53 "DNS"
check_tcp "$ZABBIX_SERVER" 10051 "Zabbix Server Active Trap"

if ss -tln | grep -qE '[:.]22\s'; then
  log_pass "SSH daemon is listening on port 22."
else
  log_fail "Nothing listening on TCP port 22."
fi

echo "=== Summary: PASS=${PASS_COUNT} WARN=${WARN_COUNT} FAIL=${FAIL_COUNT} ==="
if (( FAIL_COUNT > 0 )); then
  exit 1
fi
