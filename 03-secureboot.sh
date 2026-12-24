#!/usr/bin/env bash
# Secure Boot setup. Firmware must be in Setup Mode.
# Usage: sudo bash 03-secureboot.sh /mounted/external/dir
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root
DEST=${1:?Usage: sudo bash 03-secureboot.sh /mounted/external/dir}
mountpoint -q /efi || die "/efi not mounted"

VAR=/sys/firmware/efi/efivars/SetupMode-8be4df61-93ca-11d2-aa0d-00e098032b8c
[[ $(od -An -tu1 -j4 -N1 "$VAR" | tr -d ' ') == 1 ]] \
    || die "Not in Setup Mode. Clear Secure Boot keys in firmware first."

[[ -d /var/lib/sbctl/keys ]] || sbctl create-keys

LOADER=/usr/lib/systemd/boot/efi/systemd-bootx64.efi
sbctl sign -s -o "$LOADER.signed" "$LOADER"
# install always copies, and picks the .signed loader over the unsigned one
bootctl --esp-path=/efi install
for f in /efi/EFI/systemd/systemd-bootx64.efi /efi/EFI/BOOT/BOOTX64.EFI; do
    cmp -s "$LOADER.signed" "$f" || die "Signed loader was not installed: $f"
done
for f in /efi/EFI/systemd/systemd-bootx64.efi /efi/EFI/BOOT/BOOTX64.EFI \
         /efi/EFI/Linux/arch-linux.efi /efi/EFI/Linux/arch-linux-fallback.efi; do
    sbctl sign -s "$f"
done

sbctl verify
confirm "Are the loader, fallback loader and both UKIs shown as signed?" yes
# Back up before touching the firmware; any failure stops here
bash "$(dirname "$(readlink -f "$0")")/04-backup.sh" "$DEST"
sbctl enroll-keys -m      # -m keeps Microsoft keys (option ROMs may need them)
sbctl status
echo "Enable Secure Boot in firmware, reboot, check: sbctl status"
echo "Then run: sudo bash verify.sh"
