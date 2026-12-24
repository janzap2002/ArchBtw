#!/usr/bin/env bash
# Security lab: KVM/libvirt + BlackArch repo. Safe to rerun: sudo bash 06-cyberlab.sh
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root; load_conf

ask() { local a; read -rp "$1 [y/N]: " a; [[ $a == [yY] ]]; }

if systemctl is-enabled --quiet nftables && ! grep -q virbr0 /etc/nftables.conf; then
    die "The firewall would block VMs. Run the current 05-harden.sh first."
fi

snapper -c root create --description "Before cyberlab"

### Virtualization and basic tools (official repos) ###
pacman -Syu --needed qemu-desktop libvirt virt-manager virt-viewer dnsmasq \
    edk2-ovmf swtpm nmap tcpdump wireshark-qt curl
[[ -d /usr/lib/modules/$(uname -r) ]] \
    || die "The kernel was upgraded. Reboot, then run this script again."
[[ -e /dev/kvm ]] || echo "WARNING: no /dev/kvm. Enable VT-x or AMD-V (SVM) in firmware."

### libvirt ###
systemctl enable --now libvirtd.socket
virsh -c qemu:///system net-autostart default
if ! grep -qx default <<<"$(virsh -c qemu:///system net-list --name)"; then
    virsh -c qemu:///system net-start default
fi

echo "The libvirt group manages VMs without a password, which is effectively root access."
if ask "Add $USERNAME to the libvirt group?"; then usermod -aG libvirt "$USERNAME"; fi
if ask "Let $USERNAME capture packets in Wireshark (wireshark group)?"; then
    usermod -aG wireshark "$USERNAME"
fi

### BlackArch repository ###
echo "BlackArch is a third-party repo: its packages install and run as root on this system."
if ask "Add the BlackArch repository?"; then
    if ! grep -q '^\[blackarch\]' /etc/pacman.conf; then
        sed -i '/^#\[multilib\]/,/^#Include/ s/^#//' /etc/pacman.conf

        T=$(mktemp -d)
        trap 'rm -rf "$T"' EXIT
        curl --proto '=https' --tlsv1.2 -fsSL -o "$T/strap.sh" https://blackarch.org/strap.sh
        echo "Open https://blackarch.org/downloads.html in a browser and copy the strap.sh SHA1."
        read -rp "Paste the SHA1: " SUM
        echo "${SUM,,}  $T/strap.sh" | sha1sum -c - || die "Checksum mismatch. strap.sh was NOT run."
        (cd "$T" && bash strap.sh)
    fi
    grep -q '^\[blackarch\]' /etc/pacman.conf || die "BlackArch repo was not added"
    pacman -Syu

    echo "List categories: pacman -Sg | grep blackarch"
    read -rp "BlackArch tools/categories to install now (empty = none): " -a TOOLS
    if (( ${#TOOLS[@]} )); then pacman -S --needed -- "${TOOLS[@]}"; fi
fi

echo "Done. Reboot (applies group changes), then run: sudo bash verify.sh"
