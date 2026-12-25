sw_vers; d="$HOME/Library/Application Support/Qingqiao"; mkdir -p "$d"
se(){ osascript -e "tell application \"System Events\" to $1" 2>&1; }
shot(){
  if [ "$2" = full ]; then screencapture -x s.png; else
    r=$(osascript -e 'tell application "System Events" to tell process "Qingqiao" to get {position, size} of window 1' 2>&1 | tr -d ' '); echo "window $r"
    screencapture -x -R "$r" s.png || screencapture -x s.png; fi
  sips -s format jpeg -s formatOptions 85 -Z 2000 s.png --out s.jpg >/dev/null; echo "IMGBEGIN $1"; base64 -i s.jpg | fold -w 3000 | sed 's/^/IMGDATA /'; echo "IMGEND $1"; }
start(){ pkill -x Qingqiao; sleep 1; printf "$1" > "$d/settings.txt"; cp .github/shots/review.tsv "$d/"; open "mac/轻敲.app"; sleep 6; se 'set frontmost of process "Qingqiao" to true'; sleep 1; pgrep -lx Qingqiao || echo "NOT RUNNING"; }
./mac/build.sh 2>&1 | grep -E "error|warning|好了"; [ -d "mac/轻敲.app" ] || exit 1
start 'theme=mica\n'; shot a1; se 'keystroke "t" using command down'; sleep 2; shot a2; se 'keystroke "cancel"'; sleep 2; se 'keystroke "t" using command down'
se 'keystroke "l" using command down'; sleep 2; shot a4; se 'key code 53'; sleep 1; se 'keystroke "b" using command down'; sleep 2; shot a5; se 'key code 53'; sleep 1
se 'keystroke "r" using command down'; sleep 1; se 'keystroke "numerous"'; sleep 1; se 'keystroke "cancel"'; sleep 2; shot a6; se 'key code 36'; sleep 1; shot a7
se 'tell appearance preferences to set dark mode to true'; sleep 2; se 'keystroke "," using command down'; sleep 2; shot a8
pkill -x Qingqiao; sleep 1; cat "$d/review.tsv"; ls "$d" ~/Library/Logs/DiagnosticReports 2>/dev/null
