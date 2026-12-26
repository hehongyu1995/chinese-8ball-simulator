shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

uniform vec4 rim_color : source_color = vec4(0.92, 0.98, 1.0, 0.90);
uniform float core_alpha : hint_range(0.0, 0.4) = 0.06;

void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(max(1.0 - ndv, 0.0001), 2.1);
	float alpha = mix(core_alpha, rim_color.a, fresnel);
	// Slight crisp highlight on the grazing glass silhouette without blowing out ACES.
	vec3 col = mix(rim_color.rgb * 0.85, mix(rim_color.rgb, vec3(1.0), 0.22), fresnel);
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
