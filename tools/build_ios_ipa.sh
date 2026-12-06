#!/usr/bin/env bash
# Build PokeBrawl cho iPhone trên máy Mac.
#
# Mặc định: tạo PokeBrawl-unsigned.ipa (chưa ký) — ký bằng SideLoadly/AltStore
# trên Windows hoặc Mac, hoặc mở bằng Xcode để ký.
#
# Ký luôn bằng Apple ID của bạn (Xcode phải đã đăng nhập Apple ID trong
# Settings > Accounts):
#   TEAM_ID=ABCDE12XYZ ./tools/build_ios_ipa.sh
# -> tạo build/PokeBrawl-signed.ipa, upload được lên Loadly sau khi thêm UDID
#    iPhone vào provisioning, hoặc cài trực tiếp bằng Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-}"
if [ -z "$GODOT" ]; then
  GODOT="$(command -v godot || true)"
fi
if [ -z "$GODOT" ]; then
  echo "Không tìm thấy Godot 4.7.2. Cài từ https://godotengine.org/download hoặc đặt biến GODOT=/duong/dan/Godot"
  exit 1
fi

echo "==> Import + export Xcode project"
cd game
mkdir -p build/ios
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --export-release "iOS" "build/ios/PokeBrawl.ipa"
cd ..

echo "==> Build .app bằng Xcode (sdk iphoneos)"
if [ -n "${TEAM_ID:-}" ]; then
  xcodebuild -project game/build/ios/PokeBrawl.xcodeproj \
    -scheme PokeBrawl -configuration Release -sdk iphoneos \
    -derivedDataPath game/build/DerivedData \
    DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Automatic build
  OUT="../PokeBrawl-signed.ipa"
else
  xcodebuild -project game/build/ios/PokeBrawl.xcodeproj \
    -scheme PokeBrawl -configuration Release -sdk iphoneos \
    -derivedDataPath game/build/DerivedData \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
  OUT="../PokeBrawl-unsigned.ipa"
fi

APP="$(find game/build/DerivedData -name 'PokeBrawl.app' -type d | head -n 1)"
if [ -z "$APP" ]; then echo "Không tìm thấy PokeBrawl.app"; exit 1; fi

echo "==> Đóng gói $OUT"
rm -rf build/Payload
mkdir -p build/Payload
cp -R "$APP" build/Payload/
(cd build && zip -qry "$(basename "$OUT")" Payload)
echo "Xong: build/$(basename "$OUT")"
