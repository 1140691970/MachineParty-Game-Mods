extends "res://minigames/duck_hunt/components/hunter_player/scripts/hunter_player.gd"

## Preserves 100% vanilla DuckHunt hunter aiming, red laser visibility/length,
## zoom/scope accuracy, shooting, and reload behavior while extending duck-count
## capacity/cycle lookup tables for 4-15 ducks (5-16P).


func _ready() -> void:
	super._ready()
	var max_mag: int = int(magazine_capacity_by_duck_count.get(3, 10))
	var min_cycle: float = float(reload_speed_by_duck_count.get(3, 0.80))
	for d in range(4, 16):
		if not magazine_capacity_by_duck_count.has(d):
			magazine_capacity_by_duck_count[d] = max_mag
		if not reload_speed_by_duck_count.has(d):
			reload_speed_by_duck_count[d] = min_cycle
