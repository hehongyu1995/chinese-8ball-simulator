shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_roughness_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 wear_uv_offset = vec2(0.0);
uniform float wear_uv_scale = 1.55;
uniform float wear_strength : hint_range(0.0, 2.0) = 1.0;
uniform float base_roughness : hint_range(0.02, 0.30) = 0.055;
uniform float base_clearcoat : hint_range(0.0, 1.0) = 0.96;
uniform float base_clearcoat_roughness : hint_range(0.01, 0.25) = 0.032;

// Hot-Hand Combo Fireball level (Ball_0 cue ball only: 0=normal, 1=heating up, 2=on fire, 3=blue plasma supernova).
uniform float hot_level : hint_range(0.0, 3.0) = 0.0;

varying vec3 v_world_pos;
varying vec3 v_local_pos;

float _hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float _noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = _hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = _hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = _hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = _hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = _hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = _hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = _hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = _hash31(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
		f.z
	);
}

void vertex() {
	v_local_pos = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 tex = texture(albedo_tex, UV).rgb;
	vec2 wuv = UV * vec2(wear_uv_scale * 2.0, wear_uv_scale) + wear_uv_offset;
	float wear_r = texture(wear_roughness_tex, wuv).r;

	// Subtle chalk & micro-scuff desaturation on worn patches so specular highlights read naturally.
	tex = mix(tex, vec3(0.86, 0.88, 0.90), clamp(wear_r * wear_strength * 0.075, 0.0, 0.14));

	ALBEDO = tex;
	NORMAL_MAP = texture(wear_normal_tex, wuv).rgb;
	NORMAL_MAP_DEPTH = 0.45 * wear_strength;
	METALLIC = 0.0;
	SPECULAR = 0.68;
	ROUGHNESS = clamp(base_roughness + wear_r * 0.26 * wear_strength, 0.035, 0.52);
	CLEARCOAT = clamp(base_clearcoat - wear_r * 0.34 * wear_strength, 0.25, 1.0);
	CLEARCOAT_ROUGHNESS = clamp(base_clearcoat_roughness + wear_r * 0.16 * wear_strength, 0.02, 0.32);

	// Subtle bottom-hemisphere contact grounding against worsted cloth.
	AO = mix(0.76, 1.0, smoothstep(0.0, 0.015, v_world_pos.y));

	// NBA-Jam style "Hot Hand" animated fireball / blue plasma corona on the cue ball!
	if (hot_level > 0.01) {
		float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		float fresnel = pow(1.0 - ndotv, 2.05);

		// Multi-octave rising turbulent flame veins in local sphere space.
		vec3 fp = v_local_pos * 54.0 + vec3(0.0, -TIME * 5.6, TIME * 1.6);
		float f1 = _noise3(fp);
		float f2 = _noise3(fp * 2.15 + vec3(TIME * 2.6, -TIME * 7.8, -TIME * 1.1));
		float f3 = _noise3(fp * 4.2 + vec3(-TIME * 3.1, -TIME * 10.5, TIME * 2.2));
		float flame = clamp(f1 * 0.52 + f2 * 0.32 + f3 * 0.16, 0.0, 1.0);
		float veins = smoothstep(0.28, 0.78, flame);
		float crests = smoothstep(0.66, 0.92, flame);
		float arc_ridge = 1.0 - abs(f2 * 2.0 - 1.0);
		float lightning = smoothstep(0.76, 0.96, arc_ridge);

		// Tier 1 (0..1): warm golden-amber heating-up aura.
		float t_heat = clamp(hot_level, 0.0, 1.0);
		// Tier 2 (1..2): NBA-Jam blazing molten orange-red fireball!
		float t_fire = clamp(hot_level - 1.0, 0.0, 1.0);
		// Tier 3 (2..3): electric cobalt-violet & neon-cyan plasma supernova!
		float t_blue = clamp(hot_level - 2.0, 0.0, 1.0);

		// Preserve subtle hint of red Pro-Cup spin dots on Tier 1-2.
		float red_dot = clamp((tex.r - max(tex.g, tex.b)) * 3.0, 0.0, 1.0);

		// Pull ALBEDO deeply into high-contrast molten crimson-orange (Tier 2) and midnight-indigo (Tier 3)
		// so overhead studio lights & AgX tonemapping NEVER wash the orb out to pale cream/white!
		vec3 alb_t1 = mix(ALBEDO, vec3(0.95, 0.64, 0.18), 0.28 * t_heat * (1.0 - red_dot * 0.75));
		vec3 alb_t2 = mix(alb_t1, vec3(0.42, 0.05, 0.01), 0.84 * t_fire * (1.0 - red_dot * 0.35));
		ALBEDO = mix(alb_t2, vec3(0.03, 0.06, 0.30), 0.92 * t_blue);

		// Tame white studio clearcoat glare on molten/plasma orbs so fiery chroma dominates.
		float intense_hot = clamp(t_fire + t_blue, 0.0, 1.0);
		CLEARCOAT = mix(CLEARCOAT, 0.28, intense_hot);
		ROUGHNESS = mix(ROUGHNESS, 0.22, intense_hot * 0.75);

		// Tier 1: rich warm golden-amber veins & golden Fresnel rim.
		vec3 heat_col = mix(vec3(1.15, 0.44, 0.02), vec3(1.85, 1.05, 0.10), veins);
		vec3 emit_heat = heat_col * (0.24 * veins + 0.80 * fresnel) * t_heat;

		// Tier 2: blazing lava-red -> vivid molten orange -> licking bright gold crests + bold orange-red corona.
		vec3 fire_vein_col = mix(vec3(2.2, 0.14, 0.005), vec3(3.1, 0.65, 0.015), veins);
		fire_vein_col = mix(fire_vein_col, vec3(3.6, 1.55, 0.12), crests);
		vec3 fire_rim_col = vec3(3.2, 0.38, 0.01);
		vec3 emit_fire = fire_vein_col * (0.18 + 1.05 * veins) + fire_rim_col * fresnel * 1.95;

		// Tier 3: deep midnight-indigo core with electric royal-violet -> sapphire-blue -> crisp lightning-cyan arcs.
		vec3 blue_vein_col = mix(vec3(0.85, 0.12, 3.4), vec3(0.10, 0.58, 3.8), veins);
		blue_vein_col = mix(blue_vein_col, vec3(0.32, 2.5, 4.2), max(crests, lightning));
		vec3 blue_rim_col = vec3(0.76, 0.14, 3.8);
		vec3 emit_blue = blue_vein_col * (0.10 + 0.72 * veins + 0.95 * lightning) + blue_rim_col * fresnel * 2.05;

		vec3 final_emit = mix(emit_heat, emit_fire, t_fire);
		final_emit = mix(final_emit, emit_blue, t_blue);

		float pulse = 0.92 + 0.12 * sin(TIME * 9.5 + flame * 4.5);
		EMISSION = final_emit * pulse;
	}
}
