shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// Cloth-projected radial target zone shader for Academy challenges.
// Shows soft tinted interior disc + pulsing outer pass ring + inner gold 3-star bullseye ring & center cross.

uniform float bullseye_ratio : hint_range(0.1, 0.85) = 0.45;
uniform vec4 outer_color : source_color = vec4(0.24, 0.96, 0.82, 0.92);
uniform vec4 bullseye_color : source_color = vec4(1.0, 0.82, 0.24, 0.96);
uniform float fill_alpha : hint_range(0.0, 0.4) = 0.11;
uniform float pulse_speed = 2.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	if (r > 1.02) {
		discard;
	}

	float aa = max(fwidth(r), 0.014);
	float pulse = 0.84 + 0.16 * sin(TIME * pulse_speed);

	// Soft interior disc (outer zone + slight warm tint inside bullseye).
	float outer_fill = (1.0 - smoothstep(0.98 - aa, 0.98 + aa, r)) * fill_alpha;
	float inner_fill = (1.0 - smoothstep(bullseye_ratio - aa, bullseye_ratio + aa, r)) * (fill_alpha * 0.90);

	// Crisp outer pass ring.
	float outer_ring = (1.0 - smoothstep(0.032, 0.032 + aa * 1.4, abs(r - 0.955))) * pulse;

	// Subtle dashed radial ticks near midpoint.
	float ang = atan(p.y, p.x);
	float tick_ang = step(0.35, fract(ang * 2.546479)); // ~16 evenly spaced dashes
	float outer_inner_glow = pow(max(1.0 - smoothstep(0.0, 0.09, abs(r - 0.955)), 0.0001), 2.2) * 0.22 * tick_ang;

	// Crisp inner gold 3-star bullseye ring.
	float bull_ring = (1.0 - smoothstep(0.028, 0.028 + aa * 1.3, abs(r - bullseye_ratio))) * (0.90 + 0.10 * sin(TIME * pulse_speed + 1.1));

	// Small crisp gold center cross.
	float cross_x = (1.0 - smoothstep(0.016, 0.016 + aa, abs(p.y))) * (1.0 - smoothstep(0.085, 0.095, abs(p.x)));
	float cross_y = (1.0 - smoothstep(0.016, 0.016 + aa, abs(p.x))) * (1.0 - smoothstep(0.085, 0.095, abs(p.y)));
	float cross_mask = max(cross_x, cross_y) * 0.85;

	float gold_mask = clamp(bull_ring + cross_mask, 0.0, 1.0);
	float mint_mask = clamp(outer_ring + outer_inner_glow, 0.0, 1.0);

	vec3 col = outer_color.rgb * (outer_fill + mint_mask * outer_color.a)
		+ bullseye_color.rgb * (inner_fill + gold_mask * bullseye_color.a);
	float alpha = clamp(outer_fill + inner_fill + mint_mask * outer_color.a + gold_mask * bullseye_color.a, 0.0, 1.0);
	if (alpha <= 0.002) {
		discard;
	}

	ALBEDO = col / max(alpha, 0.001);
	ALPHA = alpha;
}
