extends RefCounted

const Character = preload("res://core/character.gd")
const MODULE := "rigpop.desktop_states"
const COMMAND_PREFIX := "state:"
const FX_MODULE := "rigpop.desktop_effects"
const FX_PREFIX := "effect:"
const TYPING_MODULE := "rigpop.desktop_typing"
const FALLBACK_MOVEMENT := {"A": "move_left", "D": "move_right", "W": "move_up", "S": "move_down"}
const ACTION_LIMIT := 5.0
const MAX_STATES := 32

static func state(title: String = "原始", key: String = "", clip: String = "",
		overlay: bool = true, locked: bool = false, variants: Dictionary = {}, lock_jump: bool = false) -> Dictionary:
	return {"name": title, "key": key, "clip": clip, "overlay": overlay,
		"lock_movement": locked, "lock_jump": lock_jump, "variants": variants.duplicate(),
		"disabled_actions": [], "allow_effects": true, "allow_interaction": true}

static func read(model: Dictionary) -> Array:
	var module = model.get("modules", {}).get(MODULE, {})
	var source = module.get("states", []) if module is Dictionary else []
	var items := []
	if source is Array:
		for item in source.slice(0, MAX_STATES):
			if not item is Dictionary: continue
			var variants = item.get("variants", {})
			var clip := str(item.get("clip", ""))
			var entry := state(str(item.get("name", "状态")), str(item.get("key", "")), clip,
				bool(item.get("overlay", true)), bool(item.get("lock_movement", false)),
				variants if variants is Dictionary else {}, bool(item.get("lock_jump", clip == "seated")))
			if item.get("disabled_actions") is Array:
				for id in item.disabled_actions:
					if id is String and not id in entry.disabled_actions: entry.disabled_actions.append(id)
			entry.allow_effects = bool(item.get("allow_effects", true))
			entry.allow_interaction = bool(item.get("allow_interaction", true))
			items.append(entry)
	return [state()] if items.is_empty() else items

static func resolve(model: Dictionary, selected: Dictionary, action: String) -> String:
	var replacement := str(selected.get("variants", {}).get(action, ""))
	return replacement if not Character.find_action(model, replacement).is_empty() else action

static func is_jump(action: String) -> bool:
	return action == "jump" or action.begins_with("jump_")

static func allows_action(selected: Dictionary, command: String, resolved: String) -> bool:
	var blocked: Array = selected.get("disabled_actions", [])
	if command in blocked or resolved in blocked: return false
	return not (selected.get("lock_jump", false) and (is_jump(command) or is_jump(resolved)))

static func effects(model: Dictionary) -> Array:
	var stored = model.get("modules", {}).get(FX_MODULE)
	if stored is Array:
		var result := []
		for item in stored:
			if not item is Dictionary or not item.get("preset", "") in ["spark", "heart", "dust"]: continue
			var scale = item.get("size", 1.0)
			var entry: Dictionary = item.duplicate(true)
			entry.name = str(item.get("name", item.preset))
			entry.key = str(item.get("key", ""))
			entry.part = str(item.get("part", ""))
			entry.color = str(item.get("color", ""))
			entry.size = clampf(float(scale), 0.5, 3.0) if Character.numeric(scale) else 1.0
			entry.offset = item.offset if Character.valid_vector(item.get("offset")) else [0, 0]
			if not Character.numeric(item.get("spread", 1)): entry.erase("spread")
			if not Character.numeric(item.get("density", 1)): entry.erase("density")
			result.append(entry)
		return result
	if not Character.find_action(model, "jump_happy").is_empty() and not Character.find_part(model, "head").is_empty():
		var used := {}
		for item in model.get("bindings", []) + read(model):
			used[str(item.get("key", "")).to_upper()] = true
		var defaults := [
			{"name": "像素闪星", "key": "5", "preset": "spark", "part": "head", "size": 1.55,
				"offset": [34, -23], "density": 5, "spread": 1.15, "pattern": "burst", "color": "3be2ed"},
			{"name": "像素爱心", "key": "6", "preset": "heart", "part": "head", "size": 1.15,
				"offset": [-25, -13], "density": 3, "spread": 1.15, "color": "f05b92"},
			{"name": "落地尘粒", "key": "7", "preset": "dust", "part": "", "size": 1.15,
				"offset": [0, 2], "density": 18, "spread": 1.15, "color": "b8a092"},
		]
		return defaults.filter(func(item: Dictionary) -> bool: return not used.has(item.key))
	return []

static func key_error(items: Array, bindings: Array) -> String:
	var used := FALLBACK_MOVEMENT.duplicate()
	for binding in bindings:
		used[str(binding.key).to_upper()] = true
	for item in items:
		var key := str(item.key).strip_edges()
		if key.is_empty(): continue
		var code := OS.find_keycode_from_string(key)
		if code == KEY_NONE or code in [KEY_ESCAPE, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
			return "「%s」的切换键无效，请输入单个键名，例如 2 或 F6。" % item.name
		item.key = OS.get_keycode_string(code)
		var canonical := str(item.key).to_upper()
		if used.has(canonical):
			return "切换键 %s 已占用，请为「%s」换一个键。" % [item.key, item.name]
		used[canonical] = true
	return ""

static func pose_frame(clip: Dictionary, elapsed: float) -> int:
	var count := maxi(1, int(clip.get("frames", 1)))
	return int(elapsed * float(clip.get("fps", 8))) % count if clip.get("loop", false) else count - 1
