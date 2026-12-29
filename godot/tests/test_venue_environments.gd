extends SceneTree

## Standalone verification suite for 5-station 3D billiard hall environments &
## Overhead Pro Light Fixture (VenueEnvironmentBuilder + TableBuilder).
##
## Verifies:
## 1. Alias/ID normalization across all 5 TourCatalog stations & 4 EquipmentCatalog tables.
## 2. Complete architectural construction & visual distinctness across tour_1..tour_5.
## 3. Mobile Vulkan 60 FPS redlines: 0 GPUParticles3D, 0 added shadow lights,
##    100% SHADOW_CASTING_SETTING_OFF on all static hall/fixture meshes, merged draw calls.
## 4. ReflectionProbe redlines (size.z < 2.0, box_projection=false, AMBIENT_DISABLED, intensity <= 0.50).
## 5. Overhead Pro Light Fixture height clearance, TOP_DOWN hiding & persistence across theme swaps.
## 6. Auto-mapping via apply_table_model / apply_table_profile / apply_equipment_profile.
## 7. Zero node leaks across repeated 5-station switching cycles.

var _failures: int = 0
var _step: int = 0
var _tb: TableBuilder = null
var _geom: Dictionary = {}
var _baseline_tb_nodes: int = 0
var _baseline_lounge_nodes: int = 0
var _baseline_canopy_nodes: int = 0


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		_failures += 1
	else:
		print("[PASS] " + msg)


func _count_subtree_nodes(node: Node) -> int:
	if node == null:
		return 0
	var count := 1
	for ch in node.get_children():
		count += _count_subtree_nodes(ch)
	return count


func _audit_performance_redlines(root: Node) -> Dictionary:
	var gpu_particles := 0
	var total_lights := 0
	var shadow_lights := 0
	var shadow_casting_meshes := 0
	var total_meshes := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is GPUParticles3D:
			gpu_particles += 1
		elif n is Light3D:
			total_lights += 1
			if (n as Light3D).shadow_enabled:
				shadow_lights += 1
		elif n is GeometryInstance3D:
			total_meshes += 1
			if (n as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_casting_meshes += 1
		for ch in n.get_children():
			stack.append(ch)
	return {
		"gpu_particles": gpu_particles,
		"total_lights": total_lights,
		"shadow_lights": shadow_lights,
		"shadow_casting_meshes": shadow_casting_meshes,
		"total_meshes": total_meshes,
	}


func _verify_reflection_probe_redlines(tb: TableBuilder, label: String) -> void:
	var rp: ReflectionProbe = tb.get_node_or_null("TableReflectionProbe")
	_assert_true(rp != null, "%s: TableReflectionProbe exists" % label)
	if rp == null:
		return
	_assert_true(
		rp.size.z < 2.0
		and not rp.box_projection
		and rp.ambient_mode == ReflectionProbe.AMBIENT_DISABLED
		and rp.intensity <= 0.50
		and rp.update_mode == ReflectionProbe.UPDATE_ONCE,
		"%s: ReflectionProbe satisfies all redlines (size.z=%.2f, box_proj=%s, ambient=%d, intensity=%.2f)" % [
			label, rp.size.z, str(rp.box_projection), rp.ambient_mode, rp.intensity
		]
	)


func _init() -> void:
	print("=== 5-Station 3D Venue Environments & Overhead Pro Light Fixture Test ===")

	# 1. Verify TourCatalog & EquipmentCatalog venue ID mapping.
	_assert_true(VenueEnvironmentBuilder.get_all_venue_ids().size() == 5, "VenueEnvironmentBuilder defines all 5 venues")
	var expected_tour_map := {
		"tour_1_casual": "tour_1",
		"tour_2_xingpai": "tour_2",
		"tour_3_joy_fast": "tour_3",
		"tour_4_vintage_nap": "tour_4",
		"tour_5_masters_final": "tour_5",
	}
	var tour_map_ok := true
	for sid in TourCatalog.STATION_ORDER:
		var mapped := VenueEnvironmentBuilder.normalize_venue_id(sid)
		if mapped != str(expected_tour_map.get(sid, "")):
			tour_map_ok = false
			push_error("Unexpected mapping for station %s -> %s" % [sid, mapped])
	_assert_true(tour_map_ok, "All 5 TourCatalog station IDs map to canonical tour_1..tour_5")

	var expected_table_map := {
		"club_casual": "tour_1",
		"xingpai_pro": "tour_2",
		"joy_fast": "tour_3",
		"vintage_nap": "tour_4",
	}
	var table_map_ok := true
	for tid in EquipmentCatalog.TABLE_ORDER:
		var mapped_t := VenueEnvironmentBuilder.venue_id_for_table_id(tid)
		if mapped_t != str(expected_table_map.get(tid, "")):
			table_map_ok = false
			push_error("Unexpected mapping for table %s -> %s" % [tid, mapped_t])
	_assert_true(table_map_ok, "All 4 EquipmentCatalog table IDs map cleanly to tour_1..tour_4")
	_assert_true(
		VenueEnvironmentBuilder.normalize_venue_id("unknown_xyz") == VenueEnvironmentBuilder.DEFAULT_VENUE_ID,
		"Unknown venue ID falls back safely to default classic venue (tour_2)"
	)

	# Zero-tofu check for venue names.
	var missing_glyphs: Array[String] = []
	for vid in VenueEnvironmentBuilder.VENUE_ORDER:
		var spec := VenueEnvironmentBuilder.get_venue_spec(vid)
		var miss := UiFont.find_missing_chars(str(spec.get("name", "")))
		for ch in miss:
			missing_glyphs.append(ch)
	_assert_true(missing_glyphs.is_empty(), "All 5 venue names pass Zero-Tofu UiFont audit (missing=%s)" % str(missing_glyphs))

	# 2. Fetch real C++ table geometry (fallback to standard 9ft dict if GDExtension unavailable).
	if ClassDB.class_exists(&"BilliardsEngine"):
		var eng: Variant = ClassDB.instantiate(&"BilliardsEngine")
		var parsed: Variant = JSON.parse_string(str(eng.call(&"get_table_geometry_json")))
		if parsed is Dictionary:
			_geom = parsed as Dictionary
	if _geom.is_empty():
		_geom = {"length": 2.540, "width": 1.270, "cushion_height": 0.03629, "ball_radius": 0.028575}

	# 3. Instantiate TableBuilder in SceneTree and build default venue.
	_tb = TableBuilder.new()
	_tb.name = "TestTableBuilder"
	root.add_child(_tb)
	_tb.build(_geom)

	_assert_true(_tb.get_venue_theme() == "tour_2", "Default build uses classic Xingpai club venue (tour_2)")
	_verify_reflection_probe_redlines(_tb, "Default build")

	var base_audit := _audit_performance_redlines(_tb)
	_assert_true(base_audit["gpu_particles"] == 0, "Default build has 0 GPUParticles3D")
	_assert_true(base_audit["total_lights"] == 3, "Default build keeps exact 3 canopy SpotLight3D nodes (got %d)" % base_audit["total_lights"])
	_assert_true(base_audit["shadow_casting_meshes"] == 0, "Default build sets SHADOW_CASTING_SETTING_OFF on all %d meshes" % base_audit["total_meshes"])

	var lounge: Node3D = _tb.get_node_or_null("LoungeEnclosure")
	var canopy: Node3D = _tb.get_node_or_null("OverheadCanopy")
	_assert_true(
		lounge != null
		and lounge.get_node_or_null("WallNorth") != null
		and lounge.get_node_or_null("WallSouth") != null
		and lounge.get_node_or_null("WallWest") != null
		and lounge.get_node_or_null("WallEast") != null
		and lounge.get_node_or_null("LoungeCeiling") != null,
		"Default LoungeEnclosure preserves WallNorth/South/West/East + LoungeCeiling"
	)
	_assert_true(
		canopy != null
		and canopy.get_node_or_null("FixtureHousing") != null
		and canopy.get_node_or_null("FixtureTrim") != null
		and canopy.get_node_or_null("FixtureSuspension") != null
		and canopy.get_node_or_null("FixtureDiffuser") != null
		and canopy.get_node_or_null("FixtureAccentGlow") != null,
		"OverheadCanopy builds full 5-part tournament pro light fixture"
	)

	# 4. Verify Overhead Pro Light Fixture vertical clearance (> 1.20m auto-hide line)
	#    and central TOP_DOWN clearance in LoungeEnclosure!
	if canopy != null:
		var housing_mi := canopy.get_node_or_null("FixtureHousing") as MeshInstance3D
		var min_world_y := INF
		if housing_mi != null and housing_mi.mesh != null:
			for v in housing_mi.mesh.get_faces():
				min_world_y = minf(min_world_y, canopy.position.y + v.y)
		_assert_true(
			min_world_y > 1.22 and min_world_y < 1.38,
			"OverheadProLightFixture bottom lip sits safely at y=%.3fm (above 1.20m aim-camera hide line, clearly framed)" % min_world_y
		)

	if lounge != null:
		var struct_mi := lounge.get_node_or_null("VenueStructure") as MeshInstance3D
		var central_beam_obstructions := 0
		if struct_mi != null and struct_mi.mesh != null:
			for v in struct_mi.mesh.get_faces():
				if v.y > 2.20 and absf(v.x) < 2.60 and absf(v.z) < 1.80:
					central_beam_obstructions += 1
		_assert_true(
			central_beam_obstructions == 0,
			"Fixed ceiling architecture leaves central TOP_DOWN view cone 100%% unobstructed (obstructions=%d)" % central_beam_obstructions
		)

	# 5. Verify set_overhead_fixture_visible() & sync with set_canopy_visible() across venue switches.
	_tb.set_overhead_fixture_visible(false)
	_assert_true(
		not _tb.is_overhead_fixture_visible() and canopy != null and not canopy.visible,
		"set_overhead_fixture_visible(false) hides OverheadCanopy cleanly"
	)
	_tb.apply_venue_theme("tour_3")
	_assert_true(
		not _tb.is_overhead_fixture_visible() and canopy != null and not canopy.visible,
		"Hidden overhead fixture stays hidden across apply_venue_theme() switch"
	)
	_tb.set_overhead_fixture_visible(true)
	_assert_true(
		_tb.is_overhead_fixture_visible() and canopy != null and canopy.visible,
		"set_overhead_fixture_visible(true) restores OverheadCanopy visibility"
	)

	# 6. Verify all 5 venues build cleanly with distinct shaders/palettes, low draw calls & zero redline violations.
	var wall_colors: Array[Color] = []
	var accent_colors: Array[Color] = []
	for vid in VenueEnvironmentBuilder.VENUE_ORDER:
		var prev_rp: ReflectionProbe = _tb.get_node_or_null("TableReflectionProbe")
		var applied := _tb.apply_venue_theme(vid)
		_assert_true(applied == vid and _tb.get_venue_theme() == vid, "apply_venue_theme('%s') applied cleanly" % vid)

		var next_rp: ReflectionProbe = _tb.get_node_or_null("TableReflectionProbe")
		if prev_rp != null and vid != "tour_3":
			_assert_true(next_rp != prev_rp, "%s: ReflectionProbe refreshed cleanly on theme switch" % vid)
		_verify_reflection_probe_redlines(_tb, vid)

		var audit := _audit_performance_redlines(_tb)
		_assert_true(
			audit["gpu_particles"] == 0
			and audit["total_lights"] == base_audit["total_lights"]
			and audit["shadow_lights"] == base_audit["shadow_lights"]
			and audit["shadow_casting_meshes"] == 0,
			"%s: 0 GPUParticles3D, 0 new lights (total=%d, shadow=%d), 0 shadow-casting static meshes" % [
				vid, audit["total_lights"], audit["shadow_lights"]
			]
		)

		var l_node: Node3D = _tb.get_node_or_null("LoungeEnclosure")
		var c_node: Node3D = _tb.get_node_or_null("OverheadCanopy")
		_assert_true(
			l_node != null and l_node.get_child_count() <= 14 and l_node.get_child_count() >= 10,
			"%s: Merged LoungeEnclosure keeps draw calls low (%d mesh children)" % [vid, l_node.get_child_count() if l_node else -1]
		)
		_assert_true(
			c_node != null and c_node.get_child_count() == 5,
			"%s: OverheadCanopy has 5 merged sub-meshes (%d)" % [vid, c_node.get_child_count() if c_node else -1]
		)
		_assert_true(
			l_node != null
			and l_node.get_node_or_null("VenueDadoWood") != null
			and l_node.get_node_or_null("VenueStructure") != null
			and l_node.get_node_or_null("VenueMetalTrim") != null
			and l_node.get_node_or_null("VenueCueShafts") != null
			and l_node.get_node_or_null("VenueAccentPrimary") != null,
			"%s: All required architectural layers (dado, pilasters/ceiling, trim, cue racks, glow bands) present" % vid
		)

		var wall_n := l_node.get_node_or_null("WallNorth") as MeshInstance3D
		var wmat := wall_n.material_override as ShaderMaterial if wall_n != null else null
		_assert_true(wmat != null, "%s: WallNorth uses architectural ShaderMaterial" % vid)
		if wmat != null:
			wall_colors.append(wmat.get_shader_parameter("wall_base"))
			accent_colors.append(wmat.get_shader_parameter("wash_primary"))

	# Verify all 5 venues have visually distinct wall base & wash palettes.
	var distinct_walls := 0
	for i in range(wall_colors.size()):
		var unique := true
		for j in range(i):
			if wall_colors[i].is_equal_approx(wall_colors[j]) and accent_colors[i].is_equal_approx(accent_colors[j]):
				unique = false
				break
		if unique:
			distinct_walls += 1
	_assert_true(distinct_walls == 5, "All 5 venues have distinct architectural wall/wash color themes (%d/5 unique)" % distinct_walls)

	# 7. Verify auto-mapping via apply_table_model / apply_table_profile / apply_equipment_profile.
	_assert_true(
		_tb.apply_table_profile(EquipmentCatalog.get_table("club_casual")) and _tb.get_venue_theme() == "tour_1",
		"apply_table_profile('club_casual') auto-maps to tour_1"
	)
	_assert_true(
		_tb.apply_table_model(EquipmentCatalog.get_table("joy_fast")) and _tb.get_venue_theme() == "tour_3",
		"apply_table_model('joy_fast') auto-maps to tour_3"
	)
	_assert_true(
		_tb.apply_equipment_profile({"table_id": "vintage_nap"}) and _tb.get_venue_theme() == "tour_4",
		"apply_equipment_profile({'table_id': 'vintage_nap'}) auto-maps to tour_4"
	)
	_assert_true(
		_tb.apply_equipment_profile({"table_id": "vintage_nap", "station_id": "tour_5_masters_final"}) and _tb.get_venue_theme() == "tour_5",
		"apply_equipment_profile with station_id='tour_5_masters_final' selects tour_5"
	)
	_assert_true(
		_tb.apply_table_model(EquipmentCatalog.get_table("vintage_nap")) and _tb.get_venue_theme() == "tour_5",
		"Refreshing vintage_nap table preserves explicit tour_5 Masters Final venue"
	)
	_assert_true(
		_tb.apply_table_profile(EquipmentCatalog.get_table("xingpai_pro")) and _tb.get_venue_theme() == "tour_2",
		"Switching back to xingpai_pro restores classic tour_2 venue"
	)

	# Record baseline node counts before leak stress test (let pending queue_free flush on _process).
	_step = 1


func _process(_delta: float) -> bool:
	if _step == 1:
		# Frame 1: queue_free from earlier tests has flushed; record exact baseline counts.
		_baseline_tb_nodes = _count_subtree_nodes(_tb)
		_baseline_lounge_nodes = _count_subtree_nodes(_tb.get_node_or_null("LoungeEnclosure"))
		_baseline_canopy_nodes = _count_subtree_nodes(_tb.get_node_or_null("OverheadCanopy"))

		# Rapidly cycle through all 5 stations x 4 full rounds (20 switches), ending on tour_2.
		for _round in range(4):
			for vid in ["tour_1", "tour_3", "tour_4", "tour_5", "tour_2"]:
				_tb.apply_venue_theme(vid)
		_step = 2
		return false

	elif _step == 2:
		# Wait one frame for queue_free to flush cleanly.
		_step = 3
		return false

	elif _step == 3:
		var final_tb_nodes := _count_subtree_nodes(_tb)
		var final_lounge_nodes := _count_subtree_nodes(_tb.get_node_or_null("LoungeEnclosure"))
		var final_canopy_nodes := _count_subtree_nodes(_tb.get_node_or_null("OverheadCanopy"))
		_assert_true(
			final_tb_nodes == _baseline_tb_nodes
			and final_lounge_nodes == _baseline_lounge_nodes
			and final_canopy_nodes == _baseline_canopy_nodes,
			"20-switch stress test has ZERO node leaks (tb=%d==%d, lounge=%d==%d, canopy=%d==%d)" % [
				final_tb_nodes, _baseline_tb_nodes,
				final_lounge_nodes, _baseline_lounge_nodes,
				final_canopy_nodes, _baseline_canopy_nodes,
			]
		)

		print("=== Venue Environment Test Summary: %d failure(s) ===" % _failures)
		quit(0 if _failures == 0 else 1)
		return true

	return false
