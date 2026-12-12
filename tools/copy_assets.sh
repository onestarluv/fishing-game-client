#!/usr/bin/env bash
# 게임이 쓰는 에셋 사본을 만든다. 원본은 읽기만 하고 고치지 않는다.
#
#   bash tools/copy_assets.sh
#
# 원본 위치는 환경 변수로 바꿀 수 있다.
#   HANSEUL_DIR   이전 팬게임 프로젝트 — 효과음·BGM·폰트만 가져온다 (기본 D:/hanseul)
#   LIMEZU_DIR    LimeZu 구매 zip 이 있는 폴더 (기본 D:/2d assets)
#
# LimeZu 에셋은 재배포 금지라 assets/thirdparty/ 는 Git 에 올리지 않는다(.gitignore).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HANSEUL_DIR="${HANSEUL_DIR:-D:/hanseul}"
LIMEZU_DIR="${LIMEZU_DIR:-D:/2d assets}"

TP="$ROOT/assets/thirdparty"
mkdir -p "$TP/limezu/fishing" "$ROOT/assets/audio/sfx" "$ROOT/assets/audio/bgm" "$ROOT/font"

copy() { # copy <원본> <대상>
	if [ -f "$1" ]; then cp -f "$1" "$2"; echo "  복사: $2"; else echo "  [없음] $1" >&2; fi
}

echo "== 이전 팬게임 프로젝트의 소리·폰트 ($HANSEUL_DIR)"
# 낚시 BGM: Xion 「フィッシング・パラダイス」 (원본 파일명 market.mp3)
copy "$HANSEUL_DIR/assets/audio/bgm/market.mp3" "$ROOT/assets/audio/bgm/fishing_paradise.mp3"
# 효과음: 원본 프로젝트의 tools/generate_sfx.gd 로 합성한 자작 wav
for s in confirm cancel cursor open close mail_get quest; do
	copy "$HANSEUL_DIR/assets/audio/sfx/$s.wav" "$ROOT/assets/audio/sfx/$s.wav"
done
# 물마루 폰트 (SIL OFL 1.1)
copy "$HANSEUL_DIR/font/Mulmaru.ttf" "$ROOT/font/Mulmaru.ttf"

echo "== LimeZu 낚시 에셋 ($LIMEZU_DIR)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FARM_ZIP="$LIMEZU_DIR/Modern_Farm_v1.3.zip"
INT_ZIP="$LIMEZU_DIR/moderninteriors-win.zip"
if [ -f "$FARM_ZIP" ]; then
	unzip -o -j -q "$FARM_ZIP" \
		"16x16/Characters_16x16/Farmer_1_Fishing_128_frames_16x16.png" \
		"16x16/Characters_16x16/Farmer_2_Fishing_128_frames_16x16.png" \
		"16x16/Single_Files_16x16/Pickup_Items_16x16/Pickup_Fishing_*" \
		"Icons/Icons_16x16/Icons_16x16_Singles/Icons_16x16_Tools_Fishing_Rod.png" \
		"LICENSE.txt" -d "$TMP/farm"
	copy "$TMP/farm/Farmer_1_Fishing_128_frames_16x16.png" "$TP/limezu/fishing/farmer_1_fishing.png"
	copy "$TMP/farm/Farmer_2_Fishing_128_frames_16x16.png" "$TP/limezu/fishing/farmer_2_fishing.png"
	copy "$TMP/farm/Pickup_Fishing_Blue_Fish_16x16.png"   "$TP/limezu/fishing/fish_blue.png"
	copy "$TMP/farm/Pickup_Fishing_Green_Fish_16x16.png"  "$TP/limezu/fishing/fish_green.png"
	copy "$TMP/farm/Pickup_Fishing_Orange_Fish_16x16.png" "$TP/limezu/fishing/fish_orange.png"
	copy "$TMP/farm/Pickup_Fishing_Red_Fish_16x16.png"    "$TP/limezu/fishing/fish_red.png"
	copy "$TMP/farm/Pickup_Fishing_Boot_16x16.png"        "$TP/limezu/fishing/boot.png"
	copy "$TMP/farm/Pickup_Fishing_Branch_16x16.png"      "$TP/limezu/fishing/branch.png"
	copy "$TMP/farm/Icons_16x16_Tools_Fishing_Rod.png"    "$TP/limezu/fishing/rod_icon.png"
	copy "$TMP/farm/LICENSE.txt"                          "$TP/limezu/LICENSE_modern_farm.txt"
else
	echo "  [없음] $FARM_ZIP" >&2
fi
if [ -f "$INT_ZIP" ]; then
	unzip -o -j -q "$INT_ZIP" "1_Interiors/16x16/Theme_Sorter/9_Fishing_16x16.png" -d "$TMP/int"
	copy "$TMP/int/9_Fishing_16x16.png" "$TP/limezu/fishing/fishing_theme.png"
	copy "$HANSEUL_DIR/assets/thirdparty/limezu/LICENSE_modern_interiors.txt" "$TP/limezu/LICENSE_modern_interiors.txt"
else
	echo "  [없음] $INT_ZIP" >&2
fi

echo "완료. Godot 에디터를 한 번 열거나 --import 로 임포트하면 적용된다."
