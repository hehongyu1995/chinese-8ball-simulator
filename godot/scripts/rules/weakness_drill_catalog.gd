class_name WeaknessDrillCatalog
extends RefCounted

## Pure-data specialty drill catalog mapped to ShotAnalysis miss archetypes
## and advanced Chinese 8-Ball practical scenarios (12 archetypes total).
## Every drill generates a safe, table-geometry-relative 2-4 ball practice setup
## with coaching tips, SimBridge-verified reference shots, and Academy stage links.
## Strictly zero Emoji.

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
	"rail_draw_stop",
	"long_thin_cut",
	"k_ball_cluster",
	"middle_bank",
	"nap_speed_control",
]

const STARTER_DRILL_IDS: Array[String] = [
	"long_straight",
	"thin_cut",
	"english_spin",
]

const ADVANCED_DRILL_IDS: Array[String] = [
	"rail_draw_stop",
	"long_thin_cut",
	"k_ball_cluster",
	"middle_bank",
	"nap_speed_control",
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
	"rail_draw_stop": {
		"id": "rail_draw_stop",
		"title": "贴库低杆刹车",
		"diagnosis": "中袋近库球未控后旋导致白球跟进摔袋",
		"desc": "目标球贴近上长库中袋口，用干脆低杆把白球刹停拉回中台，严防自然前滚摔进中袋。",
		"drill_title": "贴库低杆防摔中袋专项球阵",
		"aim_hint_deg": 6.0,
		"coaching_tip": "贴库中袋球切忌顺推跟进！平杆压低打点至 Y:-0.55，2.4 m/s 穿透送杆即可稳稳刹回中台。",
		"recommended_stage_id": "L4",
	},
	"long_thin_cut": {
		"id": "long_thin_cut",
		"title": "超长台大角度薄切",
		"diagnosis": "跨半台超远薄切未补偿齿轮摩擦与微角误差",
		"desc": "跨越大半张球台（约 1.68 米）以 45° 大角度精准薄切顶袋，磨炼远台直线送杆与薄切微修。",
		"drill_title": "跨半台 45° 远距薄切专项球阵",
		"aim_hint_deg": 45.2,
		"coaching_tip": "远台薄切要故意比纯几何假想球再切薄约半毫（抵消 CIT 吃厚），纯中杆 3.1 m/s 匀速贯穿。",
		"recommended_stage_id": "L6",
	},
	"k_ball_cluster": {
		"id": "k_ball_cluster",
		"title": "顺塞 K 球破死局",
		"diagnosis": "进球后未能利用顺塞吃库开角拆散库边死球",
		"desc": "切进目标球同时加左顺塞吃右侧短库加速开角，精准撞散上长库边死贴的两颗障碍球堆。",
		"drill_title": "一库顺塞精准 K 球专项球阵",
		"aim_hint_deg": 28.0,
		"coaching_tip": "左顺塞 X:-0.62 配微高杆 Y:+0.18，4.2 m/s 略向左让点补偿，吃一库加速直捣库边球堆。",
		"recommended_stage_id": "L7",
	},
	"middle_bank": {
		"id": "middle_bank",
		"title": "中袋一库翻中袋",
		"diagnosis": "对手做防守封死直攻后翻袋镜像点与吃速修正不足",
		"desc": "直攻中袋路线被障碍球封堵，利用下长库一库反弹精准翻进上中袋实现防守反击。",
		"drill_title": "防守反击一库翻中袋专项球阵",
		"aim_hint_deg": 12.0,
		"coaching_tip": "先找上中袋关于下长库的镜像点，再向内微修约 0.45° 抵消库边吃速，纯中杆 3.2 m/s 轻翻入袋。",
		"recommended_stage_id": "L11",
	},
	"nap_speed_control": {
		"id": "nap_speed_control",
		"title": "顺逆毛控力窗口",
		"diagnosis": "轻推走位未顾及台呢滚阻与顺逆毛差异导致短球或跑过头",
		"desc": "柔和切进过渡球并精准滚入黑八绝杀窗口，体会均质赛台与顺逆毛绒呢台的控力窗口差异。",
		"drill_title": "顺逆毛柔推走位黑八专项球阵",
		"aim_hint_deg": 32.0,
		"coaching_tip": "逆毛走位要多给一分力、顺毛走位要收一分力；微高杆 Y:+0.35 配 2.1 m/s 柔推即可稳进窗口。",
		"recommended_stage_id": "H3",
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


static func get_advanced_drills() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for aid in ADVANCED_DRILL_IDS:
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
	var ref_speed := 3.0
	var ref_elev := 3.0
	var target_id := 1
	var target_pocket_id := 5
	var aim_yaw := 0.0

	match aid:
		"thin_cut":
			cue_xz = _clamp_ball_xz(Vector2(-0.25 * hx, 0.25 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.62 * hx, 0.12 * hz), hx, hz, r, 0.08)
			var pk_br := Vector2(hx, hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_br, r)
			extra_balls.append(_make_ball(9, _clamp_ball_xz(Vector2(-0.62 * hx, -0.46 * hz), hx, hz, r, 0.10), r))
			target_id = 1
			target_pocket_id = 5
		"english_spin":
			cue_xz = _clamp_ball_xz(Vector2(-0.18 * hx, 0.12 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.52 * hx, -0.22 * hz), hx, hz, r, 0.08)
			var pk_tr := Vector2(hx, -hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_tr, r)
			tip_x = 0.45
			tip_y = 0.15
			extra_balls.append(_make_ball(2, _clamp_ball_xz(Vector2(0.10 * hx, 0.48 * hz), hx, hz, r, 0.10), r))
			target_id = 1
			target_pocket_id = 2
		"long_straight":
			var pk_lr := Vector2(hx, hz)
			var line_dir := Vector2(-hx, -0.5 * hz).normalized()
			var obj_dist := clampf(0.42, 6.0 * r, width * 0.65)
			var cue_dist := clampf(1.92, obj_dist + 0.90, length * 0.85)
			obj_xz = _clamp_ball_xz(pk_lr + line_dir * obj_dist, hx, hz, r, 0.10)
			cue_xz = _clamp_ball_xz(pk_lr + line_dir * cue_dist, hx, hz, r, 0.10)
			aim_yaw = atan2(obj_xz.y - cue_xz.y, obj_xz.x - cue_xz.x)
			target_id = 1
			target_pocket_id = 5
		"rail_shot":
			var rail_z := -(hz - r - 0.012)
			var cue_rail_z := -(hz - r - 0.030)
			cue_xz = _clamp_ball_xz(Vector2(-0.28 * hx, cue_rail_z), hx, hz, r, MIN_RAIL_CLEARANCE)
			obj_xz = _clamp_ball_xz(Vector2(0.36 * hx, rail_z), hx, hz, r, MIN_RAIL_CLEARANCE)
			var pk_top_r := Vector2(hx, -hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_top_r, r)
			extra_balls.append(_make_ball(2, _clamp_ball_xz(Vector2(0.40 * hx, 0.44 * hz), hx, hz, r, 0.10), r))
			target_id = 1
			target_pocket_id = 2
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
			target_pocket_id = 1
		"scratch":
			cue_xz = _clamp_ball_xz(Vector2(-0.08 * hx, -0.02 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.56 * hx, 0.28 * hz), hx, hz, r, 0.08)
			var pk_sc := Vector2(hx, hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_sc, r)
			tip_y = -0.52
			extra_balls.append(_make_ball(2, _clamp_ball_xz(Vector2(-0.46 * hx, 0.34 * hz), hx, hz, r, 0.10), r))
			target_id = 1
			target_pocket_id = 5
		"rail_draw_stop":
			# Target ball hugs top long rail near side pocket 1; follow/roll scratches in pocket 1,
			# while crisp low-draw stop brakes cue ball back to center table for ball 2.
			var pk_tm := Vector2(0.0, -hz)
			obj_xz = _clamp_ball_xz(Vector2(-0.03 * hx, -(hz - r - 0.075)), hx, hz, r, MIN_RAIL_CLEARANCE)
			var to_pk_tm := (pk_tm - obj_xz).normalized()
			var cue_back := clampf(0.44, 6.0 * r, width * 0.55)
			cue_xz = _clamp_ball_xz(obj_xz - to_pk_tm * cue_back, hx, hz, r, 0.08)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_tm, r)
			tip_x = 0.0
			tip_y = -0.55
			ref_speed = 2.4
			extra_balls.append(_make_ball(2, _clamp_ball_xz(Vector2(0.42 * hx, 0.22 * hz), hx, hz, r, 0.10), r))
			target_id = 1
			target_pocket_id = 1
		"long_thin_cut":
			# Cross-table (~1.68 m) ~45 deg thin cut into top-right corner pocket 2 with +0.06 deg CIT offset.
			cue_xz = _clamp_ball_xz(Vector2(-0.74 * hx, -0.22 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.58 * hx, -0.18 * hz), hx, hz, r, 0.08)
			var pk_ltc := Vector2(hx, -hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_ltc, r) + deg_to_rad(0.06)
			tip_x = 0.0
			tip_y = 0.0
			ref_speed = 3.1
			extra_balls.append(_make_ball(9, _clamp_ball_xz(Vector2(-0.22 * hx, 0.56 * hz), hx, hz, r, 0.10), r))
			target_id = 1
			target_pocket_id = 2
		"k_ball_cluster":
			# Cut ball 1 into top-right pocket 2 with left running english (-0.62, +0.18) off right rail
			# to cleanly break apart rail-frozen cluster (balls 2 & 3) along the top long rail.
			cue_xz = _clamp_ball_xz(Vector2(0.12 * hx, 0.28 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.63 * hx, -0.346 * hz), hx, hz, r, 0.08)
			var pk_kb := Vector2(hx, -hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_kb, r) + deg_to_rad(-0.54)
			tip_x = -0.62
			tip_y = 0.18
			ref_speed = 4.2
			var cluster_z := -(hz - r - 0.016)
			var cl2_xz := _clamp_ball_xz(Vector2(0.56 * hx, cluster_z), hx, hz, r, MIN_RAIL_CLEARANCE)
			var cl3_xz := _clamp_ball_xz(Vector2(cl2_xz.x - 2.15 * r, cluster_z), hx, hz, r, MIN_RAIL_CLEARANCE)
			extra_balls.append(_make_ball(2, cl2_xz, r))
			extra_balls.append(_make_ball(3, cl3_xz, r))
			target_id = 1
			target_pocket_id = 2
		"middle_bank":
			# Opponent safety leaves ball 14 blocking direct pocket 1; bank ball 1 cleanly off bottom long rail
			# into top-middle pocket 1 with -0.44 deg cushion speed-loss correction.
			cue_xz = _clamp_ball_xz(Vector2(-0.32 * hx, -0.12 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(-0.14 * hx, 0.44 * hz), hx, hz, r, 0.08)
			var mirror_pk1 := Vector2(0.0, 3.0 * (hz - r))
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, mirror_pk1, r) + deg_to_rad(-0.44)
			tip_x = 0.0
			tip_y = 0.0
			ref_speed = 3.2
			extra_balls.append(_make_ball(14, _clamp_ball_xz(Vector2(-0.16 * hx, -0.32 * hz), hx, hz, r, 0.10), r))
			target_id = 1
			target_pocket_id = 1
		"nap_speed_control":
			# Delicate soft-touch pot into top-right pocket 2 rolling into black-8 shape window,
			# highlighting isotropic vs directional-nap rolling-speed difference.
			cue_xz = _clamp_ball_xz(Vector2(-0.14 * hx, -0.02 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.54 * hx, -0.24 * hz), hx, hz, r, 0.08)
			var pk_nap := Vector2(hx, -hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_nap, r)
			tip_x = 0.0
			tip_y = 0.35
			ref_speed = 2.1
			extra_balls.append(_make_ball(8, _clamp_ball_xz(Vector2(0.66 * hx, 0.36 * hz), hx, hz, r, 0.10), r))
			target_id = 1
			target_pocket_id = 2
		_:
			cue_xz = _clamp_ball_xz(Vector2(-0.12 * hx, 0.08 * hz), hx, hz, r, 0.08)
			obj_xz = _clamp_ball_xz(Vector2(0.48 * hx, -0.14 * hz), hx, hz, r, 0.08)
			var pk_gen := Vector2(hx, -hz)
			aim_yaw = _ghost_aim_yaw(cue_xz, obj_xz, pk_gen, r)
			extra_balls.append(_make_ball(2, _clamp_ball_xz(Vector2(0.22 * hx, 0.42 * hz), hx, hz, r, 0.10), r))
			target_id = 1
			target_pocket_id = 2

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
	var min_extra_sep := r * 2.08
	for eb in extra_balls:
		var eb_pos: Array = eb["pos"]
		var eb_xz := Vector2(float(eb_pos[0]), float(eb_pos[2]))
		var clear_ok := eb_xz.distance_to(cue_xz) >= min_sep and eb_xz.distance_to(obj_xz) >= min_sep
		if clear_ok:
			for existing in balls:
				var ex_pos: Array = existing["pos"]
				var ex_xz := Vector2(float(ex_pos[0]), float(ex_pos[2]))
				if eb_xz.distance_to(ex_xz) < min_extra_sep:
					clear_ok = false
					break
		if clear_ok:
			balls.append(eb)

	var reference_shot := {
		"cue_ball_id": 0,
		"aim_yaw": aim_yaw,
		"speed": ref_speed,
		"tip_x": tip_x,
		"tip_y": tip_y,
		"elevation_deg": ref_elev,
	}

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
		"target_pocket_id": target_pocket_id,
		"recommended_aim_yaw": aim_yaw,
		"recommended_tip_x": tip_x,
		"recommended_tip_y": tip_y,
		"reference_shot": reference_shot,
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
