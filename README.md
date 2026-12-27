# ArchBtw

Interactive Bash scripts that install Arch Linux with LUKS2 encryption, Btrfs snapshots, unified kernel images and Secure Boot.

> [!CAUTION]
> The installer **erases the entire disk you select**.

> [!CAUTION]
> The script will ask for you root password several times!

## What you get

- GPT disk with an EFI partition (2 GiB by default) and a LUKS2 (argon2id) partition
- Btrfs with zstd compression and separate subvolumes: `@`, `@home`, `@srv`, `@var_log`, `@var_cache`, `@var_tmp`, `@snapshots`
- systemd-boot with default and fallback unified kernel images (UKIs), for `linux`, `linux-lts` or both
- Optional zram swap, NVIDIA open driver and TPM2 + PIN unlock
- Snapper timeline snapshots, plus pacman pre/post snapshots via `snap-pac`
- Secure Boot with your own keys (`sbctl`), keeping Microsoft's keys
- Encrypted, verified backups of the LUKS header, signing keys and boot config
- NetworkManager, time sync and a sudo user
- Monthly Btrfs scrub and weekly package cache cleanup
- Optional hardening: firewall, AppArmor and kernel settings

A desktop is optional. No disk swap or hibernation is set up.

## Requirements

- x86_64 machine with an Intel or AMD CPU, booted in UEFI mode
- Firmware that can enter Secure Boot **Setup Mode** (check that it can also restore factory keys)
- Arch ISO USB stick (Download from [Arch Linux official site](https://archlinux.org/download/).) and an internet connection
- A second USB drive or external disk for backups, physically separate from the system disk (another partition on the same disk is rejected)

## Usage

Turn Secure Boot off in firmware and boot the Arch ISO. On Wi-Fi, connect first (skip this on Ethernet):

```bash
iwctl
device list                          # find your device name, e.g. wlan0
station wlan0 scan
station wlan0 get-networks
station wlan0 connect "YourNetwork"
exit
```

Then run the one script:

```bash
pacman-key --init
pacman -Sy git
git clone https://github.com/janzap2002/ArchBtw.git
bash ArchBtw/setup.sh
```

All choices are asked at the start. After that a boot service runs each stage on tty1, reboots when needed and continues by itself, with no login required:

| Step | What happens |
|---|---|
| `install` | Partition, encrypt, install the base system |
| `snapper` | Snapshots, full upgrade, scrub and cache timers |
| `keys` | Secure Boot keys, signing, recovery key, encrypted backup |
| `secureboot` | Health check with Secure Boot on |
| `harden` | Firewall, AppArmor, kernel settings |
| `desktop` | KDE Plasma, GNOME, Xfce, Hyprland or Sway |
| `tpm` | TPM2 + PIN unlock |
| `check` | Final health check |

The security lab (KVM/libvirt and tools) does not run at boot. Once you are in your desktop, run `sudo bash ~/ArchBtw/setup.sh lab`.

### What you still do by hand

- Type your disk passphrase at boot, and other passwords, backup passphrase and PIN when asked.
- Clear the Secure Boot keys, and later turn Secure Boot on, in firmware.
- Plug in the backup drive and write down the recovery key.
- Set up Wi-Fi in `nmtui` once, if you have no Ethernet.
- Review AUR build files, if you allowed AUR builds.

If a stage fails, you can retry it, skip it (optional stages only) or log in and have it retried at the next boot.

### Other commands

```bash
sudo bash ~/ArchBtw/setup.sh verify          # health check
sudo bash ~/ArchBtw/setup.sh resume harden   # run again from a step
sudo bash ~/ArchBtw/setup.sh tpm             # enroll TPM2 again
sudo bash ~/ArchBtw/setup.sh disable         # stop continuing at boot
```

### Things to know

- The firewall blocks unsolicited incoming connections and forwarding, except for VMs on libvirt's `virbr0` network. To allow SSH, KDE Connect or containers, edit `/etc/nftables.conf`. Rerunning the harden step overwrites it.
- VMs on the default network can reach your LAN, so use an isolated network for malware or vulnerable targets.

## Backups

To make a new backup later, mount an external drive and run:

```bash
sudo bash ~/ArchBtw/setup.sh backup /mnt
```

It covers the LUKS header, Secure Boot keys and boot configuration, **not your files or the OS**. The recovery key is **not** included, so save it separately. Keep two offline copies.

## Troubleshooting

- **A script failed:** note the script name and the `ERROR:` line.
- **Install failed partway:** run `umount -R /mnt; cryptsetup close cryptroot`, then start again.
- **Won't boot with Secure Boot on:** turn it off, boot, and run `sudo sbctl verify`.
- **Anything else:** see [`RECOVERY.md`](RECOVERY.md), and keep a copy on another device. Do not use `snapper rollback` on this layout.

## License

Copyright (C) 2026 janzap2002

[GPL-3.0-only](LICENSE). Distributed without any warranty.
