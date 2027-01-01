#!/bin/bash
# Dịch và cài FigDrop vào ~/Applications. Chạy lại để cập nhật.
cd "$(dirname "$0")" || exit 1
exec > >(tee cai-dat.log) 2>&1

fail() { echo; echo "LỖI: $1"; echo "Gửi Claude biết, log đã lưu trong cai-dat.log"; exit 1; }

echo "FigDrop, $(sw_vers -productVersion), $(uname -m)"

if ! xcode-select -p >/dev/null 2>&1; then
  xcode-select --install
  fail "Máy chưa có Command Line Tools. Bấm Install ở hộp thoại vừa hiện, xong thì chạy lại file này."
fi

bash build-mac.sh || fail "Đóng gói không thành công."
APP="dist/FigDrop.app"

DEST="$HOME/Applications/FigDrop.app"
mkdir -p "$HOME/Applications"
pkill -x FigDrop
pkill -x FigmaDrop   # tên cũ
sleep 0.5
rm -rf "$DEST"
ditto "$APP" "$DEST" || fail "Không chép được vào Applications."
rm -rf "$APP"   # chỉ giữ một bản, để macOS không mở nhầm
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
OLD="$HOME/Applications/Figma Drop.app"
if [ -d "$OLD" ]; then
  "$LSREG" -u "$OLD"
  rm -rf "$OLD"
  echo "Đã gỡ bản tên cũ."
fi
"$LSREG" -f "$DEST"
"$DEST/Contents/MacOS/FigDrop" --status
open "$DEST" || fail "Không mở được app."

echo
echo "XONG. Copy hoặc kéo một link Figma, ô sẽ thả xuống từ giữa mép trên màn hình."
