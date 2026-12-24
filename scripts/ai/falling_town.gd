class_name FallingTown
extends RefCounted
## The town of a beaten rival. Once its last charge is broken nobody defends the
## walls any more: soldiers bring them down faster, a hurt building burns, and
## nobody puts the fire out. Whoever plays on past the white flag sees the Town
## Center fall. last_stand.gd says whose town falls. Only solo matches have one.

## Blows of soldiers count this many times.
const BLOW: float = 2.5
## A building burns below this share of its health.
const BURNS_BELOW: float = 0.7
## Of its full health, each second.
const BURN_PER_SECOND: float = 0.05

static var _falling: Dictionary[int, bool] = {}


static func reset() -> void:
	_falling.clear()


static func set_falling(player_id: int, on: bool) -> void:
	_falling[player_id] = on


static func falls(player_id: int) -> bool:
	return not NetworkSession.is_network_match() and bool(_falling.get(player_id, false))


static func is_falling(building: BuildingBase) -> bool:
	return falls(building.player_owner)


static func blow(building: BuildingBase) -> float:
	return BLOW if is_falling(building) else 1.0
