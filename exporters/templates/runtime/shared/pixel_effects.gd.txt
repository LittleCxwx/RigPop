extends RefCounted

const NAMES := {"dust": "落地尘粒", "spark": "像素闪星", "heart": "像素爱心"}
const DURATIONS := {"dust": 0.28, "spark": 0.42, "heart": 0.5}
const COLORS := {"dust": "c0a991", "spark": "ffe2a0", "heart": "ee86ac"}
const COUNTS := {"dust": 14, "spark": 3, "heart": 1}
const PATTERNS := {"preset": "预设轨迹", "burst": "向四周发散", "point": "集中出现"}
const MAX_COUNT := 24
const MAX_OFFSET := 256.0

static func sample(clip: Dictionary, frame: float, transforms: Dictionary, mirrored: bool) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var cues = clip.get("effects", [])
	if not cues is Array: return result
	for i in mini(64, cues.size()):
		var cue = cues[i]
		if not cue is Dictionary: continue
		var age := (frame - float(cue.get("frame", 0))) / maxf(1.0, float(clip.get("fps", 8)))
		sample_cue(result, cue, age, transforms, mirrored)
	return result

static func sample_cue(output: Array[Dictionary], cue: Dictionary, age: float, transforms: Dictionary, mirrored: bool) -> void:
	var preset := str(cue.get("preset", ""))
	var duration := float(DURATIONS.get(preset, 0))
	if age < 0.0 or age >= duration: return
	var point := origin(cue, transforms, mirrored)
	var power := clampf(float(cue.get("size", 1)), 0.5, 3.0)
	var spread := clampf(float(cue.get("spread", 1)), 0, 3)
	var count := clampi(int(cue.get("density", COUNTS[preset])), 1, MAX_COUNT)
	var tint := Color.from_string(str(cue.get("color", "")), Color(COLORS[preset]))
	var progress := age / duration
	var pattern := str(cue.get("pattern", "preset"))
	if pattern == "burst" or pattern == "point":
		scatter(output, preset, point, progress, power, tint, count, spread, pattern == "burst")
		return
	match preset:
		"dust": dust(output, point, progress, power, tint, count, spread)
		"spark": stars(output, point, progress, power, tint, count, spread)
		"heart": hearts(output, point, progress, power, tint, count, spread)

static func origin(cue: Dictionary, transforms: Dictionary, mirrored: bool) -> Vector2:
	var value = cue.get("offset", [0, 0])
	var offset := Vector2(float(value[0]), float(value[1]))
	offset = offset.clamp(Vector2.ONE * -MAX_OFFSET, Vector2.ONE * MAX_OFFSET)
	if cue.get("placement", "anchor") == "fixed": return offset
	var anchor: Transform2D = transforms.get(str(cue.get("part", "")), Transform2D.IDENTITY)
	var point := anchor.origin + offset
	if mirrored: point.x = -point.x
	return point

static func dot(output: Array[Dictionary], position: Vector2, width: float, color: Color, back: bool = false) -> void:
	var size := maxf(1.0, roundf(width))
	output.append({"box": Rect2(position.round(), Vector2.ONE * size), "color": color, "back": back})

static func dust(output: Array[Dictionary], at: Vector2, t: float, power: float, tint: Color, count: int, spread: float) -> void:
	for index in count:
		var i := index / 2
		var side := -1 if index % 2 == 0 else 1
		var distance: float = (5.0 + i * 0.9 + t * (11.0 + i)) * side
		var rise := sin(t * PI) * (2.0 + (i * 5) % 7)
		var color := tint.darkened(0.20 + 0.10 * (i % 3))
		color.a *= 1.0 - smoothstep(0.24, 1.0, t)
		dot(output, at + Vector2(distance, -rise + (i % 3) - 2) * power * spread,
			maxf(1.0, (3.0 - i * 0.22) * (1.0 - t) * power), color, i % 2 == 0)

static func stars(output: Array[Dictionary], at: Vector2, t: float, power: float, tint: Color, count: int, spread: float) -> void:
	for i in count:
		var lane := float(i) - float(count - 1) * 0.5
		var center := at + Vector2(lane * (5 + 10 * t), -(i % 5) * 3 - 8 * t) * power * spread
		star(output, center, t, power, tint)

static func star(output: Array[Dictionary], at: Vector2, t: float, power: float, tint: Color) -> void:
	tint.a *= 1.0 - smoothstep(0.45, 1.0, t)
	var step := maxf(1, roundf(power))
	var edge := tint.darkened(0.78)
	dot(output, at - Vector2.ONE, step + 2, edge)
	if t < 0.78:
		for direction in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			dot(output, at + direction * step - Vector2.ONE, step + 2, edge)
		for direction in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			dot(output, at + direction * step, step, tint)
	dot(output, at, step, tint.lightened(0.18))

static func hearts(output: Array[Dictionary], at: Vector2, t: float, power: float, tint: Color, count: int, spread: float) -> void:
	for i in count:
		var lane := float(i) - float(count - 1) * 0.5
		heart(output, at + Vector2(2 + t * 5 + lane * (7 + 7 * t), -t * 14 - (i % 3) * 3) * spread, t, power, tint)

static func heart(output: Array[Dictionary], at: Vector2, t: float, power: float, tint: Color) -> void:
	tint.a *= 1.0 - smoothstep(0.65, 1.0, t)
	var step := maxf(1, roundf(power))
	for y in 4:
		var row: String = ["11011", "11111", "01110", "00100"][y]
		for x in row.length():
			if row[x] == "1":
				dot(output, at + Vector2(x - 2, y - 2) * step, step, tint)

static func scatter(output: Array[Dictionary], preset: String, at: Vector2, t: float, power: float,
		tint: Color, count: int, spread: float, burst: bool) -> void:
	for i in count:
		var step := float((i * 37) % 13) / 12.0
		var reach := (5.0 + step * 16.0) * (0.12 + (1.0 - pow(1.0 - t, 2.0)) * 0.88) if burst else (2.0 + step * 6.0)
		var point := at + Vector2.RIGHT.rotated(i * 2.39996 - PI / 3.0) * reach * spread * power
		var size := power * (0.64 + step * 0.45)
		match preset:
			"spark": star(output, point, t, size, tint)
			"heart": heart(output, point, t, size, tint)
			"dust":
				var color := tint.darkened(step * 0.24)
				color.a *= 1.0 - smoothstep(0.3, 1.0, t)
				dot(output, point, size * 2.3 * (1.0 - t), color)
