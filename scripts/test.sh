#!/bin/zsh
# Checks the controls, the key editor and the first-time setup without starting Android.
cd "${0:A:h}/.."; out=$(mktemp -d); trap '[[ -n $server ]] && kill $server; rm -r "$out"' EXIT
mkdir "$out"/{a,b,c,www,home}
cp tests/controls-test.swift "$out/a/main.swift"; cp tests/editor-test.swift "$out/b/main.swift"; cp tests/setup-test.swift "$out/c/main.swift"
core=(app/{GRPC,Protobuf,Emulator,Controls,Home,Logs,Updates}.swift)
flags=(-O -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header app/shim.h)
mkdir "$out/thing"; head -c 3000000 /dev/urandom > "$out/thing/file"; ditto -c -k --keepParent "$out/thing" "$out/www/thing.zip"
python3 tests/hangup-server.py "$out/www" "$out/port" & server=$!
(swiftc $flags $core "$out/a/main.swift" -o "$out/controls" && "$out/controls") & first=$!
(swiftc $flags $core app/Setup.swift "$out/c/main.swift" -o "$out/setup" && "$out/setup" "http://127.0.0.1:$(<$out/port)/" "$out/home" $(stat -f %z "$out/www/thing.zip") $(shasum -a 256 "$out/www/thing.zip" | cut -d' ' -f1)) & second=$!
swiftc $flags $core app/{KeysOverlay,Editor,EditorPanel,Calibrator}.swift "$out/b/main.swift" -o "$out/editor" && "$out/editor" "$@"; third=$?
wait $first; one=$?; wait $second; two=$?
exit $(( one + two + third > 0 ))
