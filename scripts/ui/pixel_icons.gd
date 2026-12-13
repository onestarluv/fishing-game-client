extends RefCounted
## 16px HUD 도트. 공백은 투명, 같은 색은 모든 아이콘에서 공유한다.

const COLORS := {
	"#": Color("233343"), "w": Color("fff8dd"), "s": Color("cda773"),
	"y": Color("ffcc57"), "o": Color("d58439"), "r": Color("ed6551"),
	"b": Color("5094b0"), "t": Color("73d3bc"), "d": Color("306576"),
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
	"float": [
		"      ##", "      ##", "    ######", "   #wrrrrr#",
		"  #wwrrrrrr#", "  #wrrrrrrr#", "  #rrrrrrrr#", "  #wwwwwwww#",
		"  #wwwwwwws#", "   #wwwwss#", "    ######", "      ##",
		"      ##", "      ##",
	],
}

static var _cache := {}


static func get_icon(id: String) -> Texture2D:
	if not _cache.has(id):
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
					pixels.set_pixel(origin.x + x, origin.y + y, COLORS[color])
		_cache[id] = ImageTexture.create_from_image(pixels)
	return _cache[id]
