#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Health check, any time: sudo bash verify.sh
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root; load_conf
findmnt --verify
mountpoint -q /efi || die "/efi not mounted"
SB=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c
[[ $(od -An -tu1 -j4 -N1 "$SB" | tr -d ' ') == 1 ]] || die "Secure Boot is not enabled"
systemctl is-active --quiet snapper-timeline.timer || die "timeline timer inactive"
systemctl is-active --quiet snapper-cleanup.timer || die "cleanup timer inactive"
[[ $(findmnt -no OPTIONS /) =~ subvol=/?@(,|$) ]] || die "/ is not @"
for pair in @home:/home @srv:/srv @var_log:/var/log @var_cache:/var/cache @var_tmp:/var/tmp; do
    [[ $(findmnt -no OPTIONS "${pair#*:}") =~ subvol=/?${pair%:*}(,|$) ]] || die "wrong ${pair#*:}"
done
df -h /efi
[[ $(findmnt -no OPTIONS /.snapshots) =~ subvol=/?@snapshots(,|$) ]] || die "wrong /.snapshots"
[[ $(stat -c %a /var/tmp) == 1777 && $(stat -c %a /.snapshots) == 750 ]] || die "bad permissions"
while read -r u; do
    [[ -s $u ]] || die "Missing UKI $u"
done < <(ukis)
cryptsetup status cryptroot
grep -qF "rd.luks.name=$LUKS_UUID=cryptroot" /proc/cmdline || die "Booted with a different LUKS UUID"
HOOKS=$(pacman -Qlq sbctl | grep -E 'libalpm/hooks/.|initcpio/post/.') || die "sbctl signing hooks missing"
echo "$HOOKS"
snapper -c root list
sbctl status
sbctl verify
bootctl status
btrfs subvolume list /
FAILED=$(systemctl --failed --no-legend --plain)
# TPM measurement units fail on some hardware; warn instead of stopping setup
TPM_RE='^systemd-(tpm2-setup|pcrproduct|pcrlogin@)'
TPM_FAILED=$(grep -E "$TPM_RE" <<<"$FAILED" || true)
FAILED=$(grep -vE "$TPM_RE" <<<"$FAILED" || true)
[[ -z $TPM_FAILED ]] || warn "TPM units failed: $TPM_FAILED"
[[ -z $FAILED ]] || die "Failed units: $FAILED"
swapon --show
if [[ -e /etc/systemd/zram-generator.conf ]]; then
    grep -q '^/dev/zram0 ' /proc/swaps || die "zram swap is not active"
    zramctl
    [[ $(cat /sys/module/zswap/parameters/enabled) == N ]] || die "zswap is still enabled"
fi
if systemctl is-enabled --quiet nftables; then
    # nftables.service exits after loading, so check the rules, not the unit
    grep -q 'policy drop' <<<"$(nft list chain inet filter input)" \
        || die "Firewall is enabled but its rules are not loaded"
fi
for t in btrfs-scrub@-.timer paccache.timer; do
    systemctl is-active --quiet "$t" || warn "$t is inactive (run: setup.sh resume snapper)"
done
if grep -Eq 'lsm=[^ ]*apparmor' /proc/cmdline; then
    aa-enabled || die "AppArmor is not enabled"
fi
read -ra K <<<"$KERNELS"
echo "Running: $(uname -r)"
pacman -Q "${K[@]}"
echo "Automated checks passed. Still review the sbctl verify output above."
