shader_type canvas_item;

// Scheme B Anti-Aliased Parallelogram Skew Clip & Frame Shader.
// Clips any Control / ColorRect / TextureRect into a crisp ZZZ-style slanted frame
// with pixel-accurate Euclidean border, optional top neon accent bar, and smooth AA.
// Pure procedural math, zero screen reads -> 60 FPS safe on Mobile Vulkan.

uniform float skew_x : hint_range(-0.35, 0.35) = 0.14;
uniform float border_px : hint_range(0.0, 12.0) = 2.0;
uniform vec4 border_color : source_color = vec4(0.851, 1.0, 0.247, 1.0);
uniform vec4 accent_top_color : source_color = vec4(0.851, 1.0, 0.247, 0.0);
uniform float accent_top_px : hint_range(0.0, 12.0) = 3.0;
uniform float inset_px : hint_range(0.0, 8.0) = 1.0;
uniform vec2 rect_size = vec2(0.0, 0.0);

void fragment() {
	vec4 base = texture(TEXTURE, UV) * COLOR;

	// Recover exact pixel dimensions automatically when rect_size is omitted.
	vec2 size = (rect_size.x > 1.0 && rect_size.y > 1.0)
		? rect_size
		: (vec2(1.0) / max(fwidth(UV), vec2(0.0001)));

	vec2 p = UV * size;

	// Clamp horizontal slant so narrow badges never self-invert.
	float max_dx = size.x * 0.42;
	float raw_dx = abs(skew_x) * size.y;
	float dx_total = min(raw_dx, max_dx);
	float s = (size.y > 0.5) ? (sign(skew_x) * (dx_total / size.y)) : 0.0;

	// Positive skew_x leans top edge right & bottom edge left (forward italic slant).
	float shift = (0.5 * size.y - p.y) * s;
	float half_w = max(1.0, 0.5 * (size.x - dx_total) - inset_px);
	float half_h = max(1.0, 0.5 * size.y - inset_px);

	// True Euclidean signed distances to the 4 parallelogram edges in pixel units.
	float inv_norm = inversesqrt(1.0 + s * s);
	float d_x = (abs((p.x - 0.5 * size.x) - shift) - half_w) * inv_norm;
	float d_y = abs(p.y - 0.5 * size.y) - half_h;
	float sdf = max(d_x, d_y);

	// Crisp 1.5px subpixel anti-aliased outer silhouette mask.
	float outer_mask = 1.0 - smoothstep(-0.75, 0.75, sdf);
	if (outer_mask <= 0.001) {
		COLOR = vec4(0.0);
	} else {
		vec3 col = base.rgb;
		float out_alpha = base.a * outer_mask;

		// Inner border ring.
		if (border_px > 0.05 && border_color.a > 0.001) {
			float inner_mask = 1.0 - smoothstep(-0.75, 0.75, sdf + border_px);
			float border_mask = clamp(outer_mask - inner_mask, 0.0, 1.0);
			col = mix(col, border_color.rgb, border_mask * border_color.a);
			out_alpha = max(out_alpha, border_mask * border_color.a);
		}

		// Optional neon top accent bar cleanly clipped inside the slanted frame.
		if (accent_top_px > 0.05 && accent_top_color.a > 0.001) {
			float top_sdf = (p.y - inset_px) - accent_top_px;
			float top_mask = (1.0 - smoothstep(-0.75, 0.75, top_sdf)) * outer_mask;
			col = mix(col, accent_top_color.rgb, top_mask * accent_top_color.a);
			out_alpha = max(out_alpha, top_mask * accent_top_color.a);
		}

		COLOR = vec4(col, clamp(out_alpha, 0.0, 1.0));
	}
}
