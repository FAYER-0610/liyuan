shader_type spatial;
render_mode cull_back, shadows_disabled;

uniform float opacity = 1.0;

void fragment() {
	ALBEDO = COLOR.rgb;
	EMISSION = COLOR.rgb * 0.14;
	ROUGHNESS = 0.92;
	ALPHA = opacity;
}
