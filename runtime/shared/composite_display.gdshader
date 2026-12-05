shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 source = texture(TEXTURE, UV);
	COLOR = vec4(source.rgb * tint.rgb * tint.a, source.a * tint.a);
}
