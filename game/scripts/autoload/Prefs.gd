extends Node
## Viewer preferences, kept in user:// (IndexedDB on web): sound on/off and reduced motion.
## Reduced motion defaults to the OS/browser setting (`prefers-reduced-motion`, `?reduced`, `--reduced-motion`).

signal changed

const PATH := "user://prefs.cfg"

var muted := false
var reduced_motion := false


func _ready() -> void:
	reduced_motion = _system_reduced_motion()
	var config := ConfigFile.new()
	if config.load(PATH) == OK:
		muted = bool(config.get_value("view", "muted", muted))
		reduced_motion = bool(config.get_value("view", "reduced_motion", reduced_motion))
	_apply()


func set_muted(value: bool) -> void:
	muted = value
	_save()


func set_reduced_motion(value: bool) -> void:
	reduced_motion = value
	_save()


## Animation clock multiplier for ambient effects (particles, waves, drifting leaves).
func motion_scale() -> float:
	return 0.25 if reduced_motion else 1.0


func _apply() -> void:
	AudioServer.set_bus_mute(0, muted)
	changed.emit()


func _save() -> void:
	var config := ConfigFile.new()
	config.set_value("view", "muted", muted)
	config.set_value("view", "reduced_motion", reduced_motion)
	config.save(PATH)
	_apply()


func _system_reduced_motion() -> bool:
	if "--reduced-motion" in OS.get_cmdline_user_args():
		return true
	if OS.has_feature("web"):
		return bool(JavaScriptBridge.eval("location.search.includes('reduced') || matchMedia('(prefers-reduced-motion: reduce)').matches", true))
	return false
