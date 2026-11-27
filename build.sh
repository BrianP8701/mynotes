#!/bin/zsh
# Builds MyNotes.app into ~/Applications (override with APP=...). Needs the Xcode command line tools.
set -e
cd "${0:a:h}"
APP=${APP:-$HOME/Applications/MyNotes.app}
SRC=(main.swift liquid.swift demo.swift)
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

build() { swiftc -O "$@" $SRC -o "$APP/Contents/MacOS/MyNotes" }
if [[ -n $SDK ]]; then build -sdk "$SDK"
elif ! build 2>/dev/null; then
  # The command line tools sometimes ship an SDK newer than their compiler: use the newest one that builds.
  ok=0
  for s in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -rV); do
    if build -sdk "$s" 2>/dev/null; then ok=1; break; fi
  done
  (( ok )) || build   # show the real error
fi

cp Info.plist "$APP/Contents/Info.plist"
ICONSET=$(mktemp -d)/AppIcon.iconset
"$APP/Contents/MacOS/MyNotes" --iconset "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force -s - "$APP"
touch "$APP"
echo "Built $APP"
