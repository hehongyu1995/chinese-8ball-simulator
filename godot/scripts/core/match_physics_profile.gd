class_name MatchPhysicsProfile
extends RefCounted

## Immutable atomic physics snapshot builder and hash verifier.
## Combines base table geometry & physics config with selected EquipmentCatalog
## entries so local matches, replays, and LAN sessions agree on exact parameters.

const DEFAULT_TABLE_ID := EquipmentCatalog.DEFAULT_TABLE_ID
const DEFAULT_CUE_ID := EquipmentCatalog.DEFAULT_CUE_ID
const DEFAULT_TIP_ID := EquipmentCatalog.DEFAULT_TIP_ID

# Bumped from v1.3a "c8b-phys-1" to prevent mixing equipment-enabled and legacy peers.
const BASE_PHYSICS_REVISION := "c8b-phys-2"
const PHYSICS_REVISION := BASE_PHYSICS_REVISION


static func build(
	table_id: String,
	cue_id: String,
	tip_id: String,
	base_table_spec: Dictionary,
	base_physics_config: Dictionary,
	profile_id_override: String = "",
	physics_revision_override: String = "",
	enable_miscue: bool = false
) -> Dictionary:
	var norm_table := table_id.strip_edges().to_lower()
	var norm_cue := cue_id.strip_edges().to_lower()
	var norm_tip := tip_id.strip_edges().to_lower()

	var resolved_table := norm_table if EquipmentCatalog.is_valid_table_id(norm_table) else DEFAULT_TABLE_ID
	var resolved_cue := norm_cue if EquipmentCatalog.is_valid_cue_id(norm_cue) else DEFAULT_CUE_ID
	var resolved_tip := norm_tip if EquipmentCatalog.is_valid_tip_id(norm_tip) else DEFAULT_TIP_ID

	return _assemble(
		resolved_table,
		resolved_cue,
		resolved_tip,
		base_table_spec,
		base_physics_config,
		profile_id_override,
		physics_revision_override,
		enable_miscue
	)


static func build_strict(
	table_id: String,
	cue_id: String,
	tip_id: String,
	base_table_spec: Dictionary,
	base_physics_config: Dictionary,
	profile_id_override: String = "",
	physics_revision_override: String = "",
	enable_miscue: bool = false
) -> Dictionary:
	var rev := _resolve_revision(physics_revision_override)
	if not EquipmentCatalog.is_valid_table_id(table_id):
		return _error_result("unknown_table_id: %s" % table_id, table_id, cue_id, tip_id, rev)
	if not EquipmentCatalog.is_valid_cue_id(cue_id):
		return _error_result("unknown_cue_id: %s" % cue_id, table_id, cue_id, tip_id, rev)
	if not EquipmentCatalog.is_valid_tip_id(tip_id):
		return _error_result("unknown_tip_id: %s" % tip_id, table_id, cue_id, tip_id, rev)

	return _assemble(
		table_id,
		cue_id,
		tip_id,
		base_table_spec,
		base_physics_config,
		profile_id_override,
		rev,
		enable_miscue
	)


static func build_standard(
	base_table_spec: Dictionary,
	base_physics_config: Dictionary,
	physics_revision_override: String = "",
	enable_miscue: bool = false
) -> Dictionary:
	return _assemble(
		DEFAULT_TABLE_ID,
		DEFAULT_CUE_ID,
		DEFAULT_TIP_ID,
		base_table_spec,
		base_physics_config,
		"",
		physics_revision_override,
		enable_miscue
	)


static func compute_hash(
	table_id: String,
	cue_id: String,
	tip_id: String,
	table_spec: Dictionary,
	physics_config: Dictionary,
	physics_revision: String
) -> String:
	var payload := {
		"cue_id": cue_id,
		"physics_config": _canonicalize(physics_config),
		"physics_revision": physics_revision,
		"table_id": table_id,
		"table_spec": _canonicalize(table_spec),
		"tip_id": tip_id,
	}
	var canonical_json := JSON.stringify(payload, "", true)
	return canonical_json.sha256_text().substr(0, 16)


static func _assemble(
	table_id: String,
	cue_id: String,
	tip_id: String,
	base_table_spec: Dictionary,
	base_physics_config: Dictionary,
	profile_id_override: String,
	physics_revision_override: String,
	enable_miscue: bool = false
) -> Dictionary:
	var rev := _resolve_revision(physics_revision_override)
	var table_profile := EquipmentCatalog.get_table(table_id)
	var cue_profile := EquipmentCatalog.get_cue(cue_id)
	var tip_profile := EquipmentCatalog.get_tip(tip_id)

	var merged_table_spec: Dictionary = base_table_spec.duplicate(true)
	var table_spec_overrides: Dictionary = table_profile.get("table_spec_overrides", {})
	for k in table_spec_overrides.keys():
		merged_table_spec[k] = table_spec_overrides[k]

	var merged_physics: Dictionary = base_physics_config.duplicate(true)
	var table_phys: Dictionary = table_profile.get("physics_overrides", {})
	for k in table_phys.keys():
		merged_physics[k] = table_phys[k]
	var cue_phys: Dictionary = cue_profile.get("physics_overrides", {})
	for k in cue_phys.keys():
		merged_physics[k] = cue_phys[k]
	var tip_phys: Dictionary = tip_profile.get("physics_overrides", {})
	for k in tip_phys.keys():
		merged_physics[k] = tip_phys[k]
	if enable_miscue or merged_physics.has("enable_miscue"):
		merged_physics["enable_miscue"] = enable_miscue

	var profile_hash := compute_hash(
		table_id,
		cue_id,
		tip_id,
		merged_table_spec,
		merged_physics,
		rev
	)
	var trimmed_override := profile_id_override.strip_edges()
	var profile_id := trimmed_override if not trimmed_override.is_empty() else "%s__%s__%s__%s" % [
		table_id,
		cue_id,
		tip_id,
		profile_hash.substr(0, 8),
	]

	return {
		"ok": true,
		"error": "",
		"profile_id": profile_id,
		"physics_revision": rev,
		"table_id": table_id,
		"cue_id": cue_id,
		"tip_id": tip_id,
		"table_spec": merged_table_spec,
		"physics_config": merged_physics,
		"table_profile": table_profile,
		"cue_profile": cue_profile,
		"tip_profile": tip_profile,
		"profile_hash": profile_hash,
	}


static func _error_result(
	error_msg: String,
	table_id: String,
	cue_id: String,
	tip_id: String,
	physics_revision: String
) -> Dictionary:
	return {
		"ok": false,
		"error": error_msg,
		"profile_id": "",
		"physics_revision": physics_revision,
		"table_id": table_id,
		"cue_id": cue_id,
		"tip_id": tip_id,
		"table_spec": {},
		"physics_config": {},
		"table_profile": {},
		"cue_profile": {},
		"tip_profile": {},
		"profile_hash": "",
	}


static func _resolve_revision(physics_revision_override: String) -> String:
	var trimmed := physics_revision_override.strip_edges()
	return trimmed if not trimmed.is_empty() else BASE_PHYSICS_REVISION


static func _canonicalize(val: Variant) -> Variant:
	match typeof(val):
		TYPE_DICTIONARY:
			var src: Dictionary = val
			var keys: Array = src.keys()
			keys.sort_custom(func(a, b): return str(a) < str(b))
			var out := {}
			for k in keys:
				out[str(k)] = _canonicalize(src[k])
			return out
		TYPE_ARRAY:
			var src_arr: Array = val
			var out_arr: Array = []
			out_arr.resize(src_arr.size())
			for i in range(src_arr.size()):
				out_arr[i] = _canonicalize(src_arr[i])
			return out_arr
		TYPE_FLOAT:
			var f := float(val)
			if is_nan(f) or is_inf(f):
				return 0.0
			if is_zero_approx(f):
				return 0.0
			return round(f * 1000000.0) / 1000000.0
		_:
			return val
