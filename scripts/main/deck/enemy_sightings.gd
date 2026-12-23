class_name EnemySightings
extends RefCounted
## The enemy soldiers the player has really seen in the last minute, and the
## type that beats most of them. Nothing hidden is ever read.

const MEMORY_SECONDS := 60.0
const ENOUGH := 3
const RECEIPTS := preload("res://scripts/main/battle_receipts.gd")

## Unit id -> [type, game time when last seen, WeakRef]
var _seen: Dictionary[int, Array] = {}


func look(main: Node2D) -> void:
	var now: float = GameManager.game_time
	for entry: Variant in main._player_units[1]:
		if is_instance_valid(entry) and entry is UnitBase and entry.unit_type in RECEIPTS.CORE_TYPES and entry.current_state != UnitBase.State.DEAD \
				and main.game_map.is_entity_visible_to_player(entry, 0):
			_seen[_id_of(entry)] = [entry.unit_type, now, weakref(entry)]
	for id: int in _seen.keys():
		var unit: UnitBase = _seen[id][2].get_ref() as UnitBase
		# Online a soldier out of sight is no longer there; in a solo match he is dead.
		var fallen: bool = unit.current_state == UnitBase.State.DEAD if unit != null else not NetworkSession.is_client()
		if fallen or now - float(_seen[id][1]) > MEMORY_SECONDS or float(_seen[id][1]) > now:
			_seen.erase(id)


## {UnitType: how many}
func counts() -> Dictionary[int, int]:
	var found: Dictionary[int, int] = {}
	for sighting: Array in _seen.values():
		found[sighting[0]] = found.get(sighting[0], 0) + 1
	return found


## {"type": what to train, "against": what it beats, "count": how many of
## them}, or {} without a clear answer. `possible`: types within reach now.
static func best_answer(seen: Dictionary[int, int], possible: Array[int]) -> Dictionary:
	var total: int = 0
	for amount: int in seen.values():
		total += amount
	if total < ENOUGH:
		return {}
	var best: Dictionary = {}
	var best_score: int = 0
	for type: int in possible:
		var beaten: int = 0
		var against: int = -1
		var losing: int = 0
		for enemy: int in seen:
			if _beats(type, enemy):
				beaten += seen[enemy]
				if against < 0 or seen[enemy] > seen[against]:
					against = enemy
			if _beats(enemy, type):
				losing += seen[enemy]
		if beaten - losing > best_score:
			best_score = beaten - losing
			best = {"type": type, "against": against, "count": seen[against]}
	return best


static func plural(type: int, player: int) -> String:
	return RECEIPTS._plural_unit_name(type, GameManager.get_player_civilization(player))


static func _beats(type: int, enemy: int) -> bool:
	return float(UnitData.COUNTER_BONUSES.get(type, {}).get(enemy, 1.0)) > 1.0


static func _id_of(unit: UnitBase) -> int:
	return NetworkSession.entity_id(unit) if NetworkSession.is_client() else unit.get_instance_id()
