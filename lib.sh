# Shared helpers. Sourced by the numbered scripts; do not run directly.
set -Eeuo pipefail
trap 'echo "ERROR: ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2' ERR

CONF=/etc/ArchBtw.conf

die()     { echo "ERROR: $*" >&2; exit 1; }
confirm() { local a; read -rp "$1 Type '$2' to continue: " a; [[ $a == "$2" ]] || die "Aborted."; }
need_root() { (( EUID == 0 )) || die "Run as root: sudo bash $0"; }

# Sets PART_LUKS from the UUID recorded at install time (device names can change).
load_conf() {
    [[ -r $CONF ]] || die "Missing $CONF"
    source "$CONF"
    PART_LUKS=$(readlink -f "/dev/disk/by-uuid/$LUKS_UUID")
    [[ -b $PART_LUKS ]] || die "LUKS partition $LUKS_UUID not found"
}
