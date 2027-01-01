#!/bin/zsh
# Checks the controls and the key editor without starting Android.
cd "${0:A:h}/.."; out=$(mktemp -d); trap 'rm -r "$out"' EXIT
mkdir "$out/a" "$out/b"
cp tests/controls-test.swift "$out/a/main.swift"; cp tests/editor-test.swift "$out/b/main.swift"
core=(app/{GRPC,Protobuf,Emulator,Controls}.swift)
flags=(-O -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header app/shim.h)
(swiftc $flags $core "$out/a/main.swift" -o "$out/controls" && "$out/controls") & first=$!
swiftc $flags $core app/{KeysOverlay,Editor,EditorPanel,Calibrator}.swift "$out/b/main.swift" -o "$out/editor" && "$out/editor" "$@"; second=$?
wait $first && exit $second
