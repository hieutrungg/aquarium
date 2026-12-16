extends Node
## Ambient loops chosen from the tank: flowing water (filter / current / waterfall),
## aerator bubbles (filter or CO2) and rain on outdoor containers. Muting lives in Prefs (master bus).

const LOOPS := {
	"water": preload("res://assets/audio/water.wav"),
	"bubbles": preload("res://assets/audio/bubbles.wav"),
	"rain": preload("res://assets/audio/rain.wav"),
}
const VOLUME_DB := {"water": -14.0, "bubbles": -20.0, "rain": -12.0}

var players: Dictionary = {}


func _ready() -> void:
	for key: String in LOOPS:
		var player := AudioStreamPlayer.new()
		player.name = key.capitalize()
		player.stream = LOOPS[key]
		player.volume_db = VOLUME_DB[key]
		add_child(player)
		players[key] = player


## Which loops a tank should play; pure so tests can check the mapping.
static func loops_for(tank: Dictionary, style: Dictionary, weather: String) -> Array[String]:
	var equipment: Array = tank.get("equipment", [])
	var result: Array[String] = []
	if "filter" in equipment or float(style.get("current", 0)) > 0 or str(style.get("shape", "")) == "paludarium":
		result.append("water")
	if "filter" in equipment or "co2" in equipment:
		result.append("bubbles")
	if weather == "rain":
		result.append("rain")
	return result


func play(keys: Array[String]) -> void:
	for key: String in players:
		var player: AudioStreamPlayer = players[key]
		if key in keys and not player.playing:
			# Start each loop at a different point so layers do not pulse together.
			player.play(randf() * 6.0)
		elif key not in keys:
			player.stop()
