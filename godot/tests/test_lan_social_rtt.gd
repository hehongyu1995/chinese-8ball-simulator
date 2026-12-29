extends SceneTree

## Standalone TCP + UDP loopback unit test for LAN PVP quick-chat presets,
## real-time RTT ping/pong EMA monitoring, Wi-Fi jitter self-healing,
## backward compatibility with legacy v4 peers, and LanDiscovery robustness.

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	call_deferred("_run_all")


func _assert_true(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % msg)
	else:
		_failed += 1
		push_error("[FAIL] %s" % msg)
		print("[FAIL] %s" % msg)


func _run_all() -> void:
	print("=== LAN Social Quick-Chat, RTT Ping & Jitter Resilience Test ===")
	_test_protocol_constants_and_presets()
	_test_quick_chat_and_rtt_loopback()
	_test_jitter_self_healing_and_timeout()
	_test_legacy_client_and_host_compat()
	_test_discovery_rtt_hint_and_fuzzing()
	print("=== Summary: %d passed, %d failure(s) ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_protocol_constants_and_presets() -> void:
	print("--- 1. Protocol Constants, Presets, Zero-Tofu & Codecs ---")

	var ver_ok := (
		LanProtocol.PROTOCOL_VERSION == 2
		and LanProtocol.RULES_SCHEMA_VERSION == 4
		and LanProtocol.PHYSICS_REVISION == "c8b-phys-2"
		and LanProtocol.SUPPORTED_CAPABILITIES.has("aim_mode_str_v2")
		and LanProtocol.SUPPORTED_CAPABILITIES.has("equipment_v1")
		and LanProtocol.SUPPORTED_CAPABILITIES.has("race_to_v1")
		and LanProtocol.SUPPORTED_CAPABILITIES.has("quick_chat_v1")
		and LanProtocol.SUPPORTED_CAPABILITIES.has("ping_rtt_v1")
		and LanProtocol.REQUIRED_CAPABILITIES == ["aim_mode_str_v2", "equipment_v1", "race_to_v1"]
	)
	_assert_true(ver_ok, "1a Protocol version lock (proto=2, schema=4, phys=c8b-phys-2) & optional capabilities")

	var expected_presets := [
		{"id": "nice_shot", "text": "好球！这杆稳", "tone": "praise"},
		{"id": "god_shape", "text": "神仙走位！", "tone": "praise"},
		{"id": "respect", "text": "承让了兄弟", "tone": "respect"},
		{"id": "give_chance", "text": "留口饭吃啊！", "tone": "banter"},
		{"id": "no_way", "text": "这也能进？！", "tone": "shock"},
		{"id": "watch_bank", "text": "看我一库翻袋", "tone": "taunt"},
		{"id": "stay_calm", "text": "稳住，不慌", "tone": "focus"},
		{"id": "rematch", "text": "再来一局！", "tone": "respect"},
	]
	var presets := LanProtocol.get_quick_chat_presets()
	var presets_match := presets.size() == expected_presets.size()
	var zero_tofu := true
	if presets_match:
		for i in range(expected_presets.size()):
			var exp: Dictionary = expected_presets[i]
			var got: Dictionary = presets[i]
			if (
				str(got.get("id", "")) != str(exp["id"])
				or str(got.get("text", "")) != str(exp["text"])
				or str(got.get("tone", "")) != str(exp["tone"])
			):
				presets_match = false
			var missing := UiFont.find_missing_chars(str(got.get("text", "")))
			if not missing.is_empty():
				zero_tofu = false
	_assert_true(presets_match and zero_tofu, "1b All 8 quick-chat presets match spec & pass UiFont.find_missing_chars == 0")

	# Quick-chat codec & injection resistance.
	var valid_qc_bytes := LanProtocol.encode_quick_chat("nice_shot", 12345)
	var valid_qc_ext := LanProtocol.extract_frames(valid_qc_bytes)
	var valid_qc_frames: Array = valid_qc_ext.get("frames", [])
	var qc_roundtrip_ok := false
	if valid_qc_frames.size() == 1:
		var f0: Dictionary = valid_qc_frames[0]
		var val := LanProtocol.validate_quick_chat_payload(f0.get("p", {}))
		qc_roundtrip_ok = (
			str(f0.get("t", "")) == "quick_chat"
			and bool(val.get("ok", false))
			and str(val.get("preset_id", "")) == "nice_shot"
			and str(val.get("text", "")) == "好球！这杆稳"
			and str(val.get("tone", "")) == "praise"
			and int(val.get("client_ms", -1)) == 12345
		)
	var bad_qc_bytes := LanProtocol.encode_quick_chat("arbitrary_injection")
	var bad_qc_val := LanProtocol.validate_quick_chat_payload({"preset_id": "arbitrary_injection", "text": "注入文本"})
	var spoofed_text_val := LanProtocol.validate_quick_chat_payload({
		"preset_id": "respect",
		"text": "篡改任意文本",
		"tone": "hacked",
	})
	var spoof_blocked := (
		bool(spoofed_text_val.get("ok", false))
		and str(spoofed_text_val.get("text", "")) == "承让了兄弟"
		and str(spoofed_text_val.get("tone", "")) == "respect"
	)
	_assert_true(
		qc_roundtrip_ok and bad_qc_bytes.is_empty() and not bool(bad_qc_val.get("ok", true)) and spoof_blocked,
		"1c Quick-chat whitelist codec blocks invalid IDs and ignores forged wire text/tone"
	)

	# RTT ping/pong codec & connection quality boundaries.
	var ping_bytes := LanProtocol.encode_rtt_ping(7, 54321)
	var ping_ext := LanProtocol.extract_frames(ping_bytes)
	var pong_bytes := LanProtocol.encode_rtt_pong(7, 54321)
	var pong_ext := LanProtocol.extract_frames(pong_bytes)
	var ping_ok := false
	var pong_ok := false
	if (ping_ext.get("frames", []) as Array).size() == 1:
		var pf: Dictionary = (ping_ext["frames"] as Array)[0]
		var pv := LanProtocol.validate_rtt_ping_payload(pf.get("p", {}))
		ping_ok = str(pf.get("t", "")) == "rtt_ping" and bool(pv.get("ok", false)) and int(pv.get("seq", 0)) == 7 and int(pv.get("client_ms", -1)) == 54321
	if (pong_ext.get("frames", []) as Array).size() == 1:
		var qf: Dictionary = (pong_ext["frames"] as Array)[0]
		var qv := LanProtocol.validate_rtt_pong_payload(qf.get("p", {}))
		pong_ok = str(qf.get("t", "")) == "rtt_pong" and bool(qv.get("ok", false)) and int(qv.get("seq", 0)) == 7 and int(qv.get("client_ms", -1)) == 54321
	var bad_rtt_ok := (
		LanProtocol.encode_rtt_ping(0, 100).is_empty()
		and not bool(LanProtocol.validate_rtt_ping_payload({"seq": 0, "client_ms": 100})["ok"])
		and not bool(LanProtocol.validate_rtt_ping_payload({"seq": 1, "client_ms": -5})["ok"])
		and not bool(LanProtocol.validate_rtt_pong_payload({"seq": "1", "client_ms": 100})["ok"])
	)
	var quality_ok := (
		LanProtocol.classify_connection_quality(0) == "excellent"
		and LanProtocol.classify_connection_quality(34) == "excellent"
		and LanProtocol.classify_connection_quality(35) == "good"
		and LanProtocol.classify_connection_quality(89) == "good"
		and LanProtocol.classify_connection_quality(90) == "fair"
		and LanProtocol.classify_connection_quality(179) == "fair"
		and LanProtocol.classify_connection_quality(180) == "poor"
		and LanProtocol.classify_connection_quality(420) == "poor"
		and LanProtocol.classify_connection_quality(-1) == "poor"
	)
	_assert_true(
		ping_ok and pong_ok and bad_rtt_ok and quality_ok,
		"1d RTT ping/pong codec validation & connection quality thresholds (<35/<90/<180/poor)"
	)


func _test_quick_chat_and_rtt_loopback() -> void:
	print("--- 2. TCP Loopback: Bidirectional Quick-Chat, Cooldown, Forged Drop & RTT EMA ---")

	var host := LanSession.new()
	var guest := LanSession.new()
	host.set_process(false)
	guest.set_process(false)

	var host_qc_rx: Array[Dictionary] = []
	var guest_qc_rx: Array[Dictionary] = []
	var host_rtt_2arg: Array[Dictionary] = []
	var host_rtt_1arg: Array[int] = []
	var guest_rtt_2arg: Array[Dictionary] = []

	host.quick_chat_received.connect(func(sender: String, pid: String, text: String, tone: String) -> void:
		host_qc_rx.append({"sender": sender, "id": pid, "text": text, "tone": tone})
	)
	guest.quick_chat_received.connect(func(sender: String, pid: String, text: String, tone: String) -> void:
		guest_qc_rx.append({"sender": sender, "id": pid, "text": text, "tone": tone})
	)
	host.rtt_updated.connect(func(ms: int, quality: String) -> void:
		host_rtt_2arg.append({"ms": ms, "quality": quality})
	)
	# Also verify backward-compat 1-arg listener coexists with 2-arg listener!
	host.rtt_updated.connect(func(ms: int) -> void:
		host_rtt_1arg.append(ms)
	)
	guest.rtt_updated.connect(func(ms: int, quality: String) -> void:
		guest_rtt_2arg.append({"ms": ms, "quality": quality})
	)

	var hres := host.host_room("球房主", "社交测试台", "host", 29910, false)
	var port := int(hres.get("port", 0))
	var join_ok := guest.join_room("127.0.0.1", port, "街头客")
	for _i in range(60):
		host.poll(0.02)
		guest.poll(0.02)
		if host.state == LanSession.State.LOBBY_CONNECTED and guest.state == LanSession.State.LOBBY_CONNECTED and host.peer_rules_confirmed:
			break
		OS.delay_msec(10)

	var caps_ok := (
		bool(hres.get("ok", false))
		and join_ok
		and host.state == LanSession.State.LOBBY_CONNECTED
		and guest.state == LanSession.State.LOBBY_CONNECTED
		and host.peer_supports_quick_chat()
		and host.peer_supports_rtt_ping()
		and guest.peer_supports_quick_chat()
		and guest.peer_supports_rtt_ping()
	)
	_assert_true(caps_ok, "2a Host<->Guest TCP handshake negotiated quick_chat_v1 & ping_rtt_v1")

	# Invalid preset must be rejected locally without triggering cooldown.
	var invalid_local := host.send_quick_chat("not_a_real_preset")
	var no_cd_after_invalid := is_equal_approx(host.get_quick_chat_cooldown_remaining(), 0.0)

	# Bidirectional valid quick-chat.
	var h_sent_1 := host.send_quick_chat("nice_shot")
	var g_sent_1 := guest.send_quick_chat("watch_bank")
	for _i in range(40):
		host.poll(0.02)
		guest.poll(0.02)
		if not host_qc_rx.is_empty() and not guest_qc_rx.is_empty():
			break
		OS.delay_msec(5)

	var bidir_ok := (
		not invalid_local
		and no_cd_after_invalid
		and h_sent_1
		and g_sent_1
		and guest_qc_rx.size() == 1
		and str(guest_qc_rx[0]["sender"]) == "球房主"
		and str(guest_qc_rx[0]["id"]) == "nice_shot"
		and str(guest_qc_rx[0]["text"]) == "好球！这杆稳"
		and str(guest_qc_rx[0]["tone"]) == "praise"
		and host_qc_rx.size() == 1
		and str(host_qc_rx[0]["sender"]) == "街头客"
		and str(host_qc_rx[0]["id"]) == "watch_bank"
		and str(host_qc_rx[0]["text"]) == "看我一库翻袋"
		and str(host_qc_rx[0]["tone"]) == "taunt"
	)
	_assert_true(bidir_ok, "2b Bidirectional quick-chat delivery verified (nice_shot & watch_bank)")

	# 1.8s anti-spam cooldown check.
	var spam_blocked_0 := not host.send_quick_chat("god_shape")
	var cd_rem_0 := host.get_quick_chat_cooldown_remaining()
	host.poll(0.8)
	guest.poll(0.8)
	var spam_blocked_mid := not host.send_quick_chat("god_shape")
	host.poll(1.1)
	guest.poll(1.1)
	var sent_after_cd := host.send_quick_chat("god_shape")
	for _i in range(40):
		host.poll(0.02)
		guest.poll(0.02)
		if guest_qc_rx.size() >= 2:
			break
		OS.delay_msec(5)
	var cooldown_ok := (
		spam_blocked_0
		and cd_rem_0 > 0.0
		and spam_blocked_mid
		and sent_after_cd
		and guest_qc_rx.size() == 2
		and str(guest_qc_rx[1]["id"]) == "god_shape"
		and str(guest_qc_rx[1]["text"]) == "神仙走位！"
	)
	_assert_true(cooldown_ok, "2c Quick-chat 1.8s anti-spam cooldown blocks rapid spam then allows send")

	# Inject illegal quick_chat frame directly over wire -> silently ignored, connection stays healthy.
	var rx_before_forged := guest_qc_rx.size()
	host._send_frame("quick_chat", {"preset_id": "forged_evil_id", "text": "恶意任意文本"})
	host._send_frame("quick_chat", {"preset_id": "rematch", "text": "被篡改的文案", "tone": "evil"})
	for _i in range(40):
		host.poll(0.02)
		guest.poll(0.02)
		if guest_qc_rx.size() > rx_before_forged:
			break
		OS.delay_msec(5)
	var forged_ok := (
		guest_qc_rx.size() == rx_before_forged + 1
		and str(guest_qc_rx[rx_before_forged]["id"]) == "rematch"
		and str(guest_qc_rx[rx_before_forged]["text"]) == "再来一局！"
		and str(guest_qc_rx[rx_before_forged]["tone"]) == "respect"
		and guest.is_connected_to_peer()
	)
	_assert_true(forged_ok, "2d Forged quick_chat ID silently dropped & tampered wire text overridden by whitelist")

	# Periodic 2.5s rtt_ping -> rtt_pong measurement, EMA smoothing & dual-arity rtt_updated signal.
	var samples_before := host.get_rtt_sample_count()
	host.poll(host.rtt_ping_interval_sec + 0.05)
	for _i in range(50):
		guest.poll(0.02)
		host.poll(0.02)
		if host.get_rtt_sample_count() > samples_before and not host_rtt_2arg.is_empty():
			break
		OS.delay_msec(10)
	var rtt_val := host.get_rtt_ms()
	var rtt_q := host.get_connection_quality()
	var valid_qualities := ["excellent", "good", "fair", "poor"]
	var rtt_loop_ok := (
		host.get_rtt_sample_count() > samples_before
		and rtt_val >= 0
		and valid_qualities.has(rtt_q)
		and not host_rtt_2arg.is_empty()
		and not host_rtt_1arg.is_empty()
		and int(host_rtt_2arg[host_rtt_2arg.size() - 1]["ms"]) == rtt_val
		and str(host_rtt_2arg[host_rtt_2arg.size() - 1]["quality"]) == rtt_q
		and int(host_rtt_1arg[host_rtt_1arg.size() - 1]) == rtt_val
	)
	_assert_true(
		rtt_loop_ok,
		"2e Real-time rtt_ping/rtt_pong measured rtt=%dms (%s) & notified 2-arg + legacy 1-arg listeners" % [rtt_val, rtt_q]
	)

	# Verify EMA smoothing behavior deterministically on synthetic samples.
	host._reset_rtt_and_social_state()
	host._record_rtt_sample(20) # EMA = 20.0 -> 20 ("excellent")
	var ema1_ok := (host.get_rtt_ms() == 20 and host.get_connection_quality() == "excellent")
	host._record_rtt_sample(120) # EMA = 0.35*120 + 0.65*20 = 55.0 -> 55 ("good")
	var ema2_ok := (host.get_rtt_ms() == 55 and host.get_connection_quality() == "good")
	host._record_rtt_sample(300) # EMA = 0.35*300 + 0.65*55 = 140.75 -> 141 ("fair")
	var ema3_ok := (host.get_rtt_ms() == 141 and host.get_connection_quality() == "fair")
	host._record_rtt_sample(300) # EMA = 0.35*300 + 0.65*140.75 = 196.4875 -> 196 ("poor")
	var ema4_ok := (host.get_rtt_ms() == 196 and host.get_connection_quality() == "poor")
	_assert_true(
		ema1_ok and ema2_ok and ema3_ok and ema4_ok,
		"2f RTT EMA smoothing (alpha=0.35) transitions excellent(20)->good(55)->fair(141)->poor(196)"
	)

	guest.leave_room(false)
	host.leave_room(false)
	guest.free()
	host.free()


func _test_jitter_self_healing_and_timeout() -> void:
	print("--- 3. Mobile Background / Wi-Fi Jitter Grace Window Self-Healing & True Timeout ---")

	var host := LanSession.new()
	var guest := LanSession.new()
	host.set_process(false)
	guest.set_process(false)

	var disc_reasons: Array[String] = []
	host.peer_disconnected.connect(func(r: String) -> void: disc_reasons.append(r))

	var hres := host.host_room("防抖房主", "抖动测试", "host", 29912, false)
	var port := int(hres.get("port", 0))
	guest.join_room("127.0.0.1", port, "防抖客队")
	for _i in range(60):
		host.poll(0.02)
		guest.poll(0.02)
		if host.peer_rules_confirmed and guest.state == LanSession.State.LOBBY_CONNECTED:
			break
		OS.delay_msec(10)

	# 3a. Simulate mobile resume / brief Wi-Fi stall crossing heartbeat_timeout_sec (8.0s).
	# Host must enter jitter probe grace window (sending rtt_ping) instead of disconnecting immediately.
	host.poll(host.heartbeat_timeout_sec + 0.25)
	var entered_grace := (
		host.is_connected_to_peer()
		and host.is_jitter_probing()
		and disc_reasons.is_empty()
	)
	# Now Guest wakes up and responds to the lightweight rtt_ping probe.
	for _i in range(50):
		guest.poll(0.02)
		host.poll(0.02)
		if not host.is_jitter_probing() and host.get_jitter_recoveries() >= 1:
			break
		OS.delay_msec(10)
	var healed_ok := (
		entered_grace
		and host.is_connected_to_peer()
		and not host.is_jitter_probing()
		and host.get_jitter_recoveries() >= 1
		and disc_reasons.is_empty()
	)
	_assert_true(healed_ok, "3a Transient Wi-Fi jitter enters rtt_ping grace probe & self-heals without disconnect")

	# 3b. Simulate genuine silent black-hole (Guest stops polling completely) -> timeout after grace window.
	host.poll(host.heartbeat_timeout_sec + 0.2)
	var still_probing := host.is_connected_to_peer() and host.is_jitter_probing()
	# Advance in steps through jitter_grace_window_sec (4.5s) without polling guest.
	for _step in range(10):
		host.poll(0.6)
		if host.state == LanSession.State.DISCONNECTED:
			break
	var true_timeout_ok := (
		still_probing
		and host.state == LanSession.State.DISCONNECTED
		and not disc_reasons.is_empty()
		and disc_reasons[0].contains("超时")
	)
	_assert_true(true_timeout_ok, "3b Persistent black-hole peer cleanly disconnects after jitter grace window expires")

	guest.leave_room(false)
	host.leave_room(false)
	guest.free()
	host.free()


func _test_legacy_client_and_host_compat() -> void:
	print("--- 4. Backward Compatibility With Legacy v4 Clients (No quick_chat_v1 / ping_rtt_v1) ---")

	# 4a. Legacy v4 Guest connecting to our new Host.
	var host := LanSession.new()
	host.set_process(false)
	var hres := host.host_room("新版房主", "兼容房", "host", 29914, false)
	var port := int(hres.get("port", 0))

	var raw_guest := StreamPeerTCP.new()
	raw_guest.connect_to_host("127.0.0.1", port)
	var sent_hello := false
	var got_hello_ack := false
	var ack_req_caps: Array = []
	var recv_buf := PackedByteArray()
	var legacy_caps: Array[String] = ["aim_mode_str_v2", "equipment_v1", "race_to_v1"]

	for _i in range(80):
		host.poll(0.02)
		raw_guest.poll()
		if raw_guest.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if not sent_hello:
				sent_hello = true
				var legacy_hello := LanProtocol.make_hello("旧版球友", "", LanProtocol.PHYSICS_REVISION, LanProtocol.RULES_SCHEMA_VERSION, legacy_caps)
				raw_guest.put_data(LanProtocol.encode_message("hello", legacy_hello))
			var avail := raw_guest.get_available_bytes()
			if avail > 0:
				var d := raw_guest.get_data(avail)
				if int(d[0]) == OK:
					recv_buf.append_array(d[1] as PackedByteArray)
					var ext := LanProtocol.extract_frames(recv_buf)
					recv_buf = ext["remaining"]
					for f_var in (ext["frames"] as Array):
						var f := f_var as Dictionary
						if str(f.get("t", "")) == "hello_ack":
							got_hello_ack = true
							var p: Dictionary = f.get("p", {})
							ack_req_caps = p.get("required_capabilities", [])
							# Confirm rules_ack just like legacy client.
							raw_guest.put_data(LanProtocol.encode_message("rules_ack", {
								"profile_hash": str(p.get("profile_hash", "")),
								"physics_revision": LanProtocol.PHYSICS_REVISION,
							}))
		if got_hello_ack and host.peer_rules_confirmed:
			break
		OS.delay_msec(10)

	# Ensure required_capabilities only demands the 3 baseline v4 caps so old clients never reject!
	var legacy_req_subset := true
	for c in ack_req_caps:
		if not legacy_caps.has(str(c)):
			legacy_req_subset = false

	# Ensure host jitter probe falls back to legacy "ping" for legacy guest and recovers on "pong".
	host.poll(host.heartbeat_timeout_sec + 0.2)
	var saw_legacy_ping := false
	for _i in range(40):
		raw_guest.poll()
		var avail := raw_guest.get_available_bytes()
		if avail > 0:
			var d := raw_guest.get_data(avail)
			if int(d[0]) == OK:
				recv_buf.append_array(d[1] as PackedByteArray)
				var ext := LanProtocol.extract_frames(recv_buf)
				recv_buf = ext["remaining"]
				for f_var in (ext["frames"] as Array):
					var f := f_var as Dictionary
					if str(f.get("t", "")) == "ping":
						saw_legacy_ping = true
						raw_guest.put_data(LanProtocol.encode_message("pong", {"ts": int((f.get("p", {}) as Dictionary).get("ts", 0))}))
		host.poll(0.02)
		if saw_legacy_ping and not host.is_jitter_probing():
			break
		OS.delay_msec(10)

	var legacy_guest_ok := (
		got_hello_ack
		and host.state == LanSession.State.LOBBY_CONNECTED
		and host.peer_rules_confirmed
		and legacy_req_subset
		and not host.peer_supports_quick_chat()
		and not host.peer_supports_rtt_ping()
		and saw_legacy_ping
		and not host.is_jitter_probing()
	)
	_assert_true(legacy_guest_ok, "4a Legacy v4 Guest (no new caps) handshakes, confirms rules & heals via legacy ping/pong")
	raw_guest.disconnect_from_host()
	host.leave_room(false)
	host.free()

	# 4b. New Guest connecting to a simulated legacy v4 Host (no supported_capabilities in hello_ack).
	var raw_srv := TCPServer.new()
	var srv_port := 29915
	var listen_ok := raw_srv.listen(srv_port, "127.0.0.1") == OK
	var new_guest := LanSession.new()
	new_guest.set_process(false)
	new_guest.join_room("127.0.0.1", srv_port, "新版客队")
	var srv_peer: StreamPeerTCP = null
	var srv_buf := PackedByteArray()
	var ack_sent := false
	for _i in range(60):
		new_guest.poll(0.02)
		if srv_peer == null and raw_srv.is_connection_available():
			srv_peer = raw_srv.take_connection()
		if srv_peer != null:
			srv_peer.poll()
			var av := srv_peer.get_available_bytes()
			if av > 0:
				var dr := srv_peer.get_data(av)
				if int(dr[0]) == OK:
					srv_buf.append_array(dr[1] as PackedByteArray)
					var ex := LanProtocol.extract_frames(srv_buf)
					srv_buf = ex["remaining"]
					for fv in (ex["frames"] as Array):
						var fr := fv as Dictionary
						if str(fr.get("t", "")) == "hello" and not ack_sent:
							ack_sent = true
							var legacy_rules := LanProtocol.build_canonical_rules(
								"geometric_pro", true, LanProtocol.PHYSICS_REVISION, LanProtocol.RULES_SCHEMA_VERSION,
								legacy_caps, LanProtocol.DEFAULT_TABLE_MODEL, true, 1, true
							)
							var lhash := LanProtocol.compute_profile_hash(legacy_rules)
							srv_peer.put_data(LanProtocol.encode_message("hello_ack", {
								"proto": LanProtocol.PROTOCOL_VERSION,
								"protocol_version": LanProtocol.PROTOCOL_VERSION,
								"room_id": "legacy_host_room",
								"room_name": "旧房主室",
								"host_name": "旧房主",
								"starter_policy": "host",
								"rules": legacy_rules,
								"profile_hash": lhash,
								"physics_revision": LanProtocol.PHYSICS_REVISION,
								"rules_schema_version": LanProtocol.RULES_SCHEMA_VERSION,
								"required_capabilities": legacy_rules["required_capabilities"],
								"aim_assist_mode": "geometric_pro",
								"aim_assist_level": 0,
								"allow_top_down": true,
								"table_model_id": LanProtocol.DEFAULT_TABLE_MODEL,
								"allow_custom_cue": true,
								"race_to": 1,
								"alternate_break": true,
							}))
		if new_guest.state == LanSession.State.LOBBY_CONNECTED:
			break
		OS.delay_msec(10)

	var legacy_host_ok := (
		listen_ok
		and new_guest.state == LanSession.State.LOBBY_CONNECTED
		and new_guest.peer_name == "旧房主"
		and not new_guest.peer_supports_quick_chat()
		and not new_guest.peer_supports_rtt_ping()
	)
	_assert_true(legacy_host_ok, "4b New Guest gracefully connects to legacy v4 Host without optional capabilities")
	if srv_peer != null:
		srv_peer.disconnect_from_host()
	raw_srv.stop()
	new_guest.leave_room(false)
	new_guest.free()


func _test_discovery_rtt_hint_and_fuzzing() -> void:
	print("--- 5. LanDiscovery rtt_hint_ms, Malformed/Truncated Packet Robustness & Memory Cap ---")

	var disc_port := 29918
	var browser := LanDiscovery.new()
	var adv := LanDiscovery.new()
	browser.set_process(false)
	adv.set_process(false)

	var browse_ok := browser.start_browsing(disc_port)
	var adv_ok := adv.start_advertising({
		"room_id": "social_disc_room",
		"room_name": "低延迟战房",
		"host_name": "阿强房主",
		"port": 29919,
		"state": "waiting",
		"players": 1,
		"aim_assist_mode": "geometric_pro",
		"allow_top_down": true,
		"rtt_hint_ms": 24,
	}, disc_port, ["127.0.0.1"])

	var found := {}
	for _i in range(40):
		adv.poll(0.02)
		browser.poll(0.02)
		for r in browser.get_discovered_rooms():
			if str(r.get("room_id", "")) == "social_disc_room":
				found = r
				break
		if not found.is_empty():
			break
		OS.delay_msec(10)

	var hint_ok := (
		browse_ok
		and adv_ok
		and not found.is_empty()
		and int(found.get("rtt_hint_ms", -1)) == 24
		and (found.get("supported_capabilities", []) as Array).has("quick_chat_v1")
		and (found.get("supported_capabilities", []) as Array).has("ping_rtt_v1")
	)
	_assert_true(hint_ok, "5a LanDiscovery advertises & parses rtt_hint_ms=24 and optional capabilities")

	# Blast malformed, truncated, invalid UTF-8, wrong-typed, and oversized UDP datagrams.
	var fuzzer := PacketPeerUDP.new()
	fuzzer.set_dest_address("127.0.0.1", disc_port)
	fuzzer.put_packet(PackedByteArray([0xFF, 0xFE, 0x00, 0x80, 0xC0, 0xAF])) # invalid UTF-8 binary
	fuzzer.put_packet('{"magic":"C8B_LAN_V1","proto":2,"port":'.to_utf8_buffer()) # truncated JSON
	fuzzer.put_packet('[]'.to_utf8_buffer()) # JSON array not object
	fuzzer.put_packet(JSON.stringify({
		"magic": LanProtocol.DISCOVERY_MAGIC,
		"proto": [2],
		"port": {"bad": 1},
		"players": "two",
		"rtt_hint_ms": "nan",
		"room_id": 12345,
	}).to_utf8_buffer()) # wrong JSON field types
	var big := PackedByteArray()
	big.resize(12000)
	big.fill(0x7B)
	fuzzer.put_packet(big) # oversized > MAX_BEACON_BYTES

	# Also test extreme rtt_hint_ms clamping on a valid beacon.
	var valid_rules := LanProtocol.build_canonical_rules("geometric_pro", true)
	var valid_hash := LanProtocol.compute_profile_hash(valid_rules)
	fuzzer.put_packet(JSON.stringify({
		"magic": LanProtocol.DISCOVERY_MAGIC,
		"proto": LanProtocol.PROTOCOL_VERSION,
		"protocol_version": LanProtocol.PROTOCOL_VERSION,
		"room_id": "clamped_hint_room",
		"room_name": "极值延迟房",
		"host_name": "测试者",
		"port": 29920,
		"state": "invalid_state_xyz",
		"players": 99,
		"physics_revision": valid_rules["physics_revision"],
		"rules_schema_version": valid_rules["rules_schema_version"],
		"required_capabilities": valid_rules["required_capabilities"],
		"aim_assist_mode": valid_rules["aim_assist_mode"],
		"allow_top_down": valid_rules["allow_top_down"],
		"table_model_id": valid_rules["table_model_id"],
		"allow_custom_cue": valid_rules["allow_custom_cue"],
		"race_to": valid_rules["race_to"],
		"alternate_break": valid_rules["alternate_break"],
		"profile_hash": valid_hash,
		"rtt_hint_ms": 999999,
	}).to_utf8_buffer())

	for _i in range(20):
		browser.poll(0.02)
		OS.delay_msec(5)

	var clamped_found := {}
	for r in browser.get_discovered_rooms():
		if str(r.get("room_id", "")) == "clamped_hint_room":
			clamped_found = r
			break
	var fuzz_ok := (
		not clamped_found.is_empty()
		and int(clamped_found.get("rtt_hint_ms", -1)) == LanDiscovery.MAX_RTT_HINT_MS
		and str(clamped_found.get("state", "")) == "waiting"
		and int(clamped_found.get("players", -1)) == 2
		and browser.get_discovered_rooms().size() == 2
	)
	_assert_true(fuzz_ok, "5b LanDiscovery silently ignores corrupt/truncated/oversized packets & sanitizes extremes")

	# Flood 80 distinct valid room IDs -> verify bounded cache <= MAX_DISCOVERED_ROOMS (zero memory leak).
	for k in range(80):
		fuzzer.put_packet(JSON.stringify({
			"magic": LanProtocol.DISCOVERY_MAGIC,
			"proto": LanProtocol.PROTOCOL_VERSION,
			"protocol_version": LanProtocol.PROTOCOL_VERSION,
			"room_id": "flood_room_%03d" % k,
			"room_name": "洪泛房%d" % k,
			"host_name": "压测者",
			"port": 29930 + (k % 100),
			"state": "waiting",
			"players": 1,
			"physics_revision": valid_rules["physics_revision"],
			"rules_schema_version": valid_rules["rules_schema_version"],
			"required_capabilities": valid_rules["required_capabilities"],
			"aim_assist_mode": valid_rules["aim_assist_mode"],
			"allow_top_down": valid_rules["allow_top_down"],
			"table_model_id": valid_rules["table_model_id"],
			"allow_custom_cue": valid_rules["allow_custom_cue"],
			"race_to": valid_rules["race_to"],
			"alternate_break": valid_rules["alternate_break"],
			"profile_hash": valid_hash,
			"rtt_hint_ms": k,
		}).to_utf8_buffer())
		if (k % 20) == 19:
			browser.poll(0.01)
			OS.delay_msec(2)
	for _i in range(10):
		browser.poll(0.01)
		OS.delay_msec(2)
	var room_count := browser.get_discovered_rooms().size()
	var bounded_ok := room_count > 0 and room_count <= LanDiscovery.MAX_DISCOVERED_ROOMS
	_assert_true(bounded_ok, "5c LanDiscovery room cache bounded (%d <= %d) under 80-room UDP flood" % [room_count, LanDiscovery.MAX_DISCOVERED_ROOMS])

	fuzzer.close()
	adv.stop_advertising()
	browser.stop_browsing()
	adv.free()
	browser.free()
