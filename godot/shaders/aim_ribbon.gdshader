shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// Crisp 4K studio aiming ribbon shader.
// Vertex convention:
//   UV.x  : 0.0..1.0 across ribbon width (0.5 = center spine)
//   UV.y  : 0.0..1.0 normalized progress along ribbon
//   UV2.x : cumulative physical distance in meters along ribbon
//   COLOR : rgb = sRGB base color, a = per-vertex opacity (tail fade)
// shape_mode:
//   0 = ribbon strip (solid beam or smooth rounded dashes/beads)
//   1 = filled anti-aliased disc (contact kiss dot)
//   2 = filled anti-aliased swept chevron arrowhead

uniform float dash_period = 0.0;
uniform float dash_duty : hint_range(0.05, 0.95) = 0.52;
uniform float core_sharpness : hint_range(0.5, 6.0) = 2.2;
uniform float edge_shadow : hint_range(0.0, 1.0) = 0.36;
uniform float pulse_speed = 0.0;
uniform float core_boost : hint_range(0.0, 0.6) = 0.26;
uniform int shape_mode = 0;

vec3 srgb_to_linear(vec3 c) {
	vec3 lo = c / 12.92;
	vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
	return mix(lo, hi, step(vec3(0.04045), c));
}

void fragment() {
	vec3 base_lin = srgb_to_linear(clamp(COLOR.rgb, vec3(0.0), vec3(1.0)));
	float v_alpha = clamp(COLOR.a, 0.0, 1.0);
	float shimmer = (pulse_speed > 0.0 && dash_period <= 0.0)
		? (0.86 + 0.14 * sin(TIME * pulse_speed * 2.2))
		: 1.0;

	vec3 bright_rgb = base_lin;
	float b_a = 0.0;
	float s_a = 0.0;

	if (shape_mode == 1) {
		// Anti-aliased contact kiss dot with crisp dark halo.
		vec2 p = (UV - vec2(0.5)) * 2.0;
		float r = length(p);
		float aa = max(fwidth(r), 0.025);
		float fill = 1.0 - smoothstep(0.58 - aa, 0.58 + aa, r);
		float core = 1.0 - smoothstep(0.0, 0.48, r);
		float shadow = 1.0 - smoothstep(0.46, 0.96, r);
		bright_rgb = mix(base_lin, vec3(1.0), core * 0.48);
		b_a = fill * v_alpha * shimmer;
		s_a = shadow * edge_shadow * v_alpha;
	} else if (shape_mode == 2) {
		// Sleek swept chevron arrowhead (UV.y = 0 back, 1 tip).
		vec2 q = vec2(abs(UV.x - 0.5) * 2.0, UV.y);
		vec2 a = vec2(0.0, 0.90);
		vec2 b = vec2(0.78, 0.14);
		vec2 c = vec2(0.0, 0.34);
		vec2 n_out = normalize(vec2(a.y - b.y, b.x - a.x));
		vec2 n_in = normalize(vec2(b.y - c.y, c.x - b.x));
		float sd = max(dot(q - a, n_out), dot(q - c, n_in));
		float aa = max(fwidth(sd), 0.018);
		float fill = 1.0 - smoothstep(-aa, aa, sd);
		float core = (1.0 - smoothstep(0.0, 0.56, q.x)) * (0.45 + 0.55 * q.y);
		float shadow = 1.0 - smoothstep(-0.01, 0.14, sd);
		bright_rgb = mix(base_lin, vec3(1.0), core * core_boost * 1.15);
		b_a = fill * v_alpha * shimmer;
		s_a = shadow * edge_shadow * 0.95 * v_alpha;
	} else {
		// Ribbon beam / rounded dashes.
		float d = abs(UV.x - 0.5) * 2.0;
		float aa_d = max(fwidth(d), 0.02);

		float core = pow(max(1.0 - smoothstep(0.0, 0.48, d), 0.0001), core_sharpness);
		float body = 1.0 - smoothstep(max(0.22 - aa_d, 0.0), 0.68 + aa_d, d);
		float glow = pow(max(1.0 - smoothstep(0.0, 1.0, d), 0.0001), 1.95) * 0.38;
		float beam_alpha = clamp(body * 0.90 + glow, 0.0, 1.0);
		float shadow_mask = (1.0 - smoothstep(0.38, 0.98, d)) * edge_shadow;

		float dash_mask = 1.0;
		float dash_shadow_mask = 1.0;
		if (dash_period > 0.0001) {
			float phase = UV2.x / dash_period - TIME * (pulse_speed * 0.32);
			float local = abs(fract(phase) - 0.5);
			float half_duty = dash_duty * 0.5 * (1.0 - 0.20 * d * d);
			float aa_l = max(fwidth(phase), 0.028);
			dash_mask = 1.0 - smoothstep(max(half_duty - aa_l, 0.0), half_duty + aa_l, local);
			float s_half = min(half_duty + 0.065, 0.49);
			dash_shadow_mask = 1.0 - smoothstep(max(s_half - aa_l * 1.6, 0.0), s_half + aa_l * 1.6, local);
		}

		bright_rgb = mix(base_lin, vec3(1.0), core * core_boost);
		b_a = beam_alpha * dash_mask * v_alpha * shimmer;
		s_a = shadow_mask * dash_shadow_mask * v_alpha;
	}

	// Composite bright luminous beam over subtle dark contrast skirt.
	vec3 dark_rgb = vec3(0.012, 0.018, 0.024);
	float out_a = b_a + s_a * (1.0 - b_a);
	if (out_a <= 0.001) {
		discard;
	}
	vec3 out_rgb = (bright_rgb * b_a + dark_rgb * s_a * (1.0 - b_a)) / out_a;

	ALBEDO = out_rgb;
	ALPHA = clamp(out_a, 0.0, 1.0);
}
