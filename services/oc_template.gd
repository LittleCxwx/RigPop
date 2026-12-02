extends RefCounted

const Character = preload("res://core/character.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const Bending = preload("res://core/accessory_glue.gd")
const Store = preload("res://services/project_store.gd")
const Presets = preload("res://core/presets.gd")
const Rig = preload("res://core/rig.gd")
const DesktopStates = preload("res://core/desktop_states.gd")
const INK := "#303447"
const PAPER := "#f5f1ea"
const ORIGIN := Vector2i(50, 102)

# Each image is cropped independently around a shared canvas. The anchor stays
# at the corresponding joint when the image is redrawn or replaced in the editor.
static func make() -> RefCounted:
	var doc := Store.new()
	doc.model = Character.empty("三头身 OC 底模")
	var model: Dictionary = doc.model
	model.rig = Rig.BIPED
	model.desktop.scale = 2
	model.palette = ["303447", "f5f1ea", "d9d4e3", "f1b4a8", "9779ce", "655493", "b6cfc9", "e5b777"]
	model.modules["rigpop.art"] = {"texture_filter": "linear"}
	model.modules["rigpop.rig"] = {"motion_scale": 1.0}
	var anchors := {"": ORIGIN}
	add_layer(doc, anchors, "body", "", Vector2i(50, 63), Rect2i(37, 34, 26, 33), 4,
		path("M48 36H52L54 40Q61 41 61 46L57 60Q56 64 50 64Q44 64 43 60L39 46Q39 41 46 40Z", PAPER))
	add_layer(doc, anchors, "head", "body", Vector2i(50, 36), Rect2i(31, 3, 38, 37), 15,
		path("M33 21C33 10 40 5 50 5C60 5 67 10 67 21C67 31 60 37 50 37C40 37 33 31 33 21Z", PAPER))
	add_layer(doc, anchors, "face", "head", Vector2i(50, 23), Rect2i(36, 16, 28, 19), 16,
		face_line("M47 28q3 3 6 0"))
	for side in ["l", "r"]:
		var center := 42 if side == "l" else 58
		add_layer(doc, anchors, "eye_" + side, "face", Vector2i(center, 22), Rect2i(center - 5, 16, 10, 12), 17,
			face_line("M%d 21v3" % center))
	for suffix in ["l", "r"]:
		var sign_x := -1 if suffix == "l" else 1
		var x := func(offset: int) -> int: return 50 + sign_x * offset
		var shoulder := Vector2i(x.call(10), 45)
		var elbow := Vector2i(x.call(16), 56)
		var wrist := Vector2i(x.call(20), 66)
		var hip := Vector2i(x.call(5), 61)
		var knee := Vector2i(x.call(7), 77)
		var ankle := Vector2i(x.call(9), 93)
		add_limb(doc, anchors, "arm_" + suffix, "body", shoulder, elbow, 2, 8)
		add_limb(doc, anchors, "forearm_" + suffix, "arm_" + suffix, elbow, wrist, 3, 7)
		add_layer(doc, anchors, "hand_" + suffix, "forearm_" + suffix, wrist,
			Rect2i(wrist - Vector2i(5, 3), Vector2i(10, 12)), 5,
			'<ellipse cx="%d" cy="69" rx="3.5" ry="4" fill="%s" stroke="%s" stroke-width="2"/>' % [wrist.x, PAPER, INK])
		add_limb(doc, anchors, "leg_" + suffix, "body", hip, knee, 2, 9)
		add_limb(doc, anchors, "shin_" + suffix, "leg_" + suffix, knee, ankle, 3, 8)
		add_layer(doc, anchors, "foot_" + suffix, "shin_" + suffix, ankle,
			Rect2i(ankle - Vector2i(9, 3), Vector2i(18, 12)), 5,
			'<ellipse cx="%d" cy="96" rx="5.5" ry="3.8" fill="%s" stroke="%s" stroke-width="2"/>' % [ankle.x + sign_x * 2, PAPER, INK])
	add_layer(doc, anchors, "tail", "body", Vector2i(55, 60), Rect2i(51, 40, 41, 34), 0,
		path("M55 59C66 71 79 62 78 48C78 43 85 43 86 48C91 68 69 81 54 65Z", "#ad90d8"), false)
	add_layer(doc, anchors, "ear_l", "head", Vector2i(39, 11), Rect2i(28, -12, 20, 28), 14,
		path("M33 13Q29 0 31 -9Q42 -5 46 12Z", PAPER) +
		'<path d="M34 7L33-4Q39-1 42 8Z" fill="#e4a9bf"/>', false)
	add_layer(doc, anchors, "ear_r", "head", Vector2i(61, 11), Rect2i(52, -12, 20, 28), 14,
		path("M54 12Q58 -5 69 -9Q71 0 67 13Z", PAPER) +
		'<path d="M58 8Q61-1 67-4L66 7Z" fill="#e4a9bf"/>', false)
	add_layer(doc, anchors, "shirt", "body", Vector2i(50, 54), Rect2i(35, 38, 30, 29), 6,
		path("M45 41Q50 47 55 41L62 45L62 50L57 51L56 63H44L43 51L38 50L38 45Z", "#9779ce") +
		'<path d="M50 47v15m3-9h2" stroke="#655493" stroke-width="1.2" stroke-linecap="round"/>', false)
	add_layer(doc, anchors, "hair", "head", Vector2i(50, 15), Rect2i(31, 1, 38, 26), 17,
		path("M33 19C33 8 41 3 51 3C62 3 68 10 66 22C63 21 58 17 56 13C53 17 47 20 42 21L43 16Q39 20 33 23Z", "#d9d4e3"), false)
	add_layer(doc, anchors, "scarf", "body", Vector2i(53, 42), Rect2i(38, 34, 36, 32), 12,
		path("M42 36Q50 41 58 36L60 41Q62 49 71 58L66 63Q57 57 52 45Q45 47 40 41Z", "#e5a494"), false)
	var scarf := Character.find_part(model, "scarf")
	var body := Character.find_part(model, "body")
	scarf.mesh = ArtMesh.create(8, 8)
	scarf.mesh.target = body.id
	scarf.mesh.pins = ArtMesh.overlap(scarf, body, doc.images[scarf.asset], doc.images[body.asset],
		Character.transforms(model, {}, 0))

	for preset in ["idle", "walk", "run", "wave", "jump", "tail_wag"]:
		var clip := Presets.apply(Presets.build(preset, Rig.BIPED), model)
		clip.interpolation = "smooth"
		model.actions.append(clip)
	var wave := Character.find_action(model, "wave")
	for frame in [0, 2, 4, 6]:
		Character.set_key(wave, "forearm_r", frame, {"rotation": -28 if frame % 4 == 0 else -55})
	wave.effects = [{"frame": 3, "preset": "spark", "part": "hand_r", "size": 0.65}]
	var jump := Character.find_action(model, "jump")
	animate_jump(jump)
	for part in model.parts:
		if part.id.begins_with("shin_") or part.id.begins_with("forearm_"):
			part.lock_bone_length = true
			part.rotation_limit = [-105, 105]
		if part.id in ["face", "eye_l", "eye_r"]:
			part.physics_pinned = true
		if part.id in ["scarf", "face", "eye_l", "eye_r", "ear_l", "ear_r"]:
			part.inherit_visibility = true
		if part.id == "scarf":
			part.spring = Bending.spring_preset("scarf")
			part.spring.sections = Bending.sections_for(part.spring, 4)
		if part.id == "tail":
			part.spring = Bending.spring_preset("tail")
			part.spring.sections = Bending.sections_for(part.spring, 4)
			part.mesh = ArtMesh.for_image(doc.images[part.asset], 12)
		if part.id in ["ear_l", "ear_r"]:
			part.spring = Bending.spring_preset("ear")
			part.spring.axis_angle = -106 if part.id == "ear_l" else -74
			part.spring.sections = Bending.sections_for(part.spring, 3)
			var head := Character.find_part(model, "head")
			part.mesh = ArtMesh.for_image(doc.images[part.asset], 10)
			part.mesh.target = head.id
			part.mesh.pins = ArtMesh.root_overlap(part, head, doc.images[part.asset], doc.images[head.asset],
				Character.transforms(model, {}, 0))
		if part.id == "hair":
			part.spring = {"enabled": true, "bend": true, "axis_angle": 90, "pin": 7, "limit": 24,
				"stiffness": 57, "damping": 10, "weight": 0.72}
	var happy := Character.action("happy", "开心", 8)
	happy.loop = false
	happy.overlay = true
	var face: Dictionary = Character.find_part(model, "face")
	var happy_face := "assets/face_happy.png"
	doc.images[happy_face] = render(Rect2i(36, 16, 28, 19),
		face_line("M47 27h6q-3 6-6 0z"))
	Character.set_key(happy, face.id, 0, {"asset": happy_face})
	model.actions.append(happy)
	add_states(doc, jump)
	add_eye_actions(doc)
	model.bindings.back().command = "jump"
	model.bindings.append({"key": "H", "gesture": "tap", "command": "happy"})
	doc.refresh_textures()
	return doc

static func add_eye_actions(doc: RefCounted) -> void:
	var model: Dictionary = doc.model
	var happy := Character.find_action(model, "happy")
	var angry := Character.find_action(model, "angry")
	var blink := Character.action("blink", "眨眼", 6)
	blink.fps = 24.0
	blink.overlay = true
	blink.merge_pose = true
	blink.loop = false
	for side in ["l", "r"]:
		var id: String = "eye_" + side
		var x := 42 if side == "l" else 58
		var region := Rect2i(x - 5, 16, 10, 12)
		var closed := "assets/%s_closed.png" % id
		var pleased := "assets/%s_happy.png" % id
		var upset := "assets/%s_angry.png" % id
		doc.images[closed] = render(region, face_line("M%d 23h4" % (x - 2)))
		doc.images[pleased] = render(region, face_line("M%d 24q2-4 4 0" % (x - 2)))
		var eyebrow := "l4 2" if side == "l" else "l4-2"
		doc.images[upset] = render(region, face_line("M%d %d%sM%d 23v2" % [x - 2, 20 if side == "l" else 22, eyebrow, x]))
		Character.set_key(happy, id, 0, {"asset": pleased})
		Character.set_key(angry, id, 0, {"asset": upset})
		Character.set_key(blink, id, 1, {"asset": closed})
		Character.set_key(blink, id, 5, {})
	model.actions.append(blink)

static func animate_jump(jump: Dictionary) -> void:
	jump.frames = 16
	jump.fps = 16.0
	jump.tracks.clear()
	jump.effects = [{"frame": 10, "preset": "dust", "part": "", "size": 0.76}]
	jump.foot_contact = [[0, 3], [10, 15]]
	for row in [[0, 0], [2, 5], [3, 2], [6, -21], [8, -14], [10, 0], [11, 5], [13, 1], [15, 0]]:
		Character.set_key(jump, "body", row[0], {"position": [0, row[1]]})
	for row in [[0, 0], [2, 9], [4, -10], [7, -4], [10, 3], [11, 8], [15, 0]]:
		Character.set_key(jump, "head", row[0], {"rotation": row[1]})
	for side in ["l", "r"]:
		var direction := -1 if side == "l" else 1
		for row in [[0, 0], [2, 24], [6, -62], [8, -39], [11, 28], [15, 0]]:
			Character.set_key(jump, "arm_" + side, row[0], {"rotation": row[1] * direction})
		for row in [[0, 0], [2, 16], [6, -23], [8, -17], [10, 0], [11, 18], [15, 0]]:
			Character.set_key(jump, "leg_" + side, row[0], {"rotation": row[1] * direction})
		for row in [[0, 0], [2, -22], [6, 40], [8, 29], [10, 0], [11, -21], [15, 0]]:
			Character.set_key(jump, "shin_" + side, row[0], {"rotation": row[1] * direction})

static func add_states(doc: RefCounted, jump: Dictionary) -> void:
	var model: Dictionary = doc.model
	var angry := Character.action("angry", "生气", 8)
	angry.loop = false
	angry.overlay = true
	var art := "assets/face_angry.png"
	doc.images[art] = render(Rect2i(36, 16, 28, 19),
		face_line("M47 30q3-3 6 0"))
	Character.set_key(angry, "face", 0, {"asset": art})
	model.actions.append(angry)
	for info in [["jump_happy", "开心跳跃", -27, -19], ["jump_angry", "生气跳跃", -15, -9]]:
		var variant := jump.duplicate(true)
		variant.id = info[0]
		variant.name = info[1]
		Character.set_key(variant, "body", 6, {"position": [0, info[2]]})
		Character.set_key(variant, "body", 8, {"position": [0, info[3]]})
		if variant.id == "jump_happy":
			variant.effects.append({"frame": 3, "preset": "heart", "part": "head", "size": 0.7})
		model.actions.append(variant)
	var seated := Character.action("seated", "坐下姿势", 8)
	seated.loop = false
	Character.set_key(seated, "body", 0, {"position": [0, 18]})
	for side in ["l", "r"]:
		var sign_x := 1 if side == "l" else -1
		Character.set_key(seated, "leg_" + side, 0, {"rotation": 65 * sign_x})
		Character.set_key(seated, "shin_" + side, 0, {"rotation": -45 * sign_x})
		Character.set_key(seated, "foot_" + side, 0, {"rotation": -20 * sign_x})
	model.actions.append(seated)
	model.modules[DesktopStates.MODULE] = {"states": [
		DesktopStates.state("原始", "1"),
		DesktopStates.state("开心", "2", "happy", true, false, {"jump": "jump_happy"}),
		DesktopStates.state("生气", "3", "angry", true, false, {"jump": "jump_angry"}),
		DesktopStates.state("坐下", "4", "seated", false, true, {}, true),
	]}

static func add_limb(doc: RefCounted, anchors: Dictionary, id: String, parent: String,
		anchor: Vector2i, end: Vector2i, z: int, width: int) -> void:
	var box := Rect2i(anchor.min(end), (anchor - end).abs()).grow(7)
	var line := '<path d="M%d %dL%d %d" fill="none" stroke-linecap="round"' % [anchor.x, anchor.y, end.x, end.y]
	add_layer(doc, anchors, id, parent, anchor, box, z,
		line + ' stroke="%s" stroke-width="%d"/>' % [INK, width] +
		line + ' stroke="%s" stroke-width="%d"/>' % [PAPER, width - 4])

static func add_layer(doc: RefCounted, anchors: Dictionary, id: String, parent: String,
		anchor: Vector2i, box: Rect2i, z: int, art: String, visible: bool = true) -> void:
	var offset: Vector2i = anchor - anchors[parent]
	var pivot := anchor - box.position
	var part := Character.part(id, Rig.role_title(id), parent, [offset.x, offset.y], [pivot.x, pivot.y], z)
	part.role = id
	part.visible = visible
	doc.model.parts.append(part)
	doc.images[part.asset] = render(box, art)
	anchors[id] = anchor

static func path(data: String, fill: String) -> String:
	return '<path d="%s" fill="%s" stroke="%s" stroke-width="2" stroke-linejoin="round"/>' % [data, fill, INK]

static func face_line(data: String) -> String:
	return '<path d="%s" fill="none" stroke="%s" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/>' % [data, INK]

static func render(box: Rect2i, art: String) -> Image:
	var img := Image.new()
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%d %d %d %d">%s</svg>'
	var error := img.load_svg_from_string(svg % [box.size.x, box.size.y, box.position.x, box.position.y, box.size.x, box.size.y, art])
	assert(error == OK)
	return img
