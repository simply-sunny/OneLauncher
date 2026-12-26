if [ -z "$INNER" ]; then
  export INNER=1 XDG_RUNTIME_DIR=/tmp/run-tester LIBGL_ALWAYS_SOFTWARE=1 QT_FORCE_STDERR_LOGGING=1 OUT=$HOME/out LANG=C.UTF-8
  mkdir -p $OUT $XDG_RUNTIME_DIR; chmod 700 $XDG_RUNTIME_DIR
  Xvfb :99 -screen 0 1280x900x24 +extension GLX > $OUT/xvfb.log 2>&1 &
  sleep 2
  timeout 600 dbus-run-session -- bash $0; code=$?
  kill %1; exit $code
fi
set -x
D=$HOME/.local/share/Polyfrost/OneClient-dev; mkdir -p $D $HOME/.config
cp /opt/app-icon/settings.json $D/
fail=0
waitfor() { for _ in $(seq ${2:-60}); do eval "$1" && return 0; sleep 1; done; echo "FAIL: timed out: $1"; fail=1; return 1; }
case $DESKTOP in
kde-wayland)
  export XDG_CURRENT_DESKTOP=KDE KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 XDG_MENU_PREFIX=plasma- QT_QPA_PLATFORMTHEME=kde
  printf '[General]\ncount=1\nrules=1\n\n[1]\nDescription=corner\nposition=0,0\npositionrule=2\nnoborder=true\nnoborderrule=2\nwmclass=oneclient_app\nwmclassmatch=2\n' > ~/.config/kwinrulesrc
  export XDG_SESSION_TYPE=wayland
  env -u DISPLAY kwin_wayland --virtual --width 1280 --height 900 --no-lockscreen --socket wayland-9 > $OUT/kwin.log 2>&1 &
  waitfor '[ -S $XDG_RUNTIME_DIR/wayland-9 ]'
  unset DISPLAY; export WAYLAND_DISPLAY=wayland-9 QT_QPA_PLATFORM=wayland
  dbus-update-activation-environment --all
  kbuildsycoca6 > /dev/null 2>&1
  kded6 > $OUT/kded.log 2>&1 &
  plasmashell > $OUT/plasmashell.log 2>&1 &
  QDBUS=$(command -v qdbus6 || command -v qdbus)
  cat > /tmp/pin.js <<'J'
for (const p of panels()) for (const w of p.widgets())
  if (w.type.includes("taskmanager") || w.type.includes("icontasks")) {
    w.currentConfigGroup = ["General"]; w.writeConfig("launchers", ["applications:oneclient_app.desktop"]); w.reloadConfig();
    print(w.type);
  }
J
  waitfor 'gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell --method org.kde.PlasmaShell.evaluateScript "$(cat /tmp/pin.js)" 2>/dev/null | tee -a $OUT/pin.log | grep -q tasks'
  K=/opt/app-icon/kwtool
  shot() { $K shot /tmp/shot.ppm && magick /tmp/shot.ppm $OUT/$1.png; }
  click() { $K click $1 $2; sleep 0.3; }
  keys() { $K keys; }
  wheel() { $K wheel 700 550 40; }
  ;;
xfce)
  export XDG_CURRENT_DESKTOP=XFCE XDG_SESSION_TYPE=x11 DISPLAY=:99
  mkdir -p ~/.config/xfce4/xfconf/xfce-perchannel-xml
  cp /etc/xdg/xfce4/panel/default.xml ~/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml
  dbus-update-activation-environment --all
  xfwm4 > $OUT/xfwm4.log 2>&1 &
  xfce4-panel > $OUT/panel.log 2>&1 &
  sleep 5
  origin() { xwininfo -id $(xdotool search --onlyvisible --classname oneclient_app | head -1) | awk '/Absolute upper-left X/{x=$4} /Absolute upper-left Y/{y=$4} END{print x, y}'; }
  click() { read ox oy <<< "$(origin)"; xdotool mousemove $((${ox:-0} + $1)) $((${oy:-0} + $2)) sleep 0.2 click 1 sleep 0.3; }
  wheel() { read ox oy <<< "$(origin)"; xdotool mousemove $((${ox:-0} + 700)) $((${oy:-0} + 550)) sleep 0.2 click --repeat 40 --delay 15 5; }
  keys() { xdotool key ctrl+comma; }
  shot() { import -window root $OUT/$1.png; }
  ;;
gnome)
  export XDG_CURRENT_DESKTOP=GNOME XDG_SESSION_TYPE=wayland
  gsettings set org.gnome.shell favorite-apps "['oneclient_app.desktop']"
  gsettings set org.gnome.shell welcome-dialog-last-shown-version 999
  gnome-shell --headless --unsafe-mode --virtual-monitor 1280x900 --wayland-display wayland-9 > $OUT/gnome.log 2>&1 &
  waitfor '[ -S $XDG_RUNTIME_DIR/wayland-9 ]'
  export WAYLAND_DISPLAY=wayland-9; unset DISPLAY
  dbus-update-activation-environment --all
  waitfor 'gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "Main.layoutManager._startingUp" | grep -q "true, .false"'
  js() { gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "$1"; }
  js "const seat = global.stage.context.get_backend().get_default_seat(); globalThis.ptr = seat.create_virtual_device(0); 1"
  corner() { js "Main.overview.hide(); global.get_window_actors().forEach(a => { if (a.meta_window.get_wm_class() === 'oneclient_app') a.meta_window.move_frame(true, 0, 0); }); Main.layoutManager.primaryMonitor.height"; sleep 1; }
  origin() { js "let w = global.get_window_actors().map(a => a.meta_window).find(w => w.get_wm_class() === 'oneclient_app'); let f = w.get_frame_rect(), r = w.get_buffer_rect(), a = w.get_compositor_private(); [r.x, r.y, f.x, f.y, a.x, a.y, r.width, r.height].join(' ')" | tee -a $OUT/origin.log | grep -oE '[0-9]+ [0-9]+' | head -1; }
  winsize() { origin > /dev/null; tail -1 $OUT/origin.log | grep -oE '[0-9]+ [0-9]+"' | tr -d '"'; }
  click() { corner; read ox oy <<< "$(origin)"; js "ptr.notify_absolute_motion(global.get_current_time() * 1000, $1 + ${ox:-0}, $2 + ${oy:-0}); 1"; sleep 0.2; js "ptr.notify_button(global.get_current_time() * 1000, 1, 1); 1"; sleep 0.1; js "ptr.notify_button(global.get_current_time() * 1000, 1, 0); 1"; sleep 0.3; }
  js "globalThis.kbd = global.stage.context.get_backend().get_default_seat().create_virtual_device(imports.gi.Clutter.InputDeviceType.KEYBOARD_DEVICE); 1"
  key() { js "kbd.notify_key(global.get_current_time() * 1000, $1, $2); 1"; sleep 0.1; }
  keys() { key 29 1; key 51 1; key 51 0; key 29 0; }
  wheel() { js "ptr.notify_absolute_motion(global.get_current_time() * 1000, 700, 550); for (let i = 0; i < 40; i++) ptr.notify_discrete_scroll(global.get_current_time() * 1000, 1, 1); 1"; }
  shot() {
    case $1 in try-*) ;; *) js "Main.overview.show()"; sleep 2 ;; esac
    gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell/Screenshot --method org.gnome.Shell.Screenshot.Screenshot false false $OUT/$1.png
  }
  ;;
esac
sleep 5
check() {
  want=0; [ $2 = dark ] && want=21
  waitfor "[ \$(find $HOME/.local/share/icons -type l 2>/dev/null | wc -l) = $want ]" 15
  [ -z "$(find $HOME/.local/share/icons -xtype l 2>/dev/null)" ] || { echo "FAIL: dangling icon link"; fail=1; }
  sleep 4; shot $1
  {
    echo "== $1"; grep app_icon $D/settings.json
    ls -l --time-style=+%T $HOME/.local/share/applications 2>&1 | tail -n +2
    find $HOME/.local/share/icons -type l 2>/dev/null | sort
    if command -v kiconfinder6 > /dev/null; then
      icon=$(sed -n 's/^Icon=//p' /usr/share/applications/oneclient_app.desktop)
      for px in 16 22 32 48 64 128 256; do echo "$px $(kiconfinder6 $icon $px 2>/dev/null)"; done
    fi
  } >> $OUT/state.txt
}
launch() {
  /usr/bin/oneclient_app >> $OUT/app.log 2>&1 &
  app=$!; sleep 10; opened=
  kill -0 $app || { echo "FAIL: app exited"; fail=1; }
}
declare -F winsize > /dev/null || winsize() { echo 1200 800; }
settings_page() { [ -n "$opened" ] || { click 360 40; keys; sleep 1; click 115 280; sleep 1; wheel; sleep 1; opened=1; }; }
pick() {
  read w h <<< "$(winsize)"
  x=$((w - 140)); [ $1 = dark ] && x=$((w - 92))
  for try in 1 2 3 4 5 6; do
    settings_page
    shot try-$1-$try; click $x $((h - 147))
    for _ in 1 2 3 4 5 6; do grep -q "\"app_icon\": *\"$1\"" $D/settings.json && return; sleep 0.5; done
    opened=
  done
  echo "FAIL: could not click $1"; fail=1
}
quit() { kill $app; wait $app 2>/dev/null; sleep 3; }
gone() { s=$(ps -o stat= -p $app); [ -z "$s" ] || [[ $s == Z* ]]; }
restart() {
  read w h <<< "$(winsize)"
  for x in $(seq $((w - 175)) -10 $((w - 255))); do
    click $x $((h - 147))
    for _ in $(seq 20); do gone && break 2; sleep 0.5; done
  done
  wait $app 2>/dev/null
  waitfor '[ -n "$(pgrep -x oneclient_app | grep -vx $app)" ]' 30 || return
  app=$(pgrep -x oneclient_app | grep -vx $app | head -1); opened=; sleep 10
}
check 0-before-launch light
launch; check 1-light-running light
pick dark; check 2-switched-to-dark dark
pick light; check 3-switched-back-to-light light
pick dark; quit; check 4-closed-dark dark
launch; check 5-reopened-dark dark
pick light; check 6-live-light light
quit; check 7-closed-light light
cli() { timeout 60 /opt/app-icon/oneclient config set app_icon $1 > $OUT/cli-$2.txt 2>&1; echo "exit $?" >> $OUT/cli-$2.txt; cat $OUT/cli-$2.txt; }
hint() { grep -q "Requires restart" $OUT/cli-$1.txt && echo 1 || echo 0; }
cli dark closed; check 8-cli-closed-dark dark
[ $(hint closed) = 0 ] || { echo "FAIL: restart hint while closed"; fail=1; }
launch; check 9-reopened-dark dark
cli light running; check 10-cli-live-light light
want=0; [ $DESKTOP = gnome ] && want=1
[ $(hint running) = $want ] || { echo "FAIL: restart hint $(hint running), want $want"; fail=1; }
settings_page; shot try-11-row
if [ $DESKTOP = gnome ]; then
  restart; check 12-restarted-light light
  grep -q '"app_icon": *"light"' $D/settings.json || { echo "FAIL: restart click changed the icon"; fail=1; }
  settings_page; shot try-13-row-after-restart
fi
quit
cat $OUT/state.txt
exit $fail
