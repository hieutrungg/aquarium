extends SceneTree
## Phase 5: preferences (mute, reduced motion), ambient loop choice, zoom clamps, photo mode.
## Photo needs a renderer: run without --headless to cover it.

const Audio := preload("res://scripts/fx/AmbientAudio.gd")
var failed := false


func check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var prefs := root.get_node("Prefs")
	var saved := [prefs.muted, prefs.reduced_motion]

	check(Array(Audio.loops_for({"equipment": ["filter"]}, {}, "")) == ["water", "bubbles"], "filter: water + bubbles")
	check(Array(Audio.loops_for({"equipment": []}, {"shape": "jar"}, "rain")) == ["rain"], "rainy jar: rain only")
	check(Array(Audio.loops_for({"equipment": ["co2"]}, {"current": 1}, "")) == ["water", "bubbles"], "stream + co2")
	check(Audio.loops_for({}, {}, "").is_empty(), "still tank is silent")
	for key in Audio.LOOPS:
		var stream: AudioStreamWAV = Audio.LOOPS[key]
		check(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and stream.get_length() > 7, key + " loops seamlessly")

	prefs.set_muted(true)
	check(AudioServer.is_bus_mute(0), "mute silences the master bus")
	prefs.set_muted(false)
	check(not AudioServer.is_bus_mute(0), "unmute")

	var stage: Control = load("res://scenes/pixel_stage.tscn").instantiate()
	root.add_child(stage)
	for i in range(5):
		await process_frame
	var main: Node2D = stage.get_node("Frame/Viewport/Main")
	var players: Dictionary = main.audio.players
	check(players.water.playing and players.bubbles.playing and not players.rain.playing, "sample tank (filter) plays water + bubbles")

	prefs.set_reduced_motion(true)
	var view: Node2D = main.tank_view
	var swaying := 0
	for sprite: Sprite2D in view.prop_sprites:
		swaying += int(float(sprite.material.get_shader_parameter("strength")) > 0)
	check(swaying == 0 and not view.get_node("WaterBack/WaterCaustics").visible, "reduced motion stills plants and caustics")
	check(prefs.motion_scale() < 1.0, "reduced motion slows ambient clocks")
	prefs.set_reduced_motion(false)
	check(view.get_node("WaterBack/WaterCaustics").visible, "motion restored")

	main.set_zoom(10)
	await process_frame
	check(is_equal_approx(main.camera.zoom.x, 3.0), "zoom clamps at 3x")
	main.set_zoom(0.2)
	await process_frame
	check(is_equal_approx(main.camera.zoom.x, 1.0), "zoom clamps at 1x")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	main._unhandled_input(wheel)
	await process_frame
	check(main.camera.zoom.x > 1.1, "wheel zooms in")
	main.set_zoom(1)

	if DisplayServer.get_name() != "headless":
		var path: String = await main.take_photo()
		var image := Image.load_from_file(ProjectSettings.globalize_path(path))
		check(image != null and image.get_size() == Vector2i(1280, 720), "photo is a 2x PNG")
		check(main.get_node("HUD").visible, "HUD comes back after the photo")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	prefs.set_muted(saved[0])
	prefs.set_reduced_motion(saved[1])
	stage.free()
	print("Polish: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
