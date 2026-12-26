#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Desktop stage (run by setup.sh).
source "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root; load_conf; need_net

WL=(waybar wofi mako greetd greetd-tuigreet)
case $DESKTOP in
    1) DM=plasmalogin; PKGS=(plasma-meta plasma-login-manager konsole dolphin) ;;
    2) DM=gdm;         PKGS=(gnome gdm) ;;
    3) DM=lightdm;     PKGS=(xorg-server xfce4 xfce4-goodies lightdm lightdm-gtk-greeter) ;;
    4) DM=greetd;      PKGS=(hyprland kitty hyprpaper hyprlock hypridle hyprpolkitagent
                             xdg-desktop-portal-hyprland "${WL[@]}") ;;
    5) DM=greetd;      PKGS=(sway swaybg swaylock swayidle foot xdg-desktop-portal-wlr "${WL[@]}") ;;
    *) die "Choose 1-5" ;;
esac

snapper -c root create --description "Before desktop"
pac -Syu --needed pipewire pipewire-pulse wireplumber noto-fonts noto-fonts-emoji "${PKGS[@]}"

if [[ $DM == greetd ]]; then
    [[ ! -e /etc/greetd/config.toml || -e /etc/greetd/config.toml.orig ]] \
        || cp -a /etc/greetd/config.toml /etc/greetd/config.toml.orig
    cat > /etc/greetd/config.toml <<'TOML'
[terminal]
vt = 1

[default_session]
command = "tuigreet --time --remember --sessions /usr/share/wayland-sessions"
user = "greeter"
TOML
fi
# --force replaces a previously enabled login manager
systemctl enable --force "$DM.service"
kernel_check
