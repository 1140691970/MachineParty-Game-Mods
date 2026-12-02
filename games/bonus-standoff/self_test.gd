extends RefCounted

## Deterministic headless --self-test and screenshot staging for Bonus Standoff v2 (暗槍分紅).


class MockGameManager extends Node:
	var can_input_switch: bool = true
	var can_set_cursor: bool = true
	var current_input_device: int = 2
	var mouse_blocker: Control = null


class MockCursorManager extends Node:
	var active: bool = false
	var locked: bool = true
	var visible_after_lock: bool = false
	var mouse_visible: bool = false
	var mouse_mode: int = Input.MOUSE_MODE_CONFINED_HIDDEN
	var cursor_image_name: StringName = &"point"

	func is_visible() -> bool:
		return mouse_visible

	func set_locked(v: bool, _trigger: bool = true) -> void:
		locked = v

	func set_active(v: bool) -> void:
		active = v

	func set_cursor(v: bool, _play: bool = false) -> void:
		mouse_visible = v
		mouse_mode = Input.MOUSE_MODE_VISIBLE if v else Input.MOUSE_MODE_CONFINED_HIDDEN

	func set_mouse_mode(m: int) -> void:
		mouse_mode = m
		mouse_visible = (m == Input.MOUSE_MODE_VISIBLE or m == Input.MOUSE_MODE_CONFINED)

	func set_cursor_image(alias: StringName) -> void:
		cursor_image_name = alias


class MockPauseMenu extends Control:
	signal unpaused
	var active: bool = true
	var game_target_cursor_visible: bool = false
	var game_target_cursor_active: bool = false
	var game_target_can_set_cursor: bool = true
	var game_target_cursor_mouse_mode: int = Input.MOUSE_MODE_CONFINED_HIDDEN

	func simulate_controller_resume(cm: Node, gm: Node) -> void:
		active = false
		visible = false
		if gm != null:
			gm.set("can_set_cursor", game_target_can_set_cursor)
		if cm != null:
			cm.call("set_active", true)
			cm.call("set_locked", false, false)
			cm.call("set_cursor", false, false)
			cm.call("set_locked", false, false)
			cm.call("set_active", false)
		emit_signal("unpaused")


func _fail(stage: Node3D, msg: String) -> void:
	push_error("BONUS_STANDOFF_SELF_TEST_FAIL: " + msg)
	stage.get_tree().quit(1)


func _expect(stage: Node3D, cond: bool, msg: String) -> bool:
	if not cond:
		_fail(stage, msg)
		return false
	return true


func stage_screenshot_action(stage: Node3D) -> void:
	stage.stage_screenshot_scene(stage._cli_use_teams)
	if stage._hud != null:
		stage._hud.set_countdown("", false)


func run_self_tests(stage: Node3D) -> void:
	stage._load_helpers()
	var cfg = stage.C

	# ------------------------------------------------------------------
	# 1. Centripetal Circular Seat & Camera Layout across 2-8P
	# ------------------------------------------------------------------
	for count in range(2, 9):
		var seats: Array = cfg.compute_seat_layout(count) as Array
		if not _expect(stage, seats.size() == count, "Seat layout size mismatch for %dP" % count):
			return
		for i in range(count):
			var si: Dictionary = seats[i] as Dictionary
			var pi: Vector3 = si["pos"] as Vector3
			var yaw_i: float = float(si["yaw"])
			# Verify seat local +Z faces inward toward table center (0, 0, 0)
			var forward_dir := Vector3(sin(yaw_i), 0.0, cos(yaw_i))
			var inward_dir: Vector3 = (-Vector3(pi.x, 0.0, pi.z)).normalized()
			if not _expect(stage, forward_dir.dot(inward_dir) > 0.99, "%dP seat %d must face inward toward table center" % [count, i]):
				return
			for j in range(i + 1, count):
				var pj: Vector3 = (seats[j] as Dictionary)["pos"] as Vector3
				if not _expect(stage, pi.distance_to(pj) >= 1.55, "%dP seats %d & %d overlap too closely" % [count, i, j]):
					return
		var cam_pose: Dictionary = cfg.camera_pose_for_local_angle(count, 0.0) as Dictionary
		var cpos: Vector3 = cam_pose["pos"] as Vector3
		var seat0_r: float = float(cfg.seat_radius_for_count(count))
		if not _expect(stage, cpos.z > seat0_r and cpos.y > 3.5, "%dP camera must frame from behind 6-o'clock local seat" % count):
			return

	# ------------------------------------------------------------------
	# 2. RPS Matrix: Grab Split, Shoot-Steal Robbery, Mutual Clash, Duck Bait
	# ------------------------------------------------------------------
	var roster_ffa := [
		{"id": 0, "network_id": 1, "nickname": "P1", "team_id": 0, "is_ai": false, "customization": []},
		{"id": 1, "network_id": 2, "nickname": "P2", "team_id": 0, "is_ai": false, "customization": []},
		{"id": 2, "network_id": 3, "nickname": "P3", "team_id": 0, "is_ai": false, "customization": []},
		{"id": 3, "network_id": 4, "nickname": "P4", "team_id": 0, "is_ai": false, "customization": []},
	]
	stage.setup_headless_match(roster_ffa, false, 20261128, false)
	stage.begin_round_for_test(0, 3.5) # Round 1 pool = 60

	# Check anti-cheat snapshot privacy during PH_CHOOSE (must NOT leak other players' actions/targets)
	stage.submit_action(1, cfg.ACT_SHOOT, 2, true)
	stage.submit_action(2, cfg.ACT_GRAB, 0, true)
	stage.submit_action(3, cfg.ACT_DUCK, 0, true)
	stage.submit_action(4, cfg.ACT_SHOOT, 3, true) # P4 shoots ducking P3
	var pick_snap: Dictionary = stage.get_network_snapshot_for_test()
	var p1_pub: Dictionary = (pick_snap["players"] as Dictionary)[1] as Dictionary
	if not _expect(stage, not p1_pub.has("action") and not p1_pub.has("aim_target_nid") and bool(p1_pub["locked_in"]), "PH_CHOOSE snapshot must NEVER leak action or target"):
		return

	# Resolve Round 1:
	# - P1 shoots grabbing P2 -> P2 blasted ($0), P1 steals grab_share(60/1=60) + TAKEDOWN_BONUS(20) = $80, P1 ammo 2->1
	# - P4 shoots ducking P3 -> P4 blocked ($0, ammo 2->1), P3 baited (+$30, ammo min(3, 2+1)=3)
	stage.advance_to_reveal_for_test(2.6)
	var sp1: Dictionary = stage.get_player_state(1)
	var sp2: Dictionary = stage.get_player_state(2)
	var sp3: Dictionary = stage.get_player_state(3)
	var sp4: Dictionary = stage.get_player_state(4)
	if not _expect(stage, int(sp1["total_gold"]) == 80 and int(sp1["ammo"]) == 1 and str(sp1["outcome_tag"]) == "robbed", "Shoot hitting Grabber must steal grab_share + TAKEDOWN_BONUS"):
		return
	if not _expect(stage, int(sp2["total_gold"]) == 0 and bool(sp2["knocked_back"]) and str(sp2["outcome_tag"]) == "blasted", "Blasted Grabber must get $0 and knocked_back"):
		return
	if not _expect(stage, int(sp3["total_gold"]) == 30 and int(sp3["ammo"]) == 3 and str(sp3["outcome_tag"]) == "baited", "Duck blocking shot must earn +$30 and +1 ammo (capped at MAX_AMMO=3)"):
		return
	if not _expect(stage, int(sp4["total_gold"]) == 0 and int(sp4["ammo"]) == 1 and str(sp4["outcome_tag"]) == "blocked", "Shooter hitting Ducker must be blocked for $0 and spend 1 ammo"):
		return

	# PH_REVEAL snapshot exposes action and aim_target_nid
	var rev_snap: Dictionary = stage.get_network_snapshot_for_test()
	var rp1: Dictionary = (rev_snap["players"] as Dictionary)[1] as Dictionary
	if not _expect(stage, int(rp1.get("action", -1)) == cfg.ACT_SHOOT and int(rp1.get("aim_target_nid", 0)) == 2, "PH_REVEAL snapshot must expose showdown actions & targets"):
		return

	# ------------------------------------------------------------------
	# 3. Round 2: Mutual Shoot Clash & Multi-Grabber Split
	# ------------------------------------------------------------------
	stage.begin_round_for_test(1, 3.5) # Round 2 pool = 80
	stage.submit_action(1, cfg.ACT_SHOOT, 4, true)
	stage.submit_action(4, cfg.ACT_SHOOT, 1, true) # P1 & P4 mutual clash!
	stage.submit_action(2, cfg.ACT_GRAB, 0, true)
	stage.submit_action(3, cfg.ACT_GRAB, 0, true) # P2 & P3 split 80/2 = +40 each
	stage.advance_to_reveal_for_test(2.6)
	sp1 = stage.get_player_state(1)
	sp2 = stage.get_player_state(2)
	sp3 = stage.get_player_state(3)
	sp4 = stage.get_player_state(4)
	if not _expect(stage, str(sp1["outcome_tag"]) == "clash" and str(sp4["outcome_tag"]) == "clash" and int(sp1["total_gold"]) == 80 and int(sp4["total_gold"]) == 0, "Mutual Shoot must trigger clash with $0 gain for both"):
		return
	if not _expect(stage, int(sp2["total_gold"]) == 40 and int(sp3["total_gold"]) == 70, "Unshot Grabbers must evenly split pool (40 each)"):
		return

	# ------------------------------------------------------------------
	# 3b. Concurrent Unshot Grabber + Blasted Grabber & Multi-Shooter Bait Stacking
	# ------------------------------------------------------------------
	stage.setup_headless_match(roster_ffa, false, 20261128, false)
	stage.begin_round_for_test(0, 3.5) # pool = 60, all start ammo = 2
	stage.submit_action(1, cfg.ACT_SHOOT, 2, true) # blasts grabbing P2 -> steals base(60/2=30) + 20 = 50
	stage.submit_action(2, cfg.ACT_GRAB, 0, true)
	stage.submit_action(3, cfg.ACT_GRAB, 0, true) # unshot grabber -> gets full pool 60/1 = 60!
	stage.submit_action(4, cfg.ACT_DUCK, 0, true)
	stage.advance_to_reveal_for_test(2.6)
	sp1 = stage.get_player_state(1)
	sp2 = stage.get_player_state(2)
	sp3 = stage.get_player_state(3)
	if not _expect(stage, int(sp1["total_gold"]) == 50 and int(sp2["total_gold"]) == 0 and int(sp3["total_gold"]) == 60, "Unshot Grabber must claim full $60 pool while Shooter steals $30+$20=$50"):
		return

	# Multi-shooter bait stacking + cap:
	# (a) P3 starts at ammo=2 -> two attackers clamp gain to +1 (2->3), +$60 gold
	stage.begin_round_for_test(1, 3.5) # pool = 80
	(stage._players[3] as Dictionary)["ammo"] = 2
	stage.submit_action(1, cfg.ACT_SHOOT, 3, true)
	stage.submit_action(4, cfg.ACT_SHOOT, 3, true)
	stage.submit_action(2, cfg.ACT_GRAB, 0, true)
	stage.submit_action(3, cfg.ACT_DUCK, 0, true)
	stage.advance_to_reveal_for_test(2.6)
	sp3 = stage.get_player_state(3)
	if not _expect(stage, int(sp3["total_gold"]) == 120 and int(sp3["ammo"]) == 3 and int(sp3["ammo_gained"]) == 1, "Two Shooters hitting ammo=2 Ducker must stack +$60 gold and clamp ammo gain to +1 (2->3)"):
		return

	# (b) P3 starts at full ammo=3 -> two attackers grant +$60 gold, ammo stays 3, ammo_gained=0 (visual badge verified in bonus_standoff_team_test.gd)
	stage.begin_round_for_test(2, 3.5) # Round 3 pool = 100
	(stage._players[3] as Dictionary)["ammo"] = 3
	stage.submit_action(1, cfg.ACT_SHOOT, 3, true)
	stage.submit_action(4, cfg.ACT_SHOOT, 3, true)
	stage.submit_action(2, cfg.ACT_GRAB, 0, true)
	stage.submit_action(3, cfg.ACT_DUCK, 0, true)
	stage.advance_to_reveal_for_test(2.6)
	sp3 = stage.get_player_state(3)
	if not _expect(stage, int(sp3["total_gold"]) == 180 and int(sp3["round_delta"]) == 60 and int(sp3["ammo"]) == 3 and int(sp3["ammo_gained"]) == 0, "Full-ammo Ducker hit by two Shooters must still earn +$60 with ammo=3 and ammo_gained=0"):
		return

	# ------------------------------------------------------------------
	# 4. Round 3: Mid-Game Ammo Resupply & All-Duck Confiscation Easter Egg
	# ------------------------------------------------------------------
	stage.setup_headless_match(roster_ffa, false, 20261128, false)
	(stage._players[1] as Dictionary)["ammo"] = 0
	(stage._players[4] as Dictionary)["ammo"] = 1
	stage.begin_round_for_test(2, 3.5)
	if not _expect(stage, int(stage.get_player_state(1)["ammo"]) == 1 and int(stage.get_player_state(4)["ammo"]) == 2, "Round 3 resupply must grant +1 ammo"):
		return
	for nid_d in [1, 2, 3, 4]:
		stage.submit_action(nid_d, cfg.ACT_DUCK, 0, true)
	stage.advance_to_reveal_for_test(2.6)
	if not _expect(stage, stage._all_cowards_round and int(stage.get_player_state(2)["total_gold"]) == 0, "All-Duck round must confiscate gold and set _all_cowards_round"):
		return

	# ------------------------------------------------------------------
	# 5. Sequence Guard, Lock Immutability, Out-of-Order Reveal FX, Host Timeout Calibration
	# ------------------------------------------------------------------
	stage.begin_round_for_test(3, 3.5) # Round idx = 3
	# Locked player cannot have their choice overwritten in same round (test on P2, keeping P1 unlocked)
	if not _expect(stage, stage.submit_action(2, cfg.ACT_DUCK, 0, true), "Initial lock for P2 must succeed"):
		return
	if not _expect(stage, not stage.submit_action(2, cfg.ACT_GRAB, 0, true) and int(stage.get_player_state(2)["action"]) == cfg.ACT_DUCK, "Host must refuse overwriting already-locked action"):
		return
	# Shoot fails when ammo == 0
	(stage._players[4] as Dictionary)["ammo"] = 0
	if not _expect(stage, not stage.submit_action(4, cfg.ACT_SHOOT, 1, true), "Shoot with 0 ammo must be rejected"):
		return
	# Stale round_idx=2 uplink from P1 (pid=1 when headless) while server is in round 3 -> ignored
	stage._rpc_submit_action(2, 1, cfg.ACT_DUCK, 0, true)
	if not _expect(stage, not bool(stage.get_player_state(1)["locked_in"]), "Stale round _rpc_submit_action must not lock current round"):
		return
	# Rejection ack echoes incoming submit_seq=1 when armed P4 shoots P3 who disconnected right before host receives submit
	(stage._players[4] as Dictionary)["ammo"] = 2
	stage.player_disconnected(3)
	var rej_ack: Dictionary = stage._handle_client_submit(4, 3, 1, cfg.ACT_SHOOT, 3, true)
	if not _expect(stage, int(rej_ack["submit_seq"]) == 1 and not bool(rej_ack["locked_in"]) and int(rej_ack["action"]) == cfg.ACT_GRAB, "Armed shooter rejected for disconnected target must echo submit_seq=1 with host unlocked state"):
		return
	# Client receiving that rejection ack unlocks local prediction and allows immediately picking seq=2
	stage._is_server_sim = false
	stage._round_idx = 3
	stage._local_pick_action = cfg.ACT_SHOOT
	stage._local_pick_target = 3
	stage._local_pick_locked = true
	stage._local_submit_seq = 1
	stage._rpc_action_ack(int(rej_ack["round_idx"]), int(rej_ack["submit_seq"]), int(rej_ack["action"]), int(rej_ack["target_nid"]), bool(rej_ack["locked_in"]))
	if not _expect(stage, not stage._local_pick_locked and stage._local_pick_action == cfg.ACT_GRAB and stage._local_submit_seq == 1 and int(stage._local_pick_target) != 3, "Client receiving rejection ack must unlock, rotate target, and allow immediate re-pick"):
		return
	stage._is_server_sim = true
	# Host timeout in PH_CHOOSE calibrates _local_pick_* back to locked ACT_GRAB
	stage._local_pick_action = cfg.ACT_DUCK
	stage._local_pick_locked = false
	stage.step_simulation(3.6) # timeout enters PH_REVEAL
	if not _expect(stage, stage._phase == stage.PH_REVEAL and stage._local_pick_locked and stage._local_pick_action == cfg.ACT_GRAB, "Host timeout entering REVEAL must lock ACT_GRAB and calibrate _local_pick_*"):
		return
	# Client calibration via seq+round tagged _rpc_action_ack (past/lower-seq ignored, future buffered)
	stage._is_server_sim = false
	stage._local_pick_action = cfg.ACT_SHOOT
	stage._local_pick_target = 2
	stage._local_pick_locked = true
	stage._local_submit_seq = 2
	stage._rpc_action_ack(2, 99, cfg.ACT_DUCK, 3, false) # past round -> ignored
	stage._rpc_action_ack(3, 1, cfg.ACT_GRAB, 3, false) # lower same-round seq -> must NOT unlock seq=2 shoot!
	if not _expect(stage, stage._local_pick_action == cfg.ACT_SHOOT and stage._local_pick_locked, "Stale same-round lower submit_seq ack must not revert new lock"):
		return
	stage._rpc_action_ack(4, 1, cfg.ACT_SHOOT, 3, true) # future round -> buffered in _pending_action_acks
	if not _expect(stage, stage._pending_action_acks.has(4), "Future round _rpc_action_ack must buffer until snapshot advances round"):
		return
	stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 4, "phase_timer": 3.5, "players": {}})
	if not _expect(stage, stage._round_idx == 4 and stage._local_pick_action == cfg.ACT_SHOOT and stage._local_pick_target == 3 and stage._local_submit_seq == 1 and not stage._pending_action_acks.has(4), "Snapshot advancing to round 4 must apply and consume buffered _rpc_action_ack"):
		return

	# Client Reveal FX out-of-order test (Order A: RPC arrives BEFORE REVEAL snapshot; Order B: RPC arrives AFTER elapsed>=0.42)
	stage._reveal_fx_played_round = -1
	stage._reveal_fx_dispatch_count = 0
	stage._pending_reveal_events.clear()
	stage._rpc_reveal_resolution(4, [{"kind": "grab_payout", "to": 2, "gain": 80}], "GO!", Color.WHITE, false)
	stage._rpc_state_snapshot({"phase": stage.PH_REVEAL, "round_idx": 4, "phase_timer": 2.6, "players": {}})
	stage._phase_elapsed = 0.45
	stage._try_play_reveal_fx()
	stage._try_play_reveal_fx() # idempotent check
	if not _expect(stage, stage._reveal_fx_dispatch_count == 1 and stage._reveal_fx_played_round == 4, "Order A (events before snapshot) must dispatch client reveal FX exactly once"):
		return
	# Order B: Round 5 snapshot enters PH_REVEAL and passes 0.42s before _rpc_reveal_resolution arrives
	stage._rpc_state_snapshot({"phase": stage.PH_REVEAL, "round_idx": 5, "phase_timer": 2.6, "players": {}})
	stage._phase_elapsed = 0.50
	stage._try_play_reveal_fx()
	if not _expect(stage, stage._reveal_fx_dispatch_count == 1, "Client must wait for _rpc_reveal_resolution before firing reveal FX"):
		return
	stage._rpc_reveal_resolution(5, [{"kind": "grab_payout", "to": 2, "gain": 80}], "GO!", Color.WHITE, false)
	if not _expect(stage, stage._reveal_fx_dispatch_count == 2 and stage._reveal_fx_played_round == 5, "Order B (events arriving late after elapsed>=0.42) must dispatch FX immediately once"):
		return
	stage._pending_action_acks.clear()
	stage._pending_reveal_events.clear()
	stage._is_server_sim = true

	# ------------------------------------------------------------------
	# 6. Team & 2P Disconnect Preservation + Full 5-Round Completion
	# ------------------------------------------------------------------
	var roster_t := [
		{"id": 0, "network_id": 1, "nickname": "A1", "team_id": 1, "is_ai": false, "customization": []},
		{"id": 1, "network_id": 2, "nickname": "A2", "team_id": 1, "is_ai": false, "customization": []},
		{"id": 2, "network_id": 3, "nickname": "B1", "team_id": 2, "is_ai": false, "customization": []},
		{"id": 3, "network_id": 4, "nickname": "B2", "team_id": 2, "is_ai": false, "customization": []},
	]
	stage.setup_headless_match(roster_t, true, 20261128, false)
	stage.begin_round_for_test(0, 3.5)
	if stage._team != null:
		if not _expect(stage, not stage.submit_action(1, cfg.ACT_SHOOT, 2, true), "Friendly-fire shoot target must be rejected"):
			return
	if not _expect(stage, stage.submit_action(1, cfg.ACT_SHOOT, 3, false) and int(stage.get_player_state(1)["action"]) == cfg.ACT_GRAB, "Un-locked choice preview must not lock shoot"):
		return
	# Host unlocked hover target independent validation when hovered rival P4 disconnects
	stage._local_pick_locked = false
	stage._local_pick_target = 4
	(stage._players[1] as Dictionary)["aim_target_nid"] = 3
	# Disconnect P4 temporarily? Test with P3/P4: hover P4 then lock P4 later? Better check on separate setup or check after re-setup below:
	# Actually test on fresh P1 unlocked hover before locking P1!
	stage.player_disconnected(4)
	if not _expect(stage, int(stage._local_pick_target) != 4 and stage._is_valid_target(1, int(stage._local_pick_target)), "Host unlocked preview _local_pick_target must rotate off disconnected target even when authoritative aim_target_nid differed"):
		return
	# Restore P4 for team disconnect scenario below
	stage.setup_headless_match(roster_t, true, 20261128, false)
	stage.begin_round_for_test(0, 3.5)
	# P4 locks DUCK while its preview aim was P3; P1 locks SHOOT on P3; AI P2 locks SHOOT on P3 -> P3 disconnects!
	stage.submit_action(4, cfg.ACT_DUCK, 0, true)
	(stage._players[4] as Dictionary)["aim_target_nid"] = 3
	stage.submit_action(1, cfg.ACT_SHOOT, 3, true)
	(stage._players[2] as Dictionary)["is_ai"] = true
	stage._ai_ctrl.reset_match(stage._players, 20261128)
	stage._ai_ctrl.reset_round(0, stage._players, 20261128)
	stage.submit_action(2, cfg.ACT_SHOOT, 3, true)
	(stage._ai_ctrl._brains[2] as Dictionary)["done"] = true
	stage.player_disconnected(3)
	var p1_dc: Dictionary = stage.get_player_state(1)
	var p4_dc: Dictionary = stage.get_player_state(4)
	var snap_after_dc: Dictionary = (stage.get_network_snapshot_for_test()["players"] as Dictionary)
	if not _expect(stage, bool(p1_dc["locked_in"]) and bool((snap_after_dc[1] as Dictionary)["locked_in"]), "Target disconnect in CHOOSE must preserve shooter public locked_in to prevent target leak"):
		return
	if not _expect(stage, bool(p4_dc["locked_in"]) and int(p4_dc["action"]) == cfg.ACT_DUCK, "Target disconnect must NEVER revert already-locked ACT_DUCK to ACT_GRAB"):
		return
	var p1_ammo_pre: int = int(p1_dc["ammo"])
	stage.step_simulation(3.6) # advance to PH_REVEAL -> P1 & P2 convert safely to ACT_GRAB without spending ammo
	var p1_rev: Dictionary = stage.get_player_state(1)
	var p2_rev: Dictionary = stage.get_player_state(2)
	if not _expect(stage, stage._phase == stage.PH_REVEAL and int(p1_rev["action"]) == cfg.ACT_GRAB and int(p1_rev["ammo"]) == p1_ammo_pre and int(p2_rev["action"]) == cfg.ACT_GRAB, "Shooter whose target disconnected must fall back to ACT_GRAB at reveal without spending ammo"):
		return

	# Target disconnect during fast-forward countdown preserves fast-forward state (no shooter timing leak)
	stage.setup_headless_match(roster_t, true, 20261128, false)
	stage.begin_round_for_test(0, 3.5)
	stage.submit_action(1, cfg.ACT_SHOOT, 3, true)
	stage.submit_action(2, cfg.ACT_DUCK, 0, true)
	stage.submit_action(3, cfg.ACT_GRAB, 0, true)
	stage.submit_action(4, cfg.ACT_GRAB, 0, true)
	stage.step_simulation(0.1) # all_locked triggers CHOOSE_FAST_FORWARD (0.45s)
	stage.step_simulation(0.3) # timer now 0.15s
	if not _expect(stage, stage._choose_fast_forwarded and stage._phase_timer <= 0.16, "All-locked players must engage CHOOSE_FAST_FORWARD near 0.15s before disconnect"):
		return
	stage.player_disconnected(3)
	if not _expect(stage, stage._phase == stage.PH_CHOOSE and stage._choose_fast_forwarded and bool(stage.get_player_state(1)["locked_in"]), "Target disconnect during fast-forward must keep locked_in and fast-forward intact to prevent target leak"):
		return

	# Disconnect entire rival team in Round 1 -> remaining team must still play all 5 rounds + receive Round 3 resupply
	stage.setup_headless_match(roster_t, true, 20261128, true)
	stage.player_disconnected(3)
	stage.player_disconnected(4)
	var t_steps: int = 0
	while stage._phase != stage.PH_ENDED and t_steps < 5000:
		stage.step_simulation(0.05)
		t_steps += 1
	if not _expect(stage, stage._phase == stage.PH_ENDED and stage._round_idx == 4 and not stage._early_victory, "Team match with connected squad must play all 5 rounds after rival team disconnects"):
		return

	# 2P FFA Round 1 disconnect leaves 1 online player -> completes all 5 rounds & gets Round 3 resupply!
	var roster_2p := [
		{"id": 0, "network_id": 1, "nickname": "Solo", "team_id": 0, "is_ai": true, "customization": []},
		{"id": 1, "network_id": 2, "nickname": "Leaver", "team_id": 0, "is_ai": true, "customization": []},
	]
	stage.setup_headless_match(roster_2p, false, 20261128, true)
	(stage._players[1] as Dictionary)["ammo"] = 0
	stage.player_disconnected(2)
	var p2_steps: int = 0
	while stage._phase != stage.PH_ENDED and p2_steps < 5000:
		stage.step_simulation(0.05)
		p2_steps += 1
	if not _expect(stage, stage._phase == stage.PH_ENDED and stage._round_idx == 4 and int(stage.get_player_state(1)["ammo"]) == 1, "2P FFA with 1 connected survivor must complete all 5 rounds and trigger Round 3 resupply"):
		return

	# ------------------------------------------------------------------
	# 7. 8P Focus-Fire FX Pool Regression (7 Simultaneous Shots + Sparks + Smoke)
	# ------------------------------------------------------------------
	var fx_cls = stage._load_script_res(stage.FX_POOL_RES, "fx_pool.gd")
	if not _expect(stage, fx_cls != null, "fx_pool.gd must load for 8P FX regression test"):
		return
	var fx_root := Node3D.new()
	stage.add_child(fx_root)
	var fx_test = fx_cls.new()
	fx_test.setup(fx_root, 8)
	for s_i in range(7):
		var src := Vector3(float(s_i) - 3.0, 1.1, 2.0)
		var dst := Vector3(0.0, 1.0, -2.0)
		fx_test.trigger_live_shot(src, dst)
		fx_test.trigger_clash_spark(dst)
		fx_test.trigger_blank_click(dst)
	var active_flashes: int = 0
	var active_sparks: int = 0
	var active_smokes: int = 0
	var muzzle_palette_intact: bool = true
	for raw_mf in fx_test._muzzle_flashes:
		var mf: Dictionary = raw_mf as Dictionary
		var mf_n := mf["node"] as Node3D
		if mf_n != null and mf_n.visible:
			active_flashes += 1
		var mf_m := mf["mat"] as StandardMaterial3D
		if mf_m != null and mf_m.albedo_color.b < 0.40:
			muzzle_palette_intact = false
	for raw_sp in fx_test._impact_sparks:
		var sp_n := (raw_sp as Dictionary)["node"] as Node3D
		if sp_n != null and sp_n.visible:
			active_sparks += 1
	for raw_sm in fx_test._smoke_puffs:
		var sm_n := (raw_sm as Dictionary)["node"] as Node3D
		if sm_n != null and sm_n.visible:
			active_smokes += 1
	fx_test.clear_all()
	fx_root.free()
	if not _expect(stage, active_flashes == 7 and active_sparks == 7 and active_smokes == 7 and muzzle_palette_intact, "8P focus-fire must keep all 7 muzzle flashes, 7 impact sparks, and 7 smokes active without palette mutation"):
		return

	# ------------------------------------------------------------------
	# 8. Screen Left-to-Right Target Order & SeatedPoseModifier States
	# ------------------------------------------------------------------
	stage.setup_headless_match(roster_ffa, false, 20261128, false)
	stage.begin_round_for_test(0, 3.5)
	var ord_4p: Array = stage.ordered_targets_for(1)
	if not _expect(stage, ord_4p == [4, 3, 2], "4P ordered_targets_for(1) must be left-to-right [4, 3, 2], got %s" % [str(ord_4p)]):
		return
	if not _expect(stage, stage._local_pick_target == 3, "Round start default target in 4P must be middle Opposite (3), got %d" % [stage._local_pick_target]):
		return
	stage._local_pick_target = 2 # Right-hand seat
	stage._cycle_local_target(-1)
	if not _expect(stage, stage._local_pick_target == 3, "Pressing Left (-1) from Right (2) must land on Opposite (3), not skip to Left (4)"):
		return
	stage._cycle_local_target(-1)
	if not _expect(stage, stage._local_pick_target == 4, "Pressing Left (-1) from Opposite (3) must land on Left (4)"):
		return
	stage._cycle_local_target(1)
	if not _expect(stage, stage._local_pick_target == 3, "Pressing Right (+1) from Left (4) must return to Opposite (3)"):
		return

	var roster_8p: Array = []
	for k in range(8):
		roster_8p.append({"id": k, "network_id": k + 1, "nickname": "P%d" % (k + 1), "team_id": 0, "is_ai": k > 0, "customization": []})
	stage.setup_headless_match(roster_8p, false, 20261128, false)
	var ord_8p: Array = stage.ordered_targets_for(1)
	if not _expect(stage, ord_8p == [7, 8, 6, 5, 4, 2, 3], "8P perspective ordered_targets_for(1) must be left-to-right [7, 8, 6, 5, 4, 2, 3], got %s" % [str(ord_8p)]):
		return

	# Check rotated seat + team filtering (4P 2v2: P1/P2 team 1 vs P3/P4 team 2 -> P2 opposite is P4)
	stage.setup_headless_match(roster_t, true, 20261128, false)
	stage.begin_round_for_test(0, 3.5)
	if stage._team != null:
		if not _expect(stage, stage._default_target_for(2) == 4, "4P 2v2 P2 directly-opposite enemy must default to P4, got %d" % [stage._default_target_for(2)]):
			return
		var ord_2v2_p2: Array = stage.ordered_targets_for(2)
		if not _expect(stage, ord_2v2_p2 == [4, 3], "4P 2v2 P2 rotated perspective order must be [4, 3], got %s" % [str(ord_2v2_p2)]):
			return

	# Snapshot target invalidation keeps unlocked client aiming at valid enemy
	stage._is_server_sim = false
	stage._local_pick_target = 3
	stage._local_pick_locked = false
	stage._rpc_state_snapshot({
		"phase": stage.PH_CHOOSE,
		"round_idx": stage._round_idx,
		"phase_timer": 2.5,
		"all_cowards": false,
		"players": {3: {"alive": false, "ammo": 0, "locked_in": true, "total_gold": 0}},
	})
	var retarget_ok: bool = (stage._local_pick_target == 4) if stage._team != null else (stage._local_pick_target != 3 and stage._is_valid_target(1, stage._local_pick_target))
	if not _expect(stage, retarget_ok, "Client snapshot killing aimed rival (3) must retarget unlocked local player to alive rival, got %d" % [stage._local_pick_target]):
		return
	stage._is_server_sim = true

	var meshes_cls = stage._load_script_res(stage.MESHES_RES, "arena_meshes.gd")
	if not _expect(stage, meshes_cls != null, "arena_meshes.gd must load for SeatedPoseModifier test"):
		return
	var pose_mod = meshes_cls.SeatedPoseModifier.new()
	pose_mod.aim_world_pos = Vector3(1.0, 1.0, -2.0)
	pose_mod.set_pose_state(meshes_cls.POSE_SHOOT, Vector3(1.0, 0.0, -0.2), 0.75, 0.0, 0.05)
	if not _expect(stage, pose_mod.pose_state == meshes_cls.POSE_SHOOT and pose_mod.pose_blend > 0.5, "SeatedPoseModifier must enter POSE_SHOOT"):
		pose_mod.free()
		return
	pose_mod.aim_world_pos = Vector3(1.0, 1.0, 2.0)
	pose_mod.set_pose_state(meshes_cls.POSE_SHOOT, Vector3(0.4, 0.0, 0.9), 0.0, 0.0, 0.03, 0.0, 0.0, 0.65)
	var mid_z: float = pose_mod.target_dir_sk.z
	var mid_aim_z: float = pose_mod._smooth_aim_world.z
	if not _expect(stage, pose_mod.pose_blend <= 0.651 and mid_z > -0.18 and mid_z < 0.88 and mid_aim_z > -1.95 and mid_aim_z < 1.95, "SeatedPoseModifier must smooth both dir_sk & _smooth_aim_world across world targets (blend=%.2f z=%.2f aim_z=%.2f)" % [pose_mod.pose_blend, mid_z, mid_aim_z]):
		pose_mod.free()
		return
	pose_mod.aim_world_pos = Vector3(1.0, 1.0, 3.0)
	pose_mod.set_pose_state(meshes_cls.POSE_SHOOT, Vector3(0.3, 0.0, 0.95), 0.0, 0.0, 0.25, 0.0, 0.0, 0.85)
	if not _expect(stage, is_equal_approx(pose_mod.pose_blend, 0.85) and pose_mod._smooth_aim_world.z > 2.5, "SeatedPoseModifier must ramp to locked max_blend=0.85 and advance world aim, got blend=%.2f aim_z=%.2f" % [pose_mod.pose_blend, pose_mod._smooth_aim_world.z]):
		pose_mod.free()
		return
	# Leaving rival hover -> ST_IDLE fade (dt=0.03) must preserve last aim direction instead of snapping forward, then sweep cleanly to another rival
	var saved_z: float = pose_mod.target_dir_sk.z
	pose_mod.set_pose_state(meshes_cls.POSE_IDLE, Vector3(1.0, 0.0, 0.0), 0.0, 0.0, 0.03)
	var preserve_on_fade: bool = (pose_mod.pose_state == meshes_cls.POSE_SHOOT and pose_mod.pose_blend > 0.4 and is_equal_approx(pose_mod.target_dir_sk.z, saved_z))
	pose_mod.aim_world_pos = Vector3(1.0, 1.0, -2.5)
	pose_mod.set_pose_state(meshes_cls.POSE_SHOOT, Vector3(0.3, 0.0, -0.95), 0.0, 0.0, 0.03, 0.0, 0.0, 0.65)
	var smooth_reacquire: bool = (pose_mod.target_dir_sk.z < saved_z and pose_mod.target_dir_sk.z > -0.90)
	if not _expect(stage, preserve_on_fade and smooth_reacquire, "Fading ST_SHOOT -> ST_IDLE -> new ST_SHOOT must preserve last aim during fade and sweep smoothly (keep=%s reacquire=%s z=%.2f)" % [str(preserve_on_fade), str(smooth_reacquire), pose_mod.target_dir_sk.z]):
		pose_mod.free()
		return
	pose_mod.set_pose_state(meshes_cls.POSE_GRAB, Vector3.RIGHT, 0.0, 1.2, 0.05, 0.8, 0.0)
	if not _expect(stage, pose_mod.pose_state == meshes_cls.POSE_GRAB and is_equal_approx(pose_mod.grab_scoop, 0.8), "SeatedPoseModifier must enter POSE_GRAB with grab_scoop"):
		pose_mod.free()
		return
	pose_mod.set_pose_state(meshes_cls.POSE_DUCK, Vector3.RIGHT, 0.0, 0.0, 0.05, 0.0, 0.5)
	if not _expect(stage, pose_mod.pose_state == meshes_cls.POSE_DUCK and is_equal_approx(pose_mod.duck_flinch, 0.5), "SeatedPoseModifier must enter POSE_DUCK with duck_flinch"):
		pose_mod.free()
		return
	pose_mod.set_pose_state(meshes_cls.POSE_DEAD, Vector3.RIGHT, 0.0, 0.0, 0.05)
	if not _expect(stage, pose_mod.pose_state == meshes_cls.POSE_DEAD and pose_mod.pose_blend == 0.0, "SeatedPoseModifier must enter POSE_DEAD with zero pose_blend"):
		pose_mod.free()
		return
	pose_mod.free()

	# Local-only PH_CHOOSE interactive hover & lock 3D preview poses (remote pre-locked rivals stay completely hidden)
	stage.setup_headless_match(roster_ffa, false, 20261128, false)
	stage.begin_round_for_test(0, 3.5)
	stage.submit_action(2, cfg.ACT_SHOOT, 1, true)
	stage.submit_action(3, cfg.ACT_DUCK, 0, true)
	var sk_local := Skeleton3D.new()
	var mod_local = meshes_cls.SeatedPoseModifier.new()
	var gp_local := Node3D.new()
	var sh_local := Node3D.new()
	sh_local.rotation.x = 1.54
	var body_local := Node3D.new()
	var eye_mat_local := StandardMaterial3D.new()
	var tex_open_mock := ImageTexture.new()
	var tex_closed_mock := ImageTexture.new()
	eye_mat_local.albedo_texture = tex_open_mock
	var sk_rem2 := Skeleton3D.new()
	var mod_rem2 = meshes_cls.SeatedPoseModifier.new()
	var gp_rem2 := Node3D.new()
	var sh_rem2 := Node3D.new()
	sh_rem2.rotation.x = 1.54
	var body_rem2 := Node3D.new()
	var eye_mat_rem2 := StandardMaterial3D.new()
	eye_mat_rem2.albedo_texture = tex_open_mock
	var sk_rem3 := Skeleton3D.new()
	var mod_rem3 = meshes_cls.SeatedPoseModifier.new()
	var gp_rem3 := Node3D.new()
	var sh_rem3 := Node3D.new()
	sh_rem3.rotation.x = 1.54
	var body_rem3 := Node3D.new()
	var eye_mat_rem3 := StandardMaterial3D.new()
	eye_mat_rem3.albedo_texture = tex_open_mock
	var gp_fallback := Node3D.new()
	var body_fallback := Node3D.new()
	var aim_ring_mock := MeshInstance3D.new()
	var aim_line_mock := MeshInstance3D.new()
	stage.add_child(sk_local)
	stage.add_child(gp_local)
	stage.add_child(sh_local)
	stage.add_child(body_local)
	stage.add_child(sk_rem2)
	stage.add_child(gp_rem2)
	stage.add_child(sh_rem2)
	stage.add_child(body_rem2)
	stage.add_child(sk_rem3)
	stage.add_child(gp_rem3)
	stage.add_child(sh_rem3)
	stage.add_child(body_rem3)
	stage.add_child(gp_fallback)
	stage.add_child(body_fallback)
	stage.add_child(aim_ring_mock)
	stage.add_child(aim_line_mock)
	stage._aim_ring = aim_ring_mock
	stage._aim_line = aim_line_mock
	stage._seat_rigs[1] = {"skeleton": sk_local, "pose_modifier": mod_local, "gun_pivot": gp_local, "shield_pivot": sh_local, "body_root": body_local, "eye_mat": eye_mat_local, "eye_open_tex": tex_open_mock, "eye_closed_tex": tex_closed_mock, "idle_anim": "sit", "cur_anim": "sit", "shield_hit_timer": 0.0, "blink_timer": 5.0}
	stage._seat_rigs[2] = {"skeleton": sk_rem2, "pose_modifier": mod_rem2, "gun_pivot": gp_rem2, "shield_pivot": sh_rem2, "body_root": body_rem2, "eye_mat": eye_mat_rem2, "eye_open_tex": tex_open_mock, "eye_closed_tex": tex_closed_mock, "idle_anim": "sit", "cur_anim": "sit", "shield_hit_timer": 0.0, "blink_timer": 5.0}
	stage._seat_rigs[3] = {"skeleton": sk_rem3, "pose_modifier": mod_rem3, "gun_pivot": gp_rem3, "shield_pivot": sh_rem3, "body_root": body_rem3, "eye_mat": eye_mat_rem3, "eye_open_tex": tex_open_mock, "eye_closed_tex": tex_closed_mock, "idle_anim": "sit", "cur_anim": "sit", "shield_hit_timer": 0.0, "blink_timer": 5.0}
	var fx_prev_root := Node3D.new()
	stage.add_child(fx_prev_root)
	var fxp_cls_prev = stage._load_script_res(stage.FX_POOL_RES, "fx_pool.gd")
	var fx_prev = fxp_cls_prev.new()
	fx_prev.setup(fx_prev_root, 4)
	stage._fx_pool = fx_prev
	stage._is_self_test = false
	# Hover Rival with ammo -> draw pistol (0.65 blend) + aim line on; zero reveal lasers; remote pre-locked peers stay idle
	stage._hover_zone = stage.HOV_RIVAL
	stage._hover_chip = -1
	stage._local_pick_target = 2
	stage._local_pick_locked = false
	stage._animate_visuals(0.03)
	var hov_rival_ok: bool = (mod_local.pose_state == meshes_cls.POSE_SHOOT and mod_local.pose_blend > 0.35 and gp_local.visible and aim_ring_mock.visible and aim_line_mock.visible and is_equal_approx(sh_local.rotation.x, 1.54))
	var remotes_hidden_ok: bool = (mod_rem2.pose_state == meshes_cls.POSE_IDLE and not gp_rem2.visible and mod_rem3.pose_state == meshes_cls.POSE_IDLE and is_equal_approx(sh_rem3.rotation.x, 1.54) and eye_mat_rem3.albedo_texture == tex_open_mock)
	var zero_lasers_choose: bool = true
	for raw_al in fx_prev._aim_lasers:
		if (raw_al as Dictionary)["node"].visible:
			zero_lasers_choose = false
	# Stale rival hover + disconnected dead target OR right-click Duck -> aim ring/line AND pistol hide together
	(stage._players[2] as Dictionary)["alive"] = false
	stage._animate_visuals(0.03)
	var dead_target_sync_ok: bool = (not gp_local.visible and not aim_ring_mock.visible and not aim_line_mock.visible)
	(stage._players[2] as Dictionary)["alive"] = true
	stage._local_pick_locked = true
	stage._local_pick_action = cfg.ACT_DUCK
	stage._animate_visuals(0.0)
	var rmb_duck_sync_ok: bool = (not gp_local.visible and not aim_ring_mock.visible and not aim_line_mock.visible)
	stage._local_pick_locked = false
	# Hover Rival with 0 ammo -> gun stays holstered
	(stage._players[1] as Dictionary)["ammo"] = 0
	stage._animate_visuals(0.0)
	var zero_ammo_holster_ok: bool = (mod_local.pose_state == meshes_cls.POSE_IDLE and not gp_local.visible and not aim_line_mock.visible)
	(stage._players[1] as Dictionary)["ammo"] = 2
	# Hover Gold -> POSE_GRAB (0.58 blend)
	stage._hover_zone = stage.HOV_GOLD
	stage._animate_visuals(0.0)
	var hov_gold_ok: bool = (mod_local.pose_state == meshes_cls.POSE_GRAB and is_equal_approx(mod_local.pose_blend, 0.58) and not gp_local.visible)
	# Hover Self -> POSE_DUCK (0.48 blend) + hatch peek 1.08 + eyes closed
	stage._hover_zone = stage.HOV_SELF
	stage._animate_visuals(0.0)
	var hov_self_ok: bool = (mod_local.pose_state == meshes_cls.POSE_DUCK and is_equal_approx(mod_local.pose_blend, 0.48) and is_equal_approx(sh_local.rotation.x, 1.08) and eye_mat_local.albedo_texture == tex_closed_mock)
	# Hover empty space when unlocked -> resets to POSE_IDLE, hatch flat 1.54, eyes reopen
	stage._hover_zone = stage.HOV_NONE
	stage._animate_visuals(0.0)
	var hov_none_ok: bool = (mod_local.pose_state == meshes_cls.POSE_IDLE and mod_local.pose_blend == 0.0 and is_equal_approx(sh_local.rotation.x, 1.54) and eye_mat_local.albedo_texture == tex_open_mock)
	# Locked Grab -> 0.78 blend even when hover=NONE
	stage._local_pick_locked = true
	stage._local_pick_action = cfg.ACT_GRAB
	stage._animate_visuals(0.0)
	var lock_grab_ok: bool = (mod_local.pose_state == meshes_cls.POSE_GRAB and is_equal_approx(mod_local.pose_blend, 0.78) and not gp_local.visible)
	# Locked Duck -> stays ready (0.72) + half-raised hatch (0.56) + eyes closed
	stage._local_pick_action = cfg.ACT_DUCK
	stage._animate_visuals(0.0)
	var lock_duck_ok: bool = (mod_local.pose_state == meshes_cls.POSE_DUCK and is_equal_approx(mod_local.pose_blend, 0.72) and is_equal_approx(sh_local.rotation.x, 0.56) and eye_mat_local.albedo_texture == tex_closed_mock)
	# Locked Shoot -> 0.85 + pistol visible
	stage._local_pick_action = cfg.ACT_SHOOT
	stage._local_pick_target = 2
	stage._animate_visuals(0.0)
	var lock_shoot_ok: bool = (mod_local.pose_state == meshes_cls.POSE_SHOOT and is_equal_approx(mod_local.pose_blend, 0.85) and gp_local.visible and aim_line_mock.visible)
	# Fallback rig without skeleton: smooth_gun_aim interpolation across targets + proportional body_root preview lean/crouch
	stage._seat_rigs[1] = {"skeleton": null, "pose_modifier": null, "gun_pivot": gp_fallback, "shield_pivot": sh_local, "body_root": body_fallback, "idle_anim": "sit", "cur_anim": "sit", "shield_hit_timer": 0.0}
	stage._local_pick_target = 2
	stage._animate_visuals(0.0)
	var aim2: Vector3 = (stage._seat_rigs[1] as Dictionary).get("smooth_gun_aim", Vector3.ZERO) as Vector3
	stage._local_pick_target = 3
	stage._animate_visuals(0.03)
	var aim_mid: Vector3 = (stage._seat_rigs[1] as Dictionary).get("smooth_gun_aim", Vector3.ZERO) as Vector3
	var aim3_chest: Vector3 = stage._get_chest_world_pos(3)
	var fallback_smooth_ok: bool = (gp_fallback.visible and aim_mid.distance_to(aim2) > 0.05 and aim_mid.distance_to(aim3_chest) > 0.05)
	stage._local_pick_action = cfg.ACT_DUCK
	stage._animate_visuals(0.0)
	var fallback_duck_ok: bool = (not gp_fallback.visible and is_equal_approx(body_fallback.position.y, -0.34 * 0.72))
	stage._is_self_test = true
	stage._fx_pool = null
	stage._aim_ring = null
	stage._aim_line = null
	stage._seat_rigs.clear()
	fx_prev.clear_all()
	fx_prev_root.queue_free()
	mod_local.free()
	mod_rem2.free()
	mod_rem3.free()
	for nd_clean in [sk_local, gp_local, sh_local, body_local, sk_rem2, gp_rem2, sh_rem2, body_rem2, sk_rem3, gp_rem3, sh_rem3, body_rem3, gp_fallback, body_fallback, aim_ring_mock, aim_line_mock]:
		(nd_clean as Node).queue_free()
	if not _expect(stage, hov_rival_ok and dead_target_sync_ok and rmb_duck_sync_ok and zero_ammo_holster_ok and hov_gold_ok and hov_self_ok and hov_none_ok and lock_grab_ok and lock_duck_ok and lock_shoot_ok and fallback_smooth_ok and fallback_duck_ok and zero_lasers_choose and remotes_hidden_ok, "PH_CHOOSE local-only 3D preview & lock poses failed (rival=%s dead_sync=%s rmb_sync=%s zero=%s gold=%s self=%s none=%s l_grab=%s l_duck=%s l_shoot=%s fb_sm=%s fb_duck=%s no_lasers=%s priv=%s)" % [str(hov_rival_ok), str(dead_target_sync_ok), str(rmb_duck_sync_ok), str(zero_ammo_holster_ok), str(hov_gold_ok), str(hov_self_ok), str(hov_none_ok), str(lock_grab_ok), str(lock_duck_ok), str(lock_shoot_ok), str(fallback_smooth_ok), str(fallback_duck_ok), str(zero_lasers_choose), str(remotes_hidden_ok)]):
		return

	var fxp_cls = stage._load_script_res(stage.FX_POOL_RES, "fx_pool.gd")
	var fx_root_test := Node3D.new()
	stage.add_child(fx_root_test)
	var fxp_test = fxp_cls.new()
	fxp_test.setup(fx_root_test, 4)
	fxp_test.trigger_shell_eject(Vector3(1.0, 1.0, 1.0), Vector3.RIGHT)
	fxp_test.tick(0.05)
	fxp_test.clear_all()
	fx_root_test.queue_free()

	var hud_cls = stage._load_script_res(stage.HUD_RES, "hud_ui.gd")
	var hud_test = hud_cls.new()
	hud_test.setup(stage)
	hud_test.set_action_strip(stage.PH_CHOOSE, true, cfg.ACT_GRAB, "P3", 2, false)
	hud_test.set_hover_chip(1)
	var grab_rect: Rect2 = hud_test._grab_chip.get_global_rect()
	if not _expect(stage, hud_test.hit_test_chip(grab_rect.position + Vector2(2.0, 2.0)) == 0, "HUD hit_test_chip must match Grab chip rect"):
		hud_test._layer.free()
		return
	if not _expect(stage, hud_test.hit_test_chip(Vector2(-50.0, -50.0)) == -1, "HUD hit_test_chip must return -1 outside strip"):
		hud_test._layer.free()
		return
	hud_test.set_choose_timer(true, 2.5, float(cfg.CHOOSE_DURATION), false, 1, 4, false)
	await stage.get_tree().process_frame
	var track_rect: Rect2 = hud_test._choose_bar_track.get_global_rect()
	var fill_rect: Rect2 = hud_test._choose_bar_fill.get_global_rect()
	var timer_rect: Rect2 = hud_test._choose_timer_box.get_global_rect()
	var strip_rect: Rect2 = hud_test._strip_container.get_global_rect()
	var timer_gap_ok: bool = (track_rect.size.x >= 400.0 and absf(fill_rect.size.x - track_rect.size.x * 0.5) <= 2.0 and timer_rect.end.y <= strip_rect.position.y + 1.0)
	var half_frac_ok: bool = (hud_test._choose_timer_box.visible and is_equal_approx(hud_test._choose_bar_fill.anchor_right, 0.5) and hud_test._choose_timer_box.mouse_filter == Control.MOUSE_FILTER_IGNORE and hud_test._choose_bar_fill.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	hud_test.set_choose_timer(true, 1.2, float(cfg.CHOOSE_DURATION), true, 3, 4, false)
	var lock_green_ok: bool = (hud_test._choose_bar_fill.color.g > 0.8 and hud_test._choose_timer_label.text.contains("3/4"))
	hud_test.set_countdown("ROUND 2 · PICK!", true, true)
	var urgent_banner_ok: bool = (hud_test._countdown_label.visible and hud_test._countdown_label.get_theme_font_size("font_size") == 52)
	hud_test.set_choose_timer(false, 0.0, float(cfg.CHOOSE_DURATION), false, 0, 4, false)
	var hidden_timer_ok: bool = (not hud_test._choose_timer_box.visible)
	if not _expect(stage, half_frac_ok and timer_gap_ok and lock_green_ok and urgent_banner_ok and hidden_timer_ok, "HUD Choose timer bar layout & countdown failed (half=%s gap=%s lock=%s banner=%s hidden=%s fill_w=%.1f track_w=%.1f t_end=%.1f s_top=%.1f)" % [str(half_frac_ok), str(timer_gap_ok), str(lock_green_ok), str(urgent_banner_ok), str(hidden_timer_ok), fill_rect.size.x, track_rect.size.x, timer_rect.end.y, strip_rect.position.y]):
		hud_test._layer.free()
		return
	# 1) Asymmetric FPS (15 FPS host vs 60 FPS client): Choose must never pin at 0.0 while host still has time
	stage.setup_headless_match(roster_ffa, false, 20261128, false)
	stage.begin_round_for_test(1, 5.0)
	stage._is_server_sim = false
	stage._is_self_test = false
	stage._match_started = true
	stage._hud = hud_test
	stage._phase_elapsed = 1.50
	var fps_mono_ok: bool = true
	var fps_above_snap_ok: bool = true
	var host_t: float = 5.0
	var prev_c_t: float = stage._phase_timer
	for f_idx in range(1, 301):
		if f_idx % 4 == 0:
			host_t = maxf(0.0, host_t - 0.05)
		if f_idx % 6 == 0:
			stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": host_t, "choose_fast_forwarded": false, "players": {}})
		stage._process(1.0 / 60.0)
		if stage._phase_timer > prev_c_t + 0.0001:
			fps_mono_ok = false
		if stage._phase_timer < stage._client_choose_snap_timer - 0.001:
			fps_above_snap_ok = false
		prev_c_t = stage._phase_timer
	var not_frozen_at_zero_ok: bool = (stage._phase_timer >= 1.20)
	for f_tail in range(301, 480):
		if f_tail % 4 == 0:
			host_t = maxf(0.0, host_t - 0.05)
		if f_tail % 6 == 0:
			stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": host_t, "choose_fast_forwarded": false, "players": {}})
		stage._process(1.0 / 60.0)
	stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": 0.0, "choose_fast_forwarded": false, "players": {}})
	for _c_tail in range(45):
		stage._process(1.0 / 60.0)
	var caught_up_ok: bool = (stage._phase_timer <= 0.15)

	# 2) Backward jitter immunity & Prep/Reveal direct snapshot calibration
	stage.begin_round_for_test(1, 5.0)
	stage._is_server_sim = false
	stage._is_self_test = false
	stage._match_started = true
	stage._phase_elapsed = 3.05
	stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": 1.95, "choose_fast_forwarded": false, "players": {}})
	stage._phase_timer = 1.95
	stage._animate_visuals(0.01)
	var tick_at_195: int = stage._last_choose_tick_sec
	var t_before_jitter: float = stage._phase_timer
	stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": 2.05, "choose_fast_forwarded": false, "players": {}})
	var jitter_clamped_ok: bool = (stage._phase_timer <= t_before_jitter + 0.001 and stage._client_choose_snap_timer <= 1.96 and tick_at_195 == 2 and stage._last_choose_tick_sec == 2)
	stage._match_started = false
	stage._phase = stage.PH_PREP
	stage._phase_timer = 1.40
	stage._rpc_state_snapshot({"phase": stage.PH_PREP, "round_idx": 1, "phase_timer": 1.80, "choose_fast_forwarded": false, "players": {}})
	var prep_snap_ok: bool = (stage._phase_timer >= 1.79)
	stage._phase = stage.PH_REVEAL
	stage._phase_timer = 1.40
	stage._rpc_state_snapshot({"phase": stage.PH_REVEAL, "round_idx": 1, "phase_timer": 1.80, "choose_fast_forwarded": false, "players": {}})
	var reveal_snap_ok: bool = (stage._phase_timer >= 1.79)

	# 3) Disconnect unlock Order A: _rpc_action_ack(locked=false) arrives BEFORE restore snapshot
	stage.begin_round_for_test(1, 5.0)
	stage._is_server_sim = false
	stage._is_self_test = false
	stage._phase_elapsed = 1.50
	stage._local_pick_locked = true
	stage._local_submit_seq = 1
	stage._last_choose_tick_sec = 99
	stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": 0.45, "choose_fast_forwarded": true, "players": {}})
	var ff_applied_ok: bool = (stage._phase_timer <= 0.46 and stage._client_choose_fast_forwarded)
	stage._rpc_action_ack(1, 2, cfg.ACT_GRAB, 3, false)
	stage._animate_visuals(0.016)
	var order_a_suppressed_ok: bool = ((not stage._local_pick_locked) and stage._last_choose_tick_sec == 99 and (not hud_test._countdown_label.visible))
	stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": 3.20, "choose_fast_forwarded": false, "players": {}})
	var order_a_restored_ok: bool = (stage._phase_timer >= 3.19 and (not stage._client_choose_fast_forwarded))
	var order_a_ticks := []
	for rem_a in [2.90, 1.90, 0.90]:
		stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": rem_a, "choose_fast_forwarded": false, "players": {}})
		stage._phase_timer = rem_a
		stage._animate_visuals(0.01)
		order_a_ticks.append(stage._last_choose_tick_sec)
	var order_a_ticks_ok: bool = (order_a_ticks == [3, 2, 1])

	# 4) Disconnect unlock Order B: restore snapshot arrives BEFORE _rpc_action_ack(locked=false)
	stage.begin_round_for_test(1, 5.0)
	stage._is_server_sim = false
	stage._is_self_test = false
	stage._phase_elapsed = 1.50
	stage._local_pick_locked = true
	stage._local_submit_seq = 1
	stage._last_choose_tick_sec = 99
	stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": 0.45, "choose_fast_forwarded": true, "players": {}})
	stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": 3.20, "choose_fast_forwarded": false, "players": {}})
	stage._animate_visuals(0.016)
	var order_b_pre_ack_ok: bool = (stage._last_choose_tick_sec == 99 and (not stage._client_choose_fast_forwarded))
	stage._rpc_action_ack(1, 2, cfg.ACT_GRAB, 3, false)
	var order_b_ticks := []
	for rem_b in [2.90, 1.90, 0.90]:
		stage._rpc_state_snapshot({"phase": stage.PH_CHOOSE, "round_idx": 1, "phase_timer": rem_b, "choose_fast_forwarded": false, "players": {}})
		stage._phase_timer = rem_b
		stage._animate_visuals(0.01)
		order_b_ticks.append(stage._last_choose_tick_sec)
	var order_b_ticks_ok: bool = (order_b_ticks == [3, 2, 1])

	stage._hud = null
	hud_test._layer.free()
	stage._is_self_test = true
	stage._is_server_sim = true
	if not _expect(stage, fps_mono_ok and fps_above_snap_ok and not_frozen_at_zero_ok and caught_up_ok and jitter_clamped_ok and prep_snap_ok and reveal_snap_ok and ff_applied_ok and order_a_suppressed_ok and order_a_restored_ok and order_a_ticks_ok and order_b_pre_ack_ok and order_b_ticks_ok, "Client Choose timer sync regression failed (fps=%s/%s/%s/%s jitter=%s prep=%s rev=%s ff=%s ordA=%s/%s/%s ordB=%s/%s)" % [str(fps_mono_ok), str(fps_above_snap_ok), str(not_frozen_at_zero_ok), str(caught_up_ok), str(jitter_clamped_ok), str(prep_snap_ok), str(reveal_snap_ok), str(ff_applied_ok), str(order_a_suppressed_ok), str(order_a_restored_ok), str(order_a_ticks_ok), str(order_b_pre_ack_ok), str(order_b_ticks_ok)]):
		return

	# ------------------------------------------------------------------
	# 9. Dense 16P Team-Mate Click Protection, Client Visual Clock & Knocked Shoot-Shield FX
	# ------------------------------------------------------------------
	var roster_16 := []
	for ti in range(4):
		for si16 in range(4):
			var nid16: int = ti * 4 + si16 + 1
			roster_16.append({
				"id": nid16 - 1,
				"network_id": nid16,
				"nickname": "T%d-%d" % [ti + 1, si16 + 1],
				"team_id": ti + 1,
				"is_ai": (nid16 != 1),
				"customization": [],
			})
	stage.setup_headless_match(roster_16, true, 20261128, false)
	var cam_pose_16: Dictionary = cfg.camera_pose_for_local_angle(16, 0.0)
	var cam_16 := Camera3D.new()
	cam_16.fov = float(cam_pose_16["fov"])
	stage.add_child(cam_16)
	cam_16.look_at_from_position(cam_pose_16["pos"] as Vector3, cam_pose_16["look_at"] as Vector3, Vector3.UP)
	stage._camera = cam_16
	# Nid 4 (last seat of Team 1) sits directly adjacent to enemy Nid 5 (Team 2) within the 64px hit radius
	var mate_chest: Vector3 = ((stage._players[4] as Dictionary)["seat_pos"] as Vector3) + Vector3(0.0, 1.12, 0.0)
	var mate_screen: Vector2 = cam_16.unproject_position(mate_chest)
	var enemy5_sp: Vector3 = (stage._players[5] as Dictionary)["seat_pos"] as Vector3
	var enemy5_a2: Vector2 = cam_16.unproject_position(enemy5_sp + Vector3(0.0, 0.78, 0.0))
	var enemy5_b2: Vector2 = cam_16.unproject_position(enemy5_sp + Vector3(0.0, 1.48, 0.0))
	var max_r_16: float = 64.0 * stage._viewport_hit_scale()
	var enemy5_dist_sq: float = stage._point_to_segment_dist_sq(mate_screen, enemy5_a2, enemy5_b2)
	var hit_seat_16: int = stage._pick_seat_under_mouse(mate_screen)
	var hit_rival_16: int = stage._pick_rival_under_mouse(mate_screen)
	cam_16.free()
	stage._camera = null
	if not _expect(stage, enemy5_dist_sq <= max_r_16 * max_r_16, "Test precondition: enemy 5 segment must fall inside 64px hit radius of teammate 4 chest (dist_sq=%.1f, max_sq=%.1f)" % [enemy5_dist_sq, max_r_16 * max_r_16]):
		return
	if stage._team != null:
		if not _expect(stage, hit_seat_16 == 4 and hit_rival_16 == 0, "Clicking teammate chest (4) in 16P dense cluster must detect teammate (4) and block adjacent enemy (5), got seat=%d rival=%d" % [hit_seat_16, hit_rival_16]):
			return
	else:
		if not _expect(stage, hit_seat_16 == 4, "Clicking seat 4 chest in 16P dense cluster must detect seat 4, got seat=%d" % [hit_seat_16]):
			return

	# Non-host client visual clock (_vis_time & _lamp_sway) must keep ticking when _srv_time stays 0
	var lamp_pivot := Node3D.new()
	stage.add_child(lamp_pivot)
	stage._lamp_sway = lamp_pivot
	stage._is_server_sim = false
	stage._is_self_test = false
	stage._match_started = true
	stage._srv_time = 0.0
	stage._vis_time = 0.0
	stage._process(0.05)
	var sway_1: float = lamp_pivot.rotation.z
	stage._process(0.05)
	var sway_2: float = lamp_pivot.rotation.z
	stage._is_self_test = true
	stage._is_server_sim = true
	stage._lamp_sway = null
	lamp_pivot.free()
	if not _expect(stage, stage._srv_time == 0.0 and stage._vis_time > 0.08 and absf(sway_2 - sway_1) > 0.0005, "Client visual clock must advance lamp_sway while _srv_time stays 0 on non-host peers"):
		return

	# Opposite 12-o'clock rival click vs center gold tray separation (4P & 8P)
	for opp_count in [4, 8]:
		var opp_roster := []
		for oi in range(opp_count):
			opp_roster.append({
				"id": oi,
				"network_id": oi + 1,
				"nickname": "P%d" % (oi + 1),
				"team_id": 0,
				"is_ai": (oi != 0),
				"customization": [],
			})
		stage.setup_headless_match(opp_roster, false, 20261128, false)
		stage.begin_round_for_test(0, 3.5)
		var opp_nid: int = (opp_count / 2) + 1
		var opp_pose: Dictionary = cfg.camera_pose_for_local_angle(opp_count, 0.0)
		var opp_cam := Camera3D.new()
		opp_cam.fov = float(opp_pose["fov"])
		stage.add_child(opp_cam)
		opp_cam.look_at_from_position(opp_pose["pos"] as Vector3, opp_pose["look_at"] as Vector3, Vector3.UP)
		stage._camera = opp_cam
		var opp_sp: Vector3 = (stage._players[opp_nid] as Dictionary)["seat_pos"] as Vector3
		var opp_low_screen: Vector2 = opp_cam.unproject_position(opp_sp + Vector3(0.0, 0.62, 0.0))
		var gold_screen: Vector2 = opp_cam.unproject_position(stage._gold_origin)
		var pick_opp: Dictionary = stage._resolve_world_pick(opp_low_screen)
		var pick_gold: Dictionary = stage._resolve_world_pick(gold_screen)
		opp_cam.free()
		stage._camera = null
		if not _expect(stage, int(pick_opp["zone"]) == stage.HOV_RIVAL and int(pick_opp["seat"]) == opp_nid, "%dP lower torso click on 12-o'clock rival (%d) must resolve HOV_RIVAL, got zone=%d seat=%d" % [opp_count, opp_nid, int(pick_opp["zone"]), int(pick_opp["seat"])]):
			return
		if not _expect(stage, int(pick_gold["zone"]) == stage.HOV_GOLD, "%dP click on gold tray center must resolve HOV_GOLD, got zone=%d" % [opp_count, int(pick_gold["zone"])]):
			return

	# Crossfire: A (nid 1) shoots ducking B (nid 2) while C (nid 3) shoots A (nid 1), plus D (nid 4) vs C clash
	stage.setup_headless_match(roster_ffa, false, 20261128, false)
	stage.begin_round_for_test(0, 3.5)
	stage.submit_action(1, cfg.ACT_SHOOT, 2, true)
	stage.submit_action(2, cfg.ACT_DUCK, 0, true)
	stage.submit_action(3, cfg.ACT_SHOOT, 1, true)
	stage.submit_action(4, cfg.ACT_GRAB, 0, true)
	stage.advance_to_reveal_for_test(2.6)
	var fx_cross_root := Node3D.new()
	stage.add_child(fx_cross_root)
	var fx_cross = fxp_cls.new()
	fx_cross.setup(fx_cross_root, 4)
	stage._fx_pool = fx_cross
	var gp_a := Node3D.new()
	gp_a.visible = true
	var mz_a := Node3D.new()
	mz_a.position = Vector3(0.0, 0.9, 0.5)
	gp_a.add_child(mz_a)
	stage.add_child(gp_a)
	var gp_c := Node3D.new()
	gp_c.visible = true
	var mz_c := Node3D.new()
	mz_c.position = Vector3(0.0, 0.9, -0.5)
	gp_c.add_child(mz_c)
	stage.add_child(gp_c)
	stage._seat_rigs[1] = {"gun_pivot": gp_a, "muzzle_node": mz_a, "eject_node": mz_a}
	stage._seat_rigs[2] = {"shield_hit_timer": 0.0}
	stage._seat_rigs[3] = {"gun_pivot": gp_c, "muzzle_node": mz_c, "eject_node": mz_c}
	# Case A: live trigger window [0.42, 0.50) -> A shoots B AND C shoots A with visible guns at exact muzzle world coords
	stage._phase_elapsed = 0.44
	stage._is_self_test = false
	stage._apply_reveal_fx_local(stage._last_reveal_events, stage._all_cowards_round)
	stage._is_self_test = true
	var live_flashes: int = 0
	var a_flash_matches_muzzle: bool = false
	for raw_mf in fx_cross._muzzle_flashes:
		var mf_d: Dictionary = raw_mf as Dictionary
		if float(mf_d["timer"]) > 0.0:
			live_flashes += 1
			if int(mf_d.get("owner_nid", -1)) == 1:
				var mf_node := mf_d["node"] as Node3D
				if mf_node != null and mf_node.global_position.distance_to(mz_a.global_position) < 0.001:
					a_flash_matches_muzzle = true
	var live_tracers: int = 0
	for raw_tr in fx_cross._tracers:
		if float((raw_tr as Dictionary)["timer"]) > 0.0:
			live_tracers += 1
	var live_shells: int = 0
	for raw_sh in fx_cross._shell_casings:
		if float((raw_sh as Dictionary)["timer"]) > 0.0:
			live_shells += 1
	var b_recoil: float = float((stage._seat_rigs[2] as Dictionary).get("shield_hit_timer", 0.0))
	# Case B: continuous transition across knockback at 0.50s (WITHOUT clearing FX timers) -> A gun hides and A flash immediately shuts off while C flash/tracers/shells survive
	stage._phase_elapsed = 0.52
	stage._is_self_test = false
	stage._animate_visuals(0.02)
	fx_cross.tick(0.02)
	stage._is_self_test = true
	var a_flash_after_knock: bool = false
	var c_flash_after_knock: bool = false
	for raw_mf_cont in fx_cross._muzzle_flashes:
		var mf_c: Dictionary = raw_mf_cont as Dictionary
		if float(mf_c["timer"]) > 0.0:
			if int(mf_c.get("owner_nid", -1)) == 1:
				a_flash_after_knock = true
			elif int(mf_c.get("owner_nid", -1)) == 3:
				c_flash_after_knock = true
	var cont_tracers: int = 0
	for raw_tr_c in fx_cross._tracers:
		if float((raw_tr_c as Dictionary)["timer"]) > 0.0:
			cont_tracers += 1
	var cont_shells: int = 0
	for raw_sh_c in fx_cross._shell_casings:
		if float((raw_sh_c as Dictionary)["timer"]) > 0.0:
			cont_shells += 1
	var a_hidden_at_knock: bool = (not gp_a.visible)
	# Case C: late reveal after knockback (>= 0.50, A knocked and gun hidden) -> zero orphan muzzle/tracer for A, B shield & A blood still trigger
	fx_cross.tick(2.0)
	gp_a.visible = false
	(stage._seat_rigs[2] as Dictionary)["shield_hit_timer"] = 0.0
	stage._phase_elapsed = 0.60
	stage._is_self_test = false
	stage._apply_reveal_fx_local(stage._last_reveal_events, stage._all_cowards_round)
	stage._is_self_test = true
	var late_flashes: int = 0
	for raw_mf2 in fx_cross._muzzle_flashes:
		if float((raw_mf2 as Dictionary)["timer"]) > 0.0:
			late_flashes += 1
	var late_blood: int = 0
	for raw_bb2 in fx_cross._blood_bursts:
		if float((raw_bb2 as Dictionary)["timer"]) > 0.0:
			late_blood += 1
	var b_recoil_late: float = float((stage._seat_rigs[2] as Dictionary).get("shield_hit_timer", 0.0))
	stage._fx_pool = null
	stage._seat_rigs.clear()
	fx_cross_root.queue_free()
	gp_a.queue_free()
	gp_c.queue_free()
	if not _expect(stage, live_flashes == 2 and a_flash_matches_muzzle and live_tracers == 2 and live_shells == 2 and b_recoil > 0.20, "Crossfire live window [0.42, 0.50) must fire from exact gun muzzle and emit 2 flashes/tracers/shells (flashes=%d muzzle_match=%s tracers=%d shells=%d recoil=%.2f)" % [live_flashes, str(a_flash_matches_muzzle), live_tracers, live_shells, b_recoil]):
		return
	if not _expect(stage, a_hidden_at_knock and (not a_flash_after_knock) and c_flash_after_knock and cont_tracers == 2 and cont_shells == 2, "Crossing knockback threshold (0.50s) must hide A gun & extinguish A flash while keeping C flash and tracers/shells (hidden=%s a_flash=%s c_flash=%s tracers=%d shells=%d)" % [str(a_hidden_at_knock), str(a_flash_after_knock), str(c_flash_after_knock), cont_tracers, cont_shells]):
		return
	if not _expect(stage, late_flashes == 1 and late_blood == 1 and b_recoil_late > 0.20, "Late reveal (>=0.50) with knocked A gun hidden must emit only C's flash (1), plus A blood & B shield recoil (flashes=%d blood=%d recoil=%.2f)" % [late_flashes, late_blood, b_recoil_late]):
		return

	# Controller-paused -> online load -> controller resume -> first mouse click regression
	var root_n: Node = stage.get_tree().root
	var mock_gm := MockGameManager.new()
	mock_gm.name = "GameManager"
	var mock_blocker := Control.new()
	mock_blocker.visible = true
	mock_gm.add_child(mock_blocker)
	mock_gm.mouse_blocker = mock_blocker
	var mock_cm := MockCursorManager.new()
	mock_cm.name = "CursorManager"
	var mock_pm := MockPauseMenu.new()
	mock_pm.name = "PauseMenu"
	root_n.add_child(mock_gm)
	root_n.add_child(mock_cm)
	root_n.add_child(mock_pm)

	stage.setup_headless_match(roster_ffa, false, 20261128, false)
	stage.begin_round_for_test(0, 3.5)
	stage._allow_headless_cursor_for_test = true
	stage._set_cursor_visible(true)
	var pending_on_pause: bool = stage._cursor_acquire_pending
	mock_pm.simulate_controller_resume(mock_cm, mock_gm)
	var active_after_resume: bool = mock_cm.active and mock_cm.is_visible() and (not mock_gm.can_input_switch) and (not mock_gm.can_set_cursor) and (mock_gm.current_input_device == 1) and (not mock_blocker.visible)
	stage._is_self_test = false
	var first_mb := InputEventMouseButton.new()
	first_mb.button_index = MOUSE_BUTTON_RIGHT
	first_mb.pressed = true
	first_mb.position = Vector2(240.0, 240.0)
	stage._unhandled_input(first_mb)
	stage._poll_local_input()
	stage._is_self_test = true
	var clicked_on_first: bool = stage._local_pick_locked and stage._local_pick_action == cfg.ACT_DUCK
	stage._set_cursor_visible(false)
	var restored_after_exit: bool = mock_gm.can_input_switch and mock_gm.can_set_cursor and mock_gm.current_input_device == 2 and mock_blocker.visible and (not mock_cm.is_visible())
	stage._allow_headless_cursor_for_test = false
	root_n.remove_child(mock_pm)
	root_n.remove_child(mock_cm)
	root_n.remove_child(mock_gm)
	mock_pm.free()
	mock_cm.free()
	mock_gm.free()
	if not _expect(stage, pending_on_pause and active_after_resume and clicked_on_first and restored_after_exit, "Controller pause -> stage load -> controller resume must show mouse, keep GameManager in mouse mode, register first click, and restore cleanly on exit (pend=%s act=%s click=%s rest=%s)" % [str(pending_on_pause), str(active_after_resume), str(clicked_on_first), str(restored_after_exit)]):
		return

	# Early reveal RPC buffering & private online seed check
	stage.begin_round_for_test(2, 5.0)
	stage._is_server_sim = false
	stage._is_self_test = false
	stage._banner_text = "ROUND 3/5"
	stage._rpc_reveal_resolution(2, [], "EARLY_BANNER", Color.RED, true)
	var held_in_choose: bool = (stage._banner_text == "ROUND 3/5")
	stage._rpc_state_snapshot({"phase": stage.PH_REVEAL, "round_idx": 2, "phase_timer": 2.0, "choose_fast_forwarded": false, "players": {}})
	var shown_on_reveal: bool = (stage._banner_text == "EARLY_BANNER")
	# Late PH_REVEAL snapshot arriving after _rpc_round_end must not roll back phase or overwrite winner banner
	stage._banner_text = ""
	stage._rpc_round_end({1: 4}, [{"network_id": 1, "nickname": "P1"}], 0)
	stage._banner_text = "WINNER_LOCKED"
	stage._rpc_state_snapshot({"phase": stage.PH_REVEAL, "round_idx": 2, "phase_timer": 1.0, "choose_fast_forwarded": false, "players": {}})
	stage._rpc_state_snapshot({"phase": stage.PH_ENDED, "round_idx": 2, "phase_timer": 0.0, "choose_fast_forwarded": false, "players": {}})
	var end_locked_ok: bool = (stage._phase == stage.PH_ENDED and stage._banner_text == "WINNER_LOCKED")
	stage._is_server_sim = true
	stage._standalone_mode = false
	var bs1: int = stage._pick_match_seed(1)
	var bs2: int = stage._pick_match_seed(1)
	var bs3: int = stage._pick_match_seed(1)
	stage._is_self_test = true
	if not _expect(stage, held_in_choose and shown_on_reveal and end_locked_ok and not (bs1 == bs2 and bs2 == bs3), "Client reveal banner must wait for PH_REVEAL, PH_ENDED must ignore stale PH_REVEAL snapshots, and host seed must randomize"):
		return

	print("BONUS_STANDOFF_SELF_TEST_PASSED")
	stage.get_tree().quit(0)
