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

varying vec3 v_world_pos;

void vertex() {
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
}
