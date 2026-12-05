// 砾垣 · 技能笔触/地面焦痕（Claude 设计）
// 顶点色给颜色与透明度，UV.x 给“火心提亮”倍数：火心 >1，墨边 =0。
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

void fragment() {
	ALBEDO = COLOR.rgb * (1.0 + UV.x);
	ALPHA = COLOR.a;
}
