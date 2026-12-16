extends Control
## Shop drawer: lists the host catalog (fish / plants) sorted by fit with this tank; "+" asks the host to add one.

const THEME := preload("res://ui/cozy_theme.tres")

var _panel: PanelContainer
var _list: VBoxContainer
var _tab := "fish"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var toggle := Button.new()
	toggle.name = "ShopButton"
	toggle.text = "Cửa hàng"
	toggle.tooltip_text = "Thêm cá và cây vào bể (S)"
	toggle.theme = THEME
	toggle.position = Vector2(542, 40)
	toggle.size = Vector2(86, 24)
	toggle.pressed.connect(func() -> void: _panel.visible = not _panel.visible)
	add_child(toggle)
	_panel = PanelContainer.new()
	_panel.name = "ShopPanel"
	_panel.theme = THEME
	_panel.position = Vector2(392, 68)
	_panel.custom_minimum_size = Vector2(236, 268)
	_panel.size = Vector2(236, 268)
	_panel.visible = false
	add_child(_panel)
	var column := VBoxContainer.new()
	_panel.add_child(column)
	var tabs := HBoxContainer.new()
	column.add_child(tabs)
	for tab in [["fish", "Cá"], ["plant", "Cây"]]:
		var button := Button.new()
		button.text = tab[1]
		button.custom_minimum_size = Vector2(60, 22)
		button.pressed.connect(func() -> void:
			_tab = tab[0]
			_refresh())
		tabs.add_child(button)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(228, 232)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	Bridge.catalog_loaded.connect(func(_catalog: Dictionary) -> void: _refresh())
	_refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_S:
		_panel.visible = not _panel.visible
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	for child in _list.get_children():
		child.queue_free()
	var entries: Array = Bridge.catalog.get("species" if _tab == "fish" else "plants", []).duplicate()
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _score(a) > _score(b))
	if entries.is_empty():
		var empty := Label.new()
		empty.text = "Chưa có danh mục"
		_list.add_child(empty)
	for entry: Dictionary in entries:
		_list.add_child(_row(entry))


func _score(entry: Dictionary) -> float:
	var fit: Variant = entry.get("fit")
	return float(fit.get("score", 0)) if fit is Dictionary else -1.0


func _row(entry: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.custom_minimum_size = Vector2(150, 20)
	var fit: Variant = entry.get("fit")
	label.text = str(entry.get("name", "?")) + ("  %d%%" % int(fit.score) if fit is Dictionary else "")
	if fit is Dictionary and fit.get("reasons") is Array and not fit.reasons.is_empty():
		label.tooltip_text = "\n".join(fit.reasons)
		label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(label)
	var add := Button.new()
	add.text = "+"
	add.custom_minimum_size = Vector2(28, 20)
	add.tooltip_text = "Thêm vào bể"
	add.pressed.connect(func() -> void:
		Bridge.send("shop:add", {"kind": _tab, "id": entry.get("id"),
			"key": entry.get("speciesKey" if _tab == "fish" else "plantKey"),
			"name": entry.get("name"), "quantity": 1, "position": entry.get("position", "midground")})
		add.text = "Đã gửi"
		add.disabled = true)
	row.add_child(add)
	return row
