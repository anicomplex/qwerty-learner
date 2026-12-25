Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class U { [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rr, B; }
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e); }
"@
[U]::SetProcessDPIAware() | Out-Null
(Get-CimInstance Win32_OperatingSystem).Caption; [System.Windows.Forms.Screen]::PrimaryScreen.Bounds.ToString()
$exe = (Resolve-Path out/Qingqiao.exe).Path; $data = Join-Path (Split-Path $exe) ([string][char]0x8F7B + [char]0x6572 + [char]0x6570 + [char]0x636E)
function Keys($k) { [System.Windows.Forms.SendKeys]::SendWait($k) }
function Rect { $r = New-Object U+R; [U]::GetWindowRect($script:p.MainWindowHandle, [ref]$r) | Out-Null; $r }
function Click($fromRight, $y) { $r = Rect; [U]::SetCursorPos($r.Rr - $fromRight, $r.T + $y) | Out-Null; Start-Sleep -m 200; [U]::mouse_event(2,0,0,0,[UIntPtr]::Zero); [U]::mouse_event(4,0,0,0,[UIntPtr]::Zero) }
function Shot($name) {
  $r = Rect; $b = New-Object System.Drawing.Bitmap ($r.Rr - $r.L), ($r.B - $r.T); $g = [System.Drawing.Graphics]::FromImage($b); $g.CopyFromScreen($r.L, $r.T, 0, 0, $b.Size)
  $m = New-Object IO.MemoryStream; $b.Save($m, [System.Drawing.Imaging.ImageFormat]::Png); $s = [Convert]::ToBase64String($m.ToArray())
  "IMGBEGIN $name"; for ($i = 0; $i -lt $s.Length; $i += 3000) { "IMGDATA " + $s.Substring($i, [Math]::Min(3000, $s.Length - $i)) }; "IMGEND $name" }
function Start-App($settings) {
  if ($script:p -and !$script:p.HasExited) { $script:p.CloseMainWindow() | Out-Null; $script:p.WaitForExit(5000) | Out-Null }
  New-Item -ItemType Directory -Force $data | Out-Null; [IO.File]::WriteAllText("$data\settings.txt", $settings)
  $script:p = Start-Process $exe -PassThru; $t = Get-Date
  while ($script:p.MainWindowHandle -eq 0 -and ((Get-Date) - $t).TotalSeconds -lt 30) { Start-Sleep -m 100; $script:p.Refresh() }
  "window after $([int]((Get-Date) - $t).TotalMilliseconds) ms"; Start-Sleep 3; [U]::ShowWindow($script:p.MainWindowHandle, 5) | Out-Null; [U]::SetForegroundWindow($script:p.MainWindowHandle) | Out-Null; Start-Sleep 1; "in front: $([U]::GetForegroundWindow() -eq $script:p.MainWindowHandle)" }

function Cpu($name, $sec) { $p.Refresh(); $a = $p.TotalProcessorTime; Start-Sleep $sec; $p.Refresh(); $c = ($p.TotalProcessorTime - $a).TotalMilliseconds; "$name cpu $([math]::Round($c / $sec / 10, 1))% of one core, private $([math]::Round($p.PrivateMemorySize64 / 1MB)) MB, working set $([math]::Round($p.WorkingSet64 / 1MB)) MB" }
"cores $env:NUMBER_OF_PROCESSORS"
foreach ($i in 1..4) { Start-App "theme=paper`n" }
Cpu "idle" 8
$p.Refresh(); $a = $p.TotalProcessorTime; $t = [Diagnostics.Stopwatch]::StartNew(); $n = 0
foreach ($w in "cancel", "explosive", "numerous") { foreach ($c in $w.ToCharArray()) { Keys "$c"; $n++; Start-Sleep -m 60 }; Start-Sleep -m 250 }
$p.Refresh(); "typing $n keys: $([math]::Round(($p.TotalProcessorTime - $a).TotalMilliseconds / $n, 1)) ms cpu per key"
Start-Sleep 4; Cpu "after typing" 5
$r = Rect; Click ($r.Rr - $r.L - 60) 28; Start-Sleep 3; Cpu "gallery" 5; Keys "{ESC}"; Start-Sleep 1
Keys "{F11}"; Start-Sleep 5; Cpu "zen, software rendering" 10; Keys "{ESC}"
$p.CloseMainWindow() | Out-Null
