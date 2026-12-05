shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform vec4 meadow : source_color = vec4(0.455, 0.625, 0.325, 1.0);
uniform vec4 clearing : source_color = vec4(0.630, 0.710, 0.405, 1.0);
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float tile_hash(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 tile = floor(ground * 2.1);
	float patch = tile_hash(floor(ground * 0.66));
	float dirt = 1.0 - smoothstep(0.42, 1.22, length(ground / vec2(8.5, 6.0)) + (patch - 0.5) * 0.31);
	float variation = (tile_hash(tile) - 0.5) * 0.033 + (patch - 0.5) * 0.033;
	ALBEDO = mix(meadow.rgb, clearing.rgb, dirt * 0.40) + vec3(variation);
	ROUGHNESS = 1.0;
}
