extends RefCounted
## Observed lethal unit hits, not an explanation of why a battle was lost.
## The caller uses the real attack_landed signal and checks visibility at impact.
## Checking after death can conservatively omit the last unit's sight; it must
## never recover an attacker identity from hidden units or final army totals.

const CORE_TYPES: Array[int] = [UnitData.UnitType.INFANTRY, UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY]
const MAX_COUNT: int = 9999
const MIN_LESSON_LOSSES: int = 3
const FIELD_WINDOW_SECONDS := 90.0
const FIELD_WINDOW_SIZE := MIN_LESSON_LOSSES * 2 - 1
var _losses: Array[Dictionary] = [{}, {}]


func record_loss(victim_owner: int, victim_type: int, attacker_type: int, attacker_visible: bool) -> void:
	if victim_owner not in [0, 1] or not attacker_visible or victim_type not in CORE_TYPES or attacker_type not in CORE_TYPES:
		return
	var key: int = victim_type * 10 + attacker_type
	_losses[victim_owner][key] = mini(MAX_COUNT, int(_losses[victim_owner].get(key, 0)) + 1)
	_remember_counter(victim_owner, victim_type, attacker_type, 1)


# Solo saves reflect every script variable. Keep the short-lived field evidence
# on this match's recorder only, outside both save fields and wire summaries.
func _recent(owner: int) -> Array:
	const KEYS := [&"recent_home", &"recent_away"]
	if not has_meta(KEYS[owner]):
		set_meta(KEYS[owner], [])
	return get_meta(KEYS[owner])


# The debrief loader can preload this script before autoloads are available.
static func _game_time() -> float:
	var tree := Engine.get_main_loop() as SceneTree
	return float(tree.root.get_node("GameManager").game_time)


func _remember_counter(owner: int, victim: int, attacker: int, count: int) -> void:
	if count <= 0 or float(UnitData.COUNTER_BONUSES.get(attacker, {}).get(victim, 1.0)) <= 1.0:
		return
	var recent := _recent(owner)
	var now := _game_time()
	for index: int in mini(count, FIELD_WINDOW_SIZE):
		recent.append({"key": victim * 10 + attacker, "time": now})
		if recent.size() > FIELD_WINDOW_SIZE:
			recent.pop_front()


func get_field_summary(owner: int) -> Dictionary:
	# Three of the last five witnessed counter losses is a strict majority.
	# Recency selects the matchup. The text still reports its exact match total.
	var counts := {}
	var now := _game_time()
	if owner in [0, 1]:
		for loss: Dictionary in _recent(owner):
			var age: float = now - loss.time
			if age >= 0.0 and age < FIELD_WINDOW_SECONDS:
				counts[loss.key] = int(counts.get(loss.key, 0)) + 1
		for record: Array in get_summary(owner).losses_by_matchup:
			if int(counts.get(record[0] * 10 + record[1], 0)) >= MIN_LESSON_LOSSES:
				return {"losses_by_matchup": [record]}
	return {"losses_by_matchup": []}


func get_summary(owner: int) -> Dictionary:
	var records: Array = []
	if owner in [0, 1]:
		for victim: int in CORE_TYPES:
			for attacker: int in CORE_TYPES:
				var count: int = int(_losses[owner].get(victim * 10 + attacker, 0))
				if count > 0:
					records.append([victim, attacker, count])
	return {"losses_by_matchup": records}


func apply_local_summary(raw: Variant) -> void:
	# A client receives only its own summary, mapped to local player zero.
	# The server sends cumulative counts, never timestamps. Repeated packets
	# must not refresh advice. A late join or long gap only sets a baseline.
	var previous := _losses[0]
	var now := _game_time()
	var elapsed := now - float(get_meta(&"last_snapshot_time", 0.0))
	set_meta(&"last_snapshot_time", now)
	var records: Array = sanitize_summary(raw)["losses_by_matchup"]
	_losses[0] = {}
	for record: Array in records:
		_losses[0][record[0] * 10 + record[1]] = record[2]
	var recent := _recent(0)
	if elapsed < 0.0 or elapsed >= FIELD_WINDOW_SECONDS:
		recent.clear()
		return
	for index: int in range(recent.size() - 1, -1, -1):
		var key: int = recent[index].key
		if int(_losses[0].get(key, 0)) < int(previous.get(key, 0)):
			recent.remove_at(index)
	for record: Array in records:
		var delta := int(record[2]) - int(previous.get(record[0] * 10 + record[1], 0))
		_remember_counter(0, record[0], record[1], delta)


static func sanitize_summary(raw: Variant) -> Dictionary:
	var records: Array = []
	if not raw is Dictionary:
		return {"losses_by_matchup": records}
	var source: Variant = raw.get("losses_by_matchup", [])
	if not source is Array or source.size() > 9:
		return {"losses_by_matchup": records}
	var seen: Dictionary = {}
	for item: Variant in source:
		if not item is Array or item.size() != 3:
			continue
		var valid: bool = true
		for value: Variant in item:
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)) or float(value) != floorf(float(value)):
				valid = false
		if not valid:
			continue
		var victim: int = int(item[0])
		var attacker: int = int(item[1])
		var count: int = clampi(int(item[2]), 0, MAX_COUNT)
		var key: int = victim * 10 + attacker
		if victim not in CORE_TYPES or attacker not in CORE_TYPES or count <= 0 or seen.has(key):
			continue
		seen[key] = true
		records.append([victim, attacker, count])
	return {"losses_by_matchup": records}


static func get_counter_lesson(summary: Dictionary, own_civilization: int, enemy_civilization: int) -> Dictionary:
	var strongest: Array = []
	for record: Array in sanitize_summary(summary)["losses_by_matchup"]:
		var victim: int = int(record[0])
		var attacker: int = int(record[1])
		if int(record[2]) < MIN_LESSON_LOSSES or float(UnitData.COUNTER_BONUSES.get(attacker, {}).get(victim, 1.0)) <= 1.0:
			continue
		if strongest.is_empty() or int(record[2]) > int(strongest[2]):
			strongest = record
	if strongest.is_empty():
		return {}
	var recommended: int = -1
	for role: int in CORE_TYPES:
		if float(UnitData.COUNTER_BONUSES.get(role, {}).get(int(strongest[1]), 1.0)) > 1.0:
			recommended = role
			break
	if recommended < 0:
		return {}
	return {
		"victim_type": int(strongest[0]), "attacker_type": int(strongest[1]), "count": int(strongest[2]), "unit_type": recommended,
		"why": "Enemy %s killed %d of your %s." % [_plural_unit_name(int(strongest[1]), enemy_civilization), int(strongest[2]), _plural_unit_name(int(strongest[0]), own_civilization)],
		"try": "Add %s. They beat %s." % [_plural_unit_name(recommended, own_civilization), _plural_unit_name(int(strongest[1]), enemy_civilization)],
		"field_text": "Enemy %s finished %d %s. Add %s." % [
			_plural_unit_name(int(strongest[1]), enemy_civilization), int(strongest[2]),
			_plural_unit_name(int(strongest[0]), own_civilization), _plural_unit_name(recommended, own_civilization)],
	}


static func _plural_unit_name(unit_type: int, civilization: int) -> String:
	var name: String = str(CivilizationData.get_unit_stats(UnitData.UNITS[unit_type], unit_type, civilization)["name"])
	return "Horsemen" if name == "Horseman" else name + "s"
