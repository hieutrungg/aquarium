extends Node2D
## Batched CPU drawing for static scenery and small animated effects.

const Textures := preload("res://scripts/tank/PropTextures.gd")

var role := ""
var water := Rect2()
## Whole container (glass box / jar / foam box); equals `water` except for paludariums.
var tank := Rect2()
var shape := "rect"
var outdoor := false
var weather := ""
## x of the waterfall groove and the y where the fall starts (paludarium only).
var waterfall := Vector2(-1, -1)
var style: Dictionary = {}
var ground := Callable()
var aerated := false
## Living-tank levels 0..1 from TankHealth: murk adds suspended particles, algae films the glass.
var murk := 0.0
var algae := 0.0
var _algae_tex: Texture2D
var _time := 0.0
var _dust: Array[Vector3] = []
var _bubbles: Array[Vector3] = []
var _rain: Array[Vector3] = []
var _tile: Texture2D
var _shell: Texture2D


func configure(layer_role: String, rect: Rect2, data: Dictionary, substrate: Callable, equipment: Array, seed_value: int, extra: Dictionary = {}) -> void:
	role = layer_role
	water = rect
	style = data
	ground = substrate
	tank = extra.get("tank", rect)
	shape = str(extra.get("shape", "rect"))
	outdoor = bool(extra.get("outdoor", false))
	weather = str(extra.get("weather", ""))
	waterfall = extra.get("waterfall", Vector2(-1, -1))
	murk = clampf(float(extra.get("murk", 0.0)), 0, 1)
	algae = clampf(float(extra.get("algae", 0.0)), 0, 1)
	aerated = "filter" in equipment or "co2" in equipment or float(style.current) > 0
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	if role == "Particles":
		if style.effects.get("particles", true):
			for index in range(40 + int(murk * 90)):
				_dust.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.3, 1)))
		if aerated and style.effects.get("bubbles", true):
			for index in range(18):
				_bubbles.append(Vector3(rng.randf(), rng.randf_range(0, TAU), rng.randi_range(1, 3)))
		if weather == "rain":
			for index in range(70):
				_rain.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.7, 1.3)))
	_substrate_tex = null
	_algae_tex = _bake_algae(seed_value) if role == "Glass" and algae > 0.01 else null
	if role == "Substrate":
		_tile = Textures.tile(str(style.substrate.tile), Color(style.substrate.fill), Color(style.substrate.grain))
	if shape in ["jar", "box"]:
		_shell = Textures.tile("ceramic_glaze" if shape == "jar" else "styrofoam", Color("8B6B4E") if shape == "jar" else Color("FFFFFF"), Color("6B5241") if shape == "jar" else Color("C3CBC1"))
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	set_process(role in ["Particles", "Surface", "Land"])
	queue_redraw()


func _process(delta: float) -> void:
	# Looked up by path: tests preload this script before autoloads are registered.
	var prefs := get_node_or_null("/root/Prefs")
	_time += delta * (prefs.motion_scale() if prefs != null else 1.0)
	queue_redraw()


func _draw() -> void:
	if style.is_empty():
		return
	match role:
		"Wall": _outdoor() if outdoor else _wall()
		"WaterBack": draw_rect(water, Color(style.colors.water))
		"Distant": _distant()
		"Substrate": _substrate()
		"Particles": _particles()
		"Surface": _surface()
		"Land": _land()
		"Glass": _glass()


func _wall() -> void:
	draw_rect(Rect2(-1200, 0, 3040, 360), Color(style.colors.wall))
	if shape == "paludarium":
		# Air above the shallow water, inside the glass.
		draw_rect(Rect2(tank.position, Vector2(tank.size.x, water.position.y - tank.position.y)), Color("D6F0E8"))
	var shelf := Rect2(tank.position.x - 12, tank.end.y + 2, tank.size.x + 24, 7)
	draw_rect(shelf, Color(style.colors.wood))
	draw_rect(Rect2(shelf.position + Vector2(0, 6), Vector2(shelf.size.x, 3)), Color(style.colors.wood_shadow))
	draw_line(shelf.position + Vector2(1, 1), Vector2(shelf.end.x - 1, shelf.position.y + 1), Color("B08E6E"))
	for x in [tank.position.x + 28, tank.end.x - 34]:
		draw_rect(Rect2(x, shelf.end.y, 6, 12), Color("6B5241"))
	var lamp_width := minf(210, tank.size.x * 0.45)
	var lamp_x := roundf(tank.get_center().x - lamp_width / 2)
	for x in [lamp_x + 12, lamp_x + lamp_width - 12]:
		draw_rect(Rect2(x, 0, 1, 37), Color("4F5B55"))
	draw_rect(Rect2(lamp_x, 36, lamp_width, 5), Color("6B5241"))
	draw_rect(Rect2(lamp_x + 2, 36, lamp_width - 4, 1), Color("B08E6E"))
	draw_rect(Rect2(lamp_x + 4, 41, lamp_width - 8, 2), Color("F4ECD6"))


## Balcony: sky by local hour (TankHealth.hour_now, so --hour / ?hour apply) (3 posterized bands), sun or moon, railing, tiled floor, then the container shell.
func _outdoor() -> void:
	var hour := int(preload("res://scripts/tank/TankHealth.gd").hour_now())
	var bands: Array = ["B8E1D5", "D6F0E8", "F9F5E9"]
	if hour < 5 or hour >= 19:
		bands = ["35574F", "5E9E8E", "76B5A5"]
	elif hour < 7 or hour >= 17:
		bands = ["F2B77E", "F9F5E9", "F4ECD6"]
	var floor_y := tank.end.y + 10
	for i in range(3):
		var c := Color(bands[i])
		if weather == "rain":
			c = c.lerp(Color("9AA59B"), 0.45)
		draw_rect(Rect2(-1200, floor_y * i / 3.0, 3040, floor_y / 3.0 + 1), c)
	if weather != "rain":
		if bands[0] == "35574F":
			draw_circle(Vector2(600, 72), 10, Color("F4ECD6"))
			draw_circle(Vector2(605, 68), 8, Color(bands[0]))
			for star in [Vector2(80, 30), Vector2(170, 64), Vector2(300, 24), Vector2(430, 70), Vector2(600, 90)]:
				draw_rect(Rect2(star, Vector2.ONE), Color("F4ECD6"))
		else:
			draw_circle(Vector2(600, 72), 12, Color("F5D06B"))
	var rail: Texture2D = Textures.asset("scenery", "balcony_rail").texture
	var rail_y: float = floor_y - rail.get_height() + 2
	var x := -1200.0
	while x < 1840:
		draw_texture(rail, Vector2(x, rail_y))
		x += rail.get_width() - 4
	draw_rect(Rect2(-1200, floor_y, 3040, 360 - floor_y + 40), Color("CDB98F"))
	for i in range(-80, 120):
		draw_line(Vector2(i * 24, floor_y), Vector2(i * 24 - 30, 400), Color("B08E6E"))
	draw_line(Vector2(-1200, floor_y), Vector2(1840, floor_y), Color("9C8463"))
	_shell_back()


## Container body behind the water: a bulging glazed jar or a thick foam box.
func _shell_back() -> void:
	var w := water
	var points: PackedVector2Array
	if shape == "jar":
		points = PackedVector2Array([
			Vector2(w.position.x - 8, w.position.y - 8), Vector2(w.end.x + 8, w.position.y - 8),
			Vector2(w.end.x + 6, w.position.y - 2), Vector2(w.end.x + 22, w.position.y + w.size.y * 0.3),
			Vector2(w.end.x + 24, w.position.y + w.size.y * 0.55), Vector2(w.end.x + 14, w.end.y + 6),
			Vector2(w.end.x - 30, w.end.y + 14), Vector2(w.position.x + 30, w.end.y + 14),
			Vector2(w.position.x - 14, w.end.y + 6), Vector2(w.position.x - 24, w.position.y + w.size.y * 0.55),
			Vector2(w.position.x - 22, w.position.y + w.size.y * 0.3), Vector2(w.position.x - 6, w.position.y - 2)])
	else:
		var r := w.grow_individual(12, 8, 12, 12)
		points = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var uv := PackedVector2Array()
	for p in points:
		uv.append(p / 16.0)
	draw_colored_polygon(points, Color.WHITE, uv, _shell)
	draw_polyline(points + PackedVector2Array([points[0]]), Color("4A3A2E") if shape == "jar" else Color("C3CBC1"), 1)
	if shape == "jar":
		# Glaze highlight streak on the left shoulder.
		draw_line(Vector2(w.position.x - 16, w.position.y + w.size.y * 0.25), Vector2(w.position.x - 18, w.position.y + w.size.y * 0.6), Color("C9A46A"), 2)


var _substrate_tex: Texture2D
var _substrate_top := 0


func _substrate() -> void:
	# Bake once: the curve-clipped tile fill becomes one texture (one draw call instead of ~1000).
	if _substrate_tex == null:
		_substrate_tex = _bake_substrate()
	if _substrate_tex != null:
		draw_texture(_substrate_tex, Vector2(water.position.x, _substrate_top))
	if style.get("leaf_litter", false):
		var leaf: Texture2D = Textures.asset("hardscape", "catappa_leaf").texture
		for i in range(14):
			var x := water.position.x + 14 + fposmod(i * 47.0, water.size.x - 40)
			var y: float = float(ground.call(x)) - leaf.get_height() + 4 + i % 4
			draw_texture(leaf, Vector2(x, y).round(), Color.WHITE.lerp(Color("C9A46A"), 0.25 * (i % 3)))


func _bake_substrate() -> Texture2D:
	var width := int(water.size.x)
	var bottom := int(water.end.y)
	var tops := PackedInt32Array()
	tops.resize(width)
	_substrate_top = bottom
	for column in range(width):
		tops[column] = int(ground.call(water.position.x + column))
		_substrate_top = mini(_substrate_top, tops[column])
	var height := bottom - _substrate_top
	if width <= 0 or height <= 0:
		return null
	var tile := _tile.get_image()
	tile.decompress()
	var tw := tile.get_width()
	var th := tile.get_height()
	var rim := Color(style.substrate.rim)
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	for column in range(width):
		for y in range(tops[column], bottom):
			var color := rim if y == tops[column] else tile.get_pixel(posmod(column, tw), posmod(y, th))
			image.set_pixel(column, y - _substrate_top, color)
	return ImageTexture.create_from_image(image)


func _particles() -> void:
	var light := Color(style.colors.light)
	var mote_color := light.lerp(Color("A8C686"), murk * 0.8)
	for mote in _dust:
		var x := water.position.x + fposmod(mote.x * water.size.x + _time * (1.5 + float(style.current) * 5), water.size.x - 2) + 1
		var top := water.position.y + 6
		var bottom := float(ground.call(x)) - 3
		var y := top + fposmod(mote.y * (bottom - top) - _time * mote.z * 1.2, bottom - top)
		draw_rect(Rect2(Vector2(x, y).floor(), Vector2.ONE), mote_color)
	if not _bubbles.is_empty():
		var emitter_x := water.position.x + 18
		var bottom := float(ground.call(emitter_x)) - 2
		var rise := bottom - water.position.y - 5
		draw_rect(Rect2(emitter_x - 3, bottom, 8, 3), Color("6E7D74"))
		draw_line(Vector2(emitter_x, bottom), Vector2(emitter_x, water.position.y + 2), Color("8FC9BA"))
		for bubble in _bubbles:
			var age := fposmod(bubble.x * rise + _time * (12 + bubble.z * 3), rise)
			var x := roundf(water.position.x + fposmod(emitter_x - water.position.x + sin(age * 0.13 + bubble.y) * 3 + age * float(style.current) * 1.7, water.size.x))
			var y := roundf(bottom - age)
			if bubble.z <= 1:
				draw_rect(Rect2(x, y, 1, 1), light)
			else:
				draw_rect(Rect2(x, y, bubble.z, bubble.z), light, false, 1)
	# Rain: slanted streaks above the surface, expanding rings where drops land.
	for drop in _rain:
		var fall := water.position.y + 2
		var x := -40.0 + fposmod(drop.x * 720 + _time * 30, 720)
		var y := fposmod(drop.y * fall + _time * 220 * drop.z, fall)
		draw_line(Vector2(x, y).round(), Vector2(x - 2, y + 5).round(), Color("D6F0E8"), 1)
		var landed := fposmod(drop.y * 7.3 + _time * 1.6 * drop.z, 1.0)
		var rx := water.position.x + fposmod(drop.x * 977.0, water.size.x)
		if landed < 0.35:
			var r := 1.0 + landed * 10
			draw_line(Vector2(rx - r, water.position.y + 1), Vector2(rx + r, water.position.y + 1), Color("F9F5E9"), 1)


func _surface() -> void:
	var light := Color(style.colors.light)
	draw_rect(Rect2(water.position, Vector2(water.size.x, 1)), Color("8FC9BA"))
	for index in range(0, int(water.size.x) - 2, 3):
		var y := water.position.y + 1 + roundf(sin(index * 0.065 + _time * 1.4))
		draw_rect(Rect2(water.position.x + index, y, mini(3, int(water.size.x) - index), 1), light)


## Paludarium: mossy land ledge on the left half above the water line and the animated waterfall.
func _land() -> void:
	var ledge_end := tank.position.x + tank.size.x * 0.42
	var ledge_top := water.position.y - 18
	var bank := PackedVector2Array([Vector2(tank.position.x, ledge_top), Vector2(ledge_end - 18, ledge_top),
		Vector2(ledge_end, ledge_top + 10), Vector2(ledge_end - 6, water.position.y + 16),
		Vector2(tank.position.x, water.position.y + 22)])
	draw_colored_polygon(bank, Color("6E7D74"))
	draw_polyline(bank, Color("4F5B55"), 1)
	var moss := Textures.tile("moss_ground", Color("7FA86A"), Color("5E8C61"))
	draw_texture_rect(moss, Rect2(tank.position.x, ledge_top - 4, ledge_end - 18 - tank.position.x, 6), true)
	draw_line(Vector2(tank.position.x, ledge_top + 2), Vector2(ledge_end - 18, ledge_top + 2), Color("3F6B4A"))
	if waterfall.x < 0:
		return
	# Falling streaks drift down the groove; a splash band and mist sit at the surface.
	var top := waterfall.y
	var length := water.position.y - top
	for lane in range(5):
		var x := waterfall.x - 2 + lane
		draw_line(Vector2(x, top), Vector2(x, water.position.y), Color("B8E1D5"), 1)
		for k in range(4):
			var y := top + fposmod(_time * 70 + lane * 13 + k * length / 4.0, length)
			draw_line(Vector2(x, y), Vector2(x, minf(y + 6, water.position.y)), Color("FFFDF6"), 1)
	for i in range(7):
		var sx := waterfall.x + sin(_time * 5 + i * 1.7) * (3 + i)
		draw_rect(Rect2(Vector2(sx, water.position.y - 1 - (i % 3)).round(), Vector2.ONE), Color("FFFDF6"))
	draw_circle(Vector2(waterfall.x, water.position.y - 2), 6 + sin(_time * 2) * 1.5, Color(1, 1, 1, 0.12))


func _distant() -> void:
	var depth := int(get_meta("depth", 0))
	var color := Color(style.colors.wall).lerp(Color(style.colors.water), 0.65)
	color.a = 0.12 + depth * 0.03
	# Muted broad silhouettes suggest distant foliage without adding sharp detail.
	for i in range(16):
		var x := water.position.x + i * water.size.x / 15.0
		var bottom := water.end.y - 28
		var h := 55.0 + fposmod(i * 31.0 + depth * 23, 110)
		draw_colored_polygon(PackedVector2Array([Vector2(x - 14, bottom), Vector2(x - 9, bottom - h * 0.7), Vector2(x + depth * 5, bottom - h), Vector2(x + 13, bottom - h * 0.5), Vector2(x + 17, bottom)]), color)


func _glass() -> void:
	if _algae_tex != null:
		draw_texture_rect(_algae_tex, water, false)
	if shape == "jar":
		_jar_corners()
		return
	if shape == "box":
		# Foam rim lip over the water line.
		draw_rect(Rect2(water.position.x - 12, water.position.y - 8, water.size.x + 24, 4), Color("FFFFFF"))
		draw_line(Vector2(water.position.x - 12, water.position.y - 4), Vector2(water.end.x + 12, water.position.y - 4), Color("C3CBC1"))
		return
	draw_rect(tank.grow(1), Color(style.colors.ink), false, 1)
	draw_line(Vector2(tank.position.x - 1, tank.end.y + 1), tank.end + Vector2(1, 1), Color("5E9E8E"), 2)
	for offset in [30, 46]:
		var a := tank.position + Vector2(offset, 15)
		var b := a + Vector2(25, 88)
		draw_line(a, b, Color(0.839216, 0.941176, 0.909804, 0.18), 2)


## Green film in 2x2 blocks: thickest along the side panes, the substrate line and the waterline.
func _bake_algae(seed_value: int) -> Texture2D:
	var w := maxi(1, int(water.size.x / 2))
	var h := maxi(1, int(water.size.y / 2))
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.09
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var threshold := 1.2 - algae * 0.85
	var light := Color("7FA86A", 0.42)
	var dark := Color("5E8C61", 0.55)
	for y in range(h):
		for x in range(w):
			var edge := maxf(1.0 - minf(x, w - 1 - x) / 45.0, maxf(1.0 - (h - 1 - y) / 30.0, (1.0 - y / 10.0) * 0.6))
			var value := (noise.get_noise_2d(x, y) * 0.5 + 0.5) * 0.65 + clampf(edge, 0, 1) * 0.7
			if value > threshold + 0.18:
				image.set_pixel(x, y, dark)
			elif value > threshold:
				image.set_pixel(x, y, light)
	return ImageTexture.create_from_image(image)


## The jar's inside is rounded: cover the water rectangle's corners with glaze so fish there are hidden.
func _jar_corners() -> void:
	var w := water
	for corner in [[Vector2(w.position.x, w.end.y), Vector2(1, -1), 46.0], [Vector2(w.end.x, w.end.y), Vector2(-1, -1), 46.0],
			[w.position, Vector2(1, 1), 14.0], [Vector2(w.end.x, w.position.y), Vector2(-1, 1), 14.0]]:
		var origin: Vector2 = corner[0]
		var dir: Vector2 = corner[1]
		var r: float = corner[2]
		var center := origin + dir * r
		var points := PackedVector2Array([origin])
		for i in range(9):
			var a := i / 8.0 * PI / 2
			points.append(center - Vector2(dir.x * cos(a), dir.y * sin(a)) * r)
		points.append(origin + Vector2(dir.x * r, 0))
		var uv := PackedVector2Array()
		for p in points:
			uv.append(p / 16.0)
		draw_colored_polygon(points, Color.WHITE, uv, _shell)
	draw_rect(Rect2(w.position.x - 10, w.position.y - 10, w.size.x + 20, 4), Color("6B5241"))
	draw_line(Vector2(w.position.x - 10, w.position.y - 10), Vector2(w.end.x + 10, w.position.y - 10), Color("C9A46A"))
