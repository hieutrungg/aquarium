extends SceneTree
## Phase 4 rules: nitrate/water change → murk, overdue care → algae, light timer → day/night,
## temperature → sluggish fish, no feeding for a day → begging under the cursor.

const Health := preload("res://scripts/tank/TankHealth.gd")
const Brain := preload("res://scripts/fish/FishBrain.gd")
var failed := false


func check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)


func _initialize() -> void:
	call_deferred("run")


func dto(nitrate: Variant, days: Variant = 2, last_change: Variant = null, overdue: Array = []) -> Dictionary:
	return {"water": {"nitrate": nitrate, "measuredAt": "2026-12-10T08:00:00.000Z"},
		"care": {"overdue": overdue, "daysSinceWaterChange": days, "lastWaterChange": last_change, "lastFed": null}}


func run() -> void:
	# Acceptance: nitrate 5 → 60 clouds the water; a water change after the reading clears it.
	check(Health.turbidity(dto(5)) == 0.0, "nitrate 5 is clear")
	check(Health.turbidity(dto(30)) > 0.1 and Health.turbidity(dto(30)) < Health.turbidity(dto(60)), "murk grows with nitrate")
	check(Health.turbidity(dto(60)) > 0.6, "nitrate 60 is murky")
	check(Health.turbidity(dto(60, 0, "2026-12-11T09:00:00Z")) < 0.1, "water change after the reading clears it")
	check(Health.turbidity(dto(60, 6, "2026-12-04T09:00:00Z")) > 0.6, "older water change does not")
	check(Health.turbidity(dto(null, 30)) == 0.6 and Health.turbidity({}) == 0.0, "overdue change clouds; no data is clear")

	check(Health.algae(dto(5, 3)) == 0.0, "fresh tank has clean glass")
	check(Health.algae(dto(5, 3, null, ["cleaning"])) == 0.35, "overdue cleaning shows algae")
	check(Health.algae(dto(5, 28)) == 1.0, "four weeks without change is green")

	var now := Health.unix("2026-12-16T12:00:00Z")
	check(now > 0 and Health.unix("bad") < 0 and Health.unix(null) < 0, "ISO parsing")
	check(Health.hungry({"care": {"lastFed": "2026-12-15T07:00:00Z"}}, now), "29h without food is hungry")
	check(not Health.hungry({"care": {"lastFed": "2026-12-16T07:00:00Z"}}, now), "fed this morning")
	check(not Health.hungry({"care": {"lastFed": null}}, now), "unknown feeding never begs")

	var schedule := {"on": "08:00", "off": "18:00"}
	check(Health.daylight(schedule, 12) == 1.0 and Health.daylight(schedule, 22) == 0.0, "day and night")
	check(is_equal_approx(Health.daylight(schedule, 8.25), 0.5) and is_equal_approx(Health.daylight(schedule, 17.75), 0.5), "dimmer ramps")
	check(Health.daylight({"on": "22:00", "off": "06:00"}, 1) == 1.0, "schedule across midnight")
	check(Health.daylight(null, 3) == 1.0 and Health.lights_on(null, 3), "missing schedule = day")

	check(Health.temp_ok(null, [20, 26]) and Health.temp_ok(24, {"min": 20, "max": 26}), "temp fits")
	check(not Health.temp_ok(31, [20, 26]), "temp too warm")

	# Sluggish + night slow-down multiply for a diurnal fish.
	var fish: RefCounted = Brain.new()
	fish.setup("neon_tetra", {"behavior": "school", "speed": 20, "turnRate": 4, "swimZone": ["mid"]}, Rect2(0, 0, 600, 300), Callable(), 1, 1)
	fish.temp_factor = 0.55
	fish.lights_on = false
	check(is_equal_approx(fish.speed_multiplier(), 0.33), "cold + night = slow")

	# Begging: a mid-water fish rises to just under the surface below the cursor.
	fish.temp_factor = 1.0
	fish.lights_on = true
	fish.point = Vector2(300, 180)
	fish.beg_point = Vector2(320, 150)
	for i in range(240):
		fish.step(1.0 / 30.0)
	check(fish.point.y < fish.bounds.position.y + 16 and absf(fish.point.x - 320) < 30, "hungry fish gathers at the surface")
	# Integration: the dev sample (last fed weeks ago, water change overdue) loads hungry with algae.
	var stage: Control = load("res://scenes/pixel_stage.tscn").instantiate()
	root.add_child(stage)
	for i in range(5):
		await process_frame
	var main: Node2D = stage.get_node("Frame/Viewport/Main")
	check(main.world.hungry, "sample tank is hungry")
	check(main.tank_view.algae > 0.3 and main.status.text.contains("cá đói"), "HUD names the causes")
	# Cursor in the water: nearby mid-water fish rise under it; the cursor is pushed like a real mouse move.
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(240, 130)
	stage.get_node("Frame/Viewport").push_input(motion)
	main.world.set_process(false)
	var before := {}
	for brain in main.world.brains:
		before[brain] = brain.point.y
	for i in range(300):
		main.world.step(1.0 / 30.0)
	var near := 0
	var risen := 0
	var rise := 0.0
	for brain in main.world.brains:
		if brain.beg_point != Vector2.INF and not brain.is_bottom() and not brain.flag("nocturnal"):
			near += 1
			rise += float(before[brain]) - brain.point.y
			if brain.point.y < brain.bounds.position.y + 24:
				risen += 1
	# Crowding and slow (night / wrong temperature) fish keep a few below; the group clearly rises.
	check(near > 0 and risen >= near * 0.6 and rise / near > 30, "hungry fish rise under the cursor (%d/%d, %.0fpx)" % [risen, near, rise / maxi(near, 1)])
	stage.free()
	print("LivingTank: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
