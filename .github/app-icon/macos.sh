set -x
sw_vers
O=$PWD/out; mkdir -p $O; fail=0
swiftc -o /tmp/mac .github/app-icon/mac.swift || exit 1
gh release download oneclient-2.16.1 -R Polyfrost/OneLauncher -p OneClient_2.16.1_darwin_aarch64.app.tar.gz -O /tmp/app.tgz
tar xzf /tmp/app.tgz -C /tmp; B=/Applications/OneClient.app; rm -rf $B; cp -R "$(find /tmp -maxdepth 2 -name OneClient.app | head -1)" $B
chmod +x app/*; codesign -d --entitlements /tmp/ent.plist --xml $B
cp app/oneclient_app $B/Contents/MacOS/oneclient_app
codesign -f -s - --entitlements /tmp/ent.plist $B; codesign --verify --deep --strict $B || exit 1
D="$HOME/Library/Application Support/Polyfrost/OneClient-dev"; mkdir -p "$D"; cp .github/app-icon/settings.json "$D/"
defaults write com.apple.dock persistent-apps -array "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>$B</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>"
defaults write com.apple.dock tilesize -int 96; defaults write com.apple.dock show-recents -bool false; killall Dock; sleep 5
osascript -e 'tell application "System Events" to set visible of every process whose name is not "Finder" to false' || true
check() {
  sleep 4; screencapture -x $O/$1.png
  got=$(/tmp/mac icon $B $O/$1-finder.png); echo "== $1 finder $got"
  [ $got = $2 ] || { echo "FAIL: $1 finder icon is $got, want $2"; fail=1; }
  codesign --verify --deep $B || { echo "FAIL: signature broken at $1"; fail=1; }
}
running() { pgrep -x oneclient_app > /dev/null; }
launch() { open $B; for _ in $(seq 40); do /tmp/mac window > /dev/null && break; sleep 1; done; sleep 10; opened=; running || { echo "FAIL: not running"; fail=1; }; }
at() { read x y w h <<< "$(/tmp/mac window)"; }
page() { [ -n "$opened" ] || { at; /tmp/mac click $((x + 560)) $((y + 40)); /tmp/mac comma; sleep 2; /tmp/mac click $((x + 115)) $((y + 280)); sleep 1; /tmp/mac scroll $((x + 700)) $((y + 500)); sleep 1; opened=1; }; }
pick() {
  for try in 1 2 3 4 5; do
    page; at; dx=140; [ $1 = dark ] && dx=92
    /tmp/mac click $((x + w - dx)) $((y + h - 147))
    for _ in 1 2 3 4 5 6; do grep -q "\"app_icon\": *\"$1\"" "$D/settings.json" && return; sleep 0.5; done
    screencapture -x $O/try-$1-$try.png; opened=
  done
  echo "FAIL: could not click $1"; fail=1
}
quit() { pkill -x oneclient_app; sleep 5; }
check 00-pinned-before light
launch; check 01-opened-light light
page; check 02-settings-light light
pick dark; check 03-picked-dark dark
pick light; check 04-picked-light-again light
pick dark; sleep 2; quit; check 07-closed-dark dark
launch; check 08-reopened-dark dark
pick light; check 09-picked-light light
quit; check 10-closed-light light
app/oneclient config set app_icon dark > $O/cli-closed.txt 2>&1; echo "exit $?" >> $O/cli-closed.txt; cat $O/cli-closed.txt
launch; check 12-cli-closed-then-opened-dark dark
app/oneclient config set app_icon light > $O/cli-open.txt 2>&1; echo "exit $?" >> $O/cli-open.txt; cat $O/cli-open.txt
grep -q "Requires restart" $O/cli-*.txt && { echo "FAIL: restart hint on macOS"; fail=1; }
check 13-cli-open-light light
quit; launch; check 15-reopened-light light
quit; codesign --verify --deep --strict $B || { echo "FAIL: strict signature after going back to light"; fail=1; }
exit $fail
