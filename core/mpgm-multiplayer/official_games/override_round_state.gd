extends "res://minigames/shared/states/round_state.gd"

## Ensures Round overlay ALWAYS displays accurate `round/total` (e.g. `1/2`, `2/2`, `1/3`),
## falling back to `owner.round_number` / `owner.total_rounds` whenever `_msg` omits them.


func enter(_msg: Dictionary = {}) -> void:
	var fixed_msg: Dictionary = _msg.duplicate()
	var r: int = int(fixed_msg.get("round", 0))
	var t: int = int(fixed_msg.get("total", 0))
	if owner != null:
		var raw_r = owner.get("round_number")
		var raw_t = owner.get("total_rounds")
		var owner_r: int = int(raw_r) if raw_r != null else 0
		var owner_t: int = int(raw_t) if raw_t != null else 0
		if r <= 0 and owner_r > 0:
			r = owner_r
		if t <= 0 and owner_t > 0:
			t = owner_t
		if owner_t > 1 and t <= 1 and not _msg.has("total"):
			t = owner_t
			if owner_r > 0 and not _msg.has("round"):
				r = owner_r
	fixed_msg["round"] = maxi(r, 1)
	fixed_msg["total"] = maxi(t, maxi(r, 1))
	super(fixed_msg)
