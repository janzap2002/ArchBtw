#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# TPM2 + PIN stage. Safe to rerun: sudo bash setup.sh tpm
# Passphrase and recovery key stay enrolled.
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root; load_conf; need_net

SB=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c
[[ $(od -An -tu1 -j4 -N1 "$SB" | tr -d ' ') == 1 ]] || die "Enable Secure Boot first"
[[ -c /dev/tpmrm0 ]] || die "No TPM2 found. Check the firmware settings."
SLOTS=$(systemd-cryptenroll "$PART_LUKS")
grep -qw recovery <<<"$SLOTS" || die "No recovery key enrolled. Run: setup.sh backup DIR"

pac -Syu --needed tpm2-tss sbsigntools
kernel_check

if ! grep -q 'tpm2-device=' /etc/kernel/cmdline; then
    sed -i "1s/\$/ rd.luks.options=$LUKS_UUID=tpm2-device=auto/" /etc/kernel/cmdline
fi
mkinitcpio -P
sbctl verify
mapfile -t UKIS < <(ukis)
check_signed "${UKIS[@]}"

info "Enter your disk passphrase, then choose a PIN."
systemd-cryptenroll "$PART_LUKS" --wipe-slot=tpm2 --tpm2-device=auto \
    --tpm2-pcrs=7 --tpm2-with-pin=yes
echo "Done. The next boot unlocks with the PIN."
