set -ex
pkg=$1 desktop=$2
common="xorg-server-xvfb imagemagick mesa dbus xdg-utils desktop-file-utils ttf-dejavu hicolor-icon-theme tree xdotool xorg-xprop libxkbcommon-x11"
case $desktop in
kde-wayland) extra="plasma-desktop plasma-workspace kwin kiconthemes breeze-icons kde-cli-tools libei gcc pkgconf" ;;
xfce) extra="xfce4 xorg-xwininfo adwaita-icon-theme" ;;
gnome) extra="gnome-shell adwaita-icon-theme glib2 gnome-settings-daemon" ;;
esac
if grep -qi cachyos /etc/os-release && [[ $desktop == kde* ]]; then extra="$extra cachyos-kde-settings"; fi
pacman -Syu --noconfirm --needed $common $extra
useradd -m tester
echo 'tester ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/tester
dbus-uuidgen --ensure=/etc/machine-id
mkdir -p /run/dbus && dbus-daemon --system --fork
mkdir -p /opt/app-icon /tmp/.X11-unix; chmod 1777 /tmp/.X11-unix
cp .github/app-icon/* /opt/app-icon/
install -m755 app/oneclient_app /opt/app-icon/oneclient_app
install -m755 app/oneclient /opt/app-icon/oneclient
if [ $desktop = kde-wayland ]; then gcc -O2 -o /opt/app-icon/kwtool .github/app-icon/kwtool.c $(pkg-config --cflags --libs libei-1.0 libsystemd); fi
rm -rf /run/systemd/seats
if [ $desktop = kde-wayland ]; then
  pacman -S --noconfirm --needed kmod
  modprobe udmabuf || true
  [ -e /dev/udmabuf ] || mknod /dev/udmabuf c $(tr : " " < /sys/class/misc/udmabuf/dev)
  chmod 666 /dev/udmabuf
fi
chmod -R a+rX /opt/app-icon
su tester -c "cd ~ && git clone -q https://aur.archlinux.org/$pkg.git aur"
if [ $pkg = oneclient ]; then
  su tester -c 'cd ~/aur && makepkg -od --noprepare --noconfirm && d=$(echo src/OneLauncher-*) && mkdir -p $d/target/release && cp /opt/app-icon/oneclient_app $d/target/release/ && makepkg -Rd --noconfirm'
else
  su tester -c 'cd ~/aur && makepkg -d --noconfirm'
fi
pacman -U --noconfirm $(ls /home/tester/aur/*.pkg.tar.* | grep -v debug)
install -m755 app/oneclient_app /usr/bin/oneclient_app
pacman -Ql $pkg | grep -E 'icons/.*png|desktop$'
