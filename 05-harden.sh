#!/usr/bin/env bash
# Post-install hardening. Safe to rerun: sudo bash 05-harden.sh
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root; load_conf

ask() { local a; read -rp "$1 [y/N]: " a; [[ $a == [yY] ]]; }

snapper -c root create --description "Before hardening"

### Packages (full upgrade: no partial upgrades on Arch) ###
pacman -Syu --needed nftables apparmor arch-audit
[[ -d /usr/lib/modules/$(uname -r) ]] \
    || die "The kernel was upgraded. Reboot, then run this script again."

### Firewall: drop unsolicited inbound and forwarding, except for libvirt VMs ###
[[ ! -e /etc/nftables.conf || -e /etc/nftables.conf.orig ]] \
    || cp -a /etc/nftables.conf /etc/nftables.conf.orig
cat > /etc/nftables.conf <<'NFT'
#!/usr/bin/nft -f
destroy table inet filter
table inet filter {
    chain input {
        type filter hook input priority filter; policy drop;
        ct state vmap { established : accept, related : accept, invalid : drop }
        iif lo accept
        meta l4proto { icmp, ipv6-icmp } accept
        ip6 saddr fe80::/10 udp dport 546 accept comment "DHCPv6 replies"
        # DHCP and DNS for VMs on libvirt's default network
        iifname "virbr0" udp dport { 53, 67 } accept
        iifname "virbr0" tcp dport 53 accept
    }
    chain forward {
        type filter hook forward priority filter; policy drop;
        iifname "virbr0" accept
        oifname "virbr0" ct state established,related accept
    }
}
include "/etc/nftables.d/*.nft"
NFT
rm -f /etc/nftables.d/50-libvirt.nft   # these rules are now in the main file
nft -c -f /etc/nftables.conf
systemctl enable nftables
# reload, not restart: stopping nftables flushes libvirt's own rules
systemctl reload-or-restart nftables

### Kernel and network settings ###
cat > /etc/sysctl.d/99-hardening.conf <<'SYSCTL'
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.unprivileged_bpf_disabled = 1
kernel.yama.ptrace_scope = 1
kernel.kexec_load_disabled = 1
net.core.bpf_jit_harden = 2
fs.protected_fifos = 2
fs.protected_regular = 2
fs.suid_dumpable = 0
net.ipv4.conf.*.accept_redirects = 0
net.ipv4.conf.*.send_redirects = 0
net.ipv6.conf.*.accept_redirects = 0
SYSCTL
/usr/lib/systemd/systemd-sysctl /etc/sysctl.d/99-hardening.conf

### No core dumps (they can hold passwords and keys) ###
mkdir -p /etc/systemd/coredump.conf.d
printf '[Coredump]\nStorage=none\nProcessSizeMax=0\n' \
    > /etc/systemd/coredump.conf.d/disable.conf

### Unused network protocols ###
printf 'install %s /usr/bin/false\n' dccp sctp rds tipc \
    > /etc/modprobe.d/hardening.conf

### AppArmor (changes the kernel command line, rebuilds the UKIs) ###
if ! grep -q 'lsm=' /etc/kernel/cmdline; then
    cp -a /etc/kernel/cmdline /etc/kernel/cmdline.orig
    sed -i '1s/$/ lsm=landlock,lockdown,yama,integrity,apparmor,bpf/' /etc/kernel/cmdline
fi
grep -Eq 'lsm=[^ ]*apparmor' /etc/kernel/cmdline \
    || die "Existing lsm= in /etc/kernel/cmdline lacks apparmor. Add it by hand."
systemctl enable apparmor
mkinitcpio -P
sbctl verify

### Optional: lock the root password ###
echo "Locking root means no login at the emergency shell; repairs then need the Arch ISO."
if ask "Lock the root account?"; then
    [[ $(passwd -S "$USERNAME" | awk '{print $2}') == P ]] \
        || die "$USERNAME has no usable password"
    id -nG "$USERNAME" | grep -qw wheel || die "$USERNAME is not in wheel"
    passwd -l root
fi

echo "Known vulnerable packages:"
arch-audit || echo "arch-audit failed (needs network)."
echo "Listening sockets:"
ss -tulpn
echo "Check that sbctl verify above shows everything signed, then reboot."
echo "After reboot: aa-enabled && sudo nft list ruleset && sudo bash verify.sh"
