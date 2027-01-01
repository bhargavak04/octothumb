#!/bin/zsh
# Builds Octothumb.app in this folder, or updates it in Applications if you moved it there. Needs only Apple's Swift compiler.
set -e
cd "${0:A:h}/.."
BUNDLE=Octothumb.app
[ -d /Applications/Octothumb.app ] && BUNDLE=/Applications/Octothumb.app
APP=$BUNDLE/Contents
mkdir -p $APP/MacOS $APP/Resources
cat > $APP/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Octothumb</string>
<key>CFBundleIdentifier</key><string>app.octothumb</string>
<key>CFBundleExecutable</key><string>Octothumb</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleIconFile</key><string>Octothumb</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.games</string>
<key>LSSupportsGameMode</key><true/>
<key>GCSupportsGameMode</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
plutil -insert OctothumbFolder -string "$PWD" $APP/Info.plist
cp art/Octothumb.icns art/octothumb.png $APP/Resources/
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header app/shim.h app/*.swift -o $APP/MacOS/Octothumb.new
mv -f $APP/MacOS/Octothumb.new $APP/MacOS/Octothumb # a running copy keeps its old file
codesign --force --sign - $BUNDLE
echo "Built $BUNDLE"
