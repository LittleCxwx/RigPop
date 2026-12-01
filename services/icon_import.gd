extends RefCounted

const SIDE := 32
const MAX_FILE := 16 * 1024 * 1024
const MAX_DIMENSION := 8192
const MAX_PIXELS := 32_000_000
const FORMATS := ["png", "jpg", "jpeg", "webp", "ico"]

static func read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	var format := path.get_extension().to_lower()
	if not format in FORMATS: return {"error": "请选择 PNG、JPEG、WebP 或 ICO 图标。"}
	if file == null or file.get_length() == 0: return {"error": "图标文件为空或无法读取。"}
	if file.get_length() > MAX_FILE: return {"error": "图标文件超过 16 MB。"}
	var data := file.get_buffer(file.get_length())
	var image: Image
	if format == "ico":
		image = decode_ico(data)
	else:
		var dimensions := header_dimensions(data, format)
		if dimensions.x <= 0 or dimensions.y <= 0:
			return {"error": "图像文件损坏，或文件内容与扩展名不符。"}
		if not valid_dimensions(dimensions):
			return {"error": "图像超过 8192 像素边长或 3200 万像素上限。"}
		image = Image.new()
		var code: Error
		match format:
			"png": code = image.load_png_from_buffer(data)
			"webp": code = image.load_webp_from_buffer(data)
			_: code = image.load_jpg_from_buffer(data)
		if code != OK: return {"error": "图像无法解码，请检查文件格式。"}
	if image == null or image.is_empty():
		return {"error": "ICO 无法读取。请使用含 PNG 或 32 位位图的 ICO。"}
	image.convert(Image.FORMAT_RGBA8)
	if not image.get_used_rect().has_area(): return {"error": "图标完全透明。"}
	var original := image.get_size()
	var ratio := SIDE / float(maxi(original.x, original.y))
	var fitted := Vector2i((Vector2(original) * ratio).round()).max(Vector2i.ONE)
	if fitted != original:
		image.resize(fitted.x, fitted.y, Image.INTERPOLATE_LANCZOS if ratio < 1 else Image.INTERPOLATE_NEAREST)
	var canvas := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	canvas.blit_rect(image, Rect2i(Vector2i.ZERO, fitted), (Vector2i(SIDE, SIDE) - fitted) / 2)
	if not canvas.get_used_rect().has_area(): return {"error": "缩小后图标完全透明，请换一张图。"}
	return {"error": "", "image": canvas, "original": original, "fitted": fitted}

static func valid_dimensions(value: Vector2i) -> bool:
	return value.x > 0 and value.y > 0 and value.x <= MAX_DIMENSION and value.y <= MAX_DIMENSION and value.x * value.y <= MAX_PIXELS

static func big_endian(data: PackedByteArray, at: int, length: int) -> int:
	var result := 0
	for offset in length: result = (result << 8) | data[at + offset]
	return result

static func header_dimensions(data: PackedByteArray, format: String) -> Vector2i:
	if format == "png":
		if (data.size() >= 24 and big_endian(data, 0, 4) == 0x89504e47
				and big_endian(data, 4, 4) == 0x0d0a1a0a and data.slice(12, 16).get_string_from_ascii() == "IHDR"):
			var width := big_endian(data, 16, 4)
			var height := big_endian(data, 20, 4)
			return Vector2i(mini(width, MAX_DIMENSION + 1), mini(height, MAX_DIMENSION + 1))
	elif format == "webp":
		if data.size() < 25 or data.slice(0, 4).get_string_from_ascii() != "RIFF" or data.slice(8, 12).get_string_from_ascii() != "WEBP":
			return Vector2i.ZERO
		match data.slice(12, 16).get_string_from_ascii():
			"VP8X":
				if data.size() >= 30:
					return Vector2i(1 + (data[24] | data[25] << 8 | data[26] << 16), 1 + (data[27] | data[28] << 8 | data[29] << 16))
			"VP8L":
				if data[20] == 0x2f:
					var bits := data.decode_u32(21)
					return Vector2i(1 + (bits & 0x3fff), 1 + ((bits >> 14) & 0x3fff))
			"VP8 ":
				if data.size() >= 30 and data[23] == 0x9d and data[24] == 1 and data[25] == 0x2a:
					return Vector2i(data.decode_u16(26) & 0x3fff, data.decode_u16(28) & 0x3fff)
	elif data.size() >= 4 and data[0] == 0xff and data[1] == 0xd8:
		var at := 2
		while at + 3 < data.size() and data[at] == 0xff:
			at += 1
			while at < data.size() and data[at] == 0xff: at += 1
			if at + 2 >= data.size(): break
			var marker := data[at]
			if marker in [0xda, 0xd9]: break
			var length := big_endian(data, at + 1, 2)
			if length < 2 or at + 1 + length > data.size(): break
			if marker >= 0xc0 and marker <= 0xcf and not marker in [0xc4, 0xc8, 0xcc] and length >= 7:
				return Vector2i(big_endian(data, at + 6, 2), big_endian(data, at + 4, 2))
			at += 1 + length
	return Vector2i.ZERO

static func decode_ico(data: PackedByteArray) -> Image:
	if data.size() < 22 or data.decode_u16(0) != 0 or data.decode_u16(2) != 1: return null
	var count := data.decode_u16(4)
	var header := 6 + count * 16
	if count == 0 or count > 64 or header > data.size(): return null
	var best: Image
	for index in count:
		var at := 6 + index * 16
		var length := data.decode_u32(at + 8)
		var offset := data.decode_u32(at + 12)
		if offset < header or length == 0 or offset + length > data.size(): continue
		var width := 256 if data[at] == 0 else int(data[at])
		var height := 256 if data[at + 1] == 0 else int(data[at + 1])
		if best != null and width * height <= best.get_width() * best.get_height(): continue
		var payload := data.slice(offset, offset + length)
		var dimensions := header_dimensions(payload, "png")
		if dimensions == Vector2i(width, height):
			var candidate := Image.new()
			if candidate.load_png_from_buffer(payload) == OK: best = candidate
		else:
			var candidate := decode_ico_bitmap(payload, width, height)
			if candidate != null: best = candidate
	return best

static func decode_ico_bitmap(data: PackedByteArray, width: int, height: int) -> Image:
	if data.size() < 40 or data.decode_u32(0) != 40 or data.decode_s32(4) != width or data.decode_s32(8) != height * 2:
		return null
	if data.decode_u16(14) != 32 or data.decode_u32(16) != 0: return null
	var mask_offset := 40 + width * height * 4
	if data.size() < mask_offset: return null
	var mask_stride := ceili(width / 32.0) * 4
	var has_mask := data.size() >= mask_offset + mask_stride * height
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	var has_alpha := false
	for at in range(43, mask_offset, 4):
		if data[at] != 0:
			has_alpha = true
			break
	for row in height:
		for col in width:
			var at := 40 + (row * width + col) * 4
			var alpha := int(data[at + 3])
			if not has_alpha and has_mask:
				alpha = 255 if (data[mask_offset + row * mask_stride + col / 8] & (128 >> (col % 8))) == 0 else 0
			image.set_pixel(col, height - 1 - row, Color8(data[at + 2], data[at + 1], data[at], alpha))
	return image
