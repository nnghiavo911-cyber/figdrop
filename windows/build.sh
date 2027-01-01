#!/bin/bash
# Dịch bản Windows bằng mingw-w64 (Ubuntu: apt install g++-mingw-w64-x86-64-posix). Kết quả: dist/FigDrop.exe
set -e; [ -n "$REPO" ] && EXTRA="$EXTRA -DREPO=\"$REPO\""; cd "$(dirname "$0")"; mkdir -p ../dist /tmp/figdrop-win
P=x86_64-w64-mingw32-; $P"windres" app.rc -O coff -o /tmp/figdrop-win/app.o
${P}g++-posix -std=c++17 -O3 -ffast-math -msse4.1 -s -municode -mwindows -static -Wall -Wno-misleading-indentation -Wno-unknown-pragmas -Wno-parentheses $EXTRA main.cpp /tmp/figdrop-win/app.o -o "${OUT:-../dist/FigDrop.exe}" \
  -ldwmapi -lole32 -loleaut32 -luuid -lshell32 -lgdi32 -luser32 -ladvapi32 -lwinhttp -lbcrypt
