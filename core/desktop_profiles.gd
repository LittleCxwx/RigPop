extends RefCounted

const Character = preload("res://core/character.gd")
const MODULE := "rigpop.desktop_profiles"
const LABELS := {"normal": "普通桌宠", "masked": "通用键盘", "wasd": "游戏键盘 · WASD",
	"custom": "自定义键盘", "tablet": "绘画数位板"}
const LIMIT := 8

static func profile(kind: String, hands: Array = ["hand_l", "hand_r"]) -> Dictionary:
	return {"kind": kind, "name": LABELS[kind], "hands": hands.duplicate(),
		"keys": [["W"], ["A", "S", "D"]] if kind == "wasd" else [["Q", "W", "E"], ["A", "S", "D"]]}

static func chain(model: Dictionary, hand: String) -> Array:
	var part := Character.find_part(model, hand)
	var middle := Character.find_part(model, str(part.get("parent", "")))
	var upper := Character.find_part(model, str(middle.get("parent", "")))
	if upper.is_empty() or Character.vec(part.position).is_zero_approx() or Character.vec(middle.position).is_zero_approx(): return []
	return [upper.id, middle.id, part.id]

static func hands_for(model: Dictionary) -> Array:
	var hands := ["", ""]
	for part in model.parts:
		var role := str(part.get("role", part.id))
		if role in ["hand_l", "hand_r"] and not chain(model, part.id).is_empty():
			hands[0 if role == "hand_l" else 1] = part.id
	return hands

static func read(model: Dictionary) -> Dictionary:
	var stored = model.get("modules", {}).get(MODULE, {})
	var result := {"items": [], "active": 0}
	if not stored is Dictionary or not stored.get("items") is Array: return result
	for item in stored.items.slice(0, LIMIT):
		if not item is Dictionary or not LABELS.has(item.get("kind")): continue
		var entry := profile(item.kind, hands_for(model))
		entry.name = str(item.get("name", entry.name)).left(36)
		if item.get("hands") is Array and item.hands.size() == 2:
			entry.hands = [str(item.hands[0]), str(item.hands[1])]
		if item.kind == "custom" and item.get("keys") is Array:
			var rows := []
			for row in item.keys.slice(0, 4):
				if row is Array: rows.append(row.slice(0, 6))
			entry.keys = rows
		result.items.append(entry)
	result.active = clampi(int(stored.get("active", 0)), 0, maxi(0, result.items.size() - 1))
	return result

static func parse_keys(text: String) -> Dictionary:
	var rows: Array = []
	var seen := {}
	for line in text.split("\n", false):
		var row: Array[String] = []
		for word in line.replace("\t", " ").split(" ", false):
			var code := OS.find_keycode_from_string(word.strip_edges())
			if not supported(code): return {"error": "按键「%s」不受支持。" % word, "rows": []}
			if seen.has(code): return {"error": "按键「%s」重复。" % word, "rows": []}
			seen[code] = true
			row.append(OS.get_keycode_string(code))
		if row.is_empty(): continue
		if row.size() > 6: return {"error": "每行最多 6 键。", "rows": []}
		rows.append(row)
	if rows.is_empty() or rows.size() > 4: return {"error": "请输入 1 到 4 行键位。", "rows": []}
	return {"error": "", "rows": rows}

static func supported(code: Key) -> bool:
	return (code >= KEY_SPACE and code <= KEY_ASCIITILDE) or code in [KEY_TAB, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_CAPSLOCK, KEY_ENTER, KEY_BACKSPACE,
		KEY_DELETE, KEY_INSERT, KEY_HOME, KEY_END, KEY_PAGEUP, KEY_PAGEDOWN, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT] \
		or (code >= KEY_F1 and code <= KEY_F24) or (code >= KEY_KP_MULTIPLY and code <= KEY_KP_9)
