sw_vers; d="$HOME/Library/Application Support/Qingqiao"; mkdir -p "$d"
se(){ osascript -e "tell application \"System Events\" to $1" 2>&1; }
shot(){
  if [ "$2" = full ]; then screencapture -x s.png; else
    r=$(osascript -e 'tell application "System Events" to tell process "Qingqiao" to get {position, size} of window 1' 2>&1 | tr -d ' '); echo "window $r"
    screencapture -x -R "$r" s.png || screencapture -x s.png; fi
  sips -s format jpeg -s formatOptions 85 -Z 2000 s.png --out s.jpg >/dev/null; echo "IMGBEGIN $1"; base64 -i s.jpg | fold -w 3000 | sed 's/^/IMGDATA /'; echo "IMGEND $1"; }
start(){ pkill -x Qingqiao; sleep 1; printf "$1" > "$d/settings.txt"; open "mac/轻敲.app"; sleep 6; se 'set frontmost of process "Qingqiao" to true'; sleep 1; pgrep -lx Qingqiao || echo "NOT RUNNING"; }
uname -m; echo "macOS $(sw_vers -productVersion)"
for v in A B C; do
  FLAGS="-D TB_$v" ./mac/build.sh 2>&1 | grep -E "error|好了" ; [ -d "mac/轻敲.app" ] || continue
  start 'theme=paper\n'; se 'keystroke "cancelexplo"'; sleep 1; shot mac$v
  se 'keystroke "l" using command down'; sleep 2; shot mac${v}3; se 'key code 53'; sleep 1
  if [ $v = A ]; then se 'keystroke "," using command down'; sleep 1.5; shot mac2; se 'key code 53'; sleep 1
    se 'keystroke "b" using command down'; sleep 1.5; shot mac5; fi
  pkill -x Qingqiao; rm -rf "mac/轻敲.app"
done
