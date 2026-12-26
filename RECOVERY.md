# Recovery (from the Arch ISO, as root). Practise in a VM.

## Root rollback
Do not use `snapper rollback`; this system boots `subvol=@` by name.

    cryptsetup open /dev/XXXp2 cryptroot
    mount -o subvolid=5 /dev/mapper/cryptroot /mnt
    ls /mnt/@snapshots/*/info.xml          # pick a number N
    [ ! -e /mnt/@.new ] && [ ! -e /mnt/@.broken ] &&
      btrfs subvolume snapshot /mnt/@snapshots/N/snapshot /mnt/@.new
    ls /mnt/@.new/usr/lib/modules /mnt/@.new/boot/vmlinuz-linux*
    mv -T /mnt/@ /mnt/@.broken &&
      { mv -T /mnt/@.new /mnt/@ || mv -T /mnt/@.broken /mnt/@; }
    ls -d /mnt/@                           # must exist before you continue
    umount /mnt

If interrupted between the two `mv` commands, `@` is missing. With the top level
mounted, finish with `mv /mnt/@.new /mnt/@`, or undo with `mv /mnt/@.broken /mnt/@`.

    mount -o noatime,compress=zstd:3,subvol=@ /dev/mapper/cryptroot /mnt
    mount /dev/XXXp1 /mnt/efi
    mount -o subvol=@var_log /dev/mapper/cryptroot /mnt/var/log
    mount -o subvol=@var_cache /dev/mapper/cryptroot /mnt/var/cache
    rm -f /mnt/var/lib/pacman/db.lck       # left in snap-pac pre-snapshots
    cat /mnt/etc/kernel/cmdline            # UUID must match: cryptsetup luksUUID /dev/XXXp2
    arch-chroot /mnt mkinitcpio -P
    arch-chroot /mnt sbctl verify          # sign any unsigned UKI with: sbctl sign -s FILE
    umount -R /mnt && reboot

If the snapshot predates the signing keys, restore them before `mkinitcpio -P`:

    gpg -d sbctl-keys.tar.gpg | tar -C /mnt/var/lib -xf -

Delete `@.broken` only after a good boot with Secure Boot active.
/home, /srv, /var/log, /var/cache and /var/tmp are not rolled back.

## TPM2 unlock stopped working
Expected after Secure Boot key changes and some firmware updates. Unlock with your
passphrase or recovery key, check Secure Boot is on, then enroll again:

    sudo bash ~/ArchBtw/setup.sh tpm

To remove TPM2 unlock: `sudo systemd-cryptenroll --wipe-slot=tpm2 /dev/XXXp2`

## Boot files damaged or missing on the EFI partition
From the ISO, mount the system as under "Root rollback" (the `mount` lines), then:

    arch-chroot /mnt bootctl --esp-path=/efi install
    arch-chroot /mnt mkinitcpio -P
    arch-chroot /mnt sbctl verify          # sign anything unsigned: sbctl sign -s FILE

If `/efi/loader/loader.conf` is gone, restore it from `system-config.tar.gpg`.
Do not reformat the EFI partition unless it cannot be mounted or repaired.

## Signing keys lost
Turn Secure Boot off, boot, clear the firmware keys (Setup Mode), then move any
remains of `/var/lib/sbctl` aside and run
`sudo bash ~/ArchBtw/setup.sh resume keys` with the backup drive plugged in. If you
use TPM2 unlock, run `sudo bash ~/ArchBtw/setup.sh tpm` again.

## LUKS header restore
This can revive old passphrases and overwrites the current header.

    umask 077
    gpg -d luks-header.img.gpg > /run/luks-header.img
    sha256sum /run/luks-header.img         # compare with SHA256SUMS
    cryptsetup luksUUID /run/luks-header.img
    cryptsetup luksUUID /dev/XXXp2         # must match, if the header is still readable
    cryptsetup luksHeaderRestore /dev/XXXp2 --header-backup-file /run/luks-header.img
    cryptsetup open --test-passphrase /dev/XXXp2
    rm /run/luks-header.img

## Boot configuration files
Extract to a scratch directory, compare, and copy back only what you need:

    mkdir /run/oldconf
    gpg -d system-config.tar.gpg | tar -C /run/oldconf -xf -
