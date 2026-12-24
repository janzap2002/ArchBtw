#!/usr/bin/env bash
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
[[ $(findmnt -no OPTIONS /.snapshots) =~ subvol=/?@snapshots(,|$) ]] || die "wrong /.snapshots"
[[ $(stat -c %a /var/tmp) == 1777 && $(stat -c %a /.snapshots) == 750 ]] || die "bad permissions"
for u in arch-linux arch-linux-fallback; do
    [[ -s /efi/EFI/Linux/$u.efi ]] || die "Missing UKI $u"
done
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
[[ -z $FAILED ]] || die "Failed units: $FAILED"
echo "Running: $(uname -r) / Installed: $(pacman -Q linux)"
echo "Automated checks passed. Still review the sbctl verify output above."
