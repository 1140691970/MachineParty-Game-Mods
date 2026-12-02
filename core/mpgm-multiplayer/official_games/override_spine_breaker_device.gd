extends "res://minigames/spine_breaker/components/device/spine_breaker_device.gd"

## MPGM 4-12P SpineBreakerDevice override:
## Tracks per-device index, tint, speed baseline, retirement state,
## binds attached players to this exact device, and provides a server fuse watchdog.

const MPGM_RETIRE_LIGHT: Color = Color(0.2, 1.0, 0.3)
const MPGM_RETIRE_BLINK: float = 0.6

var mpgm_retired: bool = false
var mpgm_index: int = 1
var mpgm_speed_base: Array = []
var mpgm_tint: Color = Color.WHITE
var mpgm_tex_key: String = ""
var _mpgm_stuck_attached_t: float = 0.0


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not multiplayer.is_server():
		return
	if mpgm_retired or state_machine == null or state_machine.current_state == null:
		_mpgm_stuck_attached_t = 0.0
		return
	# Safety watchdog: if Attached with a valid victim and the fuse stopped without BreakSpine firing, execute.
	if String(state_machine.current_state.name) == "Attached" \
			and attached_to != null and is_instance_valid(attached_to) \
			and activation_timer != null and activation_timer.is_stopped() \
			and not breaking_spine:
		_mpgm_stuck_attached_t += delta
		if _mpgm_stuck_attached_t >= 0.25:
			_mpgm_stuck_attached_t = 0.0
			state_machine.transition_to(&"BreakSpine", {"target": attached_to})
	else:
		_mpgm_stuck_attached_t = 0.0


@rpc("any_peer", "call_local", "reliable")
func try_throw_rpc(
	_start_position: Vector3,
	_direction: Vector3,
	_strength: float,
	thrower: NodePath,
	kick: bool = false
):
	if not multiplayer.is_server():
		return
	if mpgm_retired:
		return
	super.try_throw_rpc(_start_position, _direction, _strength, thrower, kick)


@rpc("any_peer", "call_local", "reliable")
func set_spine_broken_rpc(_position: Vector3):
	if mpgm_retired:
		return
	super.set_spine_broken_rpc(_position)


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_bind_rpc(player_path: NodePath) -> void:
	var p = get_node_or_null(player_path)
	if p == null or not is_instance_valid(p):
		return
	if "mpgm_current_device" in p:
		p.mpgm_current_device = self
	if p.has_method("mpgm_set_visual_tint"):
		p.mpgm_set_visual_tint(mpgm_tint, mpgm_tex_key)


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_retire_quiet_rpc(victim_path: NodePath) -> void:
	if activation_timer != null:
		activation_timer.stop()
	if light_animation_player != null:
		light_animation_player.stop()
		light_animation_player.speed_scale = MPGM_RETIRE_BLINK
	if status_light != null:
		status_light.light_color = Color.GREEN

	var v = get_node_or_null(victim_path)
	if v != null and is_instance_valid(v):
		if "blink_animation_player" in v and v.blink_animation_player != null:
			var ap: AnimationPlayer = v.blink_animation_player
			var anim: String = ap.current_animation
			if anim == "" and ap.get_animation_list().size() > 0:
				anim = ap.get_animation_list()[0]
			if anim != "":
				ap.play(anim)
			ap.speed_scale = MPGM_RETIRE_BLINK
		if "spine_breaker_light" in v and v.spine_breaker_light != null:
			v.spine_breaker_light.light_color = MPGM_RETIRE_LIGHT
