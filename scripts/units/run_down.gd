class_name RunDown
extends RefCounted
## Who catches a villager that runs for his life. He is slower than at a walk
## to work (Villager.FLEE_SPEED), a soldier on foot who is after him runs
## faster than he marches, and a blow or a shot at him still counts when he got
## a step farther in the meantime. Between soldiers nothing of this applies.

const ON_FOOT := 1.2
const FEET: Array[int] = [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER]
## World units on top of the usual reach at the moment the swing is done.
const STEP := 20.0
## This near, on open ground, he runs straight at him. A route goes from tile to
## tile and ends where the villager was a moment ago.
const AT_HEELS := 70.0

## Seats whose soldiers never pick a villager by themselves (the rival on Easy).
static var _gentle: Dictionary[int, bool] = {}


static func set_gentle(seat: int, gentle: bool) -> void:
	_gentle[seat] = gentle


## `hunter` leaves this one alone unless he fights.
static func is_spared(hunter: UnitBase, target: UnitBase) -> bool:
	return target.unit_type == UnitData.UnitType.VILLAGER and target.current_state != UnitBase.State.ATTACKING and _gentle.get(hunter.player_owner, false)


static func is_prey(target: Variant) -> bool:
	return is_instance_valid(target) and target is Villager and (target as Villager).is_retreating()


static func speed_of(hunter: UnitBase) -> float:
	return ON_FOOT if hunter.unit_type in FEET and hunter.current_state == UnitBase.State.ATTACKING and is_prey(hunter.attack_target) else 1.0


static func is_at_heels(hunter: UnitBase, distance: float) -> bool:
	if distance > AT_HEELS or hunter.unit_type not in FEET or not is_prey(hunter.attack_target):
		return false
	return hunter._is_navigation_segment_clear(hunter.global_position, hunter.attack_target.global_position, hunter._get_navigation_map())


static func step_of(target: UnitBase) -> float:
	return STEP if is_prey(target) else 0.0
