#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Secure Boot stage (run by setup.sh). Firmware must be in Setup Mode.
# Argument: mounted external directory for the backup.
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root; load_conf
DEST=${1:?Usage: secureboot.sh /mounted/external/dir}
mountpoint -q /efi || die "/efi not mounted"

VAR=/sys/firmware/efi/efivars/SetupMode-8be4df61-93ca-11d2-aa0d-00e098032b8c
[[ $(od -An -tu1 -j4 -N1 "$VAR" | tr -d ' ') == 1 ]] \
    || die "Not in Setup Mode. Clear Secure Boot keys in firmware first."

command -v sbverify >/dev/null || pac -S --needed sbsigntools

[[ -d /var/lib/sbctl/keys ]] || sbctl create-keys

LOADER=/usr/lib/systemd/boot/efi/systemd-bootx64.efi
sbctl sign -s -o "$LOADER.signed" "$LOADER"
# install always copies, and picks the .signed loader over the unsigned one
bootctl --esp-path=/efi install
for f in /efi/EFI/systemd/systemd-bootx64.efi /efi/EFI/BOOT/BOOTX64.EFI; do
    cmp -s "$LOADER.signed" "$f" || die "Signed loader was not installed: $f"
done
# Copies the newly signed loader to the ESP at boot after systemd upgrades
systemctl enable systemd-boot-update.service
mapfile -t UKIS < <(ukis)
for f in /efi/EFI/systemd/systemd-bootx64.efi /efi/EFI/BOOT/BOOTX64.EFI "${UKIS[@]}"; do
    sbctl sign -s "$f"
done

sbctl verify
check_signed /efi/EFI/systemd/systemd-bootx64.efi /efi/EFI/BOOT/BOOTX64.EFI "${UKIS[@]}"
# Back up before touching the firmware; any failure stops here
bash "$(dirname "$(readlink -f "$0")")/backup.sh" "$DEST"
sbctl enroll-keys -m      # -m keeps Microsoft keys (option ROMs may need them)
sbctl status
