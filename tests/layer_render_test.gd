extends SceneTree

const Character = preload("res://core/character.gd")
const View = preload("res://runtime/shared/character_view.gd")
var passed := 0
var failed := 0

func _initialize() -> void:
	run.call_deferred()

func check(actual: Color, expected: Color, label: String) -> void:
	var error := Vector4(actual.r - expected.r, actual.g - expected.g, actual.b - expected.b, actual.a - expected.a).abs()
	if maxf(maxf(error.x, error.y), maxf(error.z, error.w)) > 0.015:
		failed += 1
		push_error("%s got %s, expected %s" % [label, actual, expected])
	else:
		passed += 1
		print("PASS ", label)

func strip(color: Color) -> Texture2D:
	var image := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)

func rendered(viewport: SubViewport, view: Node2D) -> Image:
	view.queue_redraw()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The layer renderer requires a graphical Godot session.")
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(30, 30)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var view := View.new()
	view.position = Vector2(10, 10)
	viewport.add_child(view)
	var lower := Character.part("lower", "Lower", "", [0, 0], [0, 0], 0)
	var upper := Character.part("upper", "Upper", "", [2, 0], [0, 0], 1)
	view.model = Character.empty("Composition")
	view.model.parts = [lower, upper]
	view.textures = {lower.asset: strip(Color(0.4, 0.2, 0.6)), upper.asset: strip(Color(0.5, 0.8, 0.3))}
	upper.appearance = {"blend": "multiply"}
	var output := await rendered(viewport, view)
	check(output.get_pixel(10, 11), Color(0.4, 0.2, 0.6), "lower layer stays intact")
	check(output.get_pixel(12, 11), Color(0.2, 0.16, 0.18), "multiply uses the lower layer")
	check(output.get_pixel(15, 11), Color(0.5, 0.8, 0.3), "multiply over transparency keeps source color")
	upper.appearance = {"blend": "soft_light", "opacity": 0.5}
	output = await rendered(viewport, view)
	check(output.get_pixel(12, 11), Color(0.4, 0.2744, 0.552), "soft light with opacity matches its formula")
	check(output.get_pixel(15, 11), Color(0.25, 0.4, 0.15, 0.5), "subviewport retains premultiplied transparency")
	upper.appearance = {"filter": "invert", "shadow": {"enabled": true, "x": 0, "y": 5, "color": "ff000080"}}
	output = await rendered(viewport, view)
	check(output.get_pixel(12, 11), Color(0.5, 0.2, 0.7), "invert changes only the styled artwork")
	check(output.get_pixel(12, 16), Color(0.5, 0, 0, 0.5), "offset shadow renders beyond artwork bounds")
	upper.erase("appearance")
	output = await rendered(viewport, view)
	check(output.get_pixel(12, 16), Color(0, 0, 0, 0), "removing styling clears the shadow")
	upper.mask = "assets/test-mask.png"
	var mask := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	mask.fill(Color.WHITE)
	mask.fill_rect(Rect2i(0, 0, 1, 4), Color.BLACK)
	mask.fill_rect(Rect2i(2, 0, 1, 4), Color(0.5, 0.5, 0.5))
	view.textures[upper.mask] = ImageTexture.create_from_image(mask)
	upper.appearance = {"shadow": {"enabled": true, "x": 0, "y": 5, "color": "ff000080"}}
	output = await rendered(viewport, view)
	check(output.get_pixel(12, 11), Color(0.4, 0.2, 0.6), "black mask reveals the lower layer")
	check(output.get_pixel(13, 11), Color(0.5, 0.8, 0.3), "white mask preserves source color")
	check(output.get_pixel(14, 11), Color(0.25, 0.4, 0.15, 0.5), "gray mask preserves half the alpha")
	check(output.get_pixel(12, 16), Color(0, 0, 0, 0), "black mask also removes the shadow")
	check(output.get_pixel(14, 16), Color(0.25, 0, 0, 0.25), "gray mask reduces shadow opacity")
	var distant := Character.part("distant", "Distant", "", [9000, 0], [0, 0], 2)
	view.model.parts.append(distant)
	view.textures[distant.asset] = strip(Color.WHITE)
	output = await rendered(viewport, view)
	check(output.get_pixel(12, 11), Color(0.4, 0.2, 0.6), "black mask survives the oversized canvas fallback")
	check(output.get_pixel(14, 11), Color(0.25, 0.4, 0.15, 0.5), "gray mask survives the oversized canvas fallback")
	view.model.parts.erase(distant)
	output = await rendered(viewport, view)
	check(output.get_pixel(14, 11), Color(0.25, 0.4, 0.15, 0.5), "mask survives reentering the compositing viewport")
	print("LAYER_RENDER_RESULT %d passed, %d failed" % [passed, failed])
	quit(int(failed > 0))
