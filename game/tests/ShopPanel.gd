extends SceneTree
## Shop drawer: rows follow the catalog sorted by fit, tabs switch lists, "+" sends shop:add once.

var failed := false


func check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var bridge := root.get_node("Bridge")
	var shop: Control = load("res://scripts/ui/ShopPanel.gd").new()
	root.add_child(shop)
	await process_frame
	bridge._receive("catalog:load", {
		"species": [{"id": "a", "speciesKey": "guppy", "name": "Bảy màu", "fit": {"score": 40, "reasons": ["Nước quá lạnh"]}},
			{"id": "b", "speciesKey": "neon_tetra", "name": "Neon", "fit": {"score": 95, "reasons": []}}],
		"plants": [{"id": "c", "plantKey": "water_lily", "name": "Súng", "position": "floating", "fit": null}]})
	await process_frame
	var list: VBoxContainer = shop._list
	check(list.get_child_count() == 2, "two fish rows")
	var first: Label = list.get_child(0).get_child(0)
	check(first.text.begins_with("Neon"), "best fit first")
	check(list.get_child(1).get_child(0).tooltip_text.contains("lạnh"), "fit reasons as tooltip")
	shop._tab = "plant"
	shop._refresh()
	await process_frame
	check(shop._list.get_child_count() == 1, "plant tab lists plants")
	var add: Button = shop._list.get_child(0).get_child(1)
	add.pressed.emit()
	check(add.disabled and add.text == "Đã gửi", "button confirms and disables")
	print("ShopPanel: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
