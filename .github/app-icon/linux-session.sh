if [ -z "$INNER" ]; then
  export INNER=1 XDG_RUNTIME_DIR=/tmp/run-tester LIBGL_ALWAYS_SOFTWARE=1 QT_FORCE_STDERR_LOGGING=1 OUT=$HOME/out LANG=C.UTF-8
  mkdir -p $OUT $XDG_RUNTIME_DIR; chmod 700 $XDG_RUNTIME_DIR
  Xvfb :99 -screen 0 1280x900x24 +extension GLX > $OUT/xvfb.log 2>&1 &
  sleep 2
  timeout 1200 dbus-run-session -- bash $0; code=$?
  kill %1; exit $code
fi
set -x
APP=oneclient_app RUN=/usr/bin/oneclient_app D=$HOME/.local/share/Polyfrost/OneClient-dev
CLI=/opt/app-icon/oneclient
export XDG_DATA_DIRS=/usr/local/share:/usr/share
if [ -n "$FLATPAK" ]; then
  APP=org.polyfrost.OneClient; RUN="flatpak run $APP"; CLI="flatpak run --command=oneclient $APP"
  D=$HOME/.var/app/$APP/data/Polyfrost/OneClient-dev
  export XDG_DATA_DIRS=/var/lib/flatpak/exports/share:$XDG_DATA_DIRS
fi
MAGICK=$(command -v magick || command -v convert)
mkdir -p $D $HOME/.config
cp /opt/app-icon/settings.json $D/
fail=0
waitfor() { for _ in $(seq ${2:-60}); do eval "$1" && return 0; sleep 1; done; echo "FAIL: timed out: $1"; fail=1; return 1; }
shot() { import -window root $OUT/$1.png; }
xwin() { xdotool search --onlyvisible --classname $APP | head -1; }
x11_input() {
  origin() { xwininfo -id $(xwin) | awk '/Absolute upper-left X/{x=$4} /Absolute upper-left Y/{y=$4} END{print x, y}'; }
  winsize() { xwininfo -id $(xwin) | awk '/Width:/{w=$2} /Height:/{h=$2} END{print w, h}'; }
  click() { read ox oy <<< "$(origin)"; xdotool mousemove $((${ox:-0} + $1)) $((${oy:-0} + $2)) sleep 0.2 click 1 sleep 0.3; }
  wheel() { read ox oy <<< "$(origin)"; xdotool mousemove $((${ox:-0} + 700)) $((${oy:-0} + 500)) sleep 0.2 click --repeat 40 --delay 15 5; }
  keys() { xdotool key ctrl+comma; }
}
nested_wayland() {
  export XDG_SESSION_TYPE=wayland WLR_BACKENDS=x11 WLR_RENDERER=pixman WLR_X11_OUTPUTS=1
  X() { DISPLAY=:99 "$@"; }
  click() { read ox oy <<< "$(origin)"; X xdotool mousemove $((${ox:-0} + $1)) $((${oy:-0} + $2)) sleep 0.2 click 1 sleep 0.3; }
  wheel() { read ox oy <<< "$(origin)"; X xdotool mousemove $((${ox:-0} + 700)) $((${oy:-0} + 500)) sleep 0.2 click --repeat 40 --delay 15 5; }
  keys() { X xdotool key ctrl+comma; }
  shot() { X import -window root $OUT/$1.png; }
}
fill_x_screen() { waitfor 'X xdotool search --name wlroots'; X xdotool search --name wlroots windowsize 1280 900 windowmove 0 0; sleep 1; }
export DISPLAY=:99
live=
case $DESKTOP in
kde)
  [ -n "$FLATPAK" ] || live=1
  export XDG_CURRENT_DESKTOP=KDE KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 XDG_MENU_PREFIX=plasma- QT_QPA_PLATFORMTHEME=kde
  printf "[General]\ncount=1\nrules=1\n\n[1]\nDescription=corner\nposition=0,0\npositionrule=2\nnoborder=true\nnoborderrule=2\nwmclass=$APP\nwmclassmatch=2\n" > ~/.config/kwinrulesrc
  export XDG_SESSION_TYPE=wayland
  env -u DISPLAY kwin_wayland --virtual --width 1280 --height 900 --no-lockscreen --socket wayland-9 > $OUT/kwin.log 2>&1 &
  waitfor '[ -S $XDG_RUNTIME_DIR/wayland-9 ]'
  unset DISPLAY; export WAYLAND_DISPLAY=wayland-9 QT_QPA_PLATFORM=wayland
  dbus-update-activation-environment --all
  kbuildsycoca6 > /dev/null 2>&1
  kded6 > $OUT/kded.log 2>&1 &
  plasmashell > $OUT/plasmashell.log 2>&1 &
  cat > /tmp/pin.js <<J
for (const p of panels()) for (const w of p.widgets())
  if (w.type.includes("taskmanager") || w.type.includes("icontasks")) {
    w.currentConfigGroup = ["General"]; w.writeConfig("launchers", ["applications:$APP.desktop"]); w.reloadConfig();
    print(w.type);
  }
J
  waitfor 'gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell --method org.kde.PlasmaShell.evaluateScript "$(cat /tmp/pin.js)" 2>/dev/null | tee -a $OUT/pin.log | grep -q tasks'
  K=/opt/app-icon/kwtool
  shot() { $K shot /tmp/shot.ppm && $MAGICK /tmp/shot.ppm $OUT/$1.png; }
  click() { $K click $1 $2; sleep 0.3; }
  keys() { $K keys; }
  wheel() { $K wheel 700 550 40; }
  ;;
gnome)
  export XDG_CURRENT_DESKTOP=GNOME XDG_SESSION_TYPE=wayland
  gsettings set org.gnome.shell favorite-apps "['$APP.desktop']"
  gsettings set org.gnome.shell welcome-dialog-last-shown-version 999
  [ -d /usr/share/gnome-shell/extensions/ubuntu-dock@ubuntu.com ] && { MODE='--mode=ubuntu'; export XDG_CURRENT_DESKTOP=ubuntu:GNOME; }
  gnome-shell $MODE --headless --unsafe-mode --virtual-monitor 1280x900 --wayland-display wayland-9 > $OUT/gnome.log 2>&1 &
  waitfor '[ -S $XDG_RUNTIME_DIR/wayland-9 ]'
  export WAYLAND_DISPLAY=wayland-9; unset DISPLAY
  dbus-update-activation-environment --all
  waitfor 'gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "Main.layoutManager._startingUp" | grep -q "true, .false"'
  js() { gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "$1"; }
  js "const seat = global.stage.context.get_backend().get_default_seat(); globalThis.ptr = seat.create_virtual_device(0); 1"
  corner() { js "Main.overview.hide(); global.get_window_actors().forEach(a => { if (a.meta_window.get_wm_class() === '$APP') a.meta_window.move_frame(true, 0, 0); }); Main.layoutManager.primaryMonitor.height"; sleep 1; }
  origin() { js "let w = global.get_window_actors().map(a => a.meta_window).find(w => w.get_wm_class() === '$APP'); let f = w.get_frame_rect(), r = w.get_buffer_rect(), a = w.get_compositor_private(); [r.x, r.y, f.x, f.y, a.x, a.y, r.width, r.height].join(' ')" | tee -a $OUT/origin.log | grep -oE '[0-9]+ [0-9]+' | head -1; }
  winsize() { origin > /dev/null; tail -1 $OUT/origin.log | grep -oE '[0-9]+ [0-9]+"' | tr -d '"'; }
  click() { corner; read ox oy <<< "$(origin)"; js "ptr.notify_absolute_motion(global.get_current_time() * 1000, $1 + ${ox:-0}, $2 + ${oy:-0}); 1"; sleep 0.2; js "ptr.notify_button(global.get_current_time() * 1000, 1, 1); 1"; sleep 0.1; js "ptr.notify_button(global.get_current_time() * 1000, 1, 0); 1"; sleep 0.3; }
  js "globalThis.kbd = global.stage.context.get_backend().get_default_seat().create_virtual_device(imports.gi.Clutter.InputDeviceType.KEYBOARD_DEVICE); 1"
  key() { js "kbd.notify_key(global.get_current_time() * 1000, $1, $2); 1"; sleep 0.1; }
  keys() { key 29 1; key 51 1; key 51 0; key 29 0; }
  wheel() { js "ptr.notify_absolute_motion(global.get_current_time() * 1000, 700, 550); for (let i = 0; i < 40; i++) ptr.notify_discrete_scroll(global.get_current_time() * 1000, 1, 1); 1"; }
  shot() {
    case $1 in try-*|*settings*|*picked*) ;; *) js "Main.overview.show()"; sleep 2 ;; esac
    gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell/Screenshot --method org.gnome.Shell.Screenshot.Screenshot false false $OUT/$1.png
    case $1 in *picked*) js "Main.overview.show()"; sleep 2; gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell/Screenshot --method org.gnome.Shell.Screenshot.Screenshot false false $OUT/$1-dock.png ;; esac
  }
  ;;
xfce)
  live=1
  export XDG_CURRENT_DESKTOP=XFCE XDG_SESSION_TYPE=x11
  mkdir -p ~/.config/xfce4/xfconf/xfce-perchannel-xml
  cp /etc/xdg/xfce4/panel/default.xml ~/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml
  dbus-update-activation-environment --all
  xfwm4 > $OUT/wm.log 2>&1 &
  xfce4-panel > $OUT/panel.log 2>&1 &
  x11_input ;;
cinnamon)
  export XDG_CURRENT_DESKTOP=X-Cinnamon XDG_SESSION_TYPE=x11 CINNAMON_SOFTWARE_RENDERING=1
  gsettings set org.cinnamon favorite-apps "['$APP.desktop']"
  dbus-update-activation-environment --all
  cinnamon > $OUT/wm.log 2>&1 &
  sleep 10; x11_input ;;
mate)
  export XDG_CURRENT_DESKTOP=MATE XDG_SESSION_TYPE=x11
  dbus-update-activation-environment --all
  mate-settings-daemon > $OUT/msd.log 2>&1 &
  marco > $OUT/wm.log 2>&1 &
  mate-panel > $OUT/panel.log 2>&1 &
  x11_input ;;
lxqt)
  export XDG_CURRENT_DESKTOP=LXQt XDG_SESSION_TYPE=x11 QT_QPA_PLATFORMTHEME=lxqt
  dbus-update-activation-environment --all
  openbox > $OUT/wm.log 2>&1 &
  lxqt-panel > $OUT/panel.log 2>&1 &
  x11_input ;;
sway)
  export XDG_CURRENT_DESKTOP=sway
  nested_wayland
  mkdir -p ~/.config/sway ~/.config/waybar
  printf 'output * resolution 1280x900\ndefault_border none\nbar {\n  swaybar_command waybar\n}\n' > ~/.config/sway/config
  echo '{"layer":"top","position":"bottom","height":44,"modules-left":["wlr/taskbar"],"modules-right":["clock"],"wlr/taskbar":{"icon-size":32,"format":"{icon}","icon-theme":"hicolor"}}' > ~/.config/waybar/config
  sway > $OUT/wm.log 2>&1 &
  waitfor '[ -S $XDG_RUNTIME_DIR/wayland-1 ]'; unset DISPLAY
  export WAYLAND_DISPLAY=wayland-1 SWAYSOCK=$(ls $XDG_RUNTIME_DIR/sway-ipc.* | head -1)
  fill_x_screen
  rect() { swaymsg -t get_tree | jq -r "[.. | objects | select(.app_id? == \"$APP\")][0].rect | \"$1\""; }
  origin() { rect '\(.x) \(.y)'; }
  winsize() { rect '\(.width) \(.height)'; } ;;
budgie)
  export XDG_CURRENT_DESKTOP=Budgie
  nested_wayland
  mkdir -p ~/.config/labwc
  echo '<labwc_config><core><decoration>server</decoration></core><windowRules><windowRule identifier="'$APP'" serverDecoration="no"><action name="MoveTo" x="0" y="0"/></windowRule></windowRules></labwc_config>' > ~/.config/labwc/rc.xml
  labwc > $OUT/wm.log 2>&1 &
  waitfor '[ -S $XDG_RUNTIME_DIR/wayland-0 ]'; unset DISPLAY
  export WAYLAND_DISPLAY=wayland-0
  fill_x_screen
  dbus-update-activation-environment --all
  budgie-panel > $OUT/panel.log 2>&1 &
  origin() { echo 0 0; } ;;
esac
sleep 5
check() {
  want=0; [ $2 = dark ] && want=21
  waitfor "[ \$(find $HOME/.local/share/icons -type l 2>/dev/null | wc -l) = $want ]" 15
  [ -z "$(find $HOME/.local/share/icons -xtype l 2>/dev/null)" ] || { echo "FAIL: dangling icon link"; fail=1; }
  sleep 4; shot $1
  { echo "== $1"; grep app_icon $D/settings.json; } >> $OUT/state.txt
}
running() { pgrep -x oneclient_app > /dev/null; }
launch() {
  $RUN >> $OUT/app.log 2>&1 &
  waitfor running 30; sleep 10; opened=
  running || { echo "FAIL: app exited"; fail=1; }
}
declare -F winsize > /dev/null || winsize() { echo 1200 800; }
settings_page() { [ -n "$opened" ] || { click 360 40; keys; sleep 1; click 115 280; sleep 1; wheel; sleep 1; opened=1; }; }
pick() {
  for try in 1 2 3 4 5 6; do
    settings_page
    read w h <<< "$(winsize)"
    x=$((w - 140)); [ $1 = dark ] && x=$((w - 92))
    click $x $((h - 147))
    for _ in 1 2 3 4 5 6; do grep -q "\"app_icon\": *\"$1\"" $D/settings.json && return; sleep 0.5; done
    shot try-$1-$try
    opened=
  done
  echo "FAIL: could not click $1"; fail=1
}
quit() { pkill -x oneclient_app; for _ in $(seq 20); do running || break; sleep 0.5; done; sleep 3; }
restart() {
  read w h <<< "$(winsize)"
  old=$(pgrep -x oneclient_app | head -1)
  for x in $((w - 197)) $((w - 215)) $((w - 180)); do
    click $x $((h - 147))
    for _ in $(seq 20); do kill -0 $old 2>/dev/null && ! grep -q '^State:.*Z' /proc/$old/status || break 2; sleep 0.5; done
  done
  waitfor '[ -n "$(pgrep -x oneclient_app | grep -vx $old)" ]' 30 || return
  echo "restarted $old"; opened=; sleep 10
}
cli() { timeout 60 $CLI config set app_icon $1 > $OUT/cli-$2.txt 2>&1; echo "exit $?" >> $OUT/cli-$2.txt; cat $OUT/cli-$2.txt; }
hint() { grep -q "Requires restart" $OUT/cli-$1.txt && echo 1 || echo 0; }
check 00-pinned-before light
launch; check 01-opened-light light
settings_page; check 02-settings-light light
pick dark; check 03-picked-dark dark
pick light; check 04-picked-light-again light
pick dark
if [ -z "$live" ] && [ -z "$FLATPAK" ]; then
  restart; check 05-clicked-restart-dark dark
  grep -q '"app_icon": *"dark"' $D/settings.json || { echo "FAIL: restart lost the choice"; fail=1; }
  settings_page; check 06-settings-after-restart dark
fi
quit; check 07-closed-dark dark
launch; check 08-reopened-dark dark
pick light; check 09-picked-light light
quit; check 10-closed-light light
cli dark closed; check 11-cli-closed-dark dark
[ $(hint closed) = 0 ] || { echo "FAIL: restart hint while closed"; fail=1; }
launch; check 12-reopened-dark dark
cli light running; check 13-cli-open-light light
want=1; [ -n "$live" ] && want=0
[ $(hint running) = $want ] || { echo "FAIL: restart hint $(hint running), want $want"; fail=1; }
settings_page; check 14-settings-after-cli light
quit; launch; check 15-reopened-light light
quit
cat $OUT/state.txt
exit $fail
