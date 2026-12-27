class_name WeaknessDrillCatalog
extends RefCounted

## Pure-data specialty drill catalog mapped to the 7 ShotAnalysis miss archetypes.
## Every drill generates a safe, table-geometry-relative 2-3 ball practice setup
## with coaching tips and recommended Academy stage links. Strictly zero Emoji.

const DEFAULT_LENGTH := 2.54
const DEFAULT_WIDTH := 1.27
const DEFAULT_BALL_RADIUS := 0.028575
const MIN_RAIL_CLEARANCE := 0.008

const ARCHETYPE_ORDER: Array[String] = [
	"thin_cut",
	"english_spin",
	"long_straight",
	"rail_shot",
	"bank_shot",
	"scratch",
	"general",
]

const STARTER_DRILL_IDS: Array[String] = [
	"long_straight",
	"thin_cut",
	"english_spin",
]

const ARCHETYPE_DEFS := {
	"thin_cut": {
		"id": "thin_cut",
		"title": "大角度薄切球",
		"diagnosis": "薄切瞄准假想球中心偏厚或偏薄",
		"desc": "练习大角度中袋与底袋薄切，强化假想球瞄准与分离角判断。",
		"drill_title": "薄切假想球专项球阵",
		"aim_hint_deg": 53.5,
		"coaching_tip": "先在目标球袋口反向延长线上锁定假想球中心，再柔和出杆防止手腕发力偏厚。",
		"recommended_stage_id": "L3",
	},
	"english_spin": {
		"id": "english_spin",
		"title": "加塞让点控制",
		"diagnosis": "侧旋让点偏移补偿不足或过度",
		"desc": "练习中台右塞切球与母球走位，掌握加塞前偏与撞库走线规律。",
		"drill_title": "加塞让点走位专项球阵",
		"aim_hint_deg": 24.0,
		"coaching_tip": "使用右塞时略微向左预补偿让点偏移，中柔力度出杆并提前预判吃库后路线。",
		"recommended_stage_id": "L8",
	},
	"long_straight": {
		"id": "long_straight",
		"title": "远台直球准度",
		"diagnosis": "远距离微角度偏差被放大",
		"desc": "练习跨台远距离直线进攻底袋，检验架杆稳定性与直线送杆。",
		"drill_title": "跨台远直球专项球阵",
		"aim_hint_deg": 0.0,
		"coaching_tip": "放慢运杆节奏，确认击球点居正中不带侧旋，出杆后保持杆头沿目标线延伸。",
		"recommended_stage_id": "L1",
	},
	"rail_shot": {
		"id": "rail_shot",
		"title": "贴库球出杆",
		"diagnosis": "母球或目标球贴库时抬杆与让点不稳",
		"desc": "练习母球与目标球贴库推进底袋，稳固库边架杆与微角度控制。",
		"drill_title": "贴库直推切库专项球阵",
		"aim_hint_deg": 2.0,
		"coaching_tip": "略微抬高球杆尾部避开库边阻挡，收小运杆幅度并保持平稳匀速推出。",
		"recommended_stage_id": "L11",
	},
	"bank_shot": {
		"id": "bank_shot",
		"title": "翻袋与吃库反弹",
		"diagnosis": "翻袋镜像点或库边速度衰减预估偏差",
		"desc": "练习一库翻中袋反弹路线，理解入库角与库边吃速修正规律。",
		"drill_title": "一库翻中袋专项球阵",
		"aim_hint_deg": 0.0,
		"coaching_tip": "找准对侧中袋的镜像参考点，中等力度直推可减小库边滑动造成的角度变大。",
		"recommended_stage_id": "L10",
	},
	"scratch": {
		"id": "scratch",
		"title": "走位防摔袋",
		"diagnosis": "母球分离角或高/低杆路线冲向袋口",
		"desc": "练习易摔袋切球线路控球，学会用低杆或推杆避开危险袋口。",
		"drill_title": "分离角避袋控球专项球阵",
		"aim_hint_deg": 32.0,
		"coaching_tip": "先看清自然 90° 分离角是否指向袋口，适当压低打点用低杆把母球拉回安全区。",
		"recommended_stage_id": "L4",
	},
	"general": {
		"id": "general",
		"title": "中台稳定进攻",
		"diagnosis": "基础瞄准与力度节奏波动",
		"desc": "练习中距离标准 35° 斜切球阵，夯实基本瞄准线与平稳出杆节奏。",
		"drill_title": "中台标准斜切专项球阵",
		"aim_hint_deg": 35.0,
		"coaching_tip": "保持呼吸与运杆节奏一致，先盯目标球进袋点再盯母球打点，平稳推出。",
		"recommended_stage_id": "L2",
	},
}


static func get_all_archetype_defs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for aid in ARCHETYPE_ORDER:
		out.append(get_archetype_def(aid))
	return out


static func get_archetype_def(archetype_id: String) -> Dictionary:
	var key := archetype_id.strip_edges()
	if not ARCHETYPE_DEFS.has(key):
		key = "general"
	return (ARCHETYPE_DEFS[key] as Dictionary).duplicate(true)


static func get_starter_drills() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for aid in STARTER_DRILL_IDS:
		out.append(get_archetype_def(aid))
	return out


static func build_drill_state(archetype_id: String, geometry: Dictionary = {}) -> Dictionary:
	var def := get_archetype_def(archetype_id)
	var aid := str(def["id"])
	var length := maxf(1.2, float(geometry.get("length", DEFAULT_LENGTH)))
	var width := maxf(0.6, float(geometry.get("width", DEFAULT_WIDTH)))
	var r := clampf(float(geometry.get("ball_radius", DEFAULT_BALL_RADIUS)), 0.015, 0.05)
	var hx := length * 0.5
	var hz := width * 0.5

	var cue_xz := Vector2.ZERO
	var obj_xz := Vector2.ZERO
	var extra_balls: Array[Dictionary] = []
	var tip_x := 0.0
	var tip_y := 0.0
	var target_id := 1
	var aim_yaw := 0.0

	match aid:
		"thin_cut":
			cue_xz = _clamp_ball_xz(Vector2(-0.25 * hx, 0.25 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.62 * hx, 0.12 * hz), hx, hz, r, 0.08)
			var pk_br := Vector2(hx, hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_br, r)
			extra_balls.append(_make_ball(9, _clamp_ball_xz(Vector2(-0.62 * hx, -0.46 * hz), hx, hz, r, 0.10), r))
			target_id = 1
		"english_spin":
			cue_xz = _clamp_ball_xz(Vector2(-0.18 * hx, 0.12 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.52 * hx, -0.22 * hz), hx, hz, r, 0.08)
			var pk_tr := Vector2(hx, -hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_tr, r)
			tip_x = 0.45
			tip_y = 0.15
			extra_balls.append(_make_ball(2, _clamp_ball_xz(Vector2(0.10 * hx, 0.48 * hz), hx, hz, r, 0.10), r))
			target_id = 1
		"long_straight":
			var pk_lr := Vector2(hx, hz)
			var line_dir := Vector2(-hx, -0.5 * hz).normalized()
			var obj_dist := clampf(0.42, 6.0 * r, width * 0.65)
			var cue_dist := clampf(1.92, obj_dist + 0.90, length * 0.85)
			obj_xz = _clamp_ball_xz(pk_lr + line_dir * obj_dist, hx, hz, r, 0.10)
			cue_xz = _clamp_ball_xz(pk_lr + line_dir * cue_dist, hx, hz, r, 0.10)
			aim_yaw = atan2(obj_xz.y - cue_xz.y, obj_xz.x - cue_xz.x)
			target_id = 1
		"rail_shot":
			var rail_z := -(hz - r - 0.012)
			var cue_rail_z := -(hz - r - 0.030)
			cue_xz = _clamp_ball_xz(Vector2(-0.28 * hx, cue_rail_z), hx, hz, r, MIN_RAIL_CLEARANCE)
			obj_xz = _clamp_ball_xz(Vector2(0.36 * hx, rail_z), hx, hz, r, MIN_RAIL_CLEARANCE)
			var pk_top_r := Vector2(hx, -hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_top_r, r)
			extra_balls.append(_make_ball(2, _clamp_ball_xz(Vector2(0.40 * hx, 0.44 * hz), hx, hz, r, 0.10), r))
			target_id = 1
		"bank_shot":
			obj_xz = _clamp_ball_xz(Vector2(0.06 * hx, 0.16 * hz), hx, hz, r, 0.10)
			var mirror_pk := Vector2(0.0, 3.0 * (hz - r))
			var bank_dir := (mirror_pk - obj_xz).normalized()
			var back_dist := clampf(0.46, 6.0 * r, width * 0.50)
			cue_xz = _clamp_ball_xz(obj_xz - bank_dir * back_dist, hx, hz, r, 0.10)
			aim_yaw = atan2(obj_xz.y - cue_xz.y, obj_xz.x - cue_xz.x)
			var blk_xz := _clamp_ball_xz(Vector2(-0.04 * hx, -0.46 * hz), hx, hz, r, 0.12)
			extra_balls.append(_make_ball(8, blk_xz, r))
			target_id = 1
		"scratch":
			cue_xz = _clamp_ball_xz(Vector2(-0.08 * hx, -0.02 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.56 * hx, 0.28 * hz), hx, hz, r, 0.08)
			var pk_sc := Vector2(hx, hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_sc, r)
			tip_y = -0.52
			extra_balls.append(_make_ball(2, _clamp_ball_xz(Vector2(-0.46 * hx, 0.34 * hz), hx, hz, r, 0.10), r))
			target_id = 1
		_:
			cue_xz = _clamp_ball_xz(Vector2(-0.12 * hx, 0.08 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.48 * hx, -0.14 * hz), hx, hz, r, 0.08)
			var pk_gen := Vector2(hx, -hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_gen, r)
			extra_balls.append(_make_ball(2, _clamp_ball_xz(Vector2(0.22 * hx, 0.42 * hz), hx, hz, r, 0.10), r))
			target_id = 1

	# Enforce strict non-overlap between cue and object ball even on tiny test geometries.
	var min_sep := r * 2.4
	if cue_xz.distance_to(obj_xz) < min_sep:
		var push_dir := (cue_xz - obj_xz)
		if push_dir.length_squared() < 1e-6:
			push_dir = Vector2(-1.0, 0.0)
		else:
			push_dir = push_dir.normalized()
		cue_xz = _clamp_ball_xz(obj_xz + push_dir * min_sep, hx, hz, r, MIN_RAIL_CLEARANCE)

	var balls: Array[Dictionary] = [
		_make_ball(0, cue_xz, r),
		_make_ball(target_id, obj_xz, r),
	]
	for eb in extra_balls:
		var eb_pos: Array = eb["pos"]
		var eb_xz := Vector2(float(eb_pos[0]), float(eb_pos[2]))
		if eb_xz.distance_to(cue_xz) >= min_sep and eb_xz.distance_to(obj_xz) >= min_sep:
			balls.append(eb)

	return {
		"archetype_id": aid,
		"title": str(def["title"]),
		"desc": str(def["desc"]),
		"diagnosis": str(def["diagnosis"]),
		"drill_title": str(def["drill_title"]),
		"coaching_tip": str(def["coaching_tip"]),
		"recommended_stage_id": str(def["recommended_stage_id"]),
		"aim_hint_deg": float(def["aim_hint_deg"]),
		"balls": balls,
		"target_ball_id": target_id,
		"recommended_aim_yaw": aim_yaw,
		"recommended_tip_x": tip_x,
		"recommended_tip_y": tip_y,
	}


static func get_all_ui_strings() -> Array[String]:
	var out: Array[String] = []
	for aid in ARCHETYPE_ORDER:
		var def: Dictionary = ARCHETYPE_DEFS[aid]
		out.append(str(def["title"]))
		out.append(str(def["diagnosis"]))
		out.append(str(def["desc"]))
		out.append(str(def["drill_title"]))
		out.append(str(def["coaching_tip"]))
	return out


static func _make_ball(id: int, xz: Vector2, ball_r: float) -> Dictionary:
	return {
		"id": id,
		"pos": [xz.x, ball_r, xz.y],
		"vel": [0.0, 0.0, 0.0],
		"omega": [0.0, 0.0, 0.0],
		"quat": [0.0, 0.0, 0.0, 1.0],
		"state": "stationary",
	}


static func _clamp_ball_xz(pos: Vector2, hx: float, hz: float, ball_r: float, margin: float) -> Vector2:
	var max_x := maxf(0.05, hx - ball_r - margin)
	var max_z := maxf(0.05, hz - ball_r - margin)
	return Vector2(clampf(pos.x, -max_x, max_x), clampf(pos.y, -max_z, max_z))


static func _ghost_aim_yaw(cue_xz: Vector2, obj_xz: Vector2, pocket_xz: Vector2, ball_r: float) -> float:
	var to_pk := pocket_xz - obj_xz
	if to_pk.length_squared() < 1e-6:
		return atan2(obj_xz.y - cue_xz.y, obj_xz.x - cue_xz.x)
	var ghost_xz := obj_xz - to_pk.normalized() * (2.0 * ball_r)
	return atan2(ghost_xz.y - cue_xz.y, ghost_xz.x - cue_xz.x)
