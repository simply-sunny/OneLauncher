$ErrorActionPreference = 'Stop'
Get-CimInstance Win32_OperatingSystem | ForEach-Object { "$($_.Caption) $($_.Version)" }
New-Item -ItemType Directory -Force out | Out-Null
$out = (Resolve-Path out).Path; $script:fail = 0
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class W {
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("shell32.dll")] public static extern void SHChangeNotify(int e, uint f, IntPtr a, IntPtr b);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, int d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int t, uint f);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, IntPtr e);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  public struct RECT { public int L, T, R, B; }
  public struct POINT { public int X, Y; }
}
'@
[W]::SetProcessDPIAware() | Out-Null
try { Set-DisplayResolution -Width 1600 -Height 1000 -Force } catch { "resolution: $_" }
gh release download oneclient-2.16.0 -R Polyfrost/OneLauncher -p oneclient_app_2.16.0_x64-setup.exe -O setup.exe
Start-Process .\setup.exe -ArgumentList '/S' -Wait
$sh = New-Object -ComObject WScript.Shell
$roots = "$env:APPDATA\Microsoft\Windows\Start Menu", "$env:ProgramData\Microsoft\Windows\Start Menu", [Environment]::GetFolderPath('Desktop'), "$env:PUBLIC\Desktop"
$made = Get-ChildItem $roots -Recurse -Filter *.lnk -ErrorAction SilentlyContinue | Where-Object { $sh.CreateShortcut($_.FullName).TargetPath -like '*oneclient*' }
"installer shortcuts:"; $made | ForEach-Object { $l = $sh.CreateShortcut($_.FullName); "$($_.FullName) -> $($l.TargetPath) [$($l.IconLocation)]" } | Tee-Object $out\installer.txt
$exe = $sh.CreateShortcut($made[0].FullName).TargetPath
Get-Process | Where-Object Path -eq $exe | Stop-Process -Force
Get-ChildItem (Split-Path $exe) -Filter *.exe | Tee-Object $out\installed.txt
Copy-Item target\debug\oneclient_app.exe $exe -Force
Copy-Item target\debug\oneclient.exe (Split-Path $exe) -Force
$desk = [Environment]::GetFolderPath('Desktop'); New-Item -ItemType Directory -Force $desk | Out-Null
$pins = "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar"; New-Item -ItemType Directory -Force $pins | Out-Null
$ours = @($made | Where-Object { $_.FullName -like "$env:USERPROFILE*" } | ForEach-Object FullName)
foreach ($p in "$desk\OneClient.lnk", "$pins\OneClient.lnk") { if (!(Test-Path $p)) { Copy-Item $made[0].FullName $p }; if ($ours -notcontains $p) { $ours += $p } }
$custom = "$desk\Custom.lnk"; $l = $sh.CreateShortcut($custom); $l.TargetPath = $exe; $l.IconLocation = "$env:windir\System32\shell32.dll,13"; $l.Save()
$other = "$desk\Notepad.lnk"; $l = $sh.CreateShortcut($other); $l.TargetPath = "$env:windir\notepad.exe"; $l.Save()
$data = "$env:APPDATA\Polyfrost\OneClient-dev"; New-Item -ItemType Directory -Force $data | Out-Null
Copy-Item .github\app-icon\settings.json $data
(New-Object -ComObject Shell.Application).MinimizeAll()

function Shot($name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  try { $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size) } catch { "screenshot: $_" }
  $bmp.Save("$out\$name.png")
}
function Check($name, $want) {
  Start-Sleep 5
  Shot $name
  "== $name"
  if ($name -match "running|switched|reopened|live|restarted|then-opened" -and (!$script:app -or $script:app.HasExited)) { "FAIL app is not running"; $script:fail++ }
  if ($script:app -and !$script:app.HasExited) {
    $script:app.Refresh(); $h = $script:app.MainWindowHandle; "window $h"
    foreach ($k in 0, 1) {
      $i = [W]::SendMessage($h, 0x7f, [IntPtr]$k, [IntPtr]::Zero)
      if ($i -eq [IntPtr]::Zero -and $k -eq 1 -and $want -eq "light") { "icon1 unset, same as main"; continue }
      if ($i -eq [IntPtr]::Zero) { "FAIL no icon $k"; $script:fail++; continue }
      $ib = [System.Drawing.Icon]::FromHandle($i).ToBitmap(); $ib.Save("$out\$name-icon$k.png")
      $c = $ib.GetPixel([int]($ib.Width / 2), [int]($ib.Height * 0.12)); $got = if ($c.GetBrightness() -lt 0.5) { 'dark' } else { 'light' }
      "icon$k $($ib.Width)px $c $got"; if ($got -ne $want) { "FAIL icon$k"; $script:fail++ }
    }
  }
  foreach ($p in $ours) {
    $loc = $sh.CreateShortcut($p).IconLocation; "$p [$loc]"
    if (($loc -like '*dark.ico*') -ne ($want -eq 'dark')) { "FAIL $p"; $script:fail++ }
  }
  $loc = $sh.CreateShortcut($custom).IconLocation; if ($loc -notlike '*shell32*') { "FAIL custom $loc"; $script:fail++ }
  $loc = $sh.CreateShortcut($other).IconLocation; if ($loc -like '*dark*') { "FAIL other $loc"; $script:fail++ }
}
function Launch {
  $script:app = Start-Process $exe -PassThru -NoNewWindow -RedirectStandardOutput "$out\app-$(Get-Random).log" -RedirectStandardError "$out\err-$(Get-Random).log"
  foreach ($n in 1..60) { $script:app.Refresh(); if ($script:app.HasExited -or $script:app.MainWindowHandle -ne 0) { break }; Start-Sleep 1 }
  if ($script:app.HasExited -or $script:app.MainWindowHandle -eq 0) { "FAIL app did not start (exited $($script:app.HasExited) $($script:app.ExitCode))"; $script:fail++; return }
  Start-Sleep 10; $script:opened = $false
  $script:app.Refresh(); $h = $script:app.MainWindowHandle
  [W]::SetWindowPos($h, [IntPtr]::Zero, 0, 0, 1000, 740, 4) | Out-Null; [W]::SetForegroundWindow($h) | Out-Null
  "dpi $([W]::GetDpiForWindow($h))"
}
function Client {
  $script:app.Refresh(); $h = $script:app.MainWindowHandle; $r = New-Object W+RECT; [W]::GetClientRect($h, [ref]$r) | Out-Null
  if ($r.R -gt 1000) { [W]::SetWindowPos($h, [IntPtr]::Zero, 0, 0, 1000, 740, 4) | Out-Null; Start-Sleep 1; [W]::GetClientRect($h, [ref]$r) | Out-Null }
  $p = New-Object W+POINT; [W]::ClientToScreen($h, [ref]$p) | Out-Null
  @{ X = $p.X; Y = $p.Y; W = $r.R; H = $r.B }
}
function Click([int]$x, [int]$y) {
  $c = Client; if ($x -lt 0) { $x += $c.W }; if ($y -lt 0) { $y += $c.H }
  "click $x,$y in client $($c.X),$($c.Y) $($c.W)x$($c.H)" | Out-File -Append "$out\clicks.txt"
  [W]::SetCursorPos($c.X + $x, $c.Y + $y) | Out-Null; Start-Sleep -Milliseconds 200
  [W]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 80; [W]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 300
}
function Open {
  if (!$script:opened) {
    Click 360 40; [W]::keybd_event(0x11, 0, 0, [IntPtr]::Zero); [W]::keybd_event(0xBC, 0, 0, [IntPtr]::Zero); [W]::keybd_event(0xBC, 0, 2, [IntPtr]::Zero); [W]::keybd_event(0x11, 0, 2, [IntPtr]::Zero)
    Start-Sleep 1; Click 115 280; Start-Sleep 1
    $c = Client; [W]::SetCursorPos($c.X + 500, $c.Y + 450) | Out-Null; foreach ($n in 1..40) { [W]::mouse_event(0x800, 0, 0, -120, [IntPtr]::Zero); Start-Sleep -Milliseconds 15 }
    Start-Sleep 1; $script:opened = $true
  }
}
function Restart {
  $old = $script:app
  foreach ($x in -197, -215, -180, -230) {
    Click $x -147
    foreach ($n in 1..20) { if ($old.HasExited) { break }; Start-Sleep -Milliseconds 500 }
    if ($old.HasExited) { break }
  }
  $new = $null
  foreach ($n in 1..40) { $new = Get-Process oneclient_app -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $old.Id -and $_.MainWindowHandle -ne 0 } | Select-Object -First 1; if ($new) { break }; Start-Sleep 1 }
  if (!$new) { "FAIL restart did not relaunch (old exited $($old.HasExited))"; $script:fail++; return }
  "restarted $($old.Id) -> $($new.Id)"
  $script:app = $new; $script:opened = $false; Start-Sleep 10
  [W]::SetWindowPos($new.MainWindowHandle, [IntPtr]::Zero, 0, 0, 1000, 740, 4) | Out-Null; [W]::SetForegroundWindow($new.MainWindowHandle) | Out-Null
}
function Pick($v) {
  $x = if ($v -eq 'dark') { -92 } else { -140 }
  foreach ($try in 1..6) {
    Open
    Click $x -147
    foreach ($n in 1..6) { if ((Get-Content "$data\settings.json" -Raw) -match "`"app_icon`":\s*`"$v`"") { return }; Start-Sleep -Milliseconds 500 }
    Check "try-$v-$try" $v | Out-Null; $script:opened = $false
  }
  "FAIL could not click $v"; $script:fail++
}
function Quit { if (!$script:app.HasExited) { $script:app.Kill(); $script:app.WaitForExit() } }
& {
  Check 0-before-launch light
  Launch; Check 1-light-running light
  Open; Start-Sleep 2; Shot 1b-settings-light
  Pick dark; Check 2-switched-to-dark dark
  Pick light; Check 3-switched-back-to-light light
  Pick dark; Restart; Check 3b-clicked-restart-dark dark
  if ((Get-Content "$data\settings.json" -Raw) -notmatch '"app_icon":\s*"dark"') { "FAIL restart lost the choice"; $script:fail++ }
  Open; Start-Sleep 2; Shot 3c-settings-after-restart
  Quit; Check 4-closed-dark dark
  Launch; Check 5-reopened-dark dark
  Pick light; Check 6-live-light light
  Quit; Check 7-closed-light light
  $cli = Join-Path (Split-Path $exe) oneclient.exe
  & $cli config set app_icon dark *> $out\cli-closed.txt; "exit $LASTEXITCODE" >> $out\cli-closed.txt; Get-Content $out\cli-closed.txt
  if (Select-String -Quiet "Requires restart" $out\cli-closed.txt) { "FAIL restart hint while closed"; $script:fail++ }
  Check 8-cli-closed-dark dark
  Launch; Check 9-reopened-dark dark
  & $cli config set app_icon light *> $out\cli-running.txt; "exit $LASTEXITCODE" >> $out\cli-running.txt; Get-Content $out\cli-running.txt
  if (!(Select-String -Quiet "Requires restart" $out\cli-running.txt)) { "FAIL no restart hint while running"; $script:fail++ }
  Check 10-cli-live-light light
  Open; Start-Sleep 2; Shot 11-row
  Restart; Check 12-restarted-light light
  if ((Get-Content "$data\settings.json" -Raw) -notmatch '"app_icon":\s*"light"') { "FAIL restart click changed the icon"; $script:fail++ }
  Open; Start-Sleep 2; Shot 13-row-after-restart
  Quit
  $solo = "$env:TEMP\solo-cli"; New-Item -ItemType Directory -Force $solo | Out-Null; Copy-Item $cli $solo
  & "$solo\oneclient.exe" config set app_icon dark *> $out\cli-standalone.txt; "exit $LASTEXITCODE" >> $out\cli-standalone.txt; Get-Content $out\cli-standalone.txt
  if (!(Select-String -Quiet "exit 0" $out\cli-standalone.txt)) { "FAIL standalone cli"; $script:fail++ }
  if (!(Select-String -Quiet "Applies the next time" $out\cli-standalone.txt)) { "FAIL no standalone hint"; $script:fail++ }
  Launch; Check 14-standalone-cli-then-opened dark
  Quit
} *>&1 | Tee-Object $out\state.txt
Get-ChildItem $data\app-icon -ErrorAction SilentlyContinue
if ($script:fail) { "$($script:fail) failures"; exit 1 }
