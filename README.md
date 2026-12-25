# ArchBtw

Interactive Bash scripts that install Arch Linux with LUKS2 encryption, Btrfs snapshots, unified kernel images and Secure Boot.

> [!WARNING]
> `01-install.sh` **erases the entire disk you select**.

## What you get

- GPT disk with an EFI partition (1 GiB by default) and a LUKS2 (argon2id) partition
- Btrfs with zstd compression and separate subvolumes: `@`, `@home`, `@srv`, `@var_log`, `@var_cache`, `@var_tmp`, `@snapshots`
- systemd-boot with default and fallback unified kernel images (UKIs)
- Snapper timeline snapshots, plus pacman pre/post snapshots via `snap-pac`
- Secure Boot with your own keys (`sbctl`), keeping Microsoft's keys
- Encrypted, verified backups of the LUKS header, signing keys and boot config
- NetworkManager, time sync and a sudo user
- Optional hardening: firewall, AppArmor and kernel settings

No desktop environment or swap is set up.

## Requirements

- x86_64 machine with an Intel or AMD CPU, booted in UEFI mode
- Firmware that can enter Secure Boot **Setup Mode** (check that it can also restore factory keys)
- Arch ISO USB stick and an internet connection
- A second USB drive or external disk for backups, physically separate from the system disk (another partition on the same disk is rejected)

## Usage

### 0. Bootable Arch ISO

Download from [Arch Linux official site](https://archlinux.org/download/).

### 1. Install (from the Arch ISO)

Turn Secure Boot off in firmware and boot the USB stick. On Wi-Fi, connect first (skip this on Ethernet):

```bash
iwctl
device list                          # find your device name, e.g. wlan0
station wlan0 scan
station wlan0 get-networks
station wlan0 connect "YourNetwork"  # enter the Wi-Fi password
exit
ping -c 3 archlinux.org              # check the connection
```

Then get the scripts and run the installer:

```bash
pacman -Syy
pacman-key --init
pacman -S git
git clone https://github.com/janzap2002/ArchBtw.git
bash ArchBtw/01-install.sh
```

The script asks for the disk, EFI size, username, hostname, timezone, locale, keymap and extra packages, then for your passphrases. Check the disk's model and size before confirming.

Remove the USB stick and reboot.

### 2. Snapshots (first boot)

The installer copies the scripts to `~/ArchBtw`. For Wi-Fi, run `nmtui`.

```bash
sudo bash ~/ArchBtw/02-snapper.sh
reboot
```

This configures Snapper and runs a full system upgrade.

### 3. Secure Boot and backup

1. Run `systemctl reboot --firmware-setup`, clear the Secure Boot keys (Setup Mode), and boot Arch with Secure Boot still off.
2. Mount the backup drive (find it with `lsblk`) and run:

   ```bash
   sudo mount /dev/sdX1 /mnt
   sudo bash ~/ArchBtw/03-secureboot.sh /mnt
   ```

3. When asked `Enroll a new recovery key? [y/N]`, answer **`y`**. Enter your disk passphrase if prompted.
4. `systemd-cryptenroll` displays the recovery key. Save it securely, for example on paper, away from the backup drive, then type `SAVED`.
5. Choose a backup passphrase you won't forget.
6. Run `sudo umount /mnt`, turn Secure Boot **on** in firmware and boot Arch.

### 4. Verify

```bash
sudo bash ~/ArchBtw/verify.sh
sudo pacman -S linux && reboot     # tests automatic signing
sudo bash ~/ArchBtw/verify.sh
```

### 5. Harden (optional)

Run this after steps 2 to 4:

```bash
sudo bash ~/ArchBtw/05-harden.sh
reboot
```

It takes a snapshot, upgrades the system, then sets up an `nftables` firewall, AppArmor and safer kernel settings, and turns off core dumps. If the kernel was upgraded, reboot and run it again. Check that `sbctl verify` shows everything signed before the final reboot.

After rebooting:

```bash
aa-enabled
sudo nft list ruleset
sudo bash ~/ArchBtw/verify.sh
```

Things to know:

- The firewall blocks unsolicited incoming connections and forwarding, except for VMs on libvirt's default `virbr0` network. To allow SSH, KDE Connect, containers or other VM networks, edit `/etc/nftables.conf`. Rerunning the script overwrites that file.
- Locking the root account is optional. If you lock it, repairs from the emergency shell need the Arch ISO.

### 6. Security lab (optional)

```bash
sudo bash ~/ArchBtw/06-cyberlab.sh
reboot
```

Installs QEMU/KVM, libvirt and virt-manager, and can add the BlackArch repository. virt-manager needs a desktop (see [KDE Plasma](#optional-kde-plasma)). The firewall rules for the default `virbr0` network are set by `05-harden.sh`. VMs on that network can reach your LAN, so use an isolated network for malware or vulnerable targets.

## Backups

To make a new backup later, mount an external drive and run:

```bash
sudo bash ~/ArchBtw/04-backup.sh /mnt
```

It covers the LUKS header, Secure Boot keys and boot configuration, **not your files or the OS**. The recovery key itself is **not** included, so save it separately. Keep two offline copies of the backup.

On later runs, answer `y` to the recovery key prompt only if you want to enroll an additional key.

## Scripts

| File | Purpose |
|---|---|
| `01-install.sh` | Partition, encrypt and install the base system |
| `02-snapper.sh` | Set up Snapper |
| `03-secureboot.sh` | Create keys, sign boot files, back up, enroll keys |
| `04-backup.sh` | Recovery key and encrypted backups |
| `05-harden.sh` | Optional post-install hardening |
| `06-cyberlab.sh` | Optional virtualization and BlackArch setup |
| `verify.sh` | Health check |
| `lib.sh` | Shared helpers (not run directly) |
| [`RECOVERY.md`](RECOVERY.md) | Root rollback and LUKS header restore |

## Optional: KDE Plasma

After finishing the steps under [Usage](#usage), log in and run:

```bash
sudo pacman -Syu --needed plasma-meta plasma-login-manager konsole dolphin
sudo systemctl enable plasmalogin.service
reboot
```

This installs Plasma, its login screen (Plasma Login Manager), a terminal and a file manager. Accept the default choices if `pacman` asks you to pick providers.

## Troubleshooting

- **A script failed:** note the script name and the `ERROR:` line.
- **Install failed partway:** run `umount -R /mnt; cryptsetup close cryptroot`, then start again.
- **Won't boot with Secure Boot on:** turn it off, boot, and run `sudo sbctl verify`.
- **Anything else:** see [`RECOVERY.md`](RECOVERY.md), and keep a copy on another device. Do not use `snapper rollback` on this layout.

## License

[MIT](LICENSE)
