shader_type canvas_item;

// Scheme B (ZZZ x Streetball Techwear) Lightweight Panel Surface Shader.
// Pure procedural math, zero screen reads, zero blur passes -> 60 FPS safe on Mobile Vulkan.
// Overlays subtle diagonal industrial stripes, micro halftone dots, and an optional
// top-right neon refraction sweep while preserving the underlying StyleBox/Control alpha.

uniform vec4 sheen_color : source_color = vec4(0.851, 1.0, 0.247, 1.0);
uniform float sheen_strength : hint_range(0.0, 0.8) = 0.16;
uniform float sheen_speed : hint_range(0.0, 2.0) = 0.22;
uniform float sheen_width : hint_range(0.05, 0.6) = 0.22;
uniform float sheen_pos_override : hint_range(-1.0, 2.0) = -1.0;

uniform float stripe_density : hint_range(0.02, 0.5) = 0.11;
uniform float stripe_alpha : hint_range(0.0, 0.25) = 0.045;
uniform float dot_spacing : hint_range(4.0, 32.0) = 10.0;
uniform float dot_alpha : hint_range(0.0, 0.25) = 0.038;

uniform vec4 top_glow_color : source_color = vec4(0.851, 1.0, 0.247, 1.0);
uniform float top_glow_strength : hint_range(0.0, 0.45) = 0.08;
uniform vec2 panel_size = vec2(0.0, 0.0);

varying vec2 v_local_pos;

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	vec4 base = texture(TEXTURE, UV) * COLOR;
	if (base.a <= 0.001) {
		COLOR = base;
	} else {
		vec2 px = v_local_pos;
		vec2 norm_uv = (panel_size.x > 1.0 && panel_size.y > 1.0)
			? clamp(px / panel_size, vec2(0.0), vec2(1.0))
			: UV;

		// 1. Subtle 45-deg industrial techwear diagonal stripe weave (pixel-locked, zero stretch).
		float diag = (px.x + px.y) * stripe_density;
		float stripe_wave = smoothstep(0.68, 0.88, fract(diag)) - smoothstep(0.88, 0.99, fract(diag));
		vec3 col = base.rgb + vec3(stripe_wave * stripe_alpha);

		// 2. Micro halftone grid concentrated slightly toward bottom-right corner.
		vec2 cell = fract(px / max(dot_spacing, 4.0)) - vec2(0.5);
		float dot_mask = 1.0 - smoothstep(0.14, 0.26, length(cell));
		float corner_weight = mix(0.35, 1.0, clamp((norm_uv.x + norm_uv.y) * 0.5, 0.0, 1.0));
		col += vec3(dot_mask * dot_alpha * corner_weight);

		// 3. Top-right neon corner glow wash.
		float tr_dist = length((norm_uv - vec2(1.0, 0.0)) * vec2(1.15, 1.55));
		float tr_glow = exp(-tr_dist * tr_dist * 3.4) * top_glow_strength;
		col += top_glow_color.rgb * tr_glow;

		// 4. Optional diagonal neon refraction scanline sweep.
		if (sheen_strength > 0.001) {
			float phase = (sheen_pos_override >= 0.0)
				? sheen_pos_override
				: fract(TIME * sheen_speed * 0.35) * 2.4 - 0.5;
			float sweep_coord = norm_uv.x * 0.85 + norm_uv.y * 0.45;
			float d_band = abs(sweep_coord - phase);
			float band = exp(-(d_band * d_band) / max(sheen_width * sheen_width * 0.18, 0.001));
			float tr_focus = smoothstep(0.15, 1.0, norm_uv.x + (1.0 - norm_uv.y) * 0.55);
			col += sheen_color.rgb * (band * sheen_strength * tr_focus);
		}

		COLOR = vec4(col, base.a);
	}
}
