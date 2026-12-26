#!/bin/bash
set -euo pipefail
: "${RUNNER_TEMP:?}" "${GITHUB_RUN_NUMBER:?}" "${GITHUB_RUN_ATTEMPT:?}"
archive="$RUNNER_TEMP/Sarf.xcarchive"
build="$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT"
xcodebuild -project Sarf.xcodeproj -scheme Sarf -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  CURRENT_PROJECT_VERSION="$build" CODE_SIGN_STYLE=Automatic \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO archive
app="$archive/Products/Applications/Sarf.app"
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = dev.a7med.sarf
test "$(plutil -extract CFBundleVersion raw "$app/Info.plist")" = "$build"
test ! -e "$app/Calendar.html"
test -z "$(find "$app" \( -iname "*.js" -o -iname "*.html" \) -print -quit)"
test -s "$app/Assets.car"
lipo "$app/Sarf" -verify_arch arm64
python3 - "$app" <<'PY'
import pathlib, sys
app = pathlib.Path(sys.argv[1])
metadata = (app / 'Metadata.appintents').rglob('*')
assert any(f.is_file() and b'WalletExpenseIntent' in f.read_bytes() for f in metadata)
print('Verified iPhone archive, Sarf ID, build number, resources, arm64 and WalletExpenseIntent')
PY
python3 ci/export_options.py
plutil -lint "$RUNNER_TEMP/ExportOptions.plist"
widget="$app/PlugIns/SarfWidgets.appex"
test "$(plutil -extract CFBundleIdentifier raw "$widget/Info.plist")" = dev.a7med.sarf.widgets
test "$(plutil -extract CFBundleVersion raw "$widget/Info.plist")" = "$build"
test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$widget/Info.plist")" = com.apple.widgetkit-extension
lipo "$widget/SarfWidgets" -verify_arch arm64
echo "Verified SarfWidgets bundle, version, extension point and arm64"
