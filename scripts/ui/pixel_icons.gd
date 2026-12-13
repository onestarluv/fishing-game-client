extends RefCounted
## 16px HUD 도트. 공백은 투명, 같은 색은 모든 아이콘에서 공유한다.

const COLORS := {
	"#": Color("233343"), "w": Color("fff8dd"), "s": Color("cda773"),
	"y": Color("ffcc57"), "o": Color("d58439"), "r": Color("ed6551"),
	"b": Color("5094b0"), "t": Color("73d3bc"), "d": Color("306576"),
	"g": Color("e4ecf0"), "G": Color("8fa3ad"), "c": Color("e89c5c"), "C": Color("9a5530"),
	"k": Color("4fb36a"), "K": Color("2f7a48"),
}

const PATTERNS := {
	"reel_fish": [
		"      ####", "     #roo#", "   ########  ##", "  #wyyyyyyo##y#",
		" #wwyywoyyyooy#", "#wy#yyyyoyyoor#", "#yy#yyyooyyooy#", " #wwwwyyyo##ry#",
		"  #wwwwwo#  ###", "   ######", "      #r#", "       #",
	],
	"coin": [
		"   ######", "  #wwyyyo#", " #wwyyyyyo#", "#wwyyyyyyoo#",
		"#wyyy#oyyoo#", "#yyy#w#yyoo#", "#yyy#y#yyoo#", "#yyyyooyyoo#",
		"#oyyyyyyooo#", " #oyyyyooo#", "  #oooooo#", "   ######",
	],
	"bag": [
		"     ####", "    #yssy#", "   ########", "  #yywwyyyo#",
		" #oyyyyyyyyo#", " #oyyyyyyyyo#", "##o########o##", "#o#rrryyrrr#o#",
		"#o#rrr##rrr#o#", "#o#rrrrrrrr#o#", "###oooooooo###", "  ##########",
	],
	"book": [
		" ####    ####", "#wwww####wwww#", "#wssww##wwssw#", "#wwwww##wwwww#",
		"#wsssws#wsssw#", "#wwwwws#wwwww#", "#wsswws#wwssw#", "#wwwwws#wwwww#",
		"######s#######", "#bbbbb##bbrrb#", " ####bbbb#rr#", "     #### ##",
	],
	"map": [
		"    ##    ###", "  ##ww####ww#", "##ttww#ss#ww#", "#wtttw#sw#bw#",
		"#wwttw#ww#bw#", "#wwwww#wb#ww#", "#wrwrw#bb#wt#", "#wwrwb#bw#tt#",
		"#wrwrb#ww#ww#", "#wwbb#www#w##", "#wb## ### #", "###",
	],
	"gear": [
		"     ####", "  ## #ww# ##", " #ww##ww##ww#", " #swwwwwwwws#",
		"  #ww####ww#", "##ww#dddd#ww##", "#wws#dttd#sww#", "#ssw#dttd#wss#",
		"##ww#dddd#ww##", "  #ww####ww#", " #swwwwwwwws#", " #ss##ww##ss#",
		"  ## #ss# ##", "     ####",
	],
	"speaker": [
		"      #", "     #y#  #", "    #wy#   #", "####wyy# #  #",
		"#ww#yyy#  # #", "#bb#yyy#  # #", "#bb#yyo#  # #", "####yoo# #  #",
		"    #oo#   #", "     #o#  #", "      #",
	],
	"music": [
		"        ####", "    ####ttt#", "   #ttttttt#", "   #ttt###t#",
		"   #t##  #t#", "   #t#   #t#", "   #t#   #t#", "   #t# ###t#",
		" ###t##wttt#", "#wttt##tttd#", "#tttd# ####", " ####",
	],
	"bell": [
		"     ##", "    #yy#", "   ######", "  #wyyyyo#",
		" #wyyyyyyo#", " #wyyyyyyo#", " #yyyyyyyo#", " #yyyyyyoo#",
		"#wwyyyyyyoo#", "############", "    #oo#", "     ##",
	],
	"chart": [
		"          ###", "          #y#", "      ### #y#", "      #r# #y#",
		"  ### #r# #y#", "  #t# #r# #y#", "  #t# #r# #y#", "  #t# #r# #y#",
		"##############", "#wwwwwwwwwwww#", "##############",
	],
	"trophy": [
		"   #######", "###wyyyyyo###", "#y#wyyyyyo#y#", "#y#yyyyyyo#y#",
		" ##yyyyyyo##", "   #yyyyo#", "    #yyo#", "     #o#",
		"     #y#", "    #yyo#", "  #########", "  #sssssss#", "  #########",
	],
	"medal": [
		"  ##    ##", "  #r#  #b#", "   #r##b#", "    #rb#",
		"   ######", "  #wyyyyo#", " #wwyyyyyo#", " #wyyyyyyo#",
		" #yyyyyyoo#", " #yyyyyyoo#", " #oyyyyooo#", "  #ooooo#", "   ######",
	],
	"user": [
		"    ####", "   #wsss#", "   #ssss#", "   #ssso#",
		"    ####", "  ########", " #bbbbbbbb#", " #bttbbbbd#",
		" #bbbbbbdd#", " ##########",
	],
	"logout": [
		"#######", "#sssss#", "#s###s#    #", "#s# #s#    ##",
		"#s# #s######y#", "#s#y#s#yyyyyyy#", "#s# #s######y#", "#s# #s#    ##",
		"#s###s#    #", "#sssss#", "#######",
	],
	"close": [
		"##    ##", "#w#  #w#", " #w##w#", "  #ww#",
		"  #ww#", " #w##w#", "#w#  #w#", "##    ##",
	],
	"fullscreen": [
		"####  ####", "#ww#  #ww#", "#w#    #w#", "##      ##",
		"", "", "##      ##", "#w#    #w#", "#ww#  #ww#", "####  ####",
	],
	"mail": [
		"############", "##wwwwwwww##", "#w#wwwwww#w#", "#ww#wwww#ww#",
		"#www####www#", "#wwwwwwwwww#", "#ssssssssss#", "############",
	],
	"lock": [
		"   ####", "  #wsss#", "  #s##s#", "  #s##s#",
		" ########", " #yyyyyy#", " #yy##yo#", " #yy##oo#", " #yyyyoo#", " ########",
	],
	"left": [
		"    ##", "   #w#", "  #ww#", " #wwy#", "#wwyy#",
		" #wyy#", "  #wy#", "   #y#", "    ##",
	],
	"right": [
		"##", "#w#", "#ww#", "#wwy#", "#wwyy#",
		"#wwy#", "#wy#", "#y#", "##",
	],
	"star": [
		"     ##", "    #yy#", "    #yy#", "#####yy#####", "#wwyyyyyyoo#",
		" #wyyyyyyo#", "  #yyyyyo#", "  #yyoyyo#", " #yo# #yo#", " ##    ##",
	],
	"float": [
		"      ##", "      ##", "    ######", "   #wrrrrr#",
		"  #wwrrrrrr#", "  #wrrrrrrr#", "  #rrrrrrrr#", "  #wwwwwwww#",
		"  #wwwwwwws#", "   #wwwwss#", "    ######", "      ##",
		"      ##", "      ##",
	],
}

## 메달 색: 1위 금 · 2위 은 · 3위 동 (같은 그림의 색만 바꾼다)
const MEDAL_SWAP := [{}, {"y": "g", "o": "G", "w": "w"}, {"y": "c", "o": "C", "w": "s"}]

static var _cache := {}


static func medal(rank: int) -> Texture2D:
	return get_icon("medal", MEDAL_SWAP[clampi(rank - 1, 0, 2)], "medal%d" % rank)


static func get_icon(id: String, swap: Dictionary = {}, cache_key: String = "") -> Texture2D:
	var key := cache_key if cache_key != "" else id
	if not _cache.has(key):
		var pixels := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		var rows: Array = PATTERNS[id]
		var width := 0
		for row in rows:
			width = maxi(width, row.length())
		var origin := Vector2i(16 - width, 16 - rows.size()) / 2
		for y in rows.size():
			for x in rows[y].length():
				var color: String = rows[y][x]
				if color != " ":
					color = swap.get(color, color)
					pixels.set_pixel(origin.x + x, origin.y + y, COLORS[color])
		_cache[key] = ImageTexture.create_from_image(pixels)
	return _cache[key]
