# SPDX-License-Identifier: GPL-3.0-only
# Shared helpers. Sourced by the other scripts; do not run directly.
set -Eeuo pipefail
trap 'echo "ERROR: ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2' ERR

CONF=/etc/ArchBtw.conf

die()     { echo "ERROR: $*" >&2; exit 1; }
confirm() { local a; read -rp "$1 Type '$2' to continue: " a; [[ $a == "$2" ]] || die "Aborted."; }
info()    { echo "==> $*"; }
warn()    { echo "WARNING: $*" >&2; }
ask()     { local a; read -rp "$1 [y/N]: " a; [[ $a == [yY] ]]; }
online()  { curl -fsS --max-time 10 -o /dev/null https://archlinux.org; }
need_net() { online || die "No network. Connect first (iwctl or nmtui)."; }
# pacman without prompts when setup.sh is driving
pac()     { if [[ ${ARCHBTW_AUTO:-0} == 1 ]]; then pacman --noconfirm "$@"; else pacman "$@"; fi; }
# Exit status 75 tells setup.sh to reboot and run the same stage again
kernel_check() {
    [[ -d /usr/lib/modules/$(uname -r) ]] && return
    echo "The kernel was upgraded. A reboot is needed before this stage can finish."
    exit 75
}
# Fails unless every file carries a signature from our db key
check_signed() {
    local f
    for f; do
        sbverify --cert /var/lib/sbctl/keys/db/db.pem "$f" >/dev/null || die "Not signed with our key: $f"
    done
}

# Every optional choice, asked once so the later stages run unattended
yn() { if ask "$1"; then echo yes; else echo no; fi; }
ask_options() {
    HARDEN=$(yn "Harden the system (firewall, AppArmor)?")
    LOCK_ROOT=no
    [[ $HARDEN == no ]] || LOCK_ROOT=$(yn "Lock the root account? (repairs then need the Arch ISO)")
    echo "Desktop: 0) none  1) KDE Plasma  2) GNOME  3) Xfce  4) Hyprland  5) Sway"
    read -rp "Choice [0]: " DESKTOP; DESKTOP=${DESKTOP:-0}
    [[ $DESKTOP =~ ^[0-5]$ ]] || die "Choose 0-5"
    TPM=$(yn "Set up TPM2 + PIN unlock?")
}
save_options() {
    printf '%s="%s"\n' HARDEN "$HARDEN" LOCK_ROOT "$LOCK_ROOT" DESKTOP "$DESKTOP" \
        TPM "$TPM" CONFIGURED yes
}
# UKI paths for every kernel in $KERNELS
ukis() {
    local k
    for k in $KERNELS; do
        printf '/efi/EFI/Linux/arch-%s.efi\n/efi/EFI/Linux/arch-%s-fallback.efi\n' "$k" "$k"
    done
}
need_root() { (( EUID == 0 )) || die "Run as root: sudo bash $0"; }

# Sets PART_LUKS from the UUID recorded at install time (device names can change).
load_conf() {
    [[ -r $CONF ]] || die "Missing $CONF"
    source "$CONF"
    KERNELS=${KERNELS:-linux}   # installs made before the kernel choice
    PART_LUKS=$(readlink -f "/dev/disk/by-uuid/$LUKS_UUID")
    [[ -b $PART_LUKS ]] || die "LUKS partition $LUKS_UUID not found"
}
export PAGER=cat SYSTEMD_PAGER=cat
