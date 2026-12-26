#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Recovery key + encrypted backups. sudo bash setup.sh backup /path/to/usb
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root; load_conf
DEST=${1:?Usage: sudo bash setup.sh backup /mounted/external/dir}
[[ -d $DEST ]] || die "No such directory"
SRC_DEV=$(findmnt -nvo SOURCE -T "$DEST")
[[ -b $SRC_DEV ]] || die "Destination is not on a local block device"
disks_of() { lsblk -srnpo NAME,TYPE "$1" | awk '$2=="disk"{print $1}'; }
SYS_DISKS=$(disks_of "$PART_LUKS")
DEST_DISKS=$(disks_of "$SRC_DEV")
[[ -n $SYS_DISKS && -n $DEST_DISKS ]] || die "Cannot identify the physical disks"
! grep -qxFf <(echo "$SYS_DISKS") <<<"$DEST_DISKS" || die "Destination is on the system disk"
case $(findmnt -no FSTYPE -T "$DEST") in tmpfs|ramfs) die "Destination is in RAM" ;; esac
[[ -d /var/lib/sbctl/keys ]] || die "No signing keys yet. Run setup.sh first"

# Enroll without asking the first time
SLOTS=$(systemd-cryptenroll "$PART_LUKS")
if ! grep -qw recovery <<<"$SLOTS" || { [[ ${ARCHBTW_AUTO:-0} != 1 ]] && ask "Enroll an additional recovery key?"; }; then
    systemd-cryptenroll "$PART_LUKS" --recovery-key
    confirm "Write the key down; store it away from the header backup." SAVED
fi

umask 077
T=$(mktemp -d /run/arch-backup.XXXXXX)
export GNUPGHOME=$T/gnupg
mkdir "$GNUPGHOME"
trap 'gpgconf --kill gpg-agent || true; rm -rf "$T"' EXIT

cryptsetup luksHeaderBackup "$PART_LUKS" --header-backup-file "$T/luks-header.img"
tar -C /var/lib -cf "$T/sbctl-keys.tar" sbctl
tar -C / -cf "$T/system-config.tar" etc/ArchBtw.conf etc/kernel/cmdline etc/fstab \
    etc/mkinitcpio.conf etc/mkinitcpio.d efi/loader/loader.conf

# Ask once; gpg gets it on fd 3, so no pinentry popups or timeouts
while true; do
    IFS= read -rsp "Backup passphrase: " PASS; echo
    IFS= read -rsp "Repeat it: " PASS2; echo
    [[ -n $PASS && $PASS == "$PASS2" ]] && break
    echo "Empty or not matching, try again."
done
GPG=(gpg --batch --no-symkey-cache --pinentry-mode loopback --passphrase-fd 3)

STAMP=$(date +%Y%m%d-%H%M%S)
FINAL=$DEST/arch-backup-$STAMP
OUT=$FINAL.partial   # renamed only after every file verifies
mkdir "$OUT"
for f in luks-header.img sbctl-keys.tar system-config.tar; do
    "${GPG[@]}" --symmetric --cipher-algo AES256 -o "$OUT/$f.gpg" "$T/$f" 3<<<"$PASS"
    sync
    want=$(sha256sum < "$T/$f")
    got=$("${GPG[@]}" --decrypt "$OUT/$f.gpg" 3<<<"$PASS" | sha256sum)
    [[ $want == "$got" ]] || die "Verification failed: $f"
    echo "${want%% *}  $f" >> "$OUT/SHA256SUMS"
done
mv -T "$OUT" "$FINAL"
sync
echo "Verified backups in $FINAL. Keep two offline copies."
echo "Covers the LUKS header, Secure Boot keys and boot config only: NOT your files or the OS."
