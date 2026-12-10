extends RefCounted

const ROLES := {"player": "玩家", "npc": "NPC / 怪物", "prop": "场景物件"}
const INPUTS := {"wasd": "WASD", "arrows": "方向键", "custom": "自定义绑定", "none": "无"}
const HEADINGS := {"world": "地图坐标", "facing": "角色朝向", "input": "当前输入方向"}
const CURVES := {"linear": "匀速", "smooth": "缓入缓出", "out": "快速起步"}
const SAMPLING := {"art": "沿用素材", "nearest": "最近邻", "linear": "线性"}
const COLLISION_SHAPES := {"circle": "圆形", "rectangle": "矩形", "polygon": "多边形"}
const MAX_COLLISION_VERTICES := 24

static func collision_settings(game: Dictionary) -> Dictionary:
	var radius := float(game.get("collision_radius", 9))
	var settings := {"shape": "circle", "offset": [0.0, 0.0], "size": [radius * 2.0, radius * 2.0],
		"points": [[0.0, -radius], [radius, 0.0], [0.0, radius], [-radius, 0.0]]}
	settings.merge(game.get("collision", {}), true)
	return settings

static func collision_vector(values: Array) -> Vector2:
	return Vector2(float(values[0]), float(values[1]))

static func polygon_points(values: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for value in values: result.append(collision_vector(value))
	return result

static func valid_polygon(points: PackedVector2Array) -> bool:
	if points.size() < 3 or points.size() > MAX_COLLISION_VERTICES: return false
	for i in points.size():
		var start := points[i]
		if not start.is_finite() or maxf(absf(start.x), absf(start.y)) > 512.0: return false
		var end := points[(i + 1) % points.size()]
		if start.distance_squared_to(end) < 0.0001: return false
		for j in range(i + 2, points.size() - int(i == 0)):
			var other_start := points[j]
			var other_end := points[(j + 1) % points.size()]
			if Geometry2D.segment_intersects_segment(start, end, other_start, other_end) != null: return false
			if Geometry2D.get_closest_point_to_segment(other_start, start, end).distance_squared_to(other_start) < 0.0001: return false
			if Geometry2D.get_closest_point_to_segment(other_end, start, end).distance_squared_to(other_end) < 0.0001: return false
			if Geometry2D.get_closest_point_to_segment(start, other_start, other_end).distance_squared_to(start) < 0.0001: return false
			if Geometry2D.get_closest_point_to_segment(end, other_start, other_end).distance_squared_to(end) < 0.0001: return false
	return not Geometry2D.triangulate_polygon(points).is_empty() and not Geometry2D.decompose_polygon_in_convex(points).is_empty()

static func role(model: Dictionary) -> String:
	return str(model.get("game", {}).get("role", "prop"))

static func bindings(model: Dictionary) -> Array:
	if role(model) != "player": return []
	var preset := str(model.get("game", {}).get("input_preset", "wasd"))
	if preset == "custom": return model.get("bindings", []).duplicate(true)
	if preset == "none": return []
	var keys := ["Left", "Right", "Up", "Down"] if preset == "arrows" else ["A", "D", "W", "S"]
	var commands := ["move_left", "move_right", "move_up", "move_down"]
	var result: Array = []
	for i in keys.size(): result.append({"key": keys[i], "gesture": "hold", "command": commands[i]})
	for clip in model.get("actions", []):
		if clip.id == "jump":
			result.append({"key": "Space", "gesture": "tap", "command": "jump"})
			break
	return result

static func create_motion() -> Dictionary:
	return {"enabled": false, "x": 0.0, "y": 0.0, "height": 0.0, "time": 1.0, "heading": "world", "curve": "linear"}

static func motion_progress(clip: Dictionary, clock: float) -> float:
	var motion: Dictionary = clip.get("game_motion", {})
	var duration := float(clip.frames) / float(clip.fps)
	return clampf(clock / maxf(0.001, duration * float(motion.get("time", 1.0))), 0.0, 1.0)

static func motion_offset(motion: Dictionary, progress: float, heading: Vector2) -> Vector3:
	var amount := progress
	match motion.get("curve", "linear"):
		"smooth": amount = smoothstep(0.0, 1.0, progress)
		"out": amount = 1.0 - (1.0 - progress) * (1.0 - progress)
	var movement := Vector2(motion.get("x", 0.0), motion.get("y", 0.0)) * amount
	if motion.get("heading", "world") != "world":
		movement = movement.x * heading + movement.y * heading.orthogonal() * -1.0
	return Vector3(movement.x, movement.y, float(motion.get("height", 0.0)) * 4.0 * progress * (1.0 - progress))
