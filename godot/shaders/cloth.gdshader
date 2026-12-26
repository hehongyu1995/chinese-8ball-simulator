shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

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

uniform vec4 ball_ao_positions[16];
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

	// Worsted wool micro-weave & directional nap grain.
	float fine_weave = value_noise(vec2(xz.x * 520.0, xz.y * 620.0));
	float mid_nap = value_noise(vec2(xz.x * 26.0, xz.y * 54.0));
	float broad_var = value_noise(xz * 3.8);
	float grain = (fine_weave - 0.5) * 0.055 + (mid_nap - 0.5) * 0.032 + (broad_var - 0.5) * 0.042;

	// Subtle overhead tournament glow grading toward cloth_edge near rails.
	float center_glow = 1.0 - smoothstep(0.15, 1.48, length(xz * vec2(0.75, 1.25)));
	vec3 cloth = mix(cloth_edge, cloth_base, 0.62 + 0.38 * center_glow);
	cloth *= (1.0 + grain);

	// Soft ambient darkening near straight cushions & pocket mouths.
	float dx = max(0.0, half_length - abs(xz.x));
	float dz = max(0.0, half_width - abs(xz.y));
	float rail_ao = smoothstep(0.0, 0.090, min(dx, dz));
	cloth *= mix(0.68, 1.0, rail_ao);

	// Authentic subtle break-lane, head-spot & foot-spot chalk dust patina (2-4%).
	float chalk_tex = value_noise(xz * 14.0) * 0.60 + value_noise(xz * 42.0) * 0.40;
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

	// Real-time analytical 16-ball contact ambient occlusion shadows.
	float ao_accum = 0.0;
	if (contact_ao_enabled > 0.5) {
		float r2 = max(ball_ao_radius * ball_ao_radius, 0.00001);
		for (int i = 0; i < 16; i++) {
			vec4 bp = ball_ao_positions[i];
			if (bp.w > 0.01) {
				vec2 dvec = xz - bp.xz;
				float d2 = dot(dvec, dvec);
				if (d2 < r2 * 16.0) {
					float h_fade = clamp(1.0 - max(0.0, bp.y - ball_ao_radius) / (ball_ao_radius * 2.5), 0.0, 1.0)
					             * clamp((bp.y + 0.015) / (ball_ao_radius + 0.015), 0.0, 1.0);
					float core = exp(-d2 / (0.42 * r2)) * 0.54;
					float pen = exp(-d2 / (1.85 * r2)) * 0.22;
					ao_accum = max(ao_accum, (core + pen) * h_fade * bp.w);
				}
			}
		}
	}
	cloth *= (1.0 - clamp(ao_accum, 0.0, 0.70));

	// Warm wool Fresnel velvety sheen on low-angle shots.
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fuzz = pow(max(1.0 - ndv, 0.0001), 3.0) * 0.16;
	cloth += cloth_sheen * fuzz * (1.0 - clamp(ao_accum * 0.75, 0.0, 0.65));

	ALBEDO = clamp(cloth, vec3(0.0), vec3(1.0));
	NORMAL_MAP = texture(cloth_normal_tex, xz * 7.5).rgb;
	NORMAL_MAP_DEPTH = cloth_normal_depth;
	AO = 1.0 - clamp(ao_accum * 0.85, 0.0, 0.65);
	ROUGHNESS = clamp(0.89 - 0.05 * center_glow + (fine_weave - 0.5) * 0.04, 0.80, 0.96);
	SPECULAR = 0.12;
	METALLIC = 0.0;
}
