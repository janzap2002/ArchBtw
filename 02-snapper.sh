#!/usr/bin/env bash
# Snapper setup. Run after first boot: sudo bash 02-snapper.sh
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root
mountpoint -q /efi || die "/efi not mounted"
[[ $(findmnt -no OPTIONS /.snapshots) =~ subvol=/?@snapshots(,|$) ]] || die "/.snapshots is not @snapshots"

# Safe to rerun: the subvolume swap is skipped once the config exists
if [[ ! -e /etc/snapper/configs/root ]]; then
    # On failure, drop Snapper's own subvolume (inode 256) and remount @snapshots
    restore() {
        if ! mountpoint -q /.snapshots; then
            [[ $(stat -c %i /.snapshots 2>/dev/null) != 256 ]] || btrfs subvolume delete /.snapshots || true
            mkdir -p -m 750 /.snapshots && mount /.snapshots
        fi
    }
    trap restore EXIT
    umount /.snapshots
    rmdir /.snapshots
    snapper -c root create-config /
    btrfs subvolume delete /.snapshots
    mkdir -m 750 /.snapshots
    mount /.snapshots
    trap - EXIT
fi
chmod 750 /.snapshots

snapper -c root set-config TIMELINE_CREATE=yes TIMELINE_CLEANUP=yes NUMBER_CLEANUP=yes \
    NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=5 TIMELINE_LIMIT_HOURLY=5 \
    TIMELINE_LIMIT_DAILY=7 TIMELINE_LIMIT_WEEKLY=4 TIMELINE_LIMIT_MONTHLY=3 \
    TIMELINE_LIMIT_YEARLY=0
systemctl enable --now snapper-timeline.timer snapper-cleanup.timer
snapper -c root create --description "Initial working installation"

pacman -Syu
snapper -c root list
echo "Reboot, then run 03-secureboot.sh"
