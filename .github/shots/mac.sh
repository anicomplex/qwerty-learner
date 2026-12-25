sw_vers; d="$HOME/Library/Application Support/Qingqiao"; mkdir -p "$d"
se(){ osascript -e "tell application \"System Events\" to $1" 2>&1; }
shot(){
  if [ "$2" = full ]; then screencapture -x s.png; else
    r=$(osascript -e 'tell application "System Events" to tell process "Qingqiao" to get {position, size} of window 1' 2>&1 | tr -d ' '); echo "window $r"
    screencapture -x -R "$r" s.png || screencapture -x s.png; fi
  sips -s format jpeg -s formatOptions 85 -Z 2000 s.png --out s.jpg >/dev/null; echo "IMGBEGIN $1"; base64 -i s.jpg | fold -w 3000 | sed 's/^/IMGDATA /'; echo "IMGEND $1"; }
start(){ pkill -x Qingqiao; sleep 1; printf "$1" > "$d/settings.txt"; open "mac/轻敲.app"; sleep 6; se 'set frontmost of process "Qingqiao" to true'; sleep 1; pgrep -lx Qingqiao || echo "NOT RUNNING"; }
start 'theme=paper\n'; se 'keystroke "cancelexplo"'; sleep 1; shot mac1
se 'keystroke "," using command down'; sleep 1.5; shot mac2; se 'key code 53'; sleep 1
se 'keystroke "l" using command down'; sleep 2; shot mac3; se 'key code 53'; sleep 1
start 'theme=pine\n'; se 'keystroke "cancelex"'; sleep 1; se 'key code 36 using command down'; sleep 7; shot mac4 full
echo "records:"; ls -R "$d"; cat "$d/settings.txt"; ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i qing || echo "no crash reports"
