shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 cord_color : source_color = vec3(0.93, 0.92, 0.89);
uniform vec3 cord_shadow_color : source_color = vec3(0.46, 0.45, 0.42);
uniform float freq_u = 14.0;
uniform float freq_v = 5.5;
uniform float cord_width = 0.145;

void fragment() {
	float u = UV.x;
	float v = clamp(UV.y, 0.0, 1.0);

	// Criss-cross diamond cotton cord coordinates.
	float d1 = fract(u * freq_u + v * freq_v) - 0.5;
	float d2 = fract(u * freq_u - v * freq_v) - 0.5;
	float c1 = abs(d1);
	float c2 = abs(d2);
	float dist = min(c1, c2);

	// Slightly thicker woven braids along top mouth and bottom drop ring.
	float edge_braid = (1.0 - smoothstep(0.0, 0.085, v)) + smoothstep(0.88, 1.0, v);
	float w = cord_width + edge_braid * 0.12;

	// Twisted cotton strand profile & knot thickening where cords cross.
	float cross_knot = (1.0 - smoothstep(0.0, w * 1.45, c1)) * (1.0 - smoothstep(0.0, w * 1.45, c2));
	float eff_w = w + cross_knot * 0.045;
	float mask = 1.0 - smoothstep(eff_w - 0.035, eff_w + 0.035, dist);
	mask = clamp(mask + edge_braid * 0.85, 0.0, 1.0);

	// Tubular shading across cord width + subtle spiral ply modulation.
	float profile = clamp(dist / max(eff_w, 0.001), 0.0, 1.0);
	float round_shade = sqrt(max(0.0, 1.0 - profile * profile));
	float twist1 = 0.5 + 0.5 * sin((u * freq_u - v * freq_v) * 42.0);
	float twist2 = 0.5 + 0.5 * sin((u * freq_u + v * freq_v) * 42.0);
	float twist = (c1 < c2) ? twist1 : twist2;
	float ply = mix(0.86, 1.08, twist);

	// Vertical depth darkening inside pocket well.
	float depth_ao = mix(1.0, 0.48, pow(max(v, 0.0001), 0.85));
	vec3 col = mix(cord_shadow_color, cord_color, 0.42 + 0.58 * round_shade);
	col *= ply * depth_ao * (1.0 + cross_knot * 0.08);

	ALBEDO = clamp(col, vec3(0.0), vec3(1.0));
	ROUGHNESS = 0.90;
	SPECULAR = 0.08;
	METALLIC = 0.0;
	ALPHA = mask;
	ALPHA_SCISSOR_THRESHOLD = 0.42;
}
