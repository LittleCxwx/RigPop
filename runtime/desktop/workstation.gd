extends RefCounted

const Character = preload("res://core/character.gd")
const Profiles = preload("res://core/desktop_profiles.gd")
const Typing = preload("res://runtime/desktop/typing_activity.gd")
const FONT = preload("res://assets/NotoSansSC-VF.ttf")
const INK := Color("272a36")
const EDGE := Color("78858d")
const KEYS := Color("465461")
const LIGHT := Color("83dfc5")
const KEY_FLASH_SECONDS := 0.19

var kind := "normal"
var chains: Array = []
var hands := PackedStringArray()
var labels := PackedStringArray()
var keys: Array[Rect2] = []
var board := Rect2()
var center := Vector2.ZERO
var reach := 24.0
var quiet := Typing.WAIT_SECONDS
var marks: Array[Vector2] = []
var cursor := Vector2.ZERO
var contact := false
var key_flash := PackedFloat32Array()
var next_left := true
var bubble := Rect2()
var label_font := FontVariation.new()

func setup(model: Dictionary, profile: Dictionary) -> void:
	kind = str(profile.get("kind", "normal"))
	if kind == "normal": return
	label_font.base_font = FONT
	label_font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 750.0}
	for hand in profile.hands:
		var chain := Profiles.chain(model, hand)
		if chain.is_empty():
			kind = "normal"
			return
		chains.append(chain)
		hands.append(hand)
	if hands.size() != 2 or chains[0][0] == chains[1][0]:
		kind = "normal"
		return
	var pose := Character.transforms(model, {}, 0)
	var shoulders: Array[Vector2] = []
	for chain in chains:
		var upper: Vector2 = pose[chain[0]].origin
		var middle: Vector2 = pose[chain[1]].origin
		var tip: Vector2 = pose[chain[2]].origin
		reach = minf(reach, upper.distance_to(middle) + middle.distance_to(tip))
		shoulders.append(upper)
	center = shoulders[0].lerp(shoulders[1], 0.5)
	var head := Character.find_part(model, "head")
	var face: Vector2 = pose[head.id].origin if not head.is_empty() else center + Vector2(0, -reach)
	bubble = Rect2(face + Vector2(18, -13), Vector2(17, 8))
	var device_center := center + Vector2(0, reach * 0.52)
	if kind == "tablet":
		board = Rect2(device_center - Vector2(20, 9), Vector2(40, 19))
		cursor = board.get_center() + Vector2(7, 0)
		return
	var rows: Array = profile.keys if kind in ["wasd", "custom"] else [["", "", "", "", "", ""], ["", "", "", "", "", ""]]
	if rows.is_empty():
		kind = "normal"
		return
	var left_wrist: Vector2 = pose[hands[0]].origin
	var right_wrist: Vector2 = pose[hands[1]].origin
	var gap := Vector2(roundf(clampf(reach * 0.46, 8, 12)), roundf(clampf(reach * 0.33, 6, 9)))
	var top := roundf((left_wrist.y + right_wrist.y) * 0.5) + 1 - maxi(0, rows.size() - 2) * 2
	var widest := 0
	for y in rows.size():
		var row: Array = rows[y]
		widest = maxi(widest, row.size())
		for x in row.size():
			var key_origin := Vector2(center.x + (x - row.size() * 0.5) * gap.x, top + 3 + y * gap.y)
			var key_box := Rect2(key_origin.round(), gap - Vector2(2, 2))
			keys.append(key_box)
			labels.append(str(row[x]))
	if keys.is_empty():
		kind = "normal"
		return
	var width := maxf(widest * gap.x + 6, maxf(52, absf(left_wrist.x - right_wrist.x) + 14))
	board = Rect2(Vector2(roundf(center.x - width * 0.5), top), Vector2(width, rows.size() * gap.y + 5))
	key_flash.resize(keys.size())

func active() -> bool:
	return kind != "normal"

func is_keyboard() -> bool:
	return active() and kind != "tablet"

func layout_keys() -> PackedStringArray:
	return labels if kind in ["wasd", "custom"] else PackedStringArray()

func advance(delta: float, typing: int, layout: int, pen: bool, pointer_delta: Vector2) -> void:
	if not active(): return
	for i in key_flash.size(): key_flash[i] = maxf(0.0, key_flash[i] - delta)
	var active_input := false
	if kind == "tablet":
		active_input = contact or pen
		if pen:
			var bounds := board.grow(-3)
			cursor = (cursor + pointer_delta * 0.30).clamp(bounds.position, bounds.end)
			if marks.is_empty() or marks[-1].distance_to(cursor) > 0.7:
				marks.append(cursor)
				if marks.size() > 40: marks.pop_front()
		contact = pen
	elif kind == "masked":
		active_input = typing != 0
		if typing & Typing.STRUCK:
			key_flash[1 if next_left else keys.size() - 2] = KEY_FLASH_SECONDS
			next_left = not next_left
	else:
		active_input = layout != 0
		var active_keys := layout | (layout >> 24)
		for i in keys.size():
			if active_keys & (1 << i): key_flash[i] = KEY_FLASH_SECONDS
	quiet = 0.0 if active_input else minf(Typing.WAIT_SECONDS, quiet + delta)

func thinking() -> bool:
	return quiet >= Typing.WAIT_SECONDS

func pose(model: Dictionary, transforms: Dictionary) -> void:
	if kind != "tablet": return
	for i in chains.size():
		var target := Vector2(board.position.x + 4 if i == 0 else board.end.x - 4, board.get_center().y - 3)
		if i == 1: target = cursor + Vector2(2, -3)
		if thinking() and i == 1: target = center + Vector2(reach * 0.45, -reach * 0.26)
		Character.place_limb(model, transforms, chains[i], target, 0.0, 1.0, -1.0 if i == 0 else 1.0)

func bounds() -> Rect2:
	var area := Rect2(board.position, board.size + Vector2(0, 2))
	return area.merge(bubble) if thinking() else area

func draw(view: Node2D) -> void:
	view.draw_rect(Rect2(board.position + Vector2(0, 2), board.size), INK.darkened(0.23))
	view.draw_rect(board, INK)
	view.draw_rect(board, EDGE, false)
	if kind == "tablet":
		view.draw_rect(board.grow(-2), Color("3b5961"))
		for point in marks: view.draw_rect(Rect2(point.round(), Vector2(2, 1)), Color("629e99"))
		if not thinking():
			view.draw_line(cursor, cursor + Vector2(4, -7), LIGHT if contact else EDGE, 2)
	else:
		view.draw_rect(board.grow(-1), Color("303944"))
		for i in keys.size():
			var key := keys[i]
			var pressed := key_flash[i] > 0.0
			view.draw_rect(Rect2(key.position + Vector2(0, 1), key.size), INK)
			view.draw_rect(key, LIGHT if pressed else KEYS)
			if not labels[i].is_empty():
				draw_label(view, key_label(labels[i]), key, INK if pressed else Color("f7fffb"))
	if thinking():
		view.draw_rect(bubble.grow(0.5), INK)
		view.draw_rect(bubble, Color("dbefe8"))
		for x in [3, 7, 11]: view.draw_rect(Rect2(bubble.position + Vector2(x, 3), Vector2(2, 2)), KEYS)

func draw_label(view: Node2D, label: String, area: Rect2, color: Color) -> void:
	const FONT_SIZE := 18
	var width := label_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	var ascent := label_font.get_ascent(FONT_SIZE)
	var zoom := minf(area.size.x / maxf(width, 1), area.size.y / maxf(ascent + 3, 1))
	var origin := area.get_center() + Vector2(-width, ascent - 2) * (zoom * 0.5)
	view.draw_set_transform(origin, 0.0, Vector2.ONE * zoom)
	view.draw_string(label_font, Vector2.ZERO, label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)
	view.draw_set_transform_matrix(Transform2D.IDENTITY)

func key_label(key: String) -> String:
	const SHORT := {"Space": "SP", "Enter": "EN", "Backspace": "BK", "Delete": "DL", "PageUp": "PU",
		"PageDown": "PD", "Left": "←", "Right": "→", "Up": "↑", "Down": "↓",
		"Shift": "Shift", "Ctrl": "Ctrl", "CapsLock": "Caps"}
	return str(SHORT.get(key, key.left(3)))
