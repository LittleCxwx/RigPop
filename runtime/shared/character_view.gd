extends Node2D

const Character = preload("res://core/character.gd")
const Effects = preload("res://runtime/shared/pixel_effects.gd")
const Secondary = preload("res://runtime/shared/secondary_motion.gd")
const Glue = preload("res://core/accessory_glue.gd")

var model: Dictionary = {}
var textures: Dictionary = {}
var action_id := "idle"
var frame := 0.0
var overlay_id := ""
var overlay_frame := 0
var layers: Array = []
var mirrored := false
var playing := false
var clock := 0.0
var show_effects := true
var secondary := Secondary.new()
var drawn_effects: Array[Dictionary] = []
var live_effects: Array[Dictionary] = []
var bends := {}

func _process(delta: float) -> void:
	if playing:
		clock += delta
		var clip := Character.find_action(model, action_id)
		if not clip.is_empty():
			frame = sample_frame(clip, clock, clip.loop)
		refresh_motion(delta, Vector2.ZERO)

static func sample_frame(clip: Dictionary, time: float, loop: bool = true) -> float:
	var count := float(clip.get("frames", 1))
	var value := time * float(clip.get("fps", 8))
	return fposmod(value, count) if loop else clampf(value, 0.0, count - 0.0001)

func pose_transforms() -> Dictionary:
	var angles := secondary.angles.duplicate()
	bends.clear()
	var clip := Character.find_action(model, action_id)
	var overlay := Character.find_action(model, overlay_id)
	for part in model.get("parts", []):
		var spring: Dictionary = part.get("spring", {})
		if not spring.get("enabled", false) or not spring.get("bend", false) or part.get("physics_pinned", false):
			continue
		var swing := float(angles.get(part.id, 0))
		angles.erase(part.id)
		var sample := Character.layered_pose(clip, part.id, frame, overlay, overlay_frame, layers)
		var texture: Texture2D = textures.get(str(sample.get("asset", part.asset)))
		if texture == null: continue
		var rect := Rect2(-Character.vec(part.pivot), texture.get_size())
		var bend := Glue.profile(rect, float(spring.get("axis_angle", 90.0)), maxf(0, float(spring.get("pin", 0))), swing)
		if not bend.is_empty(): bends[part.id] = bend
	if absf(secondary.drag_angle) >= 0.02:
		for part in model.get("parts", []):
			if str(part.parent).is_empty(): angles[part.id] = secondary.drag_angle
	return Character.transforms(model, clip, frame, overlay, overlay_frame, layers, angles, bends)

func art_outline(part: Dictionary, used: Rect2) -> PackedVector2Array:
	var rect := Rect2(used.position - Character.vec(part.pivot), used.size)
	var bend: Dictionary = bends.get(part.id, {})
	if bend.is_empty(): return Glue.corners(rect)
	var points := PackedVector2Array()
	for strip in Glue.strips(rect, bend):
		for point in strip: points.append(Glue.deform(point, bend))
	return points

func trigger_effect(cue: Dictionary) -> void:
	if not Effects.DURATIONS.has(cue.get("preset", "")): return
	if live_effects.size() >= 6: live_effects.pop_front()
	live_effects.append({"cue": cue, "age": 0.0})

func refresh_motion(delta: float, movement: Vector2, drag_speed_x: float = 0.0) -> void:
	var clip := Character.find_action(model, action_id)
	var anchors := Character.transforms(model, clip, frame, Character.find_action(model, overlay_id), overlay_frame, layers)
	secondary.advance(model, delta, movement, drag_speed_x, -1.0 if mirrored else 1.0, anchors)
	for i in range(live_effects.size() - 1, -1, -1):
		var effect := live_effects[i]
		effect.age += delta
		if effect.age >= Effects.DURATIONS[effect.cue.preset]: live_effects.remove_at(i)
	refresh_effects()

func refresh_effects() -> void:
	drawn_effects.clear()
	if show_effects:
		var clip := Character.find_action(model, action_id)
		var has_cues: bool = not live_effects.is_empty() or not clip.get("effects", []).is_empty()
		for layer in layers:
			has_cues = has_cues or (not layer.get("merge_pose", false) and not layer.clip.get("effects", []).is_empty())
		if has_cues:
			var transforms := pose_transforms()
			drawn_effects = Effects.sample(clip, frame, transforms, mirrored)
			for layer in layers:
				if not layer.get("merge_pose", false):
					drawn_effects.append_array(Effects.sample(layer.clip, float(layer.frame), transforms, mirrored))
			for effect in live_effects:
				Effects.sample_cue(drawn_effects, effect.cue, effect.age, transforms, mirrored)
	queue_redraw()

func draw_effects(back: bool) -> void:
	for cell in drawn_effects:
		if cell.back == back: draw_rect(cell.box, cell.color)

func draw_art(texture: Texture2D, part: Dictionary) -> void:
	var pivot := Character.vec(part.pivot)
	var bend: Dictionary = bends.get(part.id, {})
	if bend.is_empty():
		draw_texture(texture, -pivot)
		return
	var dimensions := texture.get_size()
	for strip in Glue.strips(Rect2(-pivot, dimensions), bend):
		var positions := PackedVector2Array()
		var uvs := PackedVector2Array()
		for point in strip:
			positions.append(Glue.deform(point, bend))
			uvs.append((point + pivot) / dimensions)
		draw_polygon(positions, PackedColorArray([Color.WHITE]), uvs, texture)

func _draw() -> void:
	var smooth: bool = model.get("modules", {}).get("rigpop.art", {}).get("texture_filter", "nearest") == "linear"
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if smooth else CanvasItem.TEXTURE_FILTER_NEAREST
	var clip := Character.find_action(model, action_id)
	var overlay := Character.find_action(model, overlay_id)
	var transforms := pose_transforms()
	draw_effects(true)
	var parts: Array = model.get("parts", []).duplicate()
	parts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.z) < int(b.z))
	for p in parts:
		var pose := Character.layered_pose(clip, p.id, frame, overlay, overlay_frame, layers)
		var asset: String = str(pose.get("asset", p.asset))
		if not textures.has(asset) or not transforms.has(p.id) or not Character.visible_with_parent(model, p, clip, frame, overlay, overlay_frame, layers):
			continue
		var t: Transform2D = transforms[p.id]
		if mirrored:
			t = Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2.ZERO) * t
		draw_set_transform_matrix(t)
		draw_art(textures[asset], p)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	draw_effects(false)
