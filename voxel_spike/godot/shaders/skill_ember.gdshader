// 砾垣 · 技能体素火块（Claude 设计）
// 不受场景光照，但按世界法线给顶面/侧面/底面不同亮度，保留体素的块面感。
// 颜色可以大于 1，用来让火心在 AgX 色调映射后仍然够亮。
shader_type spatial;
render_mode unshaded, shadows_disabled;

varying float shade;

void vertex() {
	vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	shade = 0.78 + 0.22 * n.y + 0.07 * n.x;
}

void fragment() {
	ALBEDO = COLOR.rgb * shade;
}
