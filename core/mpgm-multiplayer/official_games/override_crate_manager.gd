extends "res://minigames/forklift_certified/scripts/crate_manager.gd"

## Bounded Poisson disc crate spawner supporting up to 22 crates without hanging on 5-16P.

var mpgm_half_extent: float = 6.0
var mpgm_max_attempts: int = 200
var mpgm_override_crate_count: int = -1
const _HARD_CEILING: int = 28


func spawn_crates(amount: int):
	var size := mpgm_half_extent
	var polygon: PackedVector2Array = [
		Vector2(-size, -size),
		Vector2(size, -size),
		Vector2(size, size),
		Vector2(-size, size),
	]
	var target_size := mpgm_override_crate_count if mpgm_override_crate_count > 0 else amount
	var points := PackedVector2Array()
	var attempts := 0
	while points.size() < target_size and attempts < mpgm_max_attempts:
		attempts += 1
		var got: PackedVector2Array = PoissonDiscSampling.generate_points_for_polygon(
			polygon, spawn_radius, 20, Vector2.ZERO
		)
		if got.size() > points.size():
			points = got
	target_size = mini(points.size(), target_size)

	var counter := 0
	for i in target_size:
		spawn_crate(Vector3(points[i].x, 0.0, points[i].y))
		counter += 1
		if counter >= _HARD_CEILING:
			return
