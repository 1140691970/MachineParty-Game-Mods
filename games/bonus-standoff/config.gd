extends RefCounted

## Shared gameplay constants, 5-round vault pot progression, inward-facing
## centripetal round-table geometry, oblique 6-o'clock camera framing, and
## palette helpers for Bonus Standoff v2 (暗槍分紅).

const TOTAL_ROUNDS := 5
const START_AMMO := 2
const MAX_AMMO := 3
const RESUPPLY_ROUND_IDX := 2

const TAKEDOWN_BONUS := 20
const BAIT_BONUS := 30

const ACT_GRAB := 0
const ACT_SHOOT := 1
const ACT_DUCK := 2

const PREP_DURATION := 2.5
const CHOOSE_DURATION := 5.0
const CHOOSE_FAST_FORWARD := 0.45
const REVEAL_DURATION := 2.6

const ROUND_GOLD_POOLS := [60, 80, 100, 120, 160]
const ROUND_GOLD_BAR_COUNTS := [3, 4, 5, 6, 8]

const SNAPSHOT_INTERVAL := 0.05

const TEAM_COLORS := {
	1: Color(1.0, 0.30, 0.28, 1.0),
	2: Color(0.26, 0.68, 1.0, 1.0),
	3: Color(0.28, 0.92, 0.48, 1.0),
	4: Color(1.0, 0.84, 0.24, 1.0),
}

const FALLBACK_PLAYER_COLORS := [
	Color(0.95, 0.32, 0.26, 1.0),
	Color(0.24, 0.66, 0.98, 1.0),
	Color(0.28, 0.90, 0.46, 1.0),
	Color(0.98, 0.80, 0.22, 1.0),
	Color(0.96, 0.52, 0.18, 1.0),
	Color(0.22, 0.88, 0.86, 1.0),
	Color(0.84, 0.38, 0.96, 1.0),
	Color(0.76, 0.92, 0.28, 1.0),
	Color(1.00, 0.46, 0.74, 1.0),
	Color(0.46, 0.62, 1.00, 1.0),
	Color(0.18, 0.78, 0.58, 1.0),
	Color(0.96, 0.70, 0.52, 1.0),
]


static func round_pool(round_idx: int) -> int:
	var idx: int = clampi(round_idx, 0, ROUND_GOLD_POOLS.size() - 1)
	return int(ROUND_GOLD_POOLS[idx])


static func round_bar_count(round_idx: int) -> int:
	var idx: int = clampi(round_idx, 0, ROUND_GOLD_BAR_COUNTS.size() - 1)
	return int(ROUND_GOLD_BAR_COUNTS[idx])


static func table_radius_for_count(player_count: int) -> float:
	return 2.05 if player_count <= 4 else 2.50


static func seat_radius_for_count(player_count: int) -> float:
	return table_radius_for_count(player_count) + 0.85


static func compute_seat_layout(player_count: int) -> Array:
	var count: int = maxi(1, player_count)
	var seat_r: float = seat_radius_for_count(count)
	var seats: Array = []
	for i in range(count):
		var angle: float = float(i) * (TAU / float(count))
		var pos := Vector3(sin(angle) * seat_r, 0.0, cos(angle) * seat_r)
		# Local +Z faces inward toward table center (0, 0, 0)
		var yaw: float = atan2(-pos.x, -pos.z)
		seats.append({
			"pos": pos,
			"yaw": yaw,
			"angle": angle,
		})
	return seats


static func camera_pose_for_local_angle(player_count: int, local_angle: float = 0.0) -> Dictionary:
	var seat_r: float = seat_radius_for_count(player_count)
	var cam_dist: float = seat_r + (4.40 if player_count <= 4 else 5.25)
	var cam_h: float = 4.25 if player_count <= 4 else 4.95
	var look_y: float = 1.08 if player_count <= 4 else 1.12
	var fov: float = 50.0 if player_count <= 4 else 51.0
	return {
		"pos": Vector3(sin(local_angle) * cam_dist, cam_h, cos(local_angle) * cam_dist),
		"look_at": Vector3(0.0, look_y, 0.0),
		"fov": fov,
	}


static func camera_pose_for_count(player_count: int) -> Dictionary:
	return camera_pose_for_local_angle(player_count, 0.0)


static func team_color(team_id: int) -> Color:
	return TEAM_COLORS.get(team_id, Color.WHITE) as Color


static func player_fallback_color(slot_index: int) -> Color:
	var idx: int = posmod(slot_index, FALLBACK_PLAYER_COLORS.size())
	return FALLBACK_PLAYER_COLORS[idx] as Color
