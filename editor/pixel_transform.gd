extends RefCounted

var bounds := Rect2i()
var patch: Image
var mask: Image
var background: Image
var preview: ImageTexture
var background_texture: ImageTexture
var rotation := 0.0
var size_factor := Vector2.ONE
var center := Vector2.ZERO
var drag := ""
var drag_pointer := Vector2.ZERO
var drag_center := Vector2.ZERO
var drag_rotation := 0.0
var drag_size := Vector2.ONE
var drag_corner := Vector2.ZERO
var drag_handle := 0
var has_selection := false

func setup(image: Image, selection: Image) -> bool:
	has_selection = selection != null
	bounds = selection.get_used_rect() if selection != null else image.get_used_rect()
	if not bounds.has_area(): return false
	patch = image.get_region(bounds)
	mask = selection.get_region(bounds) if selection != null else Image.create_empty(bounds.size.x, bounds.size.y, false, Image.FORMAT_LA8)
	if selection == null: mask.fill(Color.WHITE)
	background = image.duplicate()
	var clear := Image.create_empty(bounds.size.x, bounds.size.y, false, image.get_format())
	background.blit_rect_mask(clear, mask, Rect2i(Vector2i.ZERO, bounds.size), bounds.position)
	if selection != null:
		var isolated := clear.duplicate() as Image
		isolated.blit_rect_mask(patch, mask, Rect2i(Vector2i.ZERO, bounds.size), Vector2i.ZERO)
		patch = isolated
	preview = ImageTexture.create_from_image(patch)
	background_texture = ImageTexture.create_from_image(background)
	center = Rect2(bounds).get_center()
	return true

func matrix() -> Transform2D:
	var transform := Transform2D(rotation, size_factor, 0.0, center)
	transform.origin -= transform.basis_xform(Vector2(bounds.size) * 0.5)
	return transform

func corners() -> PackedVector2Array:
	var extent := Vector2(bounds.size)
	return matrix() * PackedVector2Array([Vector2.ZERO, Vector2(extent.x, 0), extent, Vector2(0, extent.y)])

func unchanged() -> bool:
	return matrix().is_equal_approx(Transform2D(0.0, Vector2(bounds.position)))

func rasterize(expand: bool) -> Dictionary:
	var source_extent := Rect2i(Vector2i.ZERO, background.get_size())
	var transformed := matrix() * Rect2(Vector2.ZERO, Vector2(bounds.size))
	var start := Vector2i((transformed.position + Vector2.ONE * 0.0001).floor())
	var end := Vector2i((transformed.end - Vector2.ONE * 0.0001).ceil())
	var draw_area := Rect2i(start, end - start)
	if expand:
		var used := background.get_used_rect()
		# Expand for actual artwork while keeping the original drawing surface.
		if not used.has_area() and not patch.get_used_rect().has_area(): return {}
	var output_area := source_extent.merge(draw_area) if expand else source_extent
	if output_area.size.x > 4096 or output_area.size.y > 4096: return {}
	var output := Image.create_empty(output_area.size.x, output_area.size.y, false, background.get_format())
	output.blit_rect(background, source_extent, -output_area.position)
	var selection := Image.create_empty(output.get_width(), output.get_height(), false, Image.FORMAT_LA8) if has_selection else null
	var angle := roundi(rotation / (PI * 0.5))
	if size_factor.abs().is_equal_approx(Vector2.ONE) and is_equal_approx(rotation, angle * PI * 0.5) \
			and transformed.position.is_equal_approx(Vector2(start)):
		var turned := orthogonal(patch, angle)
		var dest := start - output_area.position
		output.blend_rect(turned, Rect2i(Vector2i.ZERO, turned.get_size()), dest)
		if selection != null:
			var turned_mask := orthogonal(mask, angle)
			selection.blit_rect(turned_mask, Rect2i(Vector2i.ZERO, turned_mask.get_size()), dest)
		return {"image": output, "offset": -output_area.position, "selection": selection}
	var visible := draw_area.intersection(output_area)
	var inverse := matrix().affine_inverse()
	var patch_area := Rect2i(Vector2i.ZERO, bounds.size)
	for y in range(visible.position.y, visible.end.y):
		var source := inverse * (Vector2(visible.position.x, y) + Vector2(0.5, 0.5))
		for x in range(visible.position.x, visible.end.x):
			var cell := Vector2i(source.floor())
			if patch_area.has_point(cell) and (not has_selection or mask.get_pixelv(cell).a > 0.0):
				var dest := Vector2i(x, y) - output_area.position
				var ink := patch.get_pixelv(cell)
				if ink.a > 0: output.set_pixelv(dest, ink if ink.a >= 1.0 else output.get_pixelv(dest).blend(ink))
				if selection != null: selection.set_pixelv(dest, Color.WHITE)
			source += inverse.x
	return {"image": output, "offset": -output_area.position, "selection": selection}

func orthogonal(image: Image, quarter_turns: int) -> Image:
	var result := image.duplicate() as Image
	if size_factor.x < 0.0: result.flip_x()
	if size_factor.y < 0.0: result.flip_y()
	match posmod(quarter_turns, 4):
		1: result.rotate_90(CLOCKWISE)
		2: result.rotate_180()
		3: result.rotate_90(COUNTERCLOCKWISE)
	return result
