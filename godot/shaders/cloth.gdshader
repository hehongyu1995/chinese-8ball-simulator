shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform vec3 cloth_base : source_color = vec3(0.165, 0.565, 0.225);
uniform vec3 cloth_edge : source_color = vec3(0.115, 0.435, 0.165);
uniform vec3 cloth_sheen : source_color = vec3(0.28, 0.58, 0.24);
uniform vec3 marking_color : source_color = vec3(0.90, 0.94, 0.88);
uniform float half_length = 1.270;
uniform float half_width = 0.635;
uniform float head_spot_x = -0.635;
uniform float foot_spot_x = 0.635;

uniform sampler2D cloth_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float cloth_normal_depth : hint_range(0.0, 1.0) = 0.30;
uniform sampler2D cloth_pattern_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float cloth_pattern_strength : hint_range(0.0, 1.0) = 0.0;

// Directional worsted/nap anisotropic sheen (head -> foot along +X) and soft arena edge vignette.
uniform vec2 nap_direction = vec2(1.0, 0.0);
uniform float nap_strength : hint_range(0.0, 1.0) = 0.50;
uniform float edge_vignette_strength : hint_range(0.0, 1.0) = 0.54;

uniform vec4 ball_ao_positions[16];
uniform int ball_ao_count = 16;
uniform float ball_ao_radius = 0.028575;
uniform float contact_ao_enabled = 1.0;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 xz = v_world_pos.xz;

	// Single normal-map fetch feeds NORMAL_MAP and subtle worsted wool micro-weave grain;
	// only 1 lightweight value_noise() call handles broad organic cloth variation.
	vec3 cloth_n_sample = texture(cloth_normal_tex, xz * 7.5).rgb;
	float fine_weave = clamp(0.5 + (cloth_n_sample.g - 0.5) * 1.4 + (cloth_n_sample.b - 0.92) * 1.2, 0.0, 1.0);
	float broad_var = value_noise(xz * 3.8);
	float grain = (fine_weave - 0.5) * 0.055 + (broad_var - 0.5) * 0.048;

	// Subtle overhead tournament glow grading toward cloth_edge near rails.
	float center_glow = 1.0 - smoothstep(0.15, 1.48, length(xz * vec2(0.75, 1.25)));
	vec3 cloth = mix(cloth_edge, cloth_base, 0.62 + 0.38 * center_glow);
	cloth *= (1.0 + grain);
	if (cloth_pattern_strength > 0.001) {
		vec2 table_uv = clamp(
			vec2((xz.x / max(half_length, 0.001)) * 0.5 + 0.5, (xz.y / max(half_width, 0.001)) * 0.5 + 0.5),
			vec2(0.001),
			vec2(0.999)
		);
		vec3 tex_col = texture(cloth_pattern_tex, table_uv).rgb;
		vec3 patterned_cloth = tex_col * (0.86 + 0.24 * center_glow) * (1.0 + grain * 0.50);
		cloth = mix(cloth, patterned_cloth, cloth_pattern_strength);
	}

	// Soft ambient darkening near straight cushions & pocket mouths + natural arena perimeter vignette
	// so the central tournament playing field glows naturally while preserving true cloth hue.
	float dx = max(0.0, half_length - abs(xz.x));
	float dz = max(0.0, half_width - abs(xz.y));
	float rail_ao = smoothstep(0.0, 0.092, min(dx, dz));
	vec2 norm_pos = vec2(xz.x / max(half_length, 0.001), xz.y / max(half_width, 0.001));
	float arena_r = length(norm_pos * vec2(0.88, 0.96));
	float edge_vig = smoothstep(0.56, 1.18, arena_r);
	float arena_focus = mix(1.0 + 0.042 * center_glow * edge_vignette_strength, 1.0 - 0.145 * edge_vignette_strength, edge_vig);
	cloth *= mix(0.66, 1.0, rail_ao) * arena_focus;

	// Authentic subtle break-lane, head-spot & foot-spot chalk dust patina (2-4%).
	float chalk_tex = clamp(broad_var * 0.65 + fine_weave * 0.35, 0.0, 1.0);
	float lane_x = smoothstep(head_spot_x - 0.14, head_spot_x + 0.06, xz.x)
	             * (1.0 - smoothstep(foot_spot_x - 0.05, foot_spot_x + 0.22, xz.x));
	float lane_z = exp(-xz.y * xz.y * 42.0);
	float head_chalk = exp(-dot(xz - vec2(head_spot_x, 0.0), xz - vec2(head_spot_x, 0.0)) * 24.0);
	float foot_chalk = exp(-dot(xz - vec2(foot_spot_x, 0.0), xz - vec2(foot_spot_x, 0.0)) * 18.0);
	float patina = clamp((lane_x * lane_z * 0.022 + head_chalk * 0.024 + foot_chalk * 0.028) * (0.55 + 0.90 * chalk_tex), 0.0, 0.042);
	cloth = mix(cloth, vec3(0.76, 0.84, 0.82), patina);

	// Crisp anti-aliased baulk line (x = head_spot_x).
	float aa_x = max(fwidth(xz.x), 0.0012);
	float line_mask = 1.0 - smoothstep(0.0014, 0.0014 + aa_x, abs(xz.x - head_spot_x));
	line_mask *= smoothstep(half_width, half_width - 0.015, abs(xz.y));

	// Head, center, and foot spots.
	float aa_r = max(length(fwidth(xz)), 0.0012);
	float d_head = length(xz - vec2(head_spot_x, 0.0));
	float d_center = length(xz);
	float d_foot = length(xz - vec2(foot_spot_x, 0.0));
	float spot_r = 0.0075;
	float spot_mask = (1.0 - smoothstep(spot_r - aa_r, spot_r + aa_r, d_head))
	                + (1.0 - smoothstep(spot_r - aa_r, spot_r + aa_r, d_center))
	                + (1.0 - smoothstep(spot_r - aa_r, spot_r + aa_r, d_foot));
	// Small white ring inside foot spot for crisp rack apex reading.
	float foot_ring = 1.0 - smoothstep(0.0018, 0.0018 + aa_r, abs(d_foot - 0.0045));
	float mark = clamp(line_mask * 0.50 + spot_mask * 0.72, 0.0, 1.0);
	cloth = mix(cloth, marking_color, mark);
	cloth = mix(cloth, vec3(0.95, 0.96, 0.94), foot_ring * 0.55);

	// Real-time analytical contact AO: loops only over active visible balls with fast polynomial falloff.
	float ao_accum = 0.0;
	if (contact_ao_enabled > 0.5) {
		float inv_r2 = 1.0 / max(ball_ao_radius * ball_ao_radius, 0.00001);
		int count = clamp(ball_ao_count, 0, 16);
		for (int i = 0; i < count; i++) {
			vec4 bp = ball_ao_positions[i];
			if (bp.w > 0.01) {
				vec2 dvec = xz - bp.xz;
				float d2n = dot(dvec, dvec) * inv_r2;
				if (d2n < 6.25) {
					float t_core = max(0.0, 1.0 - d2n * 0.48);
					float t_pen = max(0.0, 1.0 - d2n * 0.16);
					float ao = (t_core * t_core * 0.54 + t_pen * t_pen * 0.22) * bp.w;
					ao_accum = max(ao_accum, ao);
				}
			}
		}
	}
	cloth *= (1.0 - clamp(ao_accum, 0.0, 0.70));

	// Directional worsted/nap anisotropic velvet sheen + warm wool Fresnel fuzz on low-angle shots.
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float om = 1.0 - ndv;
	float grazing = om * om;
	float fuzz = om * om * om * 0.15;

	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float vxz_len = length(view_world.xz);
	vec2 view_horiz = (vxz_len > 0.0001) ? (view_world.xz / vxz_len) : vec2(0.0, 1.0);
	float nap_len = length(nap_direction);
	vec2 nap_n = (nap_len > 0.0001) ? (nap_direction / nap_len) : vec2(1.0, 0.0);
	// +1 when viewing WITH the nap (baulk -> foot, silkier sheen), -1 viewing AGAINST the nap (deeper velvet).
	float nap_align = dot(-view_horiz, nap_n);
	float micro_vis = 1.0 - smoothstep(0.0028, 0.014, aa_r);
	float aniso_wave = (fine_weave - 0.5) * 0.026 * micro_vis * (0.45 + 0.55 * grazing);
	float nap_tone = 1.0 + nap_align * 0.052 * nap_strength * (0.35 + 0.65 * grazing) + aniso_wave * nap_strength;
	float aniso_sheen = (0.045 + 0.065 * clamp(nap_align * 0.5 + 0.5, 0.0, 1.0)) * nap_strength * grazing * (0.55 + 0.45 * center_glow);
	float ao_mask = 1.0 - clamp(ao_accum * 0.75, 0.0, 0.65);

	cloth *= clamp(nap_tone, 0.90, 1.10);
	cloth += cloth_sheen * (fuzz + aniso_sheen) * ao_mask * (1.0 - mark * 0.75);

	ALBEDO = clamp(cloth, vec3(0.0), vec3(1.0));
	NORMAL_MAP = cloth_n_sample;
	NORMAL_MAP_DEPTH = cloth_normal_depth;
	AO = 1.0 - clamp(ao_accum * 0.85, 0.0, 0.65);
	ROUGHNESS = clamp(
		0.89 - 0.05 * center_glow - 0.032 * nap_align * nap_strength * grazing + (fine_weave - 0.5) * 0.04,
		0.78,
		0.96
	);
	SPECULAR = clamp(0.12 + 0.055 * grazing * nap_strength * (0.5 + 0.5 * nap_align), 0.08, 0.22);
	METALLIC = 0.0;
}
