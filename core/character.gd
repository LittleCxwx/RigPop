extends RefCounted

const Glue = preload("res://core/accessory_glue.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const LayerStyle = preload("res://core/layer_style.gd")
const GameSetup = preload("res://core/game_setup.gd")

const FORMAT_VERSION := 1
const API_VERSION := 1

static func uid(prefix: String) -> String:
	return "%s_%08x%08x" % [prefix, randi(), randi()]

static func part(id: String, title: String, parent: String, xy: Array, pivot: Array, z: int) -> Dictionary:
	return {"id": id, "name": title, "parent": parent, "position": xy, "pivot": pivot,
		"rotation": 0.0, "z": z, "visible": true, "asset": "assets/%s.png" % id}

static func joint(id: String, title: String, parent: String, xy: Array) -> Dictionary:
	var result := part(id, title, parent, xy, [0, 0], 0)
	result.kind = "joint"
	return result

static func reparent(model: Dictionary, id: String, parent: String) -> bool:
	var p := find_part(model, id)
	if p.is_empty() or id == parent or (not parent.is_empty() and find_part(model, parent).is_empty()): return false
	var ancestor := parent
	while not ancestor.is_empty():
		if ancestor == id: return false
		ancestor = str(find_part(model, ancestor).get("parent", ""))
	var world := transforms(model, {}, 0)
	var parent_world: Transform2D = world.get(parent, Transform2D.IDENTITY)
	var local: Transform2D = parent_world.affine_inverse() * world[id]
	p.parent = parent
	var position := local.origin + rotation_pivot(p).rotated(local.get_rotation()) - rotation_anchor(p)
	p.position = [position.x, position.y]
	p.rotation = rad_to_deg(local.get_rotation())
	return true

static func empty(title: String) -> Dictionary:
	return {"format_version": FORMAT_VERSION, "id": uid("character"), "name": title,
		"rig": "", "parts": [], "actions": [], "palette": ["263642", "f3f5ef", "8ecfbe", "4a9f91", "f18b80", "bcca82", "e8bd78", "9296b0"],
		"bindings": [{"key": "A", "gesture": "hold", "command": "move_left"},
			{"key": "D", "gesture": "hold", "command": "move_right"},
			{"key": "W", "gesture": "hold", "command": "move_up"},
			{"key": "S", "gesture": "hold", "command": "move_down"},
			{"key": "Space", "gesture": "tap", "command": "wave"}],
		"game": {"speed": 115.0, "collision_radius": 9.0},
		"desktop": {"scale": 4, "always_on_top": true, "wander": false}, "modules": {}}

static func action(id: String, title: String, count: int = 8) -> Dictionary:
	return {"id": id, "name": title, "frames": count, "fps": 8.0, "loop": true,
		"overlay": false, "priority": 0, "conflict": "replace", "lock_movement": false, "tracks": {}}

static func find_part(model: Dictionary, id: String) -> Dictionary:
	for p in model.get("parts", []):
		if p is Dictionary and p.get("id", "") == id:
			return p
	return {}

static func find_action(model: Dictionary, id: String) -> Dictionary:
	for clip in model.get("actions", []):
		if clip.id == id:
			return clip
	return {}

static func draw_order(model: Dictionary) -> Array:
	var parts: Array = model.get("parts", []).duplicate()
	var order := {}
	for i in parts.size(): order[parts[i].id] = i
	parts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return order[a.id] < order[b.id] if int(a.z) == int(b.z) else int(a.z) < int(b.z))
	return parts

static func vec(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))

static func rotation_pivot(part_data: Dictionary) -> Vector2:
	return vec(part_data.get("rotation_pivot", [0, 0]))

static func image_pivot(part_data: Dictionary, pose_data: Dictionary) -> Vector2:
	return vec(pose_data.get("image_pivot", part_data.pivot))

static func rotation_anchor(part_data: Dictionary) -> Vector2:
	return vec(part_data.rotation_anchor) if part_data.has("rotation_anchor") else rotation_pivot(part_data)

static func rotation_radians(p: Dictionary, pose_data: Dictionary, offset: float = 0.0) -> float:
	var angle := float(pose_data.get("rotation", 0))
	if not p.get("physics_pinned", false): angle += offset
	var limits: Array = p.get("rotation_limit", [])
	if limits.size() == 2:
		angle = clampf(wrapf(angle, -180.0, 180.0), float(limits[0]), float(limits[1]))
	return deg_to_rad(float(p.rotation) + angle)

static func pose(clip: Dictionary, id: String, frame: float) -> Dictionary:
	var result := {"position": [0, 0], "rotation": 0.0}
	var best := -1
	var next := {}
	var first := {}
	for key in clip.get("tracks", {}).get(id, []):
		if int(key.frame) <= frame and int(key.frame) > best:
			best = int(key.frame)
			result = key.duplicate(true)
		elif int(key.frame) > frame and (next.is_empty() or int(key.frame) < int(next.frame)):
			next = key
		if int(key.frame) == 0: first = key
	var interpolation := str(clip.get("interpolation", "step"))
	if best < 0 or is_equal_approx(frame, float(best)):
		return result
	var end_frame := float(next.get("frame", 0))
	if next.is_empty() and clip.get("loop", false) and not first.is_empty():
		next = first
		end_frame = float(clip.frames)
	if next.is_empty(): return result
	var continuous: bool = end_frame < float(clip.frames) and (next.get("rotation_spin", false) == true
		or clip.get("rotation_interpolation", "shortest") == "continuous")
	if interpolation == "step" and not continuous: return result
	var weight := clampf((frame - best) / (end_frame - best), 0.0, 1.0)
	if interpolation == "smooth": weight = smoothstep(0.0, 1.0, weight)
	if result.has("rotation") or next.has("rotation"):
		var start := float(result.get("rotation", 0))
		var end := float(next.get("rotation", 0))
		if continuous:
			result.rotation = lerpf(start, end, weight)
			if next.get("rotation_spin", false): result.rotation_spin = true
		else:
			result.rotation = rad_to_deg(lerp_angle(deg_to_rad(start), deg_to_rad(end), weight))
	if interpolation == "step": return result
	if result.has("position") or next.has("position"):
		var start := vec(result.get("position", [0, 0]))
		var end := vec(next.get("position", [0, 0]))
		var point := start.lerp(end, weight)
		result.position = [point.x, point.y]
	if result.has("bend_turns") or next.has("bend_turns"):
		var start: Dictionary = result.get("bend_turns", {})
		var end: Dictionary = next.get("bend_turns", {})
		var turns := {}
		for segment in start.merged(end):
			var angle := lerpf(float(start.get(segment, 0.0)), float(end.get(segment, 0.0)), weight)
			if not is_zero_approx(angle): turns[segment] = angle
		result.bend_turns = turns
	if result.has("mesh_offsets") or next.has("mesh_offsets"):
		var start: Dictionary = result.get("mesh_offsets", {})
		var end: Dictionary = next.get("mesh_offsets", {})
		var offsets := {}
		for vertex in start.merged(end):
			var offset := vec(start.get(vertex, [0, 0])).lerp(vec(end.get(vertex, [0, 0])), weight)
			if not offset.is_zero_approx(): offsets[vertex] = [offset.x, offset.y]
		result.mesh_offsets = offsets
	return result

static func set_key(clip: Dictionary, id: String, frame: int, value: Dictionary) -> void:
	if not clip.tracks.has(id):
		clip.tracks[id] = []
	var keys: Array = clip.tracks[id]
	for i in range(keys.size() - 1, -1, -1):
		if int(keys[i].frame) == frame:
			keys.remove_at(i)
	var key := value.duplicate(true)
	key.frame = frame
	keys.append(key)
	keys.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.frame) < int(b.frame))

static func layered_pose(clip: Dictionary, id: String, frame: float, overlay: Dictionary = {}, overlay_frame: float = 0.0, layers: Array = []) -> Dictionary:
	var result := pose(clip, id, frame)
	if not overlay.get("tracks", {}).get(id, []).is_empty(): result = pose(overlay, id, overlay_frame)
	for layer in layers:
		if layer.clip.get("tracks", {}).get(id, []).is_empty(): continue
		var sampled := pose(layer.clip, id, float(layer.frame))
		if layer.get("merge_pose", false) or layer.clip.get("merge_pose", false):
			if sampled.has("frame"): result.merge(sampled, true)
		else:
			result = sampled
	return result

static func transforms(model: Dictionary, clip: Dictionary, frame: float, overlay: Dictionary = {}, overlay_frame: float = 0.0, layers: Array = [], offsets: Dictionary = {}, bends: Dictionary = {}) -> Dictionary:
	var result := {}
	var pending: Array = model.get("parts", []).duplicate()
	for _pass in range(pending.size() + 1):
		for i in range(pending.size() - 1, -1, -1):
			var p: Dictionary = pending[i]
			if not str(p.parent).is_empty() and not result.has(p.parent):
				continue
			var sampled := layered_pose(clip, p.id, frame, overlay, overlay_frame, layers)
			var travel := vec(p.position) + vec(sampled.get("position", [0, 0]))
			if p.get("lock_bone_length", false) and not str(p.parent).is_empty():
				var rest := vec(p.position)
				travel = travel.normalized() * rest.length() if not travel.is_zero_approx() else rest
			var radians := rotation_radians(p, sampled, float(offsets.get(p.id, 0)))
			var anchor := rotation_anchor(p)
			if bends.has(p.parent):
				var bend: Dictionary = bends[p.parent]
				var tangent := Glue.tangent(travel, bend)
				radians += tangent
				anchor = anchor.rotated(tangent)
				travel = Glue.deform(travel, bend)
			travel += anchor - rotation_pivot(p).rotated(radians)
			var local := Transform2D(radians, travel)
			result[p.id] = result.get(p.parent, Transform2D.IDENTITY) * local
			pending.remove_at(i)
	var weight := contact_weight(clip.get("foot_contact", []), frame)
	if weight > 0.0:
		var roles := {}
		for part in model.get("parts", []):
			roles[str(part.get("role", part.id))] = part.id
		var rest := transforms(model, {}, 0)
		for side in ["l", "r"]:
			var ids := [str(roles.get("leg_" + side, "")), str(roles.get("shin_" + side, "")), str(roles.get("foot_" + side, ""))]
			plant_foot(model, result, rest, ids, weight, -1.0 if side == "l" else 1.0)
	return result

static func visible_with_parent(model: Dictionary, part_data: Dictionary, clip: Dictionary, frame: float,
		overlay: Dictionary = {}, overlay_frame: float = 0.0, layers: Array = []) -> bool:
	var current := part_data
	for _i in model.get("parts", []).size():
		if not current.visible or not layered_pose(clip, current.id, frame, overlay, overlay_frame, layers).get("visible", true):
			return false
		if not current.get("inherit_visibility", false) or str(current.parent).is_empty(): return true
		current = find_part(model, current.parent)
		if current.is_empty(): return false
	return false

static func contact_weight(ranges: Variant, frame: float) -> float:
	if not ranges is Array: return 0.0
	for span in ranges:
		if not valid_vector(span) or frame < float(span[0]) or frame > float(span[1]): continue
		return minf(smoothstep(float(span[0]), float(span[0]) + 0.6, frame),
			1.0 - smoothstep(float(span[1]) - 0.6, float(span[1]), frame))
	return 0.0

static func plant_foot(model: Dictionary, result: Dictionary, rest: Dictionary, ids: Array, weight: float, side: float) -> void:
	if not result.has(ids[2]): return
	var target: Transform2D = rest[ids[2]]
	place_limb(model, result, ids, target.origin, target.get_rotation(), weight, side)

static func place_limb(model: Dictionary, result: Dictionary, ids: Array,
		target: Vector2, target_rotation: float, weight: float, side: float) -> void:
	var thigh: String = ids[0]
	var shin: String = ids[1]
	var foot: String = ids[2]
	if not result.has(thigh) or not result.has(shin) or not result.has(foot): return
	if find_part(model, shin).parent != thigh or find_part(model, foot).parent != shin: return
	var hip: Vector2 = result[thigh].origin
	var knee: Vector2 = result[shin].origin
	var ankle: Vector2 = result[foot].origin
	var upper := hip.distance_to(knee)
	var lower := knee.distance_to(ankle)
	if upper < 0.01 or lower < 0.01: return
	var aim: Vector2 = ankle.lerp(target, weight) - hip
	var direction := aim.normalized() if not aim.is_zero_approx() else Vector2.DOWN
	var distance := clampf(aim.length(), absf(upper - lower) + 0.001, upper + lower - 0.001)
	var along := (upper * upper - lower * lower + distance * distance) / (2.0 * distance)
	var bend := sqrt(maxf(0.0, upper * upper - along * along))
	var perpendicular := Vector2(direction.y, -direction.x)
	var adjusted_knee := hip + direction * along + perpendicular * side * bend
	var goal := hip + direction * distance
	var foot_angle: float = result[foot].get_rotation()
	var thigh_turn := (knee - hip).angle_to(adjusted_knee - hip)
	var shin_turn := (ankle - knee).angle_to(goal - adjusted_knee)
	# Blend the joint rotations themselves so a different knee bend cannot snap on contact.
	rotate_branch(model, result, thigh, thigh_turn * weight)
	rotate_branch(model, result, shin, wrapf(shin_turn - thigh_turn, -PI, PI) * weight)
	var upright: float = lerp_angle(foot_angle, target_rotation, weight)
	rotate_branch(model, result, foot, wrapf(upright - result[foot].get_rotation(), -PI, PI))

static func rotate_branch(model: Dictionary, result: Dictionary, id: String, angle: float) -> void:
	var pivot: Vector2 = result[id].origin
	var delta := Transform2D(angle, pivot - pivot.rotated(angle))
	var affected := {id: true}
	result[id] = delta * result[id]
	for _pass in model.parts.size():
		var changed := false
		for part in model.parts:
			if affected.has(part.parent) and not affected.has(part.id) and result.has(part.id):
				result[part.id] = delta * result[part.id]
				affected[part.id] = true
				changed = true
		if not changed: break

static func validate(model: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	if int(model.get("format_version", 0)) != FORMAT_VERSION:
		errors.append("不支持的工程格式版本：%s" % model.get("format_version", "缺失"))
	if not safe_id(str(model.get("id", ""))) or str(model.get("name", "")).strip_edges().is_empty():
		errors.append("角色缺少 ID 或名称")
	if not model.get("id") is String or not model.get("name") is String: errors.append("角色 ID 与名称必须为文本")
	if not model.get("parts") is Array or not model.get("actions") is Array:
		errors.append("parts 和 actions 必须为数组")
		return errors
	if not model.get("bindings") is Array or not model.get("game") is Dictionary or not model.get("desktop") is Dictionary or not model.get("palette") is Array:
		errors.append("缺少控制、模式配置或色板")
		return errors
	if model.has("rig") and (not model.rig is String or model.rig.length() > 64):
		errors.append("骨骼模板标识无效")
	if not model.game.get("speed") is float and not model.game.get("speed") is int:
		errors.append("游戏移动速度无效")
	if not model.game.get("collision_radius") is float and not model.game.get("collision_radius") is int:
		errors.append("游戏碰撞半径无效")
	if not model.desktop.has_all(["scale", "always_on_top", "wander"]):
		errors.append("桌宠配置字段缺失")
	elif not numeric(model.desktop.scale) or float(model.desktop.scale) < 1 or float(model.desktop.scale) > 8 or not model.desktop.always_on_top is bool or not model.desktop.wander is bool:
		errors.append("桌宠配置参数无效")
	if numeric(model.game.get("speed")) and (float(model.game.speed) < 0 or float(model.game.speed) > 4096): errors.append("移动速度超出范围")
	if numeric(model.game.get("collision_radius")) and (float(model.game.collision_radius) < 1 or float(model.game.collision_radius) > 256): errors.append("碰撞半径超出范围")
	if model.game.has("collision") and not valid_game_collision(model.game.collision): errors.append("游戏碰撞体设置无效")
	if model.game.has("visual_scale"):
		if not numeric(model.game.visual_scale): errors.append("游戏显示倍率无效")
		elif float(model.game.visual_scale) < 0.1 or float(model.game.visual_scale) > 8: errors.append("游戏显示倍率超出范围")
	for entry in [["role", GameSetup.ROLES], ["input_preset", GameSetup.INPUTS], ["sampling", GameSetup.SAMPLING]]:
		if model.game.has(entry[0]) and not entry[1].has(model.game[entry[0]]): errors.append("游戏设置无效：" + entry[0])
	if not model.game.get("autoplay", "") is String: errors.append("默认动作无效")
	for color in model.palette:
		if not color is String or not color.length() in [6, 8] or not color.is_valid_hex_number(false): errors.append("色板颜色无效")
	if model.parts.size() > 256 or model.actions.size() > 256:
		errors.append("角色部件或动作过多")
	var ids := {}
	for p in model.parts:
		if not p is Dictionary or not p.has_all(["id", "name", "parent", "position", "pivot", "rotation", "z", "visible", "asset"]):
			errors.append("部件字段不完整")
			continue
		if ids.has(p.id):
			errors.append("部件 ID 重复：%s" % p.id)
		if not p.id is String or not safe_id(str(p.id)) or not p.name is String or not p.parent is String or not p.visible is bool or not numeric(p.rotation) or not numeric(p.z): errors.append("部件字段类型无效")
		if p.has("kind") and p.kind not in ["part", "joint"]: errors.append("部件类型无效")
		if not p.get("locked", false) is bool: errors.append("图层锁定状态无效")
		if p.has("appearance") and (p.get("kind", "part") == "joint" or not LayerStyle.valid(p.appearance)):
			errors.append("图层样式无效：%s" % p.id)
		if p.has("role") and (not p.role is String or p.role.length() > 64):
			errors.append("部件骨骼角色无效：%s" % p.id)
		if p.has("role") and p.role is String and not p.role.is_empty() and not safe_id(str(p.role)):
			errors.append("部件骨骼角色只能使用字母、数字、下划线与连字符：%s" % p.id)
		if not p.get("lock_bone_length", false) is bool: errors.append("骨长约束无效")
		if not p.get("physics_pinned", false) is bool or not p.get("inherit_visibility", false) is bool:
			errors.append("部件贴合或显隐绑定无效")
		var limits = p.get("rotation_limit", [])
		if not limits is Array or (not limits.is_empty() and (not valid_vector(limits) or limits[0] > limits[1])):
			errors.append("关节角度范围无效")
		var spring = p.get("spring", {})
		if not spring is Dictionary or not spring.get("enabled", false) is bool or not spring.get("bend", false) is bool:
			errors.append("摆动设置无效")
		else:
			for key in ["limit", "stiffness", "damping", "weight", "axis_angle", "pin", "angular_weight"]:
				if spring.has(key) and not numeric(spring[key]): errors.append("摆动参数无效")
			if numeric(spring.get("angular_weight", 1.0)) and (spring.get("angular_weight", 1.0) < 0.0 or spring.get("angular_weight", 1.0) > 1.0):
				errors.append("旋转响应超出范围")
			var segments = spring.get("segments", 1)
			if not numeric(segments) or segments < 1 or segments > 8 or floorf(segments) != segments: errors.append("柔性链节数无效")
			var lag = spring.get("lag", 0.55)
			if not numeric(lag) or lag < 0.0 or lag > 1.0: errors.append("柔性链末端延迟无效")
			if spring.has("sections"):
				if not valid_sections(spring.sections, segments): errors.append("物理分段无效")
			if spring.has("path") and not valid_physics_path(spring.path): errors.append("物理轨迹无效")
		ids[p.id] = p
		for field in ["position", "pivot"]:
			if not valid_vector(p[field]):
				errors.append("部件坐标无效：%s" % p.id)
		for field in ["rotation_pivot", "rotation_anchor"]:
			if p.has(field) and not valid_vector(p[field]): errors.append("旋转圆心坐标无效：%s" % p.id)
		if not safe_path(str(p.asset)):
			errors.append("素材路径必须为安全相对路径")
		if p.has("mask") and (not p.mask is String or not safe_path(p.mask) or p.get("kind", "part") == "joint"):
			errors.append("图层蒙版素材无效")
	for p in model.parts:
		if not p is Dictionary or not p.has_all(["id", "parent"]):
			continue
		if p.has("mesh"):
			if not ArtMesh.valid(p.mesh) or p.get("kind", "part") == "joint":
				errors.append("部件网格无效：%s" % p.id)
			elif not p.mesh.target.is_empty():
				var target: Dictionary = ids.get(p.mesh.target, {})
				if target.is_empty() or target.get("kind", "part") == "joint" or ArtMesh.target_cycle(ids, str(p.id), p.mesh.target):
					errors.append("胶水目标不存在或形成循环：%s" % p.id)
		var seen := {p.id: true}
		var parent: String = str(p.parent)
		while not parent.is_empty():
			if seen.has(parent) or not ids.has(parent):
				errors.append("部件层级存在循环或缺少父节点：%s" % p.id)
				break
			seen[parent] = true
			parent = str(find_part(model, parent).get("parent", ""))
	var references: Variant = model.get("references", [])
	if not references is Array or references.size() > 16:
		errors.append("参考图层列表无效或超过 16 张")
	else:
		var reference_ids := {}
		for reference in references:
			if not reference is Dictionary or not reference.has_all(["id", "name", "asset", "position", "width", "opacity", "visible"]):
				errors.append("参考图层字段不完整")
				continue
			if not reference.id is String or not safe_id(reference.id) or ids.has(reference.id) or reference_ids.has(reference.id):
				errors.append("参考图层 ID 无效或重复")
			reference_ids[reference.id] = true
			if not reference.name is String or not reference.asset is String or not safe_path(reference.asset) or not reference.visible is bool:
				errors.append("参考图层名称、素材或可见性无效")
			if not valid_vector(reference.position) or not LayerStyle.number_in(reference.width, 0.001, 32768.0) \
					or not LayerStyle.number_in(reference.opacity, 0.0, 1.0):
				errors.append("参考图层位置、宽度或不透明度无效")
	var action_ids := {}
	for clip in model.actions:
		if not clip is Dictionary or not clip.has_all(["id", "name", "frames", "fps", "loop", "overlay", "tracks"]):
			errors.append("动作字段不完整")
			continue
		if not numeric(clip.frames) or not numeric(clip.fps) or not clip.name is String or not clip.id is String or not clip.loop is bool or not clip.overlay is bool:
			errors.append("动作字段类型无效")
			continue
		if action_ids.has(clip.id) or int(clip.frames) < 1 or int(clip.frames) > 240 or float(clip.fps) <= 0 or float(clip.fps) > 120:
			errors.append("动作 ID、长度或帧率无效")
		action_ids[clip.id] = true
		if clip.has("priority") and (not numeric(clip.priority) or float(clip.priority) < -100 or float(clip.priority) > 100): errors.append("动作优先级无效")
		if clip.get("conflict", "replace") not in ["replace", "reject"]: errors.append("动作冲突规则无效")
		if clip.get("interpolation", "step") not in ["step", "linear", "smooth"]: errors.append("关键帧插值方式无效")
		if clip.get("rotation_interpolation", "shortest") not in ["shortest", "continuous"]: errors.append("旋转插值方式无效")
		if not clip.get("lock_movement", false) is bool: errors.append("动作移动锁定无效")
		if clip.has("game_motion"):
			var motion: Variant = clip.game_motion
			if not motion is Dictionary or not motion.get("enabled", false) is bool:
				errors.append("动作轨迹无效")
			else:
				for field in ["x", "y"]:
					if not LayerStyle.number_in(motion.get(field, 0.0), -4096.0, 4096.0): errors.append("动作轨迹位移无效：" + field)
				if not LayerStyle.number_in(motion.get("height", 0.0), 0.0, 4096.0): errors.append("动作轨迹高度无效")
				if not LayerStyle.number_in(motion.get("time", 1.0), 0.01, 1.0): errors.append("动作轨迹时间无效")
				if not GameSetup.HEADINGS.has(motion.get("heading", "world")) or not GameSetup.CURVES.has(motion.get("curve", "linear")):
					errors.append("动作轨迹方向或速度曲线无效")
		if not clip.get("merge_pose", false) is bool: errors.append("动作叠加属性无效")
		var effects = clip.get("effects", [])
		if not effects is Array or effects.size() > 64:
			errors.append("动作特效无效")
		else:
			for cue in effects:
				if not cue is Dictionary or not cue.has_all(["frame", "preset"]) or not numeric(cue.frame):
					errors.append("特效字段无效")
					continue
				if cue.frame < 0 or cue.frame >= clip.frames or not cue.preset is String:
					errors.append("特效帧或类型无效")
				if cue.has("part") and (not cue.part is String or (not cue.part.is_empty() and not ids.has(cue.part))):
					errors.append("特效挂点无效")
				if cue.has("size") and (not numeric(cue.size) or cue.size < 0.5 or cue.size > 3):
					errors.append("特效大小无效")
				var offset = cue.get("offset", [0, 0])
				if not valid_vector(offset) or absf(offset[0]) > 256 or absf(offset[1]) > 256:
					errors.append("特效偏移无效")
				var spread = cue.get("spread", 1)
				var density = cue.get("density", 1)
				if not numeric(spread) or spread < 0 or spread > 3 or not numeric(density) or density < 1 or density > 24:
					errors.append("特效扩散或密度无效")
				if cue.get("placement", "anchor") not in ["anchor", "fixed"] or cue.get("pattern", "preset") not in ["preset", "burst", "point"]:
					errors.append("特效位置模式或形态无效")
		var contacts = clip.get("foot_contact", [])
		if not contacts is Array or contacts.size() > clip.frames:
			errors.append("脚部接触帧无效")
		else:
			for span in contacts:
				if not valid_vector(span) or span[0] < 0 or span[1] >= clip.frames or span[0] >= span[1]:
					errors.append("脚部接触范围无效")
		if not clip.tracks is Dictionary:
			errors.append("动作轨道必须为对象")
			continue
		for id in clip.tracks:
			if not ids.has(id):
				errors.append("动作引用不存在的部件：%s" % id)
			if not clip.tracks[id] is Array:
				errors.append("动作关键帧必须为数组")
				continue
			var frames := {}
			for key in clip.tracks[id]:
				if not key is Dictionary or not key.has("frame"):
					errors.append("关键帧字段无效")
					continue
				if not numeric(key.frame):
					errors.append("关键帧编号必须为数值")
					continue
				if int(key.frame) < 0 or int(key.frame) >= int(clip.frames) or frames.has(int(key.frame)):
					errors.append("关键帧超出动作长度或重复")
				frames[int(key.frame)] = true
				if key.has("position") and not valid_vector(key.position): errors.append("关键帧位置无效")
				if key.has("rotation") and not numeric(key.rotation): errors.append("关键帧旋转无效")
				if key.has("rotation_spin") and not key.rotation_spin is bool: errors.append("关键帧连续旋转设置无效")
				if key.has("visible") and not key.visible is bool: errors.append("关键帧可见性无效")
				if key.has("asset") and not safe_path(str(key.asset)): errors.append("关键帧图片路径越界")
				if key.has("image_pivot") and not valid_vector(key.image_pivot): errors.append("关键帧图片锚点无效")
				if key.has("bend_turns"):
					var part_data: Dictionary = ids.get(id, {})
					var spring: Variant = part_data.get("spring", {})
					var sections: Variant = spring.get("sections", []) if spring is Dictionary else []
					if not sections is Array or not valid_bend_turns(key.bend_turns, sections.size()): errors.append("关键帧弯曲无效：%s" % id)
				if key.has("mesh_offsets"):
					var part_data: Dictionary = ids.get(id, {})
					var mesh: Variant = part_data.get("mesh")
					if not ArtMesh.valid(mesh) or not ArtMesh.valid_points(key.mesh_offsets, ArtMesh.grid(mesh).uv.size(), -2.0, 2.0):
						errors.append("关键帧网格偏移无效：%s" % id)
	for b in model.bindings:
		if not b is Dictionary or not b.has_all(["key", "gesture", "command"]):
			errors.append("控制绑定字段不完整")
			continue
		if not b.key is String or not b.gesture is String or not b.command is String:
			errors.append("控制绑定字段类型无效")
			continue
		if not b.gesture in ["tap", "hold", "long", "double"]: errors.append("不支持的输入手势")
		if not b.command in ["move_left", "move_right", "move_up", "move_down"] and not action_ids.has(b.command):
			errors.append("控制引用不存在的动作：" + str(b.command))
	return errors

static func valid_sections(value: Variant, count: Variant) -> bool:
	if not value is Array or value.size() < 2 or value.size() > 8 or value.size() != count: return false
	var previous := 0.0
	for section in value:
		if not section is Dictionary or not numeric(section.get("end")) or not numeric(section.get("turn")): return false
		if not numeric(section.get("motion_weight", 1.0)) or section.get("motion_weight", 1.0) < 0.0 or section.get("motion_weight", 1.0) > 1.0: return false
		if not numeric(section.get("motion_limit", 90.0)) or section.get("motion_limit", 90.0) < 0.0 or section.get("motion_limit", 90.0) > 90.0: return false
		var boundary := float(section.end)
		if boundary - previous < Glue.MIN_SECTION - 0.000001 or boundary > 1.0 or absf(section.turn) > 58.0: return false
		previous = boundary
	return is_equal_approx(previous, 1.0)

static func valid_bend_turns(turns: Variant, count: int) -> bool:
	if not turns is Dictionary or turns.size() > count: return false
	for index in turns:
		if not index is String or not index.is_valid_int() or str(int(index)) != index or int(index) < 0 or int(index) >= count: return false
		if not numeric(turns[index]) or absf(turns[index]) > 116.0: return false
	return true

static func valid_physics_path(value: Variant) -> bool:
	if not value is Array or value.size() < 2 or value.size() > Glue.MAX_PATH_POINTS: return false
	var points := PackedVector2Array()
	for pair in value:
		if not valid_vector(pair): return false
		var point := vec(pair)
		if point != point.clamp(Vector2.ZERO, Vector2.ONE): return false
		if not points.is_empty() and points[-1].distance_squared_to(point) < 0.000001: return false
		for i in range(1, points.size() - 1):
			if Geometry2D.segment_intersects_segment(points[i - 1], points[i], points[-1], point) != null: return false
		points.append(point)
	return true

static func valid_game_collision(data: Variant) -> bool:
	if not data is Dictionary or not GameSetup.COLLISION_SHAPES.has(data.get("shape", "circle")): return false
	var offset: Variant = data.get("offset", [0, 0])
	if not valid_vector(offset) or maxf(absf(float(offset[0])), absf(float(offset[1]))) > 512.0: return false
	if data.has("size"):
		if not valid_vector(data.size): return false
		if not LayerStyle.number_in(data.size[0], 1.0, 512.0) or not LayerStyle.number_in(data.size[1], 1.0, 512.0): return false
	if data.has("points"):
		if not data.points is Array or data.points.size() > GameSetup.MAX_COLLISION_VERTICES: return false
		for point in data.points:
			if not valid_vector(point): return false
		if not GameSetup.valid_polygon(GameSetup.polygon_points(data.points)): return false
	return true

static func valid_vector(value: Variant) -> bool:
	if not value is Array or value.size() != 2: return false
	return numeric(value[0]) and numeric(value[1])

static func numeric(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))

static func safe_id(id: String) -> bool:
	if id.is_empty() or id.length() > 128: return false
	for ch in id:
		if not ch.to_lower() in "abcdefghijklmnopqrstuvwxyz0123456789_-": return false
	return true

static func safe_path(path: String) -> bool:
	return not path.is_empty() and not path.is_absolute_path() and not path.contains("..") and not path.contains(":") and not path.contains("\\") and path.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp"]
