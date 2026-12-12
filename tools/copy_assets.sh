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
mkdir -p "$TP/limezu/fishing" "$TP/limezu/world" "$TP/limezu/characters" "$ROOT/assets/audio/sfx" "$ROOT/assets/audio/bgm" "$ROOT/font"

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
		"16x16/Characters_16x16/Farmer_1_16x16.png" \
		"16x16/Characters_16x16/Farmer_2_16x16.png" \
		"16x16/Single_Files_16x16/Pickup_Items_16x16/Pickup_Fishing_*" \
		"Icons/Icons_16x16/Icons_16x16_Singles/Icons_16x16_Tools_Fishing_Rod.png" \
		"LICENSE.txt" -d "$TMP/farm"
	copy "$TMP/farm/Farmer_1_Fishing_128_frames_16x16.png" "$TP/limezu/fishing/farmer_1_fishing.png"
	copy "$TMP/farm/Farmer_2_Fishing_128_frames_16x16.png" "$TP/limezu/fishing/farmer_2_fishing.png"
	copy "$TMP/farm/Farmer_1_16x16.png"                   "$TP/limezu/characters/farmer_1_walk.png"
	copy "$TMP/farm/Farmer_2_16x16.png"                   "$TP/limezu/characters/farmer_2_walk.png"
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
	PREMADE="2_Characters/Character_Generator/0_Premade_Characters/16x16"
	unzip -o -j -q "$INT_ZIP" "1_Interiors/16x16/Theme_Sorter/9_Fishing_16x16.png" \
		"$PREMADE/Premade_Character_03.png" "$PREMADE/Premade_Character_08.png" \
		"$PREMADE/Premade_Character_12.png" "$PREMADE/Premade_Character_14.png" -d "$TMP/int"
	copy "$TMP/int/9_Fishing_16x16.png" "$TP/limezu/fishing/fishing_theme.png"
	# 마을 NPC: LimeZu 기본 제공 캐릭터 (이전 팬게임 캐릭터와 무관)
	copy "$TMP/int/Premade_Character_03.png" "$TP/limezu/characters/npc_merchant.png"
	copy "$TMP/int/Premade_Character_08.png" "$TP/limezu/characters/npc_curator.png"
	copy "$TMP/int/Premade_Character_12.png" "$TP/limezu/characters/npc_rodshop.png"
	copy "$TMP/int/Premade_Character_14.png" "$TP/limezu/characters/npc_keeper.png"
	copy "$HANSEUL_DIR/assets/thirdparty/limezu/LICENSE_modern_interiors.txt" "$TP/limezu/LICENSE_modern_interiors.txt"
else
	echo "  [없음] $INT_ZIP" >&2
fi

echo "== LimeZu 맵 타일·건물 ($LIMEZU_DIR)"
EXT_ZIP="$LIMEZU_DIR/modernexteriors-win.zip"
if [ -f "$EXT_ZIP" ]; then
	ME="Modern_Exteriors_16x16/ME_Theme_Sorter_16x16"
	unzip -o -j -q "$EXT_ZIP" \
		"$ME/1_Terrains_and_Fences_16x16.png" "$ME/21_Beach_16x16.png" "$ME/11_Camping_16x16.png" \
		"$ME/9_Shopping_Center_and_Markets_16x16.png" \
		"$ME/24_Additional_Houses_Singles_16x16/24_Additional_Houses_Country_House_16x16.png" \
		"$ME/24_Additional_Houses_Singles_16x16/24_Additional_Houses_Terraced_House_1_16x16.png" \
		"$ME/24_Additional_Houses_Singles_16x16/24_Additional_Houses_Terraced_House_3_16x16.png" \
		"$ME/21_Beach_Singles_16x16/21_Beach_16x16_Example_Lighthouse.png" \
		"$ME/21_Beach_Singles_16x16/21_Beach_16x16_Palm_Tree.png" \
		"$ME/21_Beach_Singles_16x16/21_Beach_16x16_Blue_Beach_Umbrella_Opened.png" \
		"$ME/11_Camping_Singles_16x16/ME_Singles_Camping_16x16_Tree_1.png" \
		"$ME/11_Camping_Singles_16x16/ME_Singles_Camping_16x16_Tree_2.png" \
		"$ME/11_Camping_Singles_16x16/ME_Singles_Camping_16x16_Fish_Crate_1.png" \
		"$ME/11_Camping_Singles_16x16/ME_Singles_Camping_16x16_Pier_Barrel_1.png" \
		"$ME/11_Camping_Singles_16x16/ME_Singles_Camping_16x16_Pier_Crates_1.png" \
		"$ME/11_Camping_Singles_16x16/ME_Singles_Camping_16x16_Benched_Table_1.png" \
		"$ME/10_Vehicles_Singles_16x16/ME_Singles_Vehicles_16x16_Boat_1_Down_1.png" \
		"$ME/10_Vehicles_Singles_16x16/ME_Singles_Vehicles_16x16_Boat_2_Left_1.png" \
		-d "$TMP/ext"
	W="$TP/limezu/world"
	copy "$TMP/ext/1_Terrains_and_Fences_16x16.png" "$W/terrain.png"
	copy "$TMP/ext/21_Beach_16x16.png"              "$W/beach.png"
	copy "$TMP/ext/11_Camping_16x16.png"            "$W/camping.png"
	copy "$TMP/ext/9_Shopping_Center_and_Markets_16x16.png" "$W/shops.png"
	copy "$TMP/ext/24_Additional_Houses_Country_House_16x16.png"   "$W/country_house.png"
	copy "$TMP/ext/24_Additional_Houses_Terraced_House_1_16x16.png" "$W/terraced_house_1.png"
	copy "$TMP/ext/24_Additional_Houses_Terraced_House_3_16x16.png" "$W/terraced_house_3.png"
	copy "$TMP/ext/21_Beach_16x16_Example_Lighthouse.png"          "$W/lighthouse.png"
	copy "$TMP/ext/21_Beach_16x16_Palm_Tree.png"                    "$W/palm_tree.png"
	copy "$TMP/ext/21_Beach_16x16_Blue_Beach_Umbrella_Opened.png"   "$W/umbrella.png"
	copy "$TMP/ext/ME_Singles_Camping_16x16_Tree_1.png"             "$W/tree_1.png"
	copy "$TMP/ext/ME_Singles_Camping_16x16_Tree_2.png"             "$W/tree_2.png"
	copy "$TMP/ext/ME_Singles_Camping_16x16_Fish_Crate_1.png"       "$W/fish_crate.png"
	copy "$TMP/ext/ME_Singles_Camping_16x16_Pier_Barrel_1.png"      "$W/barrel.png"
	copy "$TMP/ext/ME_Singles_Camping_16x16_Pier_Crates_1.png"      "$W/crates.png"
	copy "$TMP/ext/ME_Singles_Camping_16x16_Benched_Table_1.png"    "$W/bench_table.png"
	copy "$TMP/ext/ME_Singles_Vehicles_16x16_Boat_1_Down_1.png"     "$W/boat_small.png"
	copy "$TMP/ext/ME_Singles_Vehicles_16x16_Boat_2_Left_1.png"     "$W/boat_motor.png"
else
	echo "  [없음] $EXT_ZIP" >&2
fi

echo "완료. Godot 에디터를 한 번 열거나 --import 로 임포트하면 적용된다."
