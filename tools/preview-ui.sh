#!/bin/sh
# Synthetic UIKit acceptance. Never operates another simulator without its explicit ID.
set -eu
cd "$(dirname "$0")/.."
preview_language=${IEB_PREVIEW_LANGUAGE:-he}
preview_appearance=${IEB_PREVIEW_APPEARANCE:-light}
preview_locale=$(python3 - "$preview_language" <<'PYLANG'
from pathlib import Path
import sys
language = sys.argv[1]
available = {path.stem for path in Path('Resources/Localizations').glob('*.lproj')}
if language not in available:
    raise SystemExit(f'Unsupported preview language: {language}')
print(language.replace('-', '_'))
PYLANG
)
expected_title=$(plutil -extract SINCE_UNPLUGGED raw -o - "Resources/Localizations/$preview_language.lproj/Localizable.strings" 2>/dev/null || plutil -extract SINCE_UNPLUGGED raw -o - Resources/Localizations/en.lproj/Localizable.strings)
case "$preview_appearance" in
  light|dark) ;;
  *) echo "IEB_PREVIEW_APPEARANCE must be light or dark" >&2; exit 2 ;;
esac
preview_device=${1:-}
created=0
if [ -z "$preview_device" ]; then
  runtime=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; print(next(r["identifier"] for r in reversed(json.load(sys.stdin)["runtimes"]) if r["isAvailable"] and "iOS" in r["name"]))')
  preview_device=$(xcrun simctl create IEB-Preview-QA com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro "$runtime")
  created=1
fi
cleanup() {
  if [ "$created" -eq 1 ]; then
    xcrun simctl shutdown "$preview_device" >/dev/null 2>&1 || true
    xcrun simctl delete "$preview_device"
  fi
}
trap cleanup EXIT INT TERM
app=.build/preview/IEBPreview.app
mkdir -p "$app"
# Only launch arguments differ between languages and appearances, so callers
# that run several passes in one job set IEB_PREVIEW_REUSE_APP=1 after the
# first pass instead of recompiling every source file each time.
if [ "${IEB_PREVIEW_REUSE_APP:-0}" = 1 ] && [ -x "$app/IEBPreview" ]; then
  echo "Reusing the preview app built earlier in this run"
else
  python3 tools/build-localizations.py "$app/IEBLocalizations.bundle"
  python3 - "$app/Info.plist" <<'PY'
import plistlib,sys
with open(sys.argv[1], 'wb') as f:
    plistlib.dump(dict(CFBundleIdentifier='com.twomee.unplugged-preview', CFBundleExecutable='IEBPreview', CFBundleName='IEB Preview', CFBundlePackageType='APPL', CFBundleVersion='2', CFBundleShortVersionString='0.2', MinimumOSVersion='17.0', UIDeviceFamily=[1], UILaunchScreen={}, CFBundleLocalizations=plistlib.load(open(str(__import__('pathlib').Path(sys.argv[1]).parent/'IEBLocalizations.bundle/Info.plist'), 'rb'))['CFBundleLocalizations']),f)
PY
  xcrun --sdk iphonesimulator clang -target "$(uname -m)-apple-ios17.0-simulator" -fobjc-arc \
    -framework UIKit -framework Foundation -framework CoreGraphics -Wall -Wextra -Werror \
    tests/StatisticsPreview.m Sources/Localization/*.m Sources/Presentation/*.m Sources/Diagnostics/*.m Sources/Statistics/*.m \
    Sources/Session/IEBNativePowerWindow.m Sources/Session/IEBSessionStore.m Sources/Session/IEBSessionState.m -lsqlite3 -o "$app/IEBPreview"
fi
xcrun simctl boot "$preview_device" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$preview_device" -b >/dev/null
xcrun simctl terminate "$preview_device" com.twomee.unplugged-preview >/dev/null 2>&1 || true
xcrun simctl install "$preview_device" "$app"
data=$(xcrun simctl get_app_container "$preview_device" com.twomee.unplugged-preview data)
rm -f "$data/Documents/qa.plist"
xcrun simctl ui "$preview_device" appearance "$preview_appearance"
xcrun simctl launch "$preview_device" com.twomee.unplugged-preview -AppleLanguages "($preview_language)" -AppleLocale "$preview_locale" -IEBPreviewLanguage "$preview_language" -IEBPreviewAppearance "$preview_appearance" -IEBPreviewTitle "$expected_title"

python3 - "$data/Documents" "$preview_language" "$preview_appearance" <<'PY'
import pathlib,plistlib,shutil,sys,time
source=pathlib.Path(sys.argv[1])
language, appearance = sys.argv[2:]
target=pathlib.Path('.build/preview') / f'results-{language}-{appearance}'
target.mkdir(exist_ok=True)
# A cold simulator on a shared CI runner can take well over 30 s to launch
# the preview and finish its checks; wait up to 2 minutes, then fail clearly.
for _ in range(120):
    if (source/'qa.plist').exists(): break
    time.sleep(1)
else:
    sys.exit(f'Preview app wrote no results within 120 s ({language}, {appearance}); see the simulator log.')
with (source/'qa.plist').open('rb') as f: qa=plistlib.load(f)
print(qa)
for name in ('preview.png','apps.png','details.png','panel.png','panel-scrolled.png','processes.png','history.png','comparison.png','qa.plist'): shutil.copyfile(source/name,target/name)
if language == 'he' and appearance == 'light':
    legacy=pathlib.Path('.build/preview/results'); legacy.mkdir(exist_ok=True)
    for path in target.iterdir(): shutil.copyfile(path,legacy/path.name)
print(f'Preview results: {target}')
assert qa['language'] == language and qa['appearance'] == appearance
assert qa['sections']==7 and qa['summary_rows']==3 and qa['app_rows']==2
required = ('language_selected','appearance_selected','layout_direction','panel_rebound','selection','reset','details','categories','app_icon','refresh_coalesced','clear_duration','missing_percent_explained','panel_scroll_stable','overview_retained','repeat_chart_tap','level_chart_tap','percent_column','cycle_reset','native_chart_host','live_processes','quality_and_report','unavailable_diagnostics','cycle_history')
failed = [key for key in required if not qa[key]]
assert not failed, f'Failed preview checks: {failed}'
PY
