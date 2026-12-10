shader_type canvas_item;
render_mode unshaded;

varying vec4 tint;
uniform bool has_mask = false;
uniform sampler2D layer_mask : filter_nearest, repeat_disable;

void vertex() {
	tint = COLOR;
}

void fragment() {
	float alpha = tint.a * texture(TEXTURE, UV).a;
	if (has_mask) { alpha *= texture(layer_mask, UV).r; }
	COLOR = vec4(tint.rgb, alpha);
}
