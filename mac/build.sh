#!/bin/bash
# Builds 轻敲.app next to this file. It needs a Mac with Apple's command line tools (xcode-select --install), not Xcode.
set -euo pipefail
cd "$(dirname "$0")"
xcrun --find swiftc >/dev/null 2>&1 || { echo "先安装苹果命令行工具：在终端运行 xcode-select --install，装完再运行一次本脚本。"; exit 1; }
app="轻敲.app"; tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/$app/Contents/MacOS" "$tmp/$app/Contents/Resources"
for arch in ${ARCHS:-$(uname -m)}; do
  echo "编译 $arch …"
  xcrun swiftc ${FLAGS:-} -swift-version 5 -O -parse-as-library -target "$arch-apple-macosx13.0" -module-name Qingqiao Core/*.swift App/*.swift -o "$tmp/$arch"
done
xcrun lipo -create $(for arch in ${ARCHS:-$(uname -m)}; do echo "$tmp/$arch"; done) -output "$tmp/$app/Contents/MacOS/Qingqiao"
xcrun strip -x "$tmp/$app/Contents/MacOS/Qingqiao"
cp Info.plist "$tmp/$app/Contents/"
cp -R AppIcon.icns ../data/words.pack ../data/themes.tsv ../data/article-credits.txt ../data/sounds ../LICENSE "$tmp/$app/Contents/Resources/"
# What came out of a downloaded archive carries a mark that would make macOS distrust the app.
xattr -cr "$tmp/$app"
codesign --force --sign - "$tmp/$app"
rm -rf "$app"; mv "$tmp/$app" .
echo "好了：$PWD/$app（$(du -sh "$app" | cut -f1 | tr -d ' ')）。把它拖进“应用程序”，或者直接双击打开。"
