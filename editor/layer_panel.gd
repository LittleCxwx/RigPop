extends RefCounted

const Icons = preload("res://editor/icons.gd")
const ThemeKit = preload("res://editor/theme.gd")
const LayerStyle = preload("res://core/layer_style.gd")
const Spin = preload("res://editor/scrub_spin_box.gd")

var app: Control
var filter: LineEdit
var empty: Label
var style_button: Button
var blend: OptionButton
var opacity: SpinBox
var rows := {}
var thumbnails := {}
var collapsed := {}
var document_id := 0

func _init(editor: Control) -> void:
	app = editor

func build_filter(parent: Control) -> void:
	filter = LineEdit.new()
	filter.placeholder_text = "搜索图层"
	filter.clear_button_enabled = true
	filter.right_icon = Icons.get_icon("search", 15, ThemeKit.MUTED)
	filter.tooltip_text = "按名称或 ID 搜索 · 保留父级，清空后可拖动排序"
	filter.text_changed.connect(apply_filter)
	parent.add_child(filter)
	empty = app.controls.label("没有匹配的图层", 12, ThemeKit.MUTED)
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(empty)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	blend = OptionButton.new()
	blend.fit_to_longest_item = false
	blend.clip_text = true
	blend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	blend.tooltip_text = "当前图层的混合模式"
	for key in LayerStyle.BLENDS:
		blend.add_item(LayerStyle.BLENDS[key])
		blend.set_item_metadata(blend.item_count - 1, key)
	blend.item_selected.connect(func(index: int) -> void: change("blend", blend.get_item_metadata(index)))
	row.add_child(blend)
	opacity = Spin.new()
	opacity.live_scrub = false
	opacity.max_value = 100
	opacity.custom_minimum_size.x = 76
	opacity.suffix = "%"
	opacity.tooltip_text = "图层不透明度 · 拖动或输入百分比"
	opacity.value_changed.connect(func(value: float) -> void: change("opacity", value / 100.0))
	row.add_child(opacity)

func change(field: String, value: Variant) -> void:
	var part: Dictionary = app.selected_part()
	if not editable(part): return
	app.edit("调整图层样式", func() -> void:
		var style: Dictionary = part.get("appearance", {})
		style[field] = value
		part.appearance = style)

func editable(part: Dictionary) -> bool:
	return not part.is_empty() and not part.get("locked", false) and part.get("kind", "part") != "joint"

func reset_rows() -> void:
	rows.clear()
	if document_id != app.doc.get_instance_id():
		thumbnails.clear()
		collapsed.clear()
		document_id = app.doc.get_instance_id()
		filter.clear()

func remember_fold(item: TreeItem) -> void:
	if app.building or app.tree.filtering: return
	var id := str(item.get_metadata(0))
	if item.collapsed: collapsed[id] = true
	else: collapsed.erase(id)

func apply_filter(query: String) -> void:
	var term := query.strip_edges()
	app.tree.filtering = not term.is_empty()
	var found := false
	var root: TreeItem = app.tree.get_root()
	if root == null: return
	var item := root.get_first_child()
	while item != null:
		var matches := term.is_empty() or item.get_text(0).findn(term) >= 0 or str(item.get_metadata(0)).findn(term) >= 0
		item.visible = matches
		if term.is_empty() and item.get_child_count() > 0:
			item.collapsed = collapsed.has(str(item.get_metadata(0)))
		if matches:
			found = true
			if not term.is_empty():
				var parent := item.get_parent()
				while parent != root:
					parent.visible = true
					parent.collapsed = false
					parent = parent.get_parent()
		item = item.get_next_in_tree()
	empty.visible = not found and not term.is_empty()

func next_action() -> void:
	var part: Dictionary = app.selected_part()
	if part.is_empty(): app.add_part()
	elif part.get("locked", false): app.toggle_layer_lock(part.id)
	elif not part.visible:
		app.edit("显示图层", func() -> void: part.visible = true)
		app.rebuild_tree()
		app.rebuild_inspector()
	elif part.has("text_layer"): app.show_text_layer(true)
	elif part.get("kind", "") == "joint" or app.mode == 1:
		app.set_mode(0)
		app.inspector_panel.show_page("部件")
	else:
		app.set_mode(1)
		app.pixel.set_tool("pencil")

func sync_action(part: Dictionary) -> void:
	var button: Button = app.layer_next
	button.visible = app.mode in [0, 1] and app.references.selected.is_empty()
	var action := ["pencil", "绘制图层"]
	if part.is_empty(): action = ["new", "新建图层"]
	elif part.get("locked", false): action = ["unlock", "解锁图层"]
	elif not part.visible: action = ["eye", "显示图层"]
	elif part.has("text_layer"): action = ["type", "编辑文字"]
	elif part.get("kind", "") == "joint" or app.mode == 1: action = ["bone", "编辑装配"]
	button.icon = Icons.get_icon(action[0], 15, ThemeKit.HIGHLIGHT)
	button.text = action[1]

func sync() -> void:
	var current: Dictionary = app.selected_part()
	sync_action(current)
	style_button.disabled = not editable(current)
	opacity.editable = not style_button.disabled
	blend.disabled = style_button.disabled
	var appearance: Dictionary = current.get("appearance", {})
	if not opacity.scrubbing: opacity.set_value_no_signal(float(appearance.get("opacity", 1.0)) * 100)
	blend.select(LayerStyle.BLENDS.keys().find(appearance.get("blend", "normal")))
	for part in app.doc.model.parts:
		if not rows.has(part.id) or part.get("kind", "part") == "joint" or part.has("text_layer"): continue
		var row: TreeItem = rows[part.id]
		var asset: String = app.current_asset(part)
		var texture: Texture2D = app.doc.textures.get(asset)
		if texture == null or row.get_meta("texture_id", 0) == texture.get_instance_id(): continue
		var key := texture.get_instance_id()
		row.set_meta("texture_id", key)
		if not thumbnails.has(key):
			if thumbnails.size() >= 512: thumbnails.erase(thumbnails.keys()[0])
			thumbnails[key] = thumbnail(app.doc.images[asset])
		row.set_icon(0, thumbnails[key])

func thumbnail(source: Image) -> Texture2D:
	var image := source.duplicate() as Image
	var scale := 20.0 / maxi(image.get_width(), image.get_height())
	var extent := Vector2i((Vector2(image.get_size()) * scale).round()).max(Vector2i.ONE)
	image.resize(extent.x, extent.y, Image.INTERPOLATE_NEAREST)
	image.convert(Image.FORMAT_RGBA8)
	var tile := Image.create_empty(24, 24, false, Image.FORMAT_RGBA8)
	tile.fill(ThemeKit.CANVAS)
	tile.blend_rect(image, Rect2i(Vector2i.ZERO, extent), (tile.get_size() - extent) / 2)
	return ImageTexture.create_from_image(tile)
