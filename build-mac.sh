#!/bin/bash
# Dịch bản Mac cho cả chip Apple và Intel. Kết quả: dist/FigDrop.app và dist/FigDrop-mac.zip
# REPO="ten/kho" thì app biết chỗ kiểm tra bản mới (GitHub Actions tự điền).
cd "$(dirname "$0")" || exit 1
fail() { echo "LỖI: $1"; exit 1; }
SRC="main.swift Links.swift Island.swift Browser.swift Guide.swift Update.swift ShortLinks.swift"
T="$(mktemp -d)"; APP="dist/FigDrop.app"; BIN=""
for A in arm64 x86_64; do
  echo "Đang dịch cho $A..."
  if xcrun swiftc -O -swift-version 5 -target "$A-apple-macos13.0" $SRC -o "$T/$A"; then BIN="$BIN $T/$A"
  elif [ "$A" = "$(uname -m)" ]; then fail "Dịch không thành công."
  else echo "CHÚ Ý: chưa dịch được cho $A, gói này chỉ chạy trên $(uname -m)."; fi
done
rm -rf "$APP" dist/FigDrop-mac.zip; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create $BIN -output "$APP/Contents/MacOS/FigDrop" || fail "Không ghép được hai bản."
cp Info.plist "$APP/Contents/" && cp AppIcon.icns "$APP/Contents/Resources/" || fail "Thiếu Info.plist hoặc icon."
[ -n "$REPO" ] && /usr/libexec/PlistBuddy -c "Set :FigDropRepo $REPO" "$APP/Contents/Info.plist"
"$APP/Contents/MacOS/FigDrop" --test || fail "Kiểm tra link không đạt."
codesign --force --sign "${SIGN_ID:--}" "$APP" 2>/dev/null || fail "Ký app không thành công."
ditto -c -k --norsrc --keepParent "$APP" dist/FigDrop-mac.zip || fail "Không nén được."
rm -rf "$T"; echo "Chip hỗ trợ: $(lipo -archs "$APP/Contents/MacOS/FigDrop")"
