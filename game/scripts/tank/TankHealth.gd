extends RefCounted
## Living-tank rules: maps the DTO's water log, care schedule and light schedule to visual levels.
## Pure static functions so tests can feed any `now`/`hour`.

const RAMP_HOURS := 0.5


## UTC unix seconds from an ISO string ("2026-11-17T07:30:00.000Z"); -1 when missing or invalid.
static func unix(value: Variant) -> float:
	if not value is String or value.length() < 10:
		return -1.0
	var text: String = value.trim_suffix("Z")
	if text.contains("."):
		text = text.get_slice(".", 0)
	var seconds := Time.get_unix_time_from_datetime_string(text)
	return float(seconds) if seconds != 0 or text.begins_with("1970") else -1.0


## 0 = clear, 1 = murky. Nitrate drives it; a water change after the reading dilutes it,
## and a long-overdue water change slowly clouds the tank even without a reading.
static func turbidity(dto: Dictionary) -> float:
	var water: Dictionary = dto.get("water") if dto.get("water") is Dictionary else {}
	var care: Dictionary = dto.get("care") if dto.get("care") is Dictionary else {}
	var level := 0.0
	if water.get("nitrate") != null:
		var nitrate := float(water.nitrate)
		var measured := unix(water.get("measuredAt"))
		var changed := unix(care.get("lastWaterChange"))
		if measured > 0 and changed > measured:
			nitrate *= 0.4
		level = clampf((nitrate - 20.0) / 60.0, 0, 1)
	if care.get("daysSinceWaterChange") != null:
		level = maxf(level, clampf((float(care.daysSinceWaterChange) - 10.0) / 20.0, 0, 0.6))
	return level


## 0 = clean glass, 1 = heavy green film. Grows after a week without a water change.
static func algae(dto: Dictionary) -> float:
	var care: Dictionary = dto.get("care") if dto.get("care") is Dictionary else {}
	var level := 0.0
	if care.get("daysSinceWaterChange") != null:
		level = clampf((float(care.daysSinceWaterChange) - 7.0) / 21.0, 0, 1)
	var overdue: Array = care.get("overdue", []) if care.get("overdue") is Array else []
	if "water_change" in overdue or "cleaning" in overdue:
		level = maxf(level, 0.35)
	return level


## True when nobody has fed the fish for over a day. Unknown feeding history never begs.
static func hungry(dto: Dictionary, now: float) -> bool:
	var care: Dictionary = dto.get("care") if dto.get("care") is Dictionary else {}
	var fed := unix(care.get("lastFed"))
	return fed > 0 and now - fed > 24 * 3600


## Whether a temperature fits a species range given as [min, max] or {min, max}. Unknown = fits.
static func temp_ok(temp: Variant, temp_range: Variant) -> bool:
	if temp == null:
		return true
	var low := -INF
	var high := INF
	if temp_range is Array and temp_range.size() == 2:
		low = float(temp_range[0])
		high = float(temp_range[1])
	elif temp_range is Dictionary:
		low = float(temp_range.get("min", -INF))
		high = float(temp_range.get("max", INF))
	return float(temp) >= low and float(temp) <= high


static func clock_hour(value: String) -> float:
	var parts := value.split(":")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return -1
	var h := int(parts[0])
	var m := int(parts[1])
	return h + m / 60.0 if h >= 0 and h < 24 and m >= 0 and m < 60 else -1.0


## Hours since lights on and the lit span, or [-1, -1] when the schedule is missing/invalid (= always day).
static func _span(schedule: Variant, hour: float) -> Vector2:
	if not schedule is Dictionary:
		return Vector2(-1, -1)
	var start := clock_hour(str(schedule.get("on", "")))
	var end := clock_hour(str(schedule.get("off", "")))
	if start < 0 or end < 0 or start == end:
		return Vector2(-1, -1)
	return Vector2(fposmod(hour - start, 24.0), fposmod(end - start, 24.0))


static func lights_on(schedule: Variant, hour: float) -> bool:
	var span := _span(schedule, hour)
	return span.y < 0 or span.x < span.y


## 1 = full light, 0 = night; fades over RAMP_HOURS after on and before off, like a dimmer timer.
static func daylight(schedule: Variant, hour: float) -> float:
	var span := _span(schedule, hour)
	if span.y < 0:
		return 1.0
	if span.x >= span.y:
		return 0.0
	var ramp := minf(RAMP_HOURS, span.y / 2.0)
	return clampf(minf(span.x, span.y - span.x) / ramp, 0, 1)


## Local wall-clock hour, overridable for demos: desktop `-- --hour=22`, web `?hour=22`.
static func hour_now() -> float:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hour=") and arg.trim_prefix("--hour=").is_valid_float():
			return fposmod(arg.trim_prefix("--hour=").to_float(), 24.0)
	if OS.has_feature("web"):
		var value: Variant = JavaScriptBridge.eval("new URLSearchParams(location.search).get('hour')", true)
		if value is String and value.is_valid_float():
			return fposmod(value.to_float(), 24.0)
	var clock := Time.get_time_dict_from_system()
	return float(clock.hour) + float(clock.minute) / 60.0
