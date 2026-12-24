#!/usr/bin/env bash
# Basic installation. Run from the Arch ISO: bash 01-install.sh
# Interactive. DESTROYS the selected disk.
source "$(dirname "$(readlink -f "$0")")/lib.sh"
SRC=$(dirname "$(readlink -f "$0")")

need_root
[[ -d /sys/firmware/efi ]] || die "Not booted in UEFI mode"
! mountpoint -q /mnt || die "/mnt is mounted. Run: umount -R /mnt"
[[ ! -e /dev/mapper/cryptroot ]] || die "cryptroot is open. Run: cryptsetup close cryptroot"

### Configuration ###
lsblk -d -o NAME,SIZE,TYPE,MODEL,SERIAL,WWN
while true; do
    read -rp "Target disk (e.g. /dev/nvme0n1): " DISK
    DISK=$(readlink -f -- "$DISK" || true)
    [[ -b $DISK && $(lsblk -dnro TYPE "$DISK") == disk ]] && break
    echo "Not a whole disk."
done

LIVE=$(findmnt -no SOURCE /run/archiso/bootmnt || true)
if [[ -n $LIVE ]]; then
    LIVE_PARENT=$(lsblk -dnro PKNAME "$LIVE" || true)
    [[ $DISK != "$LIVE" && $DISK != "/dev/$LIVE_PARENT" ]] || die "That is the live medium"
fi

NODES=$(lsblk -nrpo NAME,TYPE "$DISK")
awk '$2!="disk" && $2!="part"{f=1} END{exit f}' <<<"$NODES" \
    || die "Disk has active LVM/RAID/dm mappings. Close them first."
MOUNTS=$(lsblk -nro MOUNTPOINTS "$DISK")
[[ -z ${MOUNTS//[[:space:]]/} ]] || die "Disk has mounted filesystems or active swap"

case $DISK in *[0-9]) P=p ;; *) P= ;; esac
PART_EFI=${DISK}${P}1
PART_LUKS=${DISK}${P}2

read -rp "EFI size in GiB [1]: " EFI_SIZE; EFI_SIZE=${EFI_SIZE:-1}
[[ $EFI_SIZE =~ ^([1-9]|1[0-6])$ ]] || die "EFI size must be 1-16"
(( $(lsblk -dbnro SIZE "$DISK") >= (EFI_SIZE + 8) * 1073741824 )) || die "Disk too small"

read -rp "Username: " USERNAME
[[ $USERNAME =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || die "Invalid username"
case $USERNAME in root|bin|daemon|nobody|systemd-*|dbus|polkitd) die "Reserved username" ;; esac

read -rp "Hostname: " HOST
[[ $HOST =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || die "Invalid hostname"
read -rp "Timezone [UTC]: " TZONE; TZONE=${TZONE:-UTC}
[[ -f /usr/share/zoneinfo/$TZONE ]] || die "Unknown timezone"
read -rp "Locale [en_US.UTF-8]: " LOCALE; LOCALE=${LOCALE:-en_US.UTF-8}
grep -q "^$LOCALE UTF-8" /usr/share/i18n/SUPPORTED || die "Unsupported locale"
read -rp "Console keymap [us]: " KEYMAP; KEYMAP=${KEYMAP:-us}
loadkeys "$KEYMAP" || die "Unknown keymap (it is now active for passphrase entry if valid)"

read -rp "Extra packages (e.g. linux-headers iwd compsize): " -a EXTRA
for p in "${EXTRA[@]}"; do
    [[ $p =~ ^[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]] || die "Invalid package name: $p"
done

lsblk -o NAME,SIZE,FSTYPE,MODEL,SERIAL "$DISK"
confirm "ALL DATA ON $DISK WILL BE DESTROYED." "$DISK"

### Partition, encrypt, format ###
sgdisk -Z "$DISK"
sgdisk -n1:0:+"${EFI_SIZE}"G -t1:ef00 -c1:EFI -n2:0:0 -t2:8309 -c2:CRYPTROOT "$DISK"
partprobe "$DISK"; udevadm settle
[[ -b $PART_EFI && -b $PART_LUKS ]] || die "Partitions not created"

cryptsetup luksFormat --type luks2 --pbkdf argon2id "$PART_LUKS"
cryptsetup open "$PART_LUKS" cryptroot
mkfs.fat -F32 -n EFI "$PART_EFI"
mkfs.btrfs -f -L linuxroot /dev/mapper/cryptroot

### Subvolumes and mounts ###
mount -o subvolid=5 /dev/mapper/cryptroot /mnt
for v in @ @home @srv @var_log @var_cache @var_tmp @snapshots; do
    btrfs subvolume create "/mnt/$v"
done
umount /mnt

OPTS=noatime,compress=zstd:3
mount -o "$OPTS,subvol=@" /dev/mapper/cryptroot /mnt
mkdir -p /mnt/{efi,home,srv,var/log,var/cache,var/tmp,.snapshots}
for pair in @home:home @srv:srv @var_log:var/log @var_cache:var/cache \
            @var_tmp:var/tmp @snapshots:.snapshots; do
    mount -o "$OPTS,subvol=${pair%:*}" /dev/mapper/cryptroot "/mnt/${pair#*:}"
done
mount -o fmask=0077,dmask=0077 "$PART_EFI" /mnt/efi
chmod 1777 /mnt/var/tmp
chmod 750 /mnt/.snapshots
# Plain directories, so systemd does not create nested subvolumes inside @
mkdir -p /mnt/var/lib/{machines,portables}

### Base system ###
case $(awk -F': ' '/^vendor_id/{v=$2} END{print v}' /proc/cpuinfo) in
    AuthenticAMD) UCODE=amd-ucode ;;
    GenuineIntel) UCODE=intel-ucode ;;
    *) die "Unknown CPU vendor" ;;
esac

pacstrap -K /mnt base base-devel linux linux-firmware "$UCODE" \
    vim nano mkinitcpio cryptsetup btrfs-progs dosfstools util-linux \
    git unzip sbctl snapper snap-pac networkmanager sudo efibootmgr gnupg "${EXTRA[@]}"

genfstab -U /mnt > /mnt/etc/fstab
sed -i -E '/btrfs/ s/,subvolid=[0-9]+//' /mnt/etc/fstab
! grep -q 'subvolid=' /mnt/etc/fstab || die "subvolid= still in fstab"
cat /mnt/etc/fstab
confirm "Check fstab above." yes

### Configuration ###
ln -sf "/usr/share/zoneinfo/$TZONE" /mnt/etc/localtime
arch-chroot /mnt hwclock --systohc
echo "$HOST" > /mnt/etc/hostname
printf '127.0.0.1 localhost\n::1 localhost\n127.0.1.1 %s\n' "$HOST" > /mnt/etc/hosts
echo "$LOCALE UTF-8" >> /mnt/etc/locale.gen
arch-chroot /mnt locale-gen
echo "LANG=$LOCALE" > /mnt/etc/locale.conf
echo "KEYMAP=$KEYMAP" > /mnt/etc/vconsole.conf

arch-chroot /mnt useradd -m -G wheel "$USERNAME"
echo '%wheel ALL=(ALL:ALL) ALL' > /mnt/etc/sudoers.d/10-wheel
chmod 440 /mnt/etc/sudoers.d/10-wheel
arch-chroot /mnt visudo -c

echo "Password for $USERNAME:"; until arch-chroot /mnt passwd "$USERNAME"; do :; done
echo "Password for root:";      until arch-chroot /mnt passwd root; do :; done

arch-chroot /mnt systemctl enable NetworkManager systemd-timesyncd
if [[ " ${EXTRA[*]} " == *" iwd "* ]]; then
    mkdir -p /mnt/etc/NetworkManager/conf.d
    printf '[device]\nwifi.backend=iwd\n' > /mnt/etc/NetworkManager/conf.d/wifi_backend.conf
fi

### UKI and boot loader ###
LUKS_UUID=$(cryptsetup luksUUID "$PART_LUKS")
mkdir -p /mnt/etc/kernel /mnt/efi/EFI/Linux
echo "rd.luks.name=$LUKS_UUID=cryptroot root=/dev/mapper/cryptroot rootfstype=btrfs rootflags=subvol=@ rw" \
    > /mnt/etc/kernel/cmdline

sed -i 's/^HOOKS=.*/HOOKS=(base systemd keyboard autodetect microcode modconf kms sd-vconsole block sd-encrypt filesystems fsck)/' \
    /mnt/etc/mkinitcpio.conf

cat > /mnt/etc/mkinitcpio.d/linux.preset <<'PRESET'
ALL_config="/etc/mkinitcpio.conf"
ALL_kver="/boot/vmlinuz-linux"
PRESETS=('default' 'fallback')
default_uki="/efi/EFI/Linux/arch-linux.efi"
fallback_uki="/efi/EFI/Linux/arch-linux-fallback.efi"
fallback_options="-S autodetect"
PRESET

arch-chroot /mnt mkinitcpio -P
for u in arch-linux arch-linux-fallback; do
    [[ -s /mnt/efi/EFI/Linux/$u.efi ]] || die "Missing UKI $u"
done

arch-chroot /mnt bootctl --esp-path=/efi --variables=yes install
printf 'default arch-linux.efi\ntimeout 3\nconsole-mode max\neditor no\nauto-firmware yes\n' \
    > /mnt/efi/loader/loader.conf
efibootmgr | grep -q 'Linux Boot Manager' \
    || echo "WARNING: no 'Linux Boot Manager' firmware entry. Check efibootmgr."

### Record config and copy the scripts ###
printf 'LUKS_UUID=%s\nUSERNAME=%s\n' "$LUKS_UUID" "$USERNAME" > "/mnt$CONF"
mkdir -p "/mnt/home/$USERNAME/ArchBtw"
cp "$SRC"/*.sh "$SRC"/*.md "/mnt/home/$USERNAME/ArchBtw/"
arch-chroot /mnt chown -R "$USERNAME:$USERNAME" "/home/$USERNAME/ArchBtw"

sync
umount -R /mnt
cryptsetup close cryptroot
echo "Done. Remove the ISO, reboot, then: sudo bash ~/ArchBtw/02-snapper.sh"
