shader_type canvas_item;

// 2.5D Pseudo-3D Live-Portrait Shader (Mobile Vulkan 60 FPS + Desktop 4K)
// Features:
//  - 2-iteration depth-displaced relief parallax with subtle 3D perspective skew
//  - Continuous torso breathing & foreground talking micro-deform
//  - Procedural natural eye-blink pinch & eyelid crease shading
//  - Organic face-radial expression morph + transient 3-tap motion stretch
//  - Silhouette depth rim light, diagonal victory sheen, mood grading & SDF rounded clip

uniform sampler2D tex_prev : source_color, filter_linear_mipmap;
uniform sampler2D tex_curr : source_color, filter_linear_mipmap;
uniform sampler2D tex_depth : filter_linear;

uniform float expr_blend : hint_range(0.0, 1.0) = 1.0;
uniform float trans_pulse : hint_range(0.0, 1.0) = 0.0;
uniform vec2 tilt_xy = vec2(0.0, 0.0);
uniform float breath = 0.0;
uniform float blink_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec2 eye_center_uv = vec2(0.55, 0.385);
uniform float talk_amp : hint_range(0.0, 1.0) = 0.0;

uniform vec4 rim_color : source_color = vec4(1.0, 0.78, 0.22, 0.55);
uniform float rim_strength : hint_range(0.0, 1.5) = 0.45;
uniform float sheen_pos : hint_range(-0.6, 1.6) = -0.6;
uniform float mood_sat : hint_range(0.5, 1.4) = 1.0;
uniform vec3 mood_tint = vec3(1.0, 1.0, 1.0);
uniform float corner_radius : hint_range(0.0, 0.25) = 0.08;

float sd_rounded_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - (b - vec2(r));
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 uv = UV;
	float base_alpha = COLOR.a;

	// Crisp anti-aliased rounded-rect SDF frame mask.
	float cr = clamp(corner_radius, 0.0, 0.25);
	float sdf = sd_rounded_box(uv - vec2(0.5), vec2(0.5), cr);
	float aa = max(fwidth(sdf), 0.0022);
	float mask_alpha = 1.0 - smoothstep(-aa, aa, sdf);

	// 1. 2-iteration 2.5D relief parallax refinement for clean foreground silhouette.
	float d0 = texture(tex_depth, uv).r;
	vec2 refine_uv = clamp(uv - tilt_xy * (d0 - 0.42) * 0.018, vec2(0.01), vec2(0.99));
	float d = texture(tex_depth, refine_uv).r;

	// Gentle 3D card perspective skew + zoom-in margin so parallax never streaks edges.
	vec2 centered = uv - vec2(0.5, 0.48);
	vec2 skewed = vec2(
		centered.x * (1.0 - centered.y * tilt_xy.y * 0.026),
		centered.y * (1.0 - centered.x * tilt_xy.x * 0.030)
	);
	float zoom = 0.945 - talk_amp * 0.012 - trans_pulse * 0.018;
	vec2 p_uv = vec2(0.5, 0.48) + skewed * zoom - tilt_xy * (d - 0.42) * 0.038;

	// Continuous torso breathing & foreground talking micro-deform.
	float torso_mask = smoothstep(0.54, 0.92, uv.y) * smoothstep(0.35, 0.65, d);
	p_uv.y += torso_mask * breath * 0.0085;
	p_uv.x -= (uv.x - 0.5) * torso_mask * breath * 0.0055;

	float fg_mask = smoothstep(0.50, 0.85, d);
	p_uv.y += fg_mask * talk_amp * 0.005;

	// 2. Subtle procedural eye-blink pinch calibrated to per-opponent eye zone.
	vec2 eye_delta = (p_uv - eye_center_uv) / vec2(0.17, 0.032);
	float eye_mask = exp(-dot(eye_delta, eye_delta) * 1.15) * smoothstep(0.62, 0.88, d);
	vec2 sample_uv = p_uv;
	if (blink_amount > 0.001) {
		// Push sample_uv away from eye_center_uv.y so upper/lower eyelid skin draws inward to close.
		float crease_dir = clamp((sample_uv.y - eye_center_uv.y) / 0.018, -1.0, 1.0);
		sample_uv.y += crease_dir * eye_mask * blink_amount * 0.016;
	}
	vec2 uv_clamped = clamp(sample_uv, vec2(0.003), vec2(0.997));

	// 3. Organic radial expression wave from face center (0.52, 0.42) -> zero flat ghosting.
	float dist_face = length((p_uv - vec2(0.52, 0.42)) * vec2(1.0, 1.15));
	float edge = expr_blend * 1.40 - dist_face * 0.40;
	float w = smoothstep(0.0, 0.38, edge);

	vec3 col_prev = texture(tex_prev, uv_clamped).rgb;
	vec3 col_curr = texture(tex_curr, uv_clamped).rgb;
	vec3 col = mix(col_prev, col_curr, w);

	// Peak-transition 3-tap micro vertical/radial stretch masks eye/mouth swap smoothly.
	if (trans_pulse > 0.01) {
		vec2 radial_dir = normalize(p_uv - vec2(0.52, 0.42) + vec2(0.0001));
		vec2 stretch_off = vec2(0.0, 0.0045 * trans_pulse) + radial_dir * (0.0018 * trans_pulse);
		vec2 uv_a = clamp(uv_clamped + stretch_off, vec2(0.003), vec2(0.997));
		vec2 uv_b = clamp(uv_clamped - stretch_off, vec2(0.003), vec2(0.997));
		vec3 tap_a = mix(texture(tex_prev, uv_a).rgb, texture(tex_curr, uv_a).rgb, w);
		vec3 tap_b = mix(texture(tex_prev, uv_b).rgb, texture(tex_curr, uv_b).rgb, w);
		col = col * 0.52 + (tap_a + tap_b) * 0.24;
	}

	// Eyelid crease darkening during blink.
	if (blink_amount > 0.001) {
		col = mix(col, col * vec3(0.74, 0.64, 0.60), eye_mask * blink_amount * 0.68);
	}

	// 4. Mood saturation & color tint grading.
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(vec3(luma), col, mood_sat);
	col *= mood_tint;

	// Subtle 2.5D depth silhouette rim light to pop character off pool-hall background.
	vec2 rim_dir = normalize(tilt_xy + vec2(0.32, -0.22));
	float d_neighbor = texture(tex_depth, clamp(uv - rim_dir * 0.012, vec2(0.01), vec2(0.99))).r;
	float depth_rim = clamp((d - d_neighbor) * 2.4, 0.0, 1.0) * smoothstep(0.35, 0.70, d);
	col += rim_color.rgb * depth_rim * rim_strength * 0.26;

	// Diagonal victory light sweep (primarily triggered on smug).
	float diag = uv.x * 0.78 + uv.y * 0.62;
	float sheen_band = exp(-pow((diag - sheen_pos) / 0.11, 2.0));
	float sheen_core = exp(-pow((diag - sheen_pos) / 0.036, 2.0));
	float fg_sheen = smoothstep(0.30, 0.62, d);
	float sheen_vis = step(-0.46, sheen_pos) * step(sheen_pos, 1.48);
	col += vec3(1.0, 0.94, 0.76) * (sheen_band * 0.24 + sheen_core * 0.26) * fg_sheen * sheen_vis;

	// Subtle dark vignette + inner mood-colored rim glow near frame edges.
	vec2 vig_d = (uv - vec2(0.5, 0.46)) * vec2(1.12, 1.18);
	float vig = smoothstep(0.45, 0.96, length(vig_d));
	col *= (1.0 - vig * 0.26);

	float inner_rim = smoothstep(-0.085, -0.004, sdf);
	float rim_factor = inner_rim * rim_color.a * rim_strength * (0.68 + 0.32 * talk_amp + 0.28 * trans_pulse);
	col = mix(col, col + rim_color.rgb * 0.85, clamp(rim_factor * 0.62, 0.0, 0.78));

	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.25)), mask_alpha * base_alpha);
}
