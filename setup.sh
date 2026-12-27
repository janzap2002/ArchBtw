#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# The only script you run. On the Arch ISO it installs; after that a boot
# service continues on tty1, across reboots, until everything is done.
#   bash setup.sh                    on the Arch ISO: install
#   sudo bash setup.sh               continue now
#   sudo bash setup.sh verify        health check
#   sudo bash setup.sh backup DIR    new encrypted backup
#   sudo bash setup.sh lab           security lab, run from your desktop
#   sudo bash setup.sh tpm           enroll TPM2 again
#   sudo bash setup.sh resume STEP   run again from STEP
#   sudo bash setup.sh disable       stop continuing at boot
# Steps: snapper keys secureboot harden desktop tpm check done
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root
SRC=$(dirname "$(readlink -f "$0")")
if [[ $# -eq 0 && -d /run/archiso ]]; then exec bash "$SRC/install.sh"; fi

LIB=/usr/local/lib/ArchBtw      # root-owned: never run root scripts from $HOME automatically
STATE=/var/lib/archbtw/step
UNIT=/etc/systemd/system/archbtw-setup.service
KEY=/var/lib/sbctl/keys/db/db.pem
DBVAR=/sys/firmware/efi/efivars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f
STEPS=(snapper keys secureboot harden desktop tpm check done)
export ARCHBTW_AUTO=1

save() { mkdir -p "${STATE%/*}"; echo "$1" > "$STATE"; STEP=$1; }
next() {
    local i
    for i in "${!STEPS[@]}"; do
        [[ ${STEPS[i]} != "$STEP" ]] || { save "${STEPS[i+1]:-done}"; return; }
    done
    die "Unknown step: $STEP"
}
enable_service() {
    if [[ $SRC != "$LIB" ]]; then
        install -d -m 755 "$LIB"
        install -m 644 "$SRC"/*.sh "$SRC"/*.md "$SRC"/LICENSE "$LIB"/
    fi
    cat > "$UNIT" <<UNITEND
[Unit]
Description=ArchBtw automated setup
After=systemd-user-sessions.service NetworkManager.service systemd-vconsole-setup.service
Before=getty@tty1.service display-manager.service

[Service]
Type=oneshot
ExecStart=/usr/bin/bash $LIB/setup.sh
Environment=HOME=/root TERM=linux
StandardInput=tty-force
StandardOutput=tty
StandardError=tty
TTYPath=/dev/tty1
TTYReset=yes
TimeoutStartSec=infinity

[Install]
WantedBy=multi-user.target
UNITEND
    rm -f /etc/profile.d/zz-archbtw.sh      # login hook from older versions
    systemctl enable archbtw-setup.service
}
reboot_now() {
    info "Rebooting in 5 seconds. Setup continues by itself."
    sleep 5
    systemctl reboot "$@" || systemctl reboot
    exit 0
}
firmware() {
    echo; echo "MANUAL STEP: $1"
    read -rp "Press Enter to reboot into firmware settings. " _
    reboot_now --firmware-setup
}
net() {
    local i
    for i in 1 2 3 4 5 6; do online && return; sleep 5; done
    until online; do
        read -rp "No network. Press Enter to open nmtui. " _
        nmtui || true
    done
}
# Runs one stage. Status 75 means "reboot, then run this stage again".
run() {
    local rc a
    while true; do
        rc=0; bash "$SRC/$1" "${@:2}" || rc=$?
        case $rc in
            0)  return 0 ;;
            75) reboot_now ;;
        esac
        warn "$1 failed (status $rc). Read the ERROR line above."
        read -rp "r) retry  s) skip  n) network  q) log in, retry at next boot [r]: " a
        case $a in
            s)  case $STEP in
                    snapper|keys|secureboot) warn "$STEP is required" ;;
                    *) return 0 ;;
                esac ;;
            n)  nmtui || true ;;
            q)  exit 0 ;;
        esac
    done
}
efivar() { od -An -tu1 -j4 -N1 "/sys/firmware/efi/efivars/$1-8be4df61-93ca-11d2-aa0d-00e098032b8c" | tr -d ' '; }
# True if our signing certificate is already in the firmware's db
enrolled() {
    local cert db
    [[ -r $KEY && -r $DBVAR ]] || return 1
    cert=$(openssl x509 -in "$KEY" -outform DER | od -An -tx1 -v | tr -d ' \n')
    db=$(od -An -tx1 -v "$DBVAR" | tr -d ' \n')
    [[ -n $cert && $db == *"$cert"* ]]
}

case ${1:-run} in
    enable)  enable_service; [[ -e $STATE ]] || save snapper; exit 0 ;;
    verify)  exec bash "$SRC/verify.sh" ;;
    backup)  ARCHBTW_AUTO=0 exec bash "$SRC/backup.sh" "${2:?Usage: setup.sh backup DIR}" ;;
    lab)     exec bash "$SRC/cyberlab.sh" ;;
    tpm)     exec bash "$SRC/tpm.sh" ;;
    disable) systemctl disable archbtw-setup.service; info "Disabled."; exit 0 ;;
    resume)  [[ " ${STEPS[*]} " == *" ${2:-} "* ]] || die "Steps: ${STEPS[*]}"
             save "$2"; enable_service ;;
    run)     ;;
    *)       die "Usage: setup.sh [verify | backup DIR | lab | tpm | resume STEP | disable]" ;;
esac

exec 9>/run/archbtw-setup.lock
flock -n 9 || die "Setup is already running (see tty1)"
STEP=$(cat "$STATE" 2>/dev/null || echo snapper)
[[ $STEP != done ]] || { info "Setup is complete."; exit 0; }
load_conf
# Installs made by an older version have no saved answers yet
if [[ -z ${CONFIGURED:-} ]]; then ask_options; save_options >> "$CONF"; load_conf; fi
[[ -e $UNIT ]] || enable_service

while true; do
    info "Step: $STEP"
    case $STEP in
        snapper)
            net; run snapper.sh; next; reboot_now ;;
        keys)
            # "enrolled" also covers a power cut right after enrollment
            if [[ $(efivar SetupMode) != 1 ]]; then
                if enrolled; then next; continue; fi
                firmware "clear the Secure Boot keys (Setup Mode) and leave Secure Boot OFF."
            fi
            net
            until mountpoint -q /mnt; do
                lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS
                read -rp "Plug in the backup drive. Partition (e.g. /dev/sda1): " dev
                mount "$dev" /mnt || warn "Could not mount '$dev'"
            done
            run secureboot.sh /mnt
            umount /mnt || warn "Unmount /mnt yourself"
            next
            firmware "turn Secure Boot ON." ;;
        secureboot)
            [[ $(efivar SecureBoot) == 1 ]] || firmware "Secure Boot is still off. Turn it ON."
            run verify.sh; next ;;
        harden)
            if [[ $HARDEN == yes ]]; then net; run harden.sh; next; reboot_now; fi
            next ;;
        desktop)
            if [[ $DESKTOP != 0 ]]; then net; run desktop.sh; fi
            next ;;
        tpm)
            if [[ $TPM == yes ]]; then net; run tpm.sh; next; reboot_now; fi
            next ;;
        check)
            run verify.sh; next ;;
        done|lab)       # "lab" was a boot step in older versions
            systemctl disable archbtw-setup.service
            info "Setup complete."
            if [[ $LAB == yes ]]; then
                echo "Security lab: after logging in to your desktop, run: sudo bash ~/ArchBtw/setup.sh lab"
                read -rp "Press Enter to reboot. " _
            fi
            reboot_now ;;
        *) die "Unknown step: $STEP (use: setup.sh resume STEP)" ;;
    esac
done
