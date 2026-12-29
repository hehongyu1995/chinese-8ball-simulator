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
uniform float rim_sheen_strength : hint_range(0.0, 1.0) = 0.54;
uniform float glaze_depth_strength : hint_range(0.0, 1.0) = 0.42;

// Hot-Hand Combo Fireball level (Ball_0 cue ball only: 0=normal, 1=heating up, 2=on fire, 3=blue plasma supernova).
uniform float hot_level : hint_range(0.0, 3.0) = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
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
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 tex = texture(albedo_tex, UV).rgb;
	vec2 wuv = UV * vec2(wear_uv_scale * 2.0, wear_uv_scale) + wear_uv_offset;
	float wear_r = texture(wear_roughness_tex, wuv).r;

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel_coat = pow(1.0 - ndotv, 3.2);
	float fresnel_broad = pow(1.0 - ndotv, 1.80);
	vec3 wn = normalize(v_world_normal);

	// Subtle phenolic resin optical glaze depth: richer core pigment head-on, clean lacquer grazing falloff.
	float luma = dot(tex, vec3(0.2126, 0.7152, 0.0722));
	vec3 chroma = tex - vec3(luma);
	float glaze_rich = mix(1.0, 1.0 + 0.10 * glaze_depth_strength, ndotv * ndotv);
	tex = clamp(vec3(luma) + chroma * glaze_rich, vec3(0.0), vec3(1.0));

	// Subtle chalk & micro-scuff desaturation on worn patches so specular highlights read naturally.
	tex = mix(tex, vec3(0.86, 0.88, 0.90), clamp(wear_r * wear_strength * 0.075, 0.0, 0.14));

	float scuff_damp = clamp(1.0 - wear_r * wear_strength * 0.45, 0.35, 1.0);

	ALBEDO = tex;
	NORMAL_MAP = texture(wear_normal_tex, wuv).rgb;
	NORMAL_MAP_DEPTH = 0.45 * wear_strength;
	METALLIC = 0.0;
	SPECULAR = clamp(0.74 + fresnel_broad * 0.15 * rim_sheen_strength, 0.50, 0.94);
	ROUGHNESS = clamp(base_roughness + wear_r * 0.25 * wear_strength, 0.030, 0.52);
	CLEARCOAT = clamp(base_clearcoat + fresnel_coat * 0.04 * rim_sheen_strength - wear_r * 0.32 * wear_strength, 0.25, 1.0);
	CLEARCOAT_ROUGHNESS = clamp(base_clearcoat_roughness * mix(1.0, 0.62, fresnel_broad) + wear_r * 0.15 * wear_strength, 0.014, 0.32);

	// Smooth bottom-hemisphere contact grounding against cloth + natural pocket-well descent darkening.
	float h_ao = smoothstep(-0.002, 0.024, v_world_pos.y);
	float n_down = smoothstep(-0.88, 0.20, wn.y);
	float contact_ao = mix(0.66, 1.0, clamp(h_ao * 0.65 + n_down * 0.35, 0.0, 1.0));
	float pocket_fade = smoothstep(-0.11, -0.004, v_world_pos.y);
	AO = mix(0.48, contact_ao, pocket_fade);
	AO_LIGHT_AFFECT = 0.30;

	// Dual-layer phenolic clearcoat rim sheen (subtle studio glaze separation, strictly below HDR bloom threshold).
	float up_hemi = smoothstep(-0.22, 0.82, wn.y);
	float bottom_clear = smoothstep(0.004, 0.022, v_world_pos.y);
	vec3 studio_rim = mix(vec3(0.96, 0.94, 0.90), tex * 0.50 + vec3(0.50), 0.30);
	EMISSION = studio_rim * fresnel_coat * (0.048 + 0.068 * up_hemi) * rim_sheen_strength * scuff_damp * bottom_clear * pocket_fade;

	// NBA-Jam style "Hot Hand" animated fireball / blue plasma corona on the cue ball!
	if (hot_level > 0.01) {
		float fresnel = pow(1.0 - ndotv, 2.20);

		// Domain-warped 3-octave rising turbulent flame & plasma filaments in local sphere space.
		vec3 fp = v_local_pos * 56.0 + vec3(0.0, -TIME * 5.4, TIME * 1.5);
		float f1 = _noise3(fp);
		vec3 warp = vec3(f1 - 0.5, (f1 - 0.5) * 0.65, 0.5 - f1) * 0.92;
		float f2 = _noise3(fp * 2.15 + warp + vec3(TIME * 2.5, -TIME * 7.6, -TIME * 1.1));
		float f3 = _noise3(fp * 4.25 - warp * 0.80 + vec3(-TIME * 3.0, -TIME * 10.2, TIME * 2.1));
		float flame = clamp(f1 * 0.48 + f2 * 0.34 + f3 * 0.18, 0.0, 1.0);
		float veins = smoothstep(0.32, 0.80, flame);
		float vein_sharp = veins * veins;
		float crests = smoothstep(0.70, 0.93, flame);

		// Shimmering heatwave rim & crisp crackling electric arc pulsation.
		float rim_shimmer = 0.76 + 0.34 * f2 + 0.16 * sin(TIME * 7.4 + v_local_pos.y * 28.0 + f1 * 6.0);
		float heat_rim = fresnel * rim_shimmer;
		float arc_a = 1.0 - abs(f2 * 2.0 - 1.0);
		float arc_b = 1.0 - abs(f3 * 2.0 - 1.0);
		float arc_pulse = 0.62 + 0.38 * sin(TIME * 14.0 + f1 * 8.5);
		float lightning = smoothstep(0.85, 0.975, arc_a) * (0.55 + 0.45 * smoothstep(0.68, 0.94, arc_b)) * arc_pulse;
		float ember_crackle = smoothstep(0.86, 0.98, arc_b) * (0.35 + 0.65 * veins);

		// Tier 1 (0..1): warm golden-amber heating-up aura.
		float t_heat = clamp(hot_level, 0.0, 1.0);
		// Tier 2 (1..2): NBA-Jam blazing molten crimson-orange fireball!
		float t_fire = clamp(hot_level - 1.0, 0.0, 1.0);
		// Tier 3 (2..3): deep midnight-cobalt & crisp electric-cyan plasma supernova!
		float t_blue = clamp(hot_level - 2.0, 0.0, 1.0);

		// Preserve subtle hint of red Pro-Cup spin dots on Tier 1-2.
		float red_dot = clamp((tex.r - max(tex.g, tex.b)) * 3.0, 0.0, 1.0);

		// Pull ALBEDO deeply into high-contrast molten obsidian-crimson (Tier 2) and midnight-indigo (Tier 3)
		// so overhead studio lights & AgX tonemapping NEVER wash the orb out to pale peach/lavender!
		vec3 alb_t1 = mix(ALBEDO, vec3(0.92, 0.56, 0.14), 0.30 * t_heat * (1.0 - red_dot * 0.75));
		vec3 alb_t2 = mix(alb_t1, vec3(0.26, 0.025, 0.004), 0.90 * t_fire * (1.0 - red_dot * 0.30));
		ALBEDO = mix(alb_t2, vec3(0.015, 0.035, 0.20), 0.95 * t_blue);

		// Tame white studio clearcoat glare on molten/plasma orbs so fiery chroma dominates.
		float intense_hot = clamp(t_fire + t_blue, 0.0, 1.0);
		CLEARCOAT = mix(CLEARCOAT, 0.22, intense_hot);
		ROUGHNESS = mix(ROUGHNESS, 0.24, intense_hot * 0.78);
		SPECULAR = mix(SPECULAR, 0.38, intense_hot);

		// Tier 1: rich warm golden-amber veins & breathing golden heatwave rim.
		vec3 heat_col = mix(vec3(1.15, 0.38, 0.015), vec3(1.85, 0.92, 0.08), veins);
		vec3 emit_heat = heat_col * (0.20 * veins + 0.68 * heat_rim) * t_heat;

		// Tier 2: deep lava-crimson core -> blazing molten orange veins -> bright gold ember crests + heatwave rim.
		vec3 fire_vein_col = mix(vec3(1.90, 0.07, 0.002), vec3(2.95, 0.44, 0.008), veins);
		fire_vein_col = mix(fire_vein_col, vec3(3.45, 1.28, 0.07), max(crests, ember_crackle * 0.72));
		vec3 fire_rim_col = mix(vec3(2.85, 0.22, 0.005), vec3(3.25, 0.76, 0.04), f3);
		vec3 emit_fire = fire_vein_col * (0.08 + 0.96 * vein_sharp + 0.34 * ember_crackle) + fire_rim_col * heat_rim * 1.48;

		// Tier 3: deep midnight-cobalt core -> royal sapphire filaments -> razor-crisp pulsing cyan plasma arcs.
		vec3 blue_vein_col = mix(vec3(0.24, 0.06, 2.75), vec3(0.05, 0.48, 3.45), veins);
		blue_vein_col = mix(blue_vein_col, vec3(0.18, 2.15, 3.95), max(crests * 0.70, lightning));
		vec3 blue_rim_col = mix(vec3(0.32, 0.12, 3.25), vec3(0.12, 1.38, 3.75), lightning * 0.65 + f3 * 0.35);
		vec3 emit_blue = blue_vein_col * (0.05 + 0.58 * vein_sharp + 1.15 * lightning) + blue_rim_col * heat_rim * 1.45;

		vec3 final_emit = mix(emit_heat, emit_fire, t_fire);
		final_emit = mix(final_emit, emit_blue, t_blue);

		float pulse = 0.93 + 0.09 * sin(TIME * 8.8 + flame * 4.5);
		vec3 shaped_emit = final_emit * pulse;
		// Hue-preserving scalar peak compression: tames glare without desaturating fiery/plasma chroma.
		float peak = max(max(shaped_emit.r, shaped_emit.g), shaped_emit.b);
		shaped_emit *= 1.0 / (1.0 + peak * 0.18);
		EMISSION = mix(EMISSION, shaped_emit, clamp(hot_level, 0.0, 1.0));
	}
}
