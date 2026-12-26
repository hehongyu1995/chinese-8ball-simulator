class_name ShotEvaluator
extends RefCounted

## Stateless analyzer converting C++ ShotSummary + final_state into structured physics facts.
## Reusable across ChallengeMode, future CBSA MatchMode, AI scoring, and ArcadeMode.


static func analyze(summary: Dictionary, final_state: Dictionary) -> Dictionary:
	var events: Array = summary.get("events", [])
	var duration := float(summary.get("duration", 0.0))

	var first_hit_ball_id := -1
	var pocketed_balls: Array[Dictionary] = []
	var pocketed_ids: Array[int] = []
	var pocket_time_by_ball: Dictionary = {}
	var ball_cushion_times: Dictionary = {}
	var cue_cushion_hits := 0
	var jaw_hit_ball_ids: Array[int] = []
	var obj_ball_hits_by_target: Dictionary = {} # ball_id -> first object-ball contact time

	for ev_var in events:
		if not (ev_var is Dictionary):
			continue
		var ev := ev_var as Dictionary
		var t_ev := float(ev.get("time", 0.0))
		var ev_type := str(ev.get("type", ""))
		var ball_a := int(ev.get("ball_a", -1))
		var ball_b := int(ev.get("ball_b", -1))

		match ev_type:
			"ball_ball":
				if first_hit_ball_id < 0:
					if ball_a == 0 and ball_b > 0:
						first_hit_ball_id = ball_b
					elif ball_b == 0 and ball_a > 0:
						first_hit_ball_id = ball_a
				if ball_a > 0 and ball_b > 0:
					if not obj_ball_hits_by_target.has(ball_a):
						obj_ball_hits_by_target[ball_a] = t_ev
					if not obj_ball_hits_by_target.has(ball_b):
						obj_ball_hits_by_target[ball_b] = t_ev
			"ball_cushion":
				if ball_a == 0:
					cue_cushion_hits += 1
				elif ball_a > 0:
					if not ball_cushion_times.has(ball_a):
						var arr: Array[float] = []
						ball_cushion_times[ball_a] = arr
					(ball_cushion_times[ball_a] as Array).append(t_ev)
			"ball_jaw":
				if ball_a >= 0 and not jaw_hit_ball_ids.has(ball_a):
					jaw_hit_ball_ids.append(ball_a)
			"ball_pocketed":
				if ball_a >= 0:
					var pocket_idx := int(ev.get("pocket_index", -1))
					pocketed_balls.append({
						"id": ball_a,
						"pocket_index": pocket_idx,
						"time": t_ev,
					})
					if not pocketed_ids.has(ball_a):
						pocketed_ids.append(ball_a)
					if not pocket_time_by_ball.has(ball_a):
						pocket_time_by_ball[ball_a] = t_ev

	var banked_ball_ids: Array[int] = []
	for bid_var in ball_cushion_times.keys():
		var bid := int(bid_var)
		if not banked_ball_ids.has(bid):
			banked_ball_ids.append(bid)
	banked_ball_ids.sort()

	var pre_pocket_banked_ids: Array[int] = []
	for bid_var in ball_cushion_times.keys():
		var bid := int(bid_var)
		if pocket_time_by_ball.has(bid):
			var p_time := float(pocket_time_by_ball[bid])
			var c_times: Array = ball_cushion_times[bid]
			for ct in c_times:
				if float(ct) < p_time:
					if not pre_pocket_banked_ids.has(bid):
						pre_pocket_banked_ids.append(bid)
					break
	pre_pocket_banked_ids.sort()

	var combo_pocketed_ids: Array[int] = []
	for pid in pocketed_ids:
		if pid <= 0:
			continue
		if obj_ball_hits_by_target.has(pid) and pocket_time_by_ball.has(pid):
			var hit_t := float(obj_ball_hits_by_target[pid])
			var pot_t := float(pocket_time_by_ball[pid])
			if hit_t < pot_t and not combo_pocketed_ids.has(pid):
				combo_pocketed_ids.append(pid)
	combo_pocketed_ids.sort()

	jaw_hit_ball_ids.sort()

	var ball_positions: Dictionary = {}
	var ball_states: Dictionary = {}
	var balls: Array = final_state.get("balls", [])
	for b_var in balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var bid := int(b.get("id", -1))
		if bid < 0:
			continue
		var p_arr: Array = b.get("pos", [0.0, 0.0, 0.0])
		if p_arr.size() >= 3:
			ball_positions[bid] = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		ball_states[bid] = str(b.get("state", "stationary"))

	var scratched := pocketed_ids.has(0)

	return {
		"first_hit_ball_id": first_hit_ball_id,
		"pocketed_balls": pocketed_balls,
		"pocketed_ids": pocketed_ids,
		"scratched": scratched,
		"banked_ball_ids": banked_ball_ids,
		"pre_pocket_banked_ids": pre_pocket_banked_ids,
		"cue_cushion_hits": cue_cushion_hits,
		"jaw_hit_ball_ids": jaw_hit_ball_ids,
		"combo_pocketed_ids": combo_pocketed_ids,
		"ball_positions": ball_positions,
		"ball_states": ball_states,
		"duration": duration,
	}


static func get_pocket_for_ball(analysis: Dictionary, ball_id: int) -> int:
	var pballs: Array = analysis.get("pocketed_balls", [])
	for entry_var in pballs:
		if entry_var is Dictionary:
			var entry := entry_var as Dictionary
			if int(entry.get("id", -1)) == ball_id:
				return int(entry.get("pocket_index", -1))
	return -1
