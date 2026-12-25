#!/bin/bash
# Tests the parts below the views on Linux. $SWIFTC is the compiler, $1 a data folder of the Windows version, if there is one.
set -e; cd "$(dirname "$0")/.."; o=$(mktemp -d); S=${SWIFTC:-swiftc}
$S -emit-module -emit-library -static -module-name SwiftUI -o $o/libSwiftUI.a -emit-module-path $o/SwiftUI.swiftmodule Tests/Stub/Observable.swift
$S -swift-version 5 -O -I $o -I Tests/CZlib -L $o -lSwiftUI -o $o/test Core/*.swift App/Model.swift Tests/main.swift
$o/test ../data/words.pack "$@"; rm -rf $o
