# Pictures of the built app on Windows, as it starts and maximized.
New-Item -ItemType Directory -Force look | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class W {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out R r);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, IntPtr e);
  public struct R { public int L, T, Ri, B; }
}
"@
function Shot($name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $i = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  [System.Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
  $i.Save("$pwd\look\$name.png")
}
$exe = Get-ChildItem build\windows\x64\runner\Release\*.exe | Select-Object -First 1
$p = Start-Process $exe.FullName -PassThru
Start-Sleep 12; $p.Refresh()
if ($p.HasExited) { Write-Output "::error::the app stopped by itself ($($p.ExitCode))"; exit 1 }
$h = $p.MainWindowHandle
[W]::SetForegroundWindow($h) | Out-Null; Start-Sleep 1
Shot '1-start'
$r = New-Object W+R; $c = New-Object W+R
[W]::GetWindowRect($h, [ref]$r) | Out-Null; [W]::GetClientRect($h, [ref]$c) | Out-Null
"window $($r.L),$($r.T) $($r.Ri - $r.L)x$($r.B - $r.T), inside $($c.Ri)x$($c.B)"
# Drags the window by its bar.
$x = $r.L + 480; $y = $r.T + 32
[W]::SetCursorPos($x, $y) | Out-Null; Start-Sleep -Milliseconds 300
[W]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 200
1..8 | ForEach-Object { [W]::SetCursorPos($x + $_ * 10, $y + $_ * 5) | Out-Null; Start-Sleep -Milliseconds 60 }
[W]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero); Start-Sleep 1
$n = New-Object W+R; [W]::GetWindowRect($h, [ref]$n) | Out-Null
"moved to $($n.L),$($n.T)"
Shot '2-moved'
[W]::ShowWindow($h, 3) | Out-Null; Start-Sleep 2
Shot '3-maximized'
$p.Refresh(); if (-not $p.HasExited) { $p.Kill() }
# A PDF in Quick Look, and quick search by its keys.
$q = Start-Process $exe.FullName -ArgumentList "`"$HOME\Documents\Lease agreement.pdf`"" -PassThru
Start-Sleep 12; $q.Refresh(); [W]::SetForegroundWindow($q.MainWindowHandle) | Out-Null; Start-Sleep 1
Shot '4-pdf-folder'
[System.Windows.Forms.SendKeys]::SendWait(' '); Start-Sleep 3; Shot '5-pdf'; Start-Sleep 3; Shot '5-pdf-later'
# The made-up PDF has pale blue pages.
$i = New-Object System.Drawing.Bitmap "$pwd\look\5-pdf-later.png"; $blue = 0
for ($px = 200; $px -lt $i.Width; $px += 10) { for ($py = 100; $py -lt $i.Height - 100; $py += 10) {
  $k = $i.GetPixel($px, $py); if ([Math]::Abs($k.R - 217) -lt 6 -and [Math]::Abs($k.G - 234) -lt 6 -and $k.B -gt 248) { $blue++ } } }
$i.Dispose(); "$blue points of the PDF's page"

[System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep 1
[W]::keybd_event(0x12, 0, 0, [IntPtr]::Zero); [W]::keybd_event(0x20, 0, 0, [IntPtr]::Zero)
[W]::keybd_event(0x20, 0, 2, [IntPtr]::Zero); [W]::keybd_event(0x12, 0, 2, [IntPtr]::Zero)
Start-Sleep 2; Shot '6-quick-search'
$q.Refresh(); if (-not $q.HasExited) { $q.Kill() }
if ($n.L -eq $r.L) { Write-Output "::error::dragging the bar didn't move the window"; exit 1 }
if ($blue -lt 50) { Write-Output "::error::Quick Look doesn't show the PDF"; exit 1 }
