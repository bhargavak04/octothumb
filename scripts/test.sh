#!/bin/zsh
# Checks the controls, the key editor, the first-time setup, clips and the grass fix without starting Android.
cd "${0:A:h}/.."; out=$(mktemp -d); trap '[[ -n $server ]] && kill $server; rm -r "$out"' EXIT
mkdir "$out"/{a,b,c,d,www,home}
cp tests/controls-test.swift "$out/a/main.swift"; cp tests/editor-test.swift "$out/b/main.swift"; cp tests/setup-test.swift "$out/c/main.swift"; cp tests/recorder-test.swift "$out/d/main.swift"
core=(app/{GRPC,Protobuf,Emulator,Controls,Home,Logs,Updates}.swift)
flags=(-O -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header app/shim.h)
mkdir "$out/thing"; head -c 3000000 /dev/urandom > "$out/thing/file"; ditto -c -k --keepParent "$out/thing" "$out/www/thing.zip"
python3 tests/hangup-server.py "$out/www" "$out/port" & server=$!
(swiftc $flags $core "$out/a/main.swift" -o "$out/controls" && "$out/controls") & first=$!
(swiftc $flags $core app/Setup.swift "$out/c/main.swift" -o "$out/setup" && "$out/setup" "http://127.0.0.1:$(<$out/port)/" "$out/home" $(stat -f %z "$out/www/thing.zip") $(shasum -a 256 "$out/www/thing.zip" | cut -d' ' -f1)) & second=$!
swiftc $flags app/Recorder.swift "$out/d/main.swift" -o "$out/recorder" & fifth=$!
swiftc $flags $core app/{KeysOverlay,Editor,EditorPanel,Calibrator}.swift "$out/b/main.swift" -o "$out/editor" && "$out/editor" "$@"; third=$?
clang -O2 -target arm64-apple-macosx14.0 -dynamiclib steady/steady.c -framework OpenGL -o "$out/steady.dylib" && clang -O1 -target arm64-apple-macosx14.0 tests/steady-test.c -framework OpenGL -o "$out/steady" &&
"$out/steady" count && DYLD_INSERT_LIBRARIES="$out/steady.dylib" "$out/steady"; fourth=$?
wait $first; one=$?; wait $second; two=$?; wait $fifth && "$out/recorder"; five=$? # by itself: it is heavy, and the checks above watch the clock
exit $(( one + two + third + fourth + five > 0 ))
