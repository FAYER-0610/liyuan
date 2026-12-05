shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

instance uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;

void fragment() {
    ALBEDO = COLOR.rgb;
    if (hit_flash > 0.0) {
        vec3 lifted = mix(sqrt(COLOR.rgb), vec3(1.0), hit_flash);
        ALBEDO = lifted * lifted;
    }
    ROUGHNESS = 0.92;
    EMISSION = COLOR.rgb * 0.16 + vec3(0.05 * hit_flash);
}
