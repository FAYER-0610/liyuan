shader_type spatial;
render_mode unshaded;

uniform vec4 ink : source_color = vec4(0.180392, 0.133333, 0.219608, 1.0);

void fragment() {
    ALBEDO = mix(ink.rgb, COLOR.rgb, 0.20);
}
