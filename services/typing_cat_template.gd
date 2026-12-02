extends RefCounted

const Character = preload("res://core/character.gd")
const DesktopStates = preload("res://core/desktop_states.gd")
const Store = preload("res://services/project_store.gd")
const SIZE := Vector2i(76, 68)
const INK := Color("262536")
const FUR := Color("f0ad67")
const SHADE := Color("cf7851")
const CREAM := Color("ffe2a7")
const PINK := Color("ec826c")
const MINT := Color("8aead0")
const GOLD := Color("ffe17f")

static func make() -> RefCounted:
	var doc := Store.new()
	doc.model = Character.empty("敲键猫 · 柚柚")
	doc.model.bindings = []
	doc.model.desktop.scale = 4
	doc.model.palette = ["262536", "f0ad67", "cf7851", "ffe2a7", "ec826c", "8aead0", "ffe17f", "535c72"]
	doc.model.modules[DesktopStates.TYPING_MODULE] = {"enabled": true}
	var anchors := {"": Vector2i(36, 62)}
	add_part(doc, anchors, "tail", "尾巴", "", Vector2i(52, 48), 0, tail_art())
	add_part(doc, anchors, "body", "身体", "", Vector2i(36, 47), 1, body_art())
	add_part(doc, anchors, "head", "头部", "body", Vector2i(36, 37), 2, head_art())
	add_part(doc, anchors, "face", "表情", "head", Vector2i(36, 32), 3, face_art())
	add_part(doc, anchors, "keyboard", "键盘", "", Vector2i(36, 61), 4, keyboard_art())
	add_part(doc, anchors, "keys_left", "左键灯", "keyboard", Vector2i(22, 54), 5, light_art(18, MINT))
	add_part(doc, anchors, "keys_right", "右键灯", "keyboard", Vector2i(48, 54), 5, light_art(45, GOLD))
	add_part(doc, anchors, "paw_left", "左爪", "body", Vector2i(23, 48), 6, paw_art(23))
	add_part(doc, anchors, "paw_right", "右爪", "body", Vector2i(48, 48), 6, paw_art(48))
	add_part(doc, anchors, "thought", "思考气泡", "", Vector2i(61, 15), 7, thought_art())
	var face: Dictionary = Character.find_part(doc.model, "face")
	var face_origin := Vector2i(36, 32) - Vector2i(Character.vec(face.pivot))
	var face_size: Vector2i = doc.images[face.asset].get_size()
	doc.images["assets/face_think.png"] = face_art(true).get_region(Rect2i(face_origin, face_size))
	doc.model.actions = [ready_action(), strike_action(true), strike_action(false), think_action()]
	doc.refresh_textures()
	return doc

static func add_part(doc: RefCounted, anchors: Dictionary, id: String, title: String, parent: String,
		anchor: Vector2i, depth: int, art: Image) -> void:
	var bounds := art.get_used_rect()
	var offset: Vector2i = anchor - anchors[parent]
	var pivot := anchor - bounds.position
	var part := Character.part(id, title, parent, [offset.x, offset.y], [pivot.x, pivot.y], depth)
	part.role = id
	doc.model.parts.append(part)
	doc.images[part.asset] = art.get_region(bounds)
	anchors[id] = anchor

static func ready_action() -> Dictionary:
	var clip := Character.action("idle", "悬手待敲", 12)
	clip.interpolation = "smooth"
	hide_lights(clip)
	Character.set_key(clip, "thought", 0, {"visible": false})
	Character.set_key(clip, "paw_left", 0, {"position": [0, -1], "rotation": -5})
	Character.set_key(clip, "paw_left", 6, {"position": [0, -3], "rotation": -9})
	Character.set_key(clip, "paw_right", 0, {"position": [0, -3], "rotation": 8})
	Character.set_key(clip, "paw_right", 6, {"position": [0, -1], "rotation": 4})
	Character.set_key(clip, "tail", 0, {"rotation": -4})
	Character.set_key(clip, "tail", 6, {"rotation": 6})
	return clip

static func strike_action(left: bool) -> Dictionary:
	var clip := Character.action("type_left" if left else "type_right", "左爪敲击" if left else "右爪敲击", 4)
	clip.fps = 24.0
	clip.loop = false
	clip.interpolation = "smooth"
	var paw := "paw_left" if left else "paw_right"
	var other := "paw_right" if left else "paw_left"
	var lights := "keys_left" if left else "keys_right"
	var angle := -8 if left else 8
	hide_lights(clip)
	Character.set_key(clip, "thought", 0, {"visible": false})
	Character.set_key(clip, paw, 0, {"position": [0, -2], "rotation": angle})
	Character.set_key(clip, paw, 1, {"position": [0, 4], "rotation": 0})
	Character.set_key(clip, paw, 2, {"position": [0, 4], "rotation": 0})
	Character.set_key(clip, paw, 3, {"position": [0, -1], "rotation": angle})
	Character.set_key(clip, other, 0, {"position": [0, -3], "rotation": -angle})
	Character.set_key(clip, "head", 0, {"position": [0, 0]})
	Character.set_key(clip, "head", 1, {"position": [0, 1], "rotation": angle * 0.35})
	Character.set_key(clip, "head", 3, {"position": [0, 0]})
	Character.set_key(clip, lights, 1, {"visible": true})
	Character.set_key(clip, lights, 3, {"visible": false})
	return clip

static func think_action() -> Dictionary:
	var clip := Character.action("think", "托腮思考", 18)
	clip.interpolation = "smooth"
	hide_lights(clip)
	Character.set_key(clip, "face", 0, {"asset": "assets/face_think.png"})
	Character.set_key(clip, "head", 0, {"rotation": 3})
	Character.set_key(clip, "head", 9, {"rotation": 8})
	Character.set_key(clip, "paw_left", 0, {"position": [-2, 2], "rotation": -12})
	Character.set_key(clip, "paw_right", 0, {"position": [-4, -10], "rotation": -22})
	Character.set_key(clip, "paw_right", 9, {"position": [-5, -11], "rotation": -25})
	Character.set_key(clip, "thought", 0, {"position": [0, 1]})
	Character.set_key(clip, "thought", 9, {"position": [0, -1]})
	return clip

static func hide_lights(clip: Dictionary) -> void:
	for id in ["keys_left", "keys_right"]:
		Character.set_key(clip, id, 0, {"visible": false})

static func image() -> Image:
	return Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)

static func rect(art: Image, x: int, y: int, width: int, height: int, color: Color) -> void:
	art.fill_rect(Rect2i(x, y, width, height), color)

static func shape(art: Image, color: Color, vertices: Array) -> void:
	var polygon := PackedVector2Array()
	for point in vertices: polygon.append(Vector2(point[0], point[1]))
	for y in art.get_height():
		for x in art.get_width():
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), polygon):
				art.set_pixel(x, y, color)

static func tail_art() -> Image:
	var art := image()
	shape(art, INK, [[49, 51], [55, 50], [61, 46], [63, 41], [61, 37], [63, 34], [68, 34], [72, 38], [73, 44], [71, 49], [66, 54], [56, 58], [48, 56]])
	shape(art, SHADE, [[52, 52], [59, 50], [65, 45], [65, 40], [63, 37], [65, 36], [68, 37], [70, 41], [70, 46], [67, 50], [61, 53], [54, 55]])
	shape(art, CREAM, [[64, 37], [67, 36], [70, 40], [70, 43], [65, 42], [65, 40]])
	return art

static func body_art() -> Image:
	var art := image()
	shape(art, INK, [[24, 37], [48, 37], [55, 43], [57, 53], [52, 59], [20, 59], [15, 54], [16, 45]])
	shape(art, SHADE, [[24, 40], [47, 39], [53, 44], [54, 52], [50, 56], [21, 56], [18, 53], [19, 46]])
	shape(art, CREAM, [[28, 40], [42, 40], [48, 44], [48, 51], [43, 55], [30, 55], [24, 50], [24, 45]])
	rect(art, 26, 43, 20, 3, INK)
	rect(art, 27, 43, 18, 2, Color("576e71"))
	rect(art, 34, 44, 5, 4, INK)
	rect(art, 35, 45, 3, 2, GOLD)
	return art

static func head_art() -> Image:
	var art := image()
	shape(art, INK, [[15, 26], [14, 13], [15, 6], [19, 5], [28, 14], [42, 14], [51, 6], [55, 6], [58, 11], [57, 26], [60, 31], [60, 36], [54, 42], [45, 45], [28, 45], [17, 41], [12, 36], [12, 31]])
	shape(art, FUR, [[17, 27], [16, 14], [17, 8], [20, 9], [27, 16], [43, 16], [52, 8], [55, 9], [56, 13], [55, 26], [58, 32], [58, 36], [53, 40], [44, 43], [29, 43], [19, 39], [14, 35], [14, 32]])
	shape(art, PINK, [[19, 11], [25, 17], [19, 22], [18, 15]])
	shape(art, PINK, [[53, 11], [54, 17], [53, 22], [47, 17]])
	shape(art, CREAM, [[23, 32], [31, 30], [36, 32], [42, 30], [50, 32], [55, 36], [51, 40], [43, 43], [30, 43], [21, 39], [17, 36]])
	rect(art, 32, 16, 3, 5, SHADE)
	rect(art, 37, 16, 3, 6, SHADE)
	rect(art, 42, 16, 2, 3, SHADE)
	rect(art, 14, 30, 5, 2, SHADE)
	rect(art, 54, 30, 5, 2, SHADE)
	return art

static func face_art(thinking: bool = false) -> Image:
	var art := image()
	for x in [24, 44]:
		rect(art, x, 27 if thinking else 28, 5, 2 if thinking else 6, INK)
		if thinking: rect(art, x, 29, 2, 3, INK)
		else: rect(art, x + 1, 28, 1, 2, CREAM)
	rect(art, 21, 34, 4, 2, PINK)
	rect(art, 48, 34, 4, 2, PINK)
	rect(art, 34, 34, 4, 2, INK)
	rect(art, 35, 36, 2, 1, INK)
	rect(art, 33, 38, 6 if thinking else 4, 1, INK)
	if not thinking: rect(art, 37, 37, 2, 1, INK)
	return art

static func keyboard_art() -> Image:
	var art := image()
	shape(art, INK, [[12, 50], [60, 50], [67, 58], [67, 62], [64, 65], [8, 65], [5, 62], [5, 58]])
	shape(art, Color("535c72"), [[13, 51], [59, 51], [65, 58], [64, 61], [8, 61], [7, 58]])
	rect(art, 10, 62, 52, 1, Color("394255"))
	for col in 9:
		rect(art, 14 + 5 * col, 53, 4, 2, Color("b7c9c9"))
		rect(art, 11 + 5 * col, 56, 4, 2, Color("8c9dac"))
	rect(art, 24, 59, 24, 1, Color("b7c9c9"))
	rect(art, 56, 56, 5, 1, MINT.darkened(0.4))
	return art

static func light_art(x: int, color: Color) -> Image:
	var art := image()
	rect(art, x, 53, 4, 2, color)
	rect(art, x + 5, 53, 4, 2, color)
	rect(art, x - 3, 56, 4, 2, color.darkened(0.12))
	rect(art, x + 2, 56, 4, 2, color)
	return art

static func paw_art(x: int) -> Image:
	var art := image()
	shape(art, INK, [[x - 5, 44], [x + 3, 44], [x + 6, 47], [x + 6, 51], [x + 4, 54], [x - 4, 54], [x - 7, 51], [x - 7, 47]])
	shape(art, CREAM, [[x - 4, 46], [x + 3, 46], [x + 4, 48], [x + 4, 51], [x + 3, 52], [x - 4, 52], [x - 5, 50], [x - 5, 47]])
	rect(art, x - 2, 50, 1, 2, SHADE)
	rect(art, x + 1, 50, 1, 2, SHADE)
	return art

static func thought_art() -> Image:
	var art := image()
	shape(art, INK, [[58, 4], [72, 4], [75, 7], [75, 13], [72, 16], [59, 16], [55, 13], [55, 8]])
	shape(art, Color("d2f3e9"), [[59, 6], [71, 6], [73, 8], [73, 12], [71, 14], [59, 14], [57, 12], [57, 9]])
	for x in [60, 64, 68]: rect(art, x, 9, 2, 2, Color("426d74"))
	rect(art, 57, 17, 4, 3, INK)
	rect(art, 58, 17, 2, 2, MINT)
	rect(art, 55, 20, 2, 2, INK)
	return art
