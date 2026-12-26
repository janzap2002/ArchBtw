#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Security lab stage: KVM/libvirt + security tools (run by setup.sh). Safe to rerun.
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root; load_conf; need_net

if systemctl is-enabled --quiet nftables && ! grep -q virbr0 <<<"$(nft list ruleset)"; then
    die "The firewall would block VMs. Run: setup.sh resume harden"
fi

snapper -c root create --description "Before cyberlab"

### Virtualization and basic tools (official repos) ###
pac -Syu --needed qemu-desktop libvirt virt-manager virt-viewer dnsmasq \
    edk2-ovmf swtpm nmap tcpdump wireshark-qt curl
kernel_check
[[ -e /dev/kvm ]] || echo "WARNING: no /dev/kvm. Enable VT-x or AMD-V (SVM) in firmware."

### libvirt ###
systemctl enable --now libvirtd.socket
virsh -c qemu:///system net-autostart default
if ! grep -qx default <<<"$(virsh -c qemu:///system net-list --name)"; then
    virsh -c qemu:///system net-start default
fi

if [[ $LIBVIRT == yes ]]; then usermod -aG libvirt "$USERNAME"; fi
if [[ $WIRESHARK == yes ]]; then usermod -aG wireshark "$USERNAME"; fi

### Security tools: official repos first, AUR only if you agree ###
MISSING=()
# Installs what the repos have; collects the rest for the AUR step
for g in "${LAB_LIST[@]}"; do
    read -ra words <<<"$g"
    [[ " $LAB_GROUPS " == *" ${words[0]} "* ]] || continue
    have=()
    for p in "${words[@]:1}"; do
        if pacman -Si "$p" &>/dev/null; then have+=("$p"); else MISSING+=("$p"); fi
    done
    (( ${#have[@]} == 0 )) || pac -S --needed "${have[@]}"
done

# hashcat needs OpenCL to use an NVIDIA card
if pacman -Q hashcat nvidia-utils &>/dev/null; then pac -S --needed opencl-nvidia; fi

if (( ${#MISSING[@]} )); then
    echo "Not in the official repos: ${MISSING[*]}"
    echo "AUR packages are user-submitted and unvetted. Read each PKGBUILD before building."
    if [[ $AUR == yes ]]; then
        if ! command -v paru >/dev/null; then
            pac -S --needed base-devel git
            B=$(sudo -u "$USERNAME" mktemp -d /var/tmp/paru.XXXXXX)
            sudo -u "$USERNAME" git clone https://aur.archlinux.org/paru.git "$B/paru"
            less "$B/paru/PKGBUILD"
            ask "Build paru?" || die "Stopped before building paru"
            (cd "$B/paru" && sudo -u "$USERNAME" makepkg -si)
            rm -rf "$B"
        fi
        FAILED=()
        for p in "${MISSING[@]}"; do
            sudo -u "$USERNAME" paru -S --needed "$p" || FAILED+=("$p")
        done
        (( ${#FAILED[@]} == 0 )) || warn "Not installed: ${FAILED[*]}"
    fi
fi
echo "Nessus is not packaged here: download it from Tenable if you want it."

