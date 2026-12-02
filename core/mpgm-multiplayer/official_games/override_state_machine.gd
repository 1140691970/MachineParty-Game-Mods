extends "res://modules/state_machine/StateMachine.gd"

## Prevents StateMachine._ready() from re-entering the initial state when
## minigame.initialize() already transitioned synchronously before owner.ready fired.

var _mpgm_pre_ready_entered: bool = false
var _mpgm_wired: bool = false


func _mpgm_wire_children() -> void:
	if _mpgm_wired:
		return
	_mpgm_wired = true
	for child in get_children():
		if not (child is State):
			continue
		var st: State = child as State
		st.state_machine = self
		st.init()


func _ready() -> void:
	if owner != null and not owner.is_node_ready():
		await owner.ready
	_mpgm_wire_children()
	if _mpgm_pre_ready_entered:
		return
	if current_state != null:
		last_state = current_state.name
		current_state.active = true
		current_state.enter()


func transition_to(target_state_name: String, msg: Dictionary = {}, force: bool = false) -> void:
	if not _mpgm_wired:
		_mpgm_wire_children()
		_mpgm_pre_ready_entered = true
	super(target_state_name, msg, force)
