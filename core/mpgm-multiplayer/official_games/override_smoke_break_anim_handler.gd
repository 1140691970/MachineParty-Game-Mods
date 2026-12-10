extends "res://minigames/smoke_break/components/player/scripts/smoke_break_player_anim_handler.gd"

## 4-12P SmokeBreakPlayer_Anim override:
## 1. Synchronizes inhale / exhale / trolley FOV bounds with manager.mpgm_base_fov in >8P mode so
##    puffing or trolley zoom never crops the raised wall countdown timer.
## 2. Resolves fallback death and finish animations from player metadata when seat >= 4.


func _ready() -> void:
	super()
	_mpgm_sync_fov_bounds()


func _mpgm_sync_fov_bounds() -> void:
	if player == null or not is_instance_valid(player):
		return
	var mgr = player.get("manager")
	if mgr != null and bool(mgr.get("mpgm_wide_mode")):
		var base_fov = mgr.get("mpgm_base_fov")
		var inhale_fov = mgr.get("mpgm_inhale_fov")
		if base_fov != null:
			tween_camera_fov_original = float(base_fov)
		if inhale_fov != null:
			tween_camera_fov_decrease_end = float(inhale_fov)


func pan_in_fov():
	_mpgm_sync_fov_bounds()
	super()


func pan_back_fov():
	_mpgm_sync_fov_bounds()
	super()


func pan_trolley_animation_fov():
	if player != null and is_instance_valid(player):
		var mgr = player.get("manager")
		if mgr != null and bool(mgr.get("mpgm_wide_mode")):
			var is_local: bool = GameManager.local_game
			if not is_local and player.player_presence != null and multiplayer != null:
				is_local = (multiplayer.get_unique_id() == int(player.player_presence.network_id))
			if is_local and mgr.get("camera") != null:
				if tween_camera_fov != null:
					tween_camera_fov.kill()
				var tw_tree: SceneTree = get_tree()
				if tw_tree == null or not is_inside_tree():
					return
				tween_camera_fov = tw_tree.create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC).set_parallel(true)
				var target_fov: float = float(mgr.get("mpgm_trolley_fov")) if mgr.get("mpgm_trolley_fov") != null else 32.0
				tween_camera_fov.tween_property(mgr.camera, "fov", target_fov, 1.0)
			return
	super()


@rpc("any_peer", "call_local", "reliable")
func cigarette_finished(on_seat_index: int):
	if on_seat_index > 3:
		pan_back_fov()
		tween_ik_influence(0.0, 1.0)
		var fin_anim: String = String(player.get("mpgm_finish_anim")) if player != null else ""
		if fin_anim.is_empty():
			fin_anim = "finish_look_left"
		if anim_player != null:
			if anim_player.has_animation(fin_anim):
				anim_player.play(fin_anim)
			elif anim_player.has_animation("finish_look_left"):
				anim_player.play("finish_look_left")
		var fin_tree: SceneTree = get_tree()
		if fin_tree == null or not is_inside_tree():
			return
		await fin_tree.create_timer(2.8, false).timeout
		if is_inside_tree() and anim_player != null and anim_player.has_animation("finish_idle"):
			anim_player.play("finish_idle", 0.5)
		return
	super(on_seat_index)


@rpc("any_peer", "call_local", "reliable")
func get_eliminated():
	if anim_player != null and anim_player.has_animation("death_window") and player != null:
		var seat: int = int(player.active_player_seat_index)
		if seat > 3:
			var fallback_anim: String = String(player.get("mpgm_death_anim"))
			if fallback_anim.is_empty():
				fallback_anim = "death_window"
			if not anim_player.has_animation(fallback_anim):
				fallback_anim = "death_window"
			if ik_right != null:
				ik_right.stop()
			anim_player.play(fallback_anim, 0.2)
			return
	super()
