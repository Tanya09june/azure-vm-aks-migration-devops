#!/usr/bin/env bash
# Incremental data synchronization and SHA-256 verification helper for Linux app/file migrations.
# Designed for pre-cutover delta syncs over ExpressRoute/VPN with bandwidth throttling,
# followed by deterministic checksum verification before DNS/traffic cutover.

set -euo pipefail

BWLIMIT_KBPS="${BWLIMIT_KBPS:-25000}" # ~200 Mbps default cap to avoid saturating WAN links
DRY_RUN=false
MIRROR_DELETE=false
VERIFY_CHECKSUMS=true
SSH_PORT="${SSH_PORT:-22}"
EXCLUDE_FILE=""

usage() {
  cat <<EOF
Usage: $(basename "$0") --source <dir> --target <user@host:/dir> [options]
  --source <path>          Local source directory (trailing slash handled automatically)
  --target <user@host:dir> Remote SSH destination (e.g. azops@10.42.2.10:/srv/appdata)
  --bwlimit <kbps>         rsync bandwidth limit in KB/s (default: $BWLIMIT_KBPS)
  --ssh-port <port>        SSH port (default: $SSH_PORT)
  --exclude-from <file>    Optional file containing rsync exclude patterns
  --mirror                 Pass --delete to remove destination files absent on source
  --skip-verify            Skip SHA-256 verification pass
  --dry-run                Perform dry-run without modifying target
  -h, --help               Show this help
EOF
}

SOURCE=""
TARGET=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --source)       SOURCE="$2"; shift 2 ;;
    --target)       TARGET="$2"; shift 2 ;;
    --bwlimit)      BWLIMIT_KBPS="$2"; shift 2 ;;
    --ssh-port)     SSH_PORT="$2"; shift 2 ;;
    --exclude-from) EXCLUDE_FILE="$2"; shift 2 ;;
    --mirror)       MIRROR_DELETE=true; shift ;;
    --skip-verify)  VERIFY_CHECKSUMS=false; shift ;;
    --dry-run)      DRY_RUN=true; shift ;;
    -h|--help)      usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

if [[ -z "$SOURCE" || -z "$TARGET" ]]; then
  echo "ERROR: --source and --target are required." >&2
  usage
  exit 2
fi

if [[ ! -d "$SOURCE" ]]; then
  echo "ERROR: Source directory does not exist: $SOURCE" >&2
  exit 1
fi

if [[ "$TARGET" != *:* ]]; then
  echo "ERROR: --target must be in user@host:/remote/path format." >&2
  exit 2
fi

REMOTE_HOST="${TARGET%%:*}"
REMOTE_DIR="${TARGET#*:}"
SRC_NORM="${SOURCE%/}/"
DST_NORM="${TARGET%/}/"
MANIFEST_FILE="/tmp/mig-checksums-$(date -u +%Y%m%dT%H%M%SZ).sha256"

RSYNC_OPTS=(
  --archive
  --numeric-ids
  --acls
  --xattrs
  --partial
  --human-readable
  --itemize-changes
  --stats
  --bwlimit="$BWLIMIT_KBPS"
  -e "ssh -p $SSH_PORT -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
)

if [[ "$MIRROR_DELETE" == "true" ]]; then
  RSYNC_OPTS+=(--delete --delete-delay)
fi

if [[ -n "$EXCLUDE_FILE" ]]; then
  if [[ ! -r "$EXCLUDE_FILE" ]]; then
    echo "ERROR: Exclude file not readable: $EXCLUDE_FILE" >&2
    exit 1
  fi
  RSYNC_OPTS+=(--exclude-from="$EXCLUDE_FILE")
fi

if [[ "$DRY_RUN" == "true" ]]; then
  RSYNC_OPTS+=(--dry-run)
  echo "[INFO] Dry-run mode enabled."
fi

echo "[1/2] Running incremental rsync: $SRC_NORM -> $DST_NORM (bwlimit=${BWLIMIT_KBPS}KB/s)"
rsync "${RSYNC_OPTS[@]}" "$SRC_NORM" "$DST_NORM"

if [[ "$DRY_RUN" == "true" || "$VERIFY_CHECKSUMS" == "false" ]]; then
  echo "[INFO] Checksum verification skipped (dry-run=$DRY_RUN, verify=$VERIFY_CHECKSUMS)."
  exit 0
fi

echo "[2/2] Generating SHA-256 manifest on source and verifying on $REMOTE_HOST:$REMOTE_DIR..."
(
  cd "$SOURCE"
  find . -type f -print0 | sort -z | xargs -0 sha256sum > "$MANIFEST_FILE"
)

FILE_COUNT=$(wc -l < "$MANIFEST_FILE" | tr -d ' ')
if [[ "$FILE_COUNT" -eq 0 ]]; then
  echo "[WARN] No regular files found in $SOURCE; nothing to checksum."
  rm -f "$MANIFEST_FILE"
  exit 0
fi

echo "[INFO] Verifying $FILE_COUNT files against remote destination..."
if ssh -p "$SSH_PORT" -o BatchMode=yes "$REMOTE_HOST" "cd '$REMOTE_DIR' && sha256sum -c --quiet -" < "$MANIFEST_FILE"; then
  echo "[PASS] All $FILE_COUNT files verified with matching SHA-256 checksums."
  rm -f "$MANIFEST_FILE"
else
  echo "[FAIL] Checksum mismatch detected! Manifest retained at: $MANIFEST_FILE" >&2
  exit 1
fi
