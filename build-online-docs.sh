#!/bin/bash
# Packages the Search fork as 「云文档.app」 without modifying upstream build.sh,
# without overwriting /Applications, and without changing the system default browser.
set -euo pipefail

cd "$(dirname "$0")"
CONFIG="${1:-release}"
ARCH="${SEARCH_ARCH:-$(uname -m)}"
case "$ARCH" in
  arm64) OUT="build" ;;
  x86_64) OUT="build/intel" ;;
  *) echo "SEARCH_ARCH must be arm64 or x86_64, not '$ARCH'" >&2; exit 1 ;;
esac

APP_NAME="云文档"
BUNDLE_ID="com.officecommun.search.onlinedocs"
EXECUTABLE_NAME="Search"
APP="$OUT/$APP_NAME.app"
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD="$(date +%Y%m%d%H%M)"
MINIMUM="14.0"

SWIFTFLAGS=(-c "$CONFIG" --arch "$ARCH")
[ "$CONFIG" = "release" ] && SWIFTFLAGS+=(-Xswiftc -Osize)
if [ -n "${ONLINE_DOCS_SWIFT_FLAGS:-}" ]; then
  # shellcheck disable=SC2206
  SWIFTFLAGS+=($ONLINE_DOCS_SWIFT_FLAGS)
fi

# Command Line Tools for macOS 27 omit SwiftUIMacros. When full Xcode isn't
# selected and MacOSX26.5.sdk is present, build with it so @State compiles cleanly.
DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
if [ -z "${SDKROOT:-}" ] && [ "$DEV_DIR" = "/Library/Developer/CommandLineTools" ] \
   && [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
  export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
  echo "note: using MacOSX26.5.sdk (Command Line Tools without Xcode)"
fi

echo "Building $APP_NAME ($CONFIG, $ARCH)..."
swift build "${SWIFTFLAGS[@]}" --product Search
BINARY="$(swift build "${SWIFTFLAGS[@]}" --show-bin-path)/Search"
[ "$(lipo -archs "$BINARY")" = "$ARCH" ] || { echo "$BINARY is not a $ARCH binary" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/$EXECUTABLE_NAME"

SDK="$(xcrun --sdk "${SDKROOT:-macosx}" --show-sdk-version 2>/dev/null || basename "${SDKROOT:-macosx}" .sdk | sed 's/MacOSX//')"
vtool -set-build-version macos "$MINIMUM" "$SDK" -replace \
  -output "$APP/Contents/MacOS/$EXECUTABLE_NAME.sdk" "$APP/Contents/MacOS/$EXECUTABLE_NAME"
mv "$APP/Contents/MacOS/$EXECUTABLE_NAME.sdk" "$APP/Contents/MacOS/$EXECUTABLE_NAME"

cp Search.sdef "$APP/Contents/Resources/"
cp "Resources/cloud-doc-icon.svg" "$APP/Contents/Resources/"
# Simplified Chinese interface strings (Search-CN) and localized bundle metadata.
for LOC in zh-Hans; do
  if [ -d "Resources/$LOC.lproj" ]; then
    cp -R "Resources/$LOC.lproj" "$APP/Contents/Resources/"
  fi
done

if [ "$CONFIG" = "release" ]; then
  rm -rf "$APP.dSYM"
  dsymutil "$BINARY" -o "$APP.dSYM" 2>/dev/null || echo "note: no dSYM generated" >&2
  strip -x "$APP/Contents/MacOS/$EXECUTABLE_NAME"
fi

# App icon: Icon/AppIcon.icon (Icon Composer package). actool from a full
# Xcode build turns it into AppIcon.icns and a layered Assets.car; without
# Xcode, fall back to the prebuilt Icon/AppIcon.icns.
mkdir -p build
ICONOUT="build/AppIcon.out"
rm -rf "$ICONOUT"
mkdir -p "$ICONOUT"
ICONNAME=""
ICON_OK=0
for DEV in "${DEVELOPER_DIR:-}" /Applications/Xcode.app/Contents/Developer; do
  [ -n "$DEV" ] || continue
  if DEVELOPER_DIR="$DEV" xcrun actool "$PWD/Icon/AppIcon.icon" --compile "$PWD/$ICONOUT" \
       --platform macosx --minimum-deployment-target "$MINIMUM" --app-icon AppIcon \
       --optimization space --output-partial-info-plist "$PWD/$ICONOUT/partial.plist" > /dev/null 2>&1 \
     && [ -f "$ICONOUT/AppIcon.icns" ] && [ -f "$ICONOUT/Assets.car" ]; then
    cp "$ICONOUT/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
    cp "$ICONOUT/Assets.car" "$APP/Contents/Resources/Assets.car"
    ICONNAME="<key>CFBundleIconName</key><string>AppIcon</string>"
    ICON_OK=1
    break
  fi
done
if [ "$ICON_OK" = 0 ]; then
  echo "note: actool unavailable — using prebuilt Icon/AppIcon.icns" >&2
  cp "$PWD/Icon/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
rm -rf "$ICONOUT"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
  <key>CFBundleLocalizations</key><array><string>zh-Hans</string><string>en</string></array>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>LSHasLocalizedDisplayName</key><true/>
  <key>CFBundleExecutable</key><string>$EXECUTABLE_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  $ICONNAME
  <key>LSMinimumSystemVersion</key><string>$MINIMUM</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHumanReadableCopyright</key><string>基于 Search (MIT) 定制 · 云文档</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac</key><true/>
  <key>NSAppleScriptEnabled</key><true/>
  <key>OSAScriptingDefinition</key><string>Search.sdef</string>
  <key>NSUserActivityTypes</key>
  <array><string>NSUserActivityTypeBrowsingWeb</string></array>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>Web address</string>
      <key>CFBundleURLSchemes</key>
      <array><string>http</string><string>https</string></array>
    </dict>
    <dict>
      <key>CFBundleURLName</key><string>Email address</string>
      <key>CFBundleURLSchemes</key>
      <array><string>mailto</string></array>
    </dict>
  </array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Web page</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSItemContentTypes</key>
      <array><string>public.html</string><string>com.apple.web-internet-location</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>XHTML page</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSItemContentTypes</key>
      <array><string>public.xhtml</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Document</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array><string>com.adobe.pdf</string><string>public.png</string><string>public.jpeg</string><string>com.compuserve.gif</string><string>public.heic</string><string>org.webmproject.webp</string><string>public.tiff</string><string>public.plain-text</string><string>public.json</string></array>
    </dict>
  </array>
  <key>NSAppTransportSecurity</key>
  <dict><key>NSAllowsArbitraryLoads</key><true/></dict>
  <key>NSLocalNetworkUsageDescription</key>
  <string>「云文档」使用局域网访问本地或内网文档地址。</string>
  <key>NSCameraUsageDescription</key>
  <string>网站可能会请求使用摄像头。</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>网站可能会请求使用麦克风。</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>网站可能会请求使用语音识别。</string>
  <key>NSLocationUsageDescription</key>
  <string>网站可能会请求获取您的位置。</string>
  <key>NSLocationWhenInUseUsageDescription</key>
  <string>网站可能会请求获取您的位置。</string>
  <key>NSDownloadsFolderUsageDescription</key>
  <string>下载的文件将保存到“下载”文件夹。</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>用于可选的系统联动功能。</string>
  <key>NSContactsUsageDescription</key>
  <string>仅在您开启表单自动填充时读取您的名片信息。</string>
</dict>
</plist>
PLIST

mkdir -p "$APP/Contents/Resources/en.lproj"
printf '"CFBundleDisplayName" = "%s";\n"CFBundleName" = "%s";\n' "$APP_NAME" "$APP_NAME" \
  > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"
if [ ! -f "$APP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings" ]; then
  mkdir -p "$APP/Contents/Resources/zh-Hans.lproj"
  printf '"CFBundleDisplayName" = "%s";\n"CFBundleName" = "%s";\n' "$APP_NAME" "$APP_NAME" \
    > "$APP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings"
fi

IDENTITY="${SEARCH_SIGN_IDENTITY:-}"
if [ -n "$IDENTITY" ]; then
  codesign --force --deep --timestamp --options runtime --sign "$IDENTITY" "$APP"
else
  codesign --force --deep --sign - "$APP"
fi
codesign --verify --strict "$APP"

echo "built: $APP ($BUNDLE_ID, $VERSION, $ARCH, build $BUILD)"
