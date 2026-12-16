extends Node2D

signal tank_built

const Fish := preload("res://scenes/fish/fish.tscn")
const Styles := preload("res://scripts/tank/StyleLibrary.gd")
const Solver := preload("res://scripts/tank/LayoutSolver.gd")
const Textures := preload("res://scripts/tank/PropTextures.gd")
const Scenery := preload("res://scripts/tank/EnvironmentLayer.gd")
const SWAY := preload("res://shaders/plant_sway.gdshader")
const CAUSTICS := preload("res://shaders/caustics.gdshader")
const RAYS := preload("res://shaders/god_rays.gdshader")
const TINT := preload("res://shaders/water_tint.gdshader")
const Plants := preload("res://scripts/tank/PlantLibrary.gd")
const Health := preload("res://scripts/tank/TankHealth.gd")
const NIGHT := Color("6878A8")
const MAX_FISH := 120
const LAYERS := ["Wall", "WaterBack", "HardscapeBack", "PlantsBack", "FishBack",
	"HardscapeMid", "PlantsMid", "FishFront", "Substrate", "PlantsFront", "Particles", "Surface", "Glass"]

var water_rect := Rect2(Vector2(20, 44), Vector2(600, 300))
## Whole container; differs from water_rect only when the water is shallow (paludarium).
var tank_rect := water_rect
var fish_count := 0
var style: Dictionary = {}
var layout: Array[Dictionary] = []
var _layers: Dictionary = {}
var prop_sprites: Array[Sprite2D] = []
var _float_time := 0.0
## Living-tank state, exposed for tests and the HUD.
var turbidity := 0.0
var algae := 0.0
var daylight := 1.0
var weather := ""
var _night: Polygon2D
var _rays: Polygon2D
var _light_timer := 0.0


func _process(delta: float) -> void:
	_float_time += delta * Prefs.motion_scale()
	_light_timer -= delta
	if _light_timer <= 0 and is_instance_valid(_night):
		_light_timer = 1.0
		apply_daylight(Health.daylight(light_schedule(), Health.hour_now()))
	for i in range(layout.size()):
		if layout[i].layer != "Surface":
			continue
		var prop := layout[i]
		prop_sprites[i].position.x = prop.position.x + sin(_float_time * 0.18 + prop.phase) * 12
		prop_sprites[i].rotation = sin(_float_time * 0.4 + prop.phase) * 0.025


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	Bridge.scene_loaded.connect(_on_scene_loaded)
	Prefs.changed.connect(apply_motion)


## Reduced motion: plants stand still and the moving caustic pattern is hidden.
func apply_motion() -> void:
	for i in range(mini(layout.size(), prop_sprites.size())):
		prop_sprites[i].material.set_shader_parameter("strength", _sway_strength(layout[i]))
	for path in ["WaterBack/WaterCaustics", "Substrate/SubstrateCaustics"]:
		var node := get_node_or_null(path)
		if node != null:
			node.visible = not Prefs.reduced_motion


func _sway_strength(prop: Dictionary) -> float:
	if prop.kind != "plants" or Prefs.reduced_motion:
		return 0.0
	return clampf(float(Plants.profile(prop.key).sway) * float(style.sway) / 2.0, 0, 2)


func get_water_rect() -> Rect2:
	return water_rect


func get_tank_rect() -> Rect2:
	return tank_rect


## Tank light timer from the DTO; outdoor containers follow the sun instead.
func light_schedule() -> Variant:
	if bool(style.get("outdoor", false)):
		return {"on": "06:00", "off": "18:30"}
	return Bridge.current_dto.get("tank", {}).get("lightSchedule", null)


## Night: multiply the tank by a moonlit blue and fade the light shafts with the dimmer.
func apply_daylight(level: float) -> void:
	daylight = clampf(level, 0, 1)
	if is_instance_valid(_night):
		_night.color = Color.WHITE.lerp(NIGHT, 1.0 - daylight)
		_night.visible = daylight < 0.999
	if is_instance_valid(_rays):
		_rays.material.set_shader_parameter("intensity", float(style.light.god_rays) * daylight)


func get_substrate_y(x: float) -> float:
	var settings: Dictionary = style.get("substrate", Styles.NATURE.substrate)
	var t := clampf((x - water_rect.position.x) / water_rect.size.x, 0, 1)
	var smooth_t := t * t * (3.0 - 2.0 * t)
	var height := lerpf(float(settings.back_height), float(settings.front_height), smooth_t)
	height += sin(t * PI) * float(settings.get("curve", 3))
	return roundf(water_rect.end.y - height)


func fish_layers() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for key in ["FishBack", "FishFront"]:
		if _layers.has(key):
			result.append(_layers[key])
	return result


func _on_scene_loaded(dto: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_layers.clear()
	prop_sprites.clear()
	fish_count = 0
	# SceneState is also an engine resource class, so resolve our autoload by path.
	var size: Vector2 = get_node("/root/SceneState").scene_size()
	tank_rect = Rect2(Vector2(roundf((640.0 - size.x) / 2.0), 44), size.round())
	water_rect = tank_rect
	var tank: Dictionary = dto.get("tank", {})
	style = Styles.load_style(str(tank.get("style", "nature")))
	var shape := str(style.get("shape", "rect"))
	if shape == "paludarium":
		var depth := roundf(tank_rect.size.y * clampf(float(style.get("water_level", 0.42)), 0.2, 0.9))
		water_rect = Rect2(Vector2(tank_rect.position.x, tank_rect.end.y - depth), Vector2(tank_rect.size.x, depth))
	elif shape in ["jar", "box"]:
		# Outdoor containers sit lower; leave room for the rim and the balcony above.
		water_rect = tank_rect.grow_individual(-26, -20, -26, -12)
	var waterfall := Vector2(roundf(tank_rect.position.x + tank_rect.size.x * 0.68), tank_rect.position.y + 30) if shape == "paludarium" else Vector2(-1, -1)
	weather = _weather(tank)
	turbidity = maxf(clampf(float(style.get("turbidity", 0)), 0, 1), Health.turbidity(dto))
	algae = Health.algae(dto)
	var extra := {"murk": turbidity, "algae": algae, "tank": tank_rect, "shape": shape, "outdoor": bool(style.get("outdoor", false)), "weather": weather, "waterfall": waterfall}
	var seed_value := str(tank.get("id", "nature")).hash()
	for layer_name: String in LAYERS:
		var layer: Node2D
		if layer_name in ["Wall", "WaterBack", "Substrate", "Particles", "Surface", "Glass"]:
			layer = Scenery.new()
			layer.configure(layer_name, water_rect, style, get_substrate_y, tank.get("equipment", []), seed_value, extra)
		else:
			layer = Node2D.new()
		layer.name = layer_name
		add_child(layer)
		_layers[layer_name] = layer
	if shape == "paludarium":
		_build_land(extra, seed_value)
	_layers.FishBack.modulate = Color.WHITE.lerp(Color("8FC9BA"), 0.30)
	_layers.PlantsBack.modulate = Color.WHITE.lerp(Color("8FC9BA"), 0.15)
	_layers.WaterBack.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_build_depth()
	if style.effects.get("god_rays", true):
		var rays := _effect(_layers.WaterBack, "GodRays", _rect_polygon(water_rect), RAYS)
		rays.material.set_shader_parameter("rect_size", water_rect.size)
		rays.material.set_shader_parameter("light_color", Color(style.colors.light))
		rays.material.set_shader_parameter("intensity", float(style.light.god_rays))
		_rays = rays
	if style.effects.get("caustics", true):
		var lower := Rect2(water_rect.position + Vector2(0, water_rect.size.y / 2), Vector2(water_rect.size.x, water_rect.size.y / 2))
		_effect(_layers.WaterBack, "WaterCaustics", _rect_polygon(lower), CAUSTICS)
		_effect(_layers.Substrate, "SubstrateCaustics", _substrate_polygon(), CAUSTICS)
	layout = Solver.solve(dto, style, water_rect, get_substrate_y)
	for prop in layout:
		_spawn_prop(prop)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for item: Dictionary in dto.get("livestock", []):
		var quantity := clampi(int(item.get("quantity", 0)), 0, MAX_FISH - fish_count)
		for index in range(quantity):
			var fish := Fish.instantiate()
			fish.dto = item.duplicate(true)
			fish.setup(str(item.get("speciesKey", "unknown")), item.get("render", {}), water_rect, get_substrate_y, fish_count, seed_value + fish_count * 7919)
			fish.brain.current = float(style.get("current", 0))
			var water: Dictionary = dto.get("water") if dto.get("water") is Dictionary else {}
			fish.brain.temp_factor = 1.0 if Health.temp_ok(water.get("temp"), item.get("tempRange", fish.profile.get("tempRange"))) else 0.55
			_layers["FishBack" if rng.randf() < 0.35 else "FishFront"].add_child(fish)
			fish_count += 1
		if fish_count >= MAX_FISH:
			break
	var tint := _effect(_layers.Glass, "WaterTint", _rect_polygon(water_rect), TINT)
	tint.material.set_shader_parameter("turbidity", turbidity)
	var tint_color := Color(str(style.water_tint.color))
	tint_color.a = clampf(float(style.water_tint.alpha), 0, 1)
	tint.material.set_shader_parameter("water_color", tint_color)
	_night = Polygon2D.new()
	_night.name = "Night"
	_night.polygon = _rect_polygon(tank_rect.grow(2))
	var multiply := CanvasItemMaterial.new()
	multiply.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
	_night.material = multiply
	_layers.Glass.add_child(_night)
	apply_daylight(Health.daylight(light_schedule(), Health.hour_now()))
	apply_motion()
	tank_built.emit()


func _spawn_prop(prop: Dictionary) -> void:
	var asset := Textures.asset(prop.kind, prop.key)
	var sprite := Sprite2D.new()
	sprite.name = str(prop.key)
	sprite.texture = asset.texture
	sprite.set_meta("hit_image", sprite.texture.get_image())
	sprite.centered = false
	sprite.offset = -asset.pivot
	sprite.position = prop.position
	sprite.rotation = float(prop.get("lean", 0.0))
	if prop.get("band", "") == "floating":
		# Metadata may move the pivot: place the unpadded sprite top at water level.
		sprite.offset.y = water_rect.position.y - prop.position.y - 2
	# Mirror around the metadata pivot, keeping the same foot.
	sprite.scale.x = -1 if prop.flip else 1
	var sway := ShaderMaterial.new()
	sway.shader = SWAY
	sway.set_shader_parameter("strength", _sway_strength(prop))
	sway.set_shader_parameter("current", float(style.current) * sprite.scale.x if prop.kind == "plants" else 0.0)
	sway.set_shader_parameter("floating", prop.get("band", "") == "floating")
	sway.set_shader_parameter("phase", float(prop.phase))
	sprite.material = sway
	_layers[prop.layer].add_child(sprite)
	prop_sprites.append(sprite)


func refresh_props() -> void:
	for sprite in prop_sprites:
		sprite.get_parent().remove_child(sprite)
		sprite.queue_free()
	prop_sprites.clear()
	for prop in layout:
		_spawn_prop(prop)


func update_prop(index: int) -> void:
	var prop := layout[index]
	var sprite := prop_sprites[index]
	sprite.position = prop.position
	sprite.scale.x = -1 if prop.flip else 1
	sprite.material.set_shader_parameter("current", float(style.current) * sprite.scale.x if prop.kind == "plants" else 0.0)
	if sprite.get_parent() != _layers[prop.layer]:
		sprite.reparent(_layers[prop.layer])
		sprite.position = prop.position


func pick_prop(point: Vector2) -> int:
	# Pick in painter order, with alpha testing so transparent corners pass through.
	for layer_index in range(LAYERS.size() - 1, -1, -1):
		for index in range(prop_sprites.size() - 1, -1, -1):
			var sprite := prop_sprites[index]
			if sprite.get_parent().name != LAYERS[layer_index]:
				continue
			var pixel := Vector2i((sprite.to_local(point) - sprite.offset).floor())
			var image: Image = sprite.get_meta("hit_image")
			if pixel.x >= 0 and pixel.y >= 0 and pixel.x < image.get_width() and pixel.y < image.get_height() and image.get_pixelv(pixel).a > 0.5:
				return index
	return -1


func highlight_prop(index: int) -> void:
	for i in range(prop_sprites.size()):
		prop_sprites[i].material.set_shader_parameter("highlighted", i == index)


func _effect(parent: Node2D, effect_name: String, points: PackedVector2Array, shader: Shader) -> Polygon2D:
	var polygon := Polygon2D.new()
	polygon.name = effect_name
	polygon.polygon = points
	var uv := PackedVector2Array()
	for point in points:
		uv.append((point - water_rect.position) / water_rect.size)
	polygon.uv = uv
	var effect := ShaderMaterial.new()
	effect.shader = shader
	if shader == CAUSTICS:
		effect.set_shader_parameter("light_color", Color(style.colors.light))
		# Algae on the glass blocks part of the light pattern.
		effect.set_shader_parameter("intensity", 0.07 * float(style.light.caustics) * (1.0 - algae * 0.6))
	polygon.material = effect
	parent.add_child(polygon)
	return polygon


func _build_depth() -> void:
	# These layers move by fractions of camera travel, behind all scene props.
	for index in range(clampi(int(style.get("parallax_layers", 3)), 0, 4)):
		var layer := Parallax2D.new()
		layer.name = "Depth%d" % index
		layer.scroll_scale = Vector2(0.15 + index * 0.18, 1)
		_layers.WaterBack.add_child(layer)
		var distant := Scenery.new()
		distant.configure("Distant", water_rect, style, get_substrate_y, [], index)
		distant.set_meta("depth", index)
		layer.add_child(distant)


func _rect_polygon(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])


func _substrate_polygon() -> PackedVector2Array:
	var points := PackedVector2Array()
	for x in range(int(water_rect.position.x), int(water_rect.end.x)):
		points.append(Vector2(x, get_substrate_y(x) + 1))
		points.append(Vector2(x + 1, get_substrate_y(x) + 1))
	points.append(water_rect.end)
	points.append(Vector2(water_rect.position.x, water_rect.end.y))
	return points


## Weather from the DTO, overridable for demos with `--weather=rain` (desktop) or `?weather=rain` (web).
func _weather(tank: Dictionary) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--weather="):
			return arg.trim_prefix("--weather=")
	if OS.has_feature("web") and bool(JavaScriptBridge.eval("location.search.includes('weather=rain')", true)):
		return "rain"
	return str(tank.get("weather", ""))


## Paludarium land: rock wall behind (waterfall groove centred on extra.waterfall.x), mossy ledge with land plants in front.
func _build_land(extra: Dictionary, seed_value: int) -> void:
	var wall := Textures.asset("hardscape", "rock_wall")
	var sprite := Sprite2D.new()
	sprite.name = "RockWall"
	sprite.texture = wall.texture
	sprite.centered = false
	# The groove sits at x 76..84 of the 160px drawing (plus the 2px pad); bottom dips into the water.
	sprite.position = Vector2(extra.waterfall.x - 82, water_rect.position.y + 24 - wall.texture.get_height())
	_layers.HardscapeBack.add_child(sprite)
	var land := Scenery.new()
	land.name = "Land"
	land.configure("Land", water_rect, style, get_substrate_y, [], seed_value, extra)
	add_child(land)
	move_child(land, _layers.Glass.get_index())
	_layers["Land"] = land
	var ledge_top := water_rect.position.y - 18
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for i in range(4):
		var key := "land_fern" if i % 2 == 0 else "pothos"
		var asset := Textures.asset("plants", key)
		var plant := Sprite2D.new()
		plant.texture = asset.texture
		plant.centered = false
		plant.offset = -asset.pivot
		var x := tank_rect.position.x + 20 + i * (tank_rect.size.x * 0.36 - 30) / 3.0
		# Pothos hangs from the ledge edge (pivot top), ferns stand on it (pivot bottom).
		plant.position = Vector2(roundf(x + rng.randf_range(-6, 6)), ledge_top - 3 if key == "land_fern" else ledge_top + 2)
		var sway := ShaderMaterial.new()
		sway.shader = SWAY
		sway.set_shader_parameter("strength", 0.4)
		sway.set_shader_parameter("phase", rng.randf() * TAU)
		plant.material = sway
		land.add_child(plant)
