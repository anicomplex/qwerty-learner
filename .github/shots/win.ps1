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
  Copy-Item .github/shots/review.tsv "$data\review.tsv"; $script:p = Start-Process $exe -PassThru; $t = Get-Date
  while ($script:p.MainWindowHandle -eq 0 -and ((Get-Date) - $t).TotalSeconds -lt 30) { Start-Sleep -m 100; $script:p.Refresh() }
  "window after $([int]((Get-Date) - $t).TotalMilliseconds) ms"; Start-Sleep 3; [U]::ShowWindow($script:p.MainWindowHandle, 5) | Out-Null; [U]::SetForegroundWindow($script:p.MainWindowHandle) | Out-Null; Start-Sleep 1; "in front: $([U]::GetForegroundWindow() -eq $script:p.MainWindowHandle)" }

Add-Type 'using System; using System.Runtime.InteropServices; public static class V { [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern bool SystemParametersInfo(int a, int b, string c, int d); [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int s); }'
$b = New-Object Drawing.Bitmap 1920, 1080; $g = [Drawing.Graphics]::FromImage($b); $br = New-Object Drawing.Drawing2D.LinearGradientBrush (New-Object Drawing.Rectangle 0,0,1920,1080), ([Drawing.Color]::FromArgb(20,90,230)), ([Drawing.Color]::FromArgb(240,60,130)), 30; $g.FillRectangle($br, 0, 0, 1920, 1080); $b.Save("$pwd\\wall.bmp", [Drawing.Imaging.ImageFormat]::Bmp)
"wallpaper $([V]::SystemParametersInfo(20, 0, "$pwd\\wall.bmp", 3))"; $k = 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize'
"build $([Environment]::OSVersion.Version) transparency $((Get-ItemProperty $k).EnableTransparency)"; Set-ItemProperty $k EnableTransparency 1; Start-Sleep 2
Start-App "theme=mica`n"; $v = 0; $hr = [V]::DwmGetWindowAttribute($p.MainWindowHandle, 38, [ref]$v, 4); "backdrop $v hr $hr"
Shot m1; Keys '^t'; Start-Sleep 2; Shot m2; Keys 'cancel'; Start-Sleep -m 300; Shot m3; Start-Sleep 2; Keys '^t'
Keys '^l'; Start-Sleep 2; Shot m4; Keys '{ESC}'; Keys '^b'; Start-Sleep 2; Shot m5; Keys '{ESC}'; Start-Sleep 1
Keys '^r'; Start-Sleep 1; Keys 'numerous'; Start-Sleep 1; Keys 'cancel'; Start-Sleep 2; Shot m6; Keys '{ENTER}'; Start-Sleep 1; Keys '{F11}'; Start-Sleep 2; Keys '{ESC}'; Start-Sleep 2; Shot m7
Set-ItemProperty $k AppsUseLightTheme 0; Start-App "theme=mica`nhide=1`n"; Keys 'can'; Click 178 28; Start-Sleep 1; Shot m8
$p.CloseMainWindow() | Out-Null; $p.WaitForExit(5000) | Out-Null; Get-Content -Encoding UTF8 "$data\\review.tsv"; if (Test-Path "$data\\error.log") { Get-Content "$data\\error.log" }

