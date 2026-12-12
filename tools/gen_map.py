"""항구 마을 맵(data/maps/harbor.json)을 만든다.

    py tools/gen_map.py

손으로 100x64 글자 지도를 고치기는 어려워서, 해안선·길·건물 위치를 여기서 정하고 JSON 으로 뽑는다.
게임은 JSON 만 읽는다. 바닥 글자 뜻은 data/world.json 의 "ground" 참고.
  ,  풀       :  흙길       .  모래       ~  바다
선착장은 바닥 위에 덮는 판자 층이라 "piers"(사각형 목록)에 따로 둔다.
좌표는 전부 16px 타일 단위 [열, 줄].
"""
import json
import math
import os

W, H = 100, 64
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "data", "maps", "harbor.json")

grid = [[","] * W for _ in range(H)]


def south_coast(x: int) -> int:      # 이 줄부터 바다
    return 47 + round(1.2 * math.sin(x * 0.13))


def east_coast(y: int) -> int:       # 이 열부터 바다
    return 85 + round(1.2 * math.sin(y * 0.21))


def sand_top(x: int) -> int:
    return south_coast(x) - 9 + round(math.sin(x * 0.3 + 1.0))


def sand_left(y: int) -> int:
    return east_coast(y) - 7 + round(math.sin(y * 0.35))


def cape(x: int, y: int) -> bool:    # 등대 언덕 (북동쪽으로 튀어나온 모래톱)
    if 78 <= x <= 90 and 8 <= y <= 23:   # 해안과 이어지는 부분
        return True
    return ((x - 90) / 8.0) ** 2 + ((y - 15) / 7.5) ** 2 <= 1.0


for y in range(H):
    for x in range(W):
        if cape(x, y):
            grid[y][x] = "."
        elif y >= south_coast(x) or x >= east_coast(y):
            grid[y][x] = "~"
        elif y >= sand_top(x) or x >= sand_left(y):
            grid[y][x] = "."


def land(c: str) -> str:
    return "g" if c in ",:" else c


def cleanup() -> None:
    """자동 타일이 그릴 수 없는 1칸짜리 띠·대각선 체스판 모양을 없앤다."""
    changed = True
    while changed:
        changed = False
        for y in range(H):
            for x in range(W):
                c = grid[y][x]
                for (ax, ay), (bx, by) in (((-1, 0), (1, 0)), ((0, -1), (0, 1))):
                    x1, y1, x2, y2 = x + ax, y + ay, x + bx, y + by
                    if not (0 <= x1 < W and 0 <= y1 < H and 0 <= x2 < W and 0 <= y2 < H):
                        continue
                    n1, n2 = grid[y1][x1], grid[y2][x2]
                    if land(n1) == land(n2) and land(n1) != land(c):
                        grid[y][x] = "," if land(n1) == "g" else n1
                        changed = True
                        break
        for y in range(H - 1):
            for x in range(W - 1):
                a, b, c, d = grid[y][x], grid[y][x + 1], grid[y + 1][x], grid[y + 1][x + 1]
                if land(a) == land(d) and land(b) == land(c) and land(a) != land(b):
                    # 대각선으로만 닿는 두 덩어리 → 모래로 메운다
                    for xx, yy in ((x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1)):
                        grid[yy][xx] = "."
                    changed = True


cleanup()


def fill(ch: str, x0: int, y0: int, x1: int, y1: int) -> None:
    """[x0, x1] x [y0, y1] (끝 포함)"""
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            if 0 <= x < W and 0 <= y < H and grid[y][x] == ",":
                grid[y][x] = ch


# 큰길 · 광장 · 해변으로 가는 길 (흙길은 2칸 이상 폭)
fill(":", 3, 20, 77, 22)
fill(":", 26, 23, 48, 27)
fill(":", 36, 28, 39, 40)
# 길이 모래에 바로 닿으면 경계가 두 겹으로 그려지므로 모래 바로 앞 한 줄은 풀로 둔다
for y in range(28, 41):
    for x in range(36, 40):
        if grid[y][x] == ":" and y + 1 < H and grid[y + 1][x] == ".":
            grid[y][x] = ","
cleanup()

piers = []
pier_a_top = min(south_coast(x) for x in range(38, 41)) - 1
piers.append([38, pier_a_top, 3, 58 - pier_a_top + 1])   # 큰 선착장 (세로)
piers.append([32, 57, 15, 3])                            # 끝의 T자 부분
pier_b_top = min(south_coast(x) for x in range(60, 62)) - 1
piers.append([60, pier_b_top, 2, 55 - pier_b_top + 1])   # 작은 선착장
piers.append([58, 53, 6, 3])

props = []


def prop(preset: str, x: int, y: int) -> None:
    props.append({"preset": preset, "at": [x, y]})


# 마을 건물
prop("dex_hall", 5, 2)
prop("market", 28, 7)
prop("rod_shop", 40, 9)
prop("house_a", 50, 3)
prop("house_b", 63, 2)
# 등대
prop("lighthouse", 87, 3)
# 나무 (가장자리 + 사이사이)
for i, x in enumerate(range(0, 48, 5)):
    if x < 4 or x > 24:
        prop("tree_a" if i % 2 else "tree_b", x, -1)
for y in (4, 9, 14, 24, 29):
    prop("tree_b" if y % 2 else "tree_a", -1, y)
for x, y in [(8, 26), (15, 29), (21, 24), (52, 25), (58, 30), (66, 25), (72, 29), (45, 1), (76, 6), (77, 13)]:
    prop("tree_a" if (x + y) % 2 else "tree_b", x, y)
# 광장 소품
prop("bench_table", 27, 24)
prop("bench_table", 45, 24)
prop("fish_crate", 35, 18)
prop("crates", 27, 18)
prop("barrel", 46, 18)
# 해변
for x, y in [(8, 36), (22, 37), (49, 36), (70, 37), (79, 30)]:
    prop("palm", x, y)
for x, y in [(15, 40), (28, 41), (54, 40), (74, 41)]:
    prop("umbrella", x, y)
prop("fish_crate", 35, 41)
prop("barrel", 40, 50)
prop("crates", 38, 54)
prop("barrel", 61, 50)
# 바다
prop("boat_small", 43, 50)
prop("boat_motor", 64, 57)
prop("sea_rock_big", 94, 25)
prop("sea_rock_big", 80, 53)
prop("sea_rock_small", 96, 6)
prop("sea_rock_small", 25, 55)
prop("sea_rock_small", 72, 60)

npcs = [
    {"id": "merchant", "role": "merchant", "name": "어시장 상인 해순", "sprite": "npc_merchant", "at": [31, 19], "dir": 3,
     "lines": ["싱싱한 거 들고 왔어? 오늘 시세 괜찮아!"]},
    {"id": "curator", "role": "curator", "name": "도감 관리인 윤 박사", "sprite": "npc_curator", "at": [14, 19], "dir": 3,
     "lines": ["어서 와요. 바다 도감관입니다.", "처음 잡은 물고기를 보여 주면 도감에 올려 줄게요."]},
    {"id": "rodshop", "role": "rodshop", "name": "낚시점 사장 덕배", "sprite": "npc_rodshop", "at": [42, 19], "dir": 3,
     "lines": ["낚싯대 손볼 때 됐지? 좋은 대는 손맛부터 달라."]},
    {"id": "keeper", "role": "keeper", "name": "등대지기 할아버지", "sprite": "npc_keeper", "at": [90, 20], "dir": 3,
     "lines": [
         "이 등대는 밤마다 바다를 비춰 왔지.",
         "입질이 오면 망설이지 말고 바로 채게. 늦으면 미끼만 털린다네.",
         "방향키 입질은 서두르지 말고 화살표를 하나씩 정확히 누르는 게 요령이야.",
         "릴을 감을 땐 초록 칸 안에 물고기를 붙잡아 두게. 낚싯대가 좋을수록 칸이 넓지.",
         "선착장 끝이나 이 언덕 끝에서 던지면 사람이 덜 붐벼서 좋다네.",
     ]},
]

zones = [
    {"name": "선착장", "rect": [30, 44, 36, 20]},
    {"name": "등대 언덕", "rect": [80, 0, 20, 27]},
    {"name": "모래 해변", "rect": [0, 33, 100, 31]},
    {"name": "항구 마을", "rect": [0, 0, 100, 64]},
]

data = {
    "_설명": "tools/gen_map.py 로 만든 파일. 직접 고치지 말고 스크립트를 고친 뒤 다시 실행한다.",
    "id": "harbor",
    "name": "물빛 항구",
    "width": W,
    "height": H,
    "spawn": [37, 25],
    "tiles": ["".join(r) for r in grid],
    "piers": piers,
    "props": props,
    "npcs": npcs,
    "zones": zones,
}
os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w", encoding="utf-8", newline="\n") as f:
    json.dump(data, f, ensure_ascii=False, indent="\t")
    f.write("\n")
print("wrote", OUT)
