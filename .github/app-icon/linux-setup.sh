set -ex
. /etc/os-release
rel=https://github.com/Polyfrost/OneLauncher/releases/download/oneclient-2.16.1
case "$ID" in
ubuntu|debian|linuxmint)
  export DEBIAN_FRONTEND=noninteractive
  p="xvfb imagemagick dbus dbus-x11 xdg-utils desktop-file-utils fonts-dejavu hicolor-icon-theme xdotool x11-utils libgl1-mesa-dri libegl1 libxkbcommon-x11-0 sudo procps curl ca-certificates ffmpeg libglib2.0-bin"
  case $DESKTOP in
  gnome) p="$p gnome-shell ubuntu-session gnome-shell-extension-ubuntu-dock yaru-theme-icon gnome-settings-daemon" ;;
  cinnamon) p="$p cinnamon cinnamon-session mint-y-icons mint-themes" ;;
  xfce) p="$p xfce4 adwaita-icon-theme" ;;
  lxqt) p="$p lxqt-core lxqt-panel openbox papirus-icon-theme" ;;
  esac
  apt-get update; apt-get install -y --no-install-recommends $p
  curl -fsSLo /tmp/oneclient.deb $rel/OneClient_2.16.1_linux_x86_64.deb; apt-get install -y /tmp/oneclient.deb ;;
fedora)
  p="xorg-x11-server-Xvfb ImageMagick dbus-daemon dbus-x11 xdg-utils desktop-file-utils dejavu-sans-fonts hicolor-icon-theme xdotool xprop xwininfo mesa-dri-drivers mesa-libEGL libxkbcommon-x11 sudo procps-ng curl glib2 util-linux findutils ffmpeg-free"
  case $DESKTOP in
  gnome) p="$p gnome-shell adwaita-icon-theme gnome-settings-daemon" ;;
  kde) p="$p plasma-desktop plasma-workspace kwin-wayland kde-cli-tools breeze-icon-theme libei-devel systemd-devel gcc pkgconf-pkg-config kmod" ;;
  esac
  [ -z "$FLATPAK" ] || p="$p flatpak"
  dnf install -y --setopt=install_weak_deps=False $p
  [ -n "$FLATPAK" ] || dnf install -y $rel/OneClient_2.16.1_linux_x86_64.rpm ;;
opensuse*)
  zypper -n install --no-recommends xorg-x11-server-Xvfb ImageMagick dbus-1 dbus-1-daemon xdg-utils desktop-file-utils dejavu-fonts hicolor-icon-theme xdotool xprop xwininfo Mesa-dri Mesa-libEGL1 libxkbcommon-x11-0 sudo procps curl glib2-tools util-linux findutils plasma6-desktop plasma6-workspace kwin6 kde-cli-tools6 kf6-breeze-icons libei-devel systemd-devel gcc pkgconf-pkg-config kmod shadow gawk
  curl -fsSLo /tmp/oneclient.rpm $rel/OneClient_2.16.1_linux_x86_64.rpm; zypper -n install --allow-unsigned-rpm /tmp/oneclient.rpm ;;
*)
  p="xorg-server-xvfb imagemagick mesa dbus xdg-utils desktop-file-utils ttf-dejavu hicolor-icon-theme xdotool xorg-xprop xorg-xwininfo libxkbcommon-x11 base-devel git ffmpeg"
  case $DESKTOP in
  kde) p="$p plasma-desktop plasma-workspace kwin kiconthemes breeze-icons kde-cli-tools libei kmod" ;;
  mate) p="$p mate-panel marco mate-settings-daemon mate-icon-theme mate-session-manager" ;;
  budgie) p="$p budgie-desktop labwc adwaita-icon-theme" ;;
  sway) p="$p sway waybar jq adwaita-icon-theme" ;;
  esac
  if [ "$ID" = cachyos ]; then p="$p cachyos-kde-settings"; fi
  pacman -Syu --noconfirm --needed $p ;;
esac
useradd -m tester
echo 'tester ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/tester
dbus-uuidgen --ensure=/etc/machine-id
mkdir -p /run/dbus /opt/app-icon /tmp/.X11-unix; dbus-daemon --system --fork
chmod 1777 /tmp/.X11-unix
cp .github/app-icon/* /opt/app-icon/
install -m755 app/oneclient_app /opt/app-icon/oneclient_app
install -m755 app/oneclient /opt/app-icon/oneclient
rm -rf /run/systemd/seats
if [ "$DESKTOP" = kde ]; then
  gcc -O2 -o /opt/app-icon/kwtool .github/app-icon/kwtool.c $(pkg-config --cflags --libs libei-1.0 libsystemd)
  modprobe udmabuf || true
  [ -e /dev/udmabuf ] || mknod /dev/udmabuf c $(tr : " " < /sys/class/misc/udmabuf/dev)
  chmod 666 /dev/udmabuf
fi
chmod -R a+rX /opt/app-icon
if [ -n "$FLATPAK" ]; then
  flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  curl -fsSLo /tmp/oneclient.flatpak $rel/OneClient_2.16.1_linux_x86_64.flatpak
  flatpak install -y --noninteractive /tmp/oneclient.flatpak
  files=$(flatpak info --show-location org.polyfrost.OneClient)/files
  rm $files/bin/oneclient_app; install -m755 app/oneclient_app $files/bin/oneclient_app
  install -m755 app/oneclient $files/bin/oneclient
  flatpak override $(sed -n 's/^  - \(--filesystem=xdg-data.*\)/\1/p' distribution/flatpak/org.polyfrost.OneClient.yml) org.polyfrost.OneClient
  flatpak info --show-permissions org.polyfrost.OneClient
elif [ "$ID" = arch ] || [ "$ID" = cachyos ]; then
  su tester -c "cd ~ && git clone -q https://aur.archlinux.org/oneclient-bin.git aur && cd aur && makepkg -d --noconfirm"
  pacman -U --noconfirm $(ls /home/tester/aur/*.pkg.tar.* | grep -v debug)
fi
[ -n "$FLATPAK" ] || { rm -f /usr/bin/oneclient_app; install -m755 app/oneclient_app /usr/bin/oneclient_app; ls /usr/share/applications | grep -i oneclient; find /usr/share/icons -name '*oneclient*'; }
