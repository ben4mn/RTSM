class_name Resting
extends Node
## Hurt soldiers sent home to heal. While one rests, Army and the type buttons
## leave him alone. Kept on this device only, by unit, and saved with the match.
## Whoever goes around enemies on his way home is led on from leg to leg.

const HEALED_SHARE := UnitBattleSense.HEALED_SHARE
const HOME_SECONDS := 45.0
## At home an enemy fighter this near wakes him, but not while he is still badly
## hurt: whoever was saved from a fight stays out of it.
const DANGER_TILES := 8.0
const AWAKE_SHARE := 0.5
const TICK_SECONDS := 0.25
## Stands still too far from the town to heal: he is sent closer this often.
const NUDGE_SECONDS := 2.0
const NUDGES := 4
## So near to the end of a leg, in tiles, or half way on a short one, he turns to
## the next. After so many he takes the shortest way.
const LEG_TILES := 2.0
const LEGS := 8
const SAVE_NAME := "resting"
const MARK_NAME := "RestingMark"
const MARK_SIZE := 13.0

signal changed

var main: Node2D
## unit instance id -> {"unit": WeakRef, "home": WeakRef, "at_home": bool, "seconds": float, "nudges": int, "wait": float}
var _rows: Dictionary[int, Dictionary] = {}
var _elapsed: float = 0.0
## unit instance id -> {"to": Vector2, "legs": int, "near": tiles,
## "since": game seconds}: he goes there first.
var _legs: Dictionary[int, Dictionary] = {}


## Before a save is restored: a save without this part still loads.
static func install(for_main: Node2D) -> void:
	var resting := Resting.new()
	resting.name = "Resting"
	resting.main = for_main
	for_main.add_child(resting)
	for_main.ext.register_save(SAVE_NAME, resting._capture, func(_saved: Dictionary, _codec: RefCounted) -> void: pass, resting._finalize)


func rest(units: Array, home: BuildingBase) -> void:
	for unit: UnitBase in units:
		_rows[unit.get_instance_id()] = {"unit": weakref(unit), "home": weakref(home), "at_home": false, "seconds": 0.0, "nudges": 0, "wait": 0.0}
		unit.is_resting = true
		_mark(unit)
	changed.emit()


## What nobody runs through, as FallBack knows it.
func dangers() -> Array[Vector3]:
	return FallBack.dangers(main.game_map, _enemies(), main._player_buildings[1])


## `units`, sent home, go to `place` first. Vector2.INF: straight home.
func lead_around(units: Array, place: Vector2) -> void:
	for unit: UnitBase in units:
		if place.is_finite():
			# Each has his own place there; online only the server knows it.
			_begin_leg(unit, place if NetworkSession.is_client() else unit.move_target, 1)
		else:
			_legs.erase(unit.get_instance_id())


func _begin_leg(unit: UnitBase, place: Vector2, count: int) -> void:
	var near: float = clampf(UnitBattleSense.tiles_on_ground(unit.global_position - place) * 0.5, 1.0, LEG_TILES)
	_legs[unit.get_instance_id()] = {"to": place, "legs": count, "near": near, "since": GameManager.game_time}


func is_resting(unit: UnitBase) -> bool:
	return unit.is_resting


func count() -> int:
	return _rows.size()


func wake(unit: UnitBase) -> void:
	if _rows.has(unit.get_instance_id()):
		_drop(unit.get_instance_id())
		changed.emit()


func _process(delta: float) -> void:
	if _rows.is_empty() or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	_elapsed += delta
	if _elapsed >= TICK_SECONDS:
		step(_elapsed)
		_elapsed = 0.0


## One look at everybody who rests, `seconds` of match time after the last.
func step(seconds: float) -> void:
	var before: int = _rows.size()
	var enemies: Array[UnitBase] = _enemies()
	_lead_on()
	for id: int in _rows.keys():
		if _is_over(_rows[id], enemies, seconds):
			var row: Dictionary = _rows[id]
			var unit: UnitBase = row["unit"].get_ref() as UnitBase
			_drop(id)
			if unit != null:
				# From now on he helps his friends again.
				unit._told_to_run = false
				if row["at_home"] and unit.hp >= unit.max_hp * HEALED_SHARE:
					main.new_soldiers.rejoin(unit)
	if _rows.size() != before:
		changed.emit()


func _enemies() -> Array[UnitBase]:
	var enemies: Array[UnitBase] = []
	for enemy: UnitBase in main.game_map.get_visible_enemy_units_for_player(0):
		if is_instance_valid(enemy) and enemy.current_state != UnitBase.State.DEAD and enemy.damage > 0.0 and not enemy is Villager:
			enemies.append(enemy)
	return enemies


## Who is at the end of a leg turns to the next before he stops there.
func _lead_on() -> void:
	var circles: Array[Vector3] = []
	var looked: bool = false
	for id: int in _legs.keys():
		var unit: UnitBase = _rows[id]["unit"].get_ref() as UnitBase if _rows.has(id) else null
		var home: BuildingBase = _rows[id]["home"].get_ref() as BuildingBase if _rows.has(id) else null
		if unit == null or home == null:
			_legs.erase(id)
			continue
		var row: Dictionary = _legs[id]
		# Online he stands until the server has answered.
		var stopped: bool = unit.current_state == UnitBase.State.IDLE and GameManager.game_time - float(row["since"]) >= NUDGE_SECONDS
		if not stopped and UnitBattleSense.tiles_on_ground(unit.global_position - row["to"]) > row["near"]:
			continue
		var exit: Dictionary = main._resolve_production_egress(home)
		if not exit["valid"]:
			continue
		if not looked:
			looked = true
			circles = dangers()
		var next: Vector2i = exit["tile"]
		if row["legs"] < LEGS:
			next = FallBack.leg(main.game_map, main.game_map.world_to_tile(unit.global_position), next, circles)
		if next == exit["tile"]:
			_legs.erase(id)
		else:
			_begin_leg(unit, main.game_map.tile_to_world(next), row["legs"] + 1)
		_walk(unit, main.game_map.tile_to_world(next))


func _is_over(row: Dictionary, enemies: Array[UnitBase], seconds: float) -> bool:
	var unit: UnitBase = row["unit"].get_ref() as UnitBase
	var home: BuildingBase = row["home"].get_ref() as BuildingBase
	if unit == null or unit.current_state == UnitBase.State.DEAD or unit.hp >= unit.max_hp * HEALED_SHARE:
		return true
	if home == null or home.state != BuildingBase.State.ACTIVE or home.hp <= 0:
		return true
	if unit.current_state == UnitBase.State.GARRISONED:
		return false
	if Garrison.tile_distance(home, unit.global_position) <= Garrison.HOME_HEAL_RADIUS_TILES:
		row["at_home"] = true
	elif unit.current_state == UnitBase.State.IDLE:
		row["wait"] += seconds
		if row["wait"] >= NUDGE_SECONDS:
			row["wait"] = 0.0
			row["nudges"] += 1
			if row["nudges"] <= NUDGES:
				_nudge(unit, home)
			else:
				# No room near the town: the time counts here too, or he would rest for ever.
				row["at_home"] = true
	if not row["at_home"]:
		return false
	row["seconds"] += seconds
	if row["seconds"] >= HOME_SECONDS:
		return true
	if unit.hp < unit.max_hp * AWAKE_SHARE:
		return false
	var tile := Vector2(main.game_map.world_to_tile(unit.global_position))
	return enemies.any(func(enemy: UnitBase) -> bool:
		return tile.distance_to(Vector2(main.game_map.world_to_tile(enemy.global_position))) <= DANGER_TILES)


func _nudge(unit: UnitBase, home: BuildingBase) -> void:
	var exit: Dictionary = main._resolve_production_egress(home)
	if not exit["valid"]:
		return
	_walk(unit, main.game_map.tile_to_world(exit["tile"]))


## Without a mark on the map, and online too.
func _walk(unit: UnitBase, place: Vector2) -> void:
	if NetworkSession.is_client():
		main._dispatch_network_units("move", {"position": [place.x, place.y]}, [unit])
	else:
		unit.command_move(place)
		UnitBattleSense.run(unit)


func _drop(id: int) -> void:
	var unit: UnitBase = _rows[id]["unit"].get_ref() as UnitBase
	_rows.erase(id)
	_legs.erase(id)
	if unit != null:
		unit.is_resting = false
		var mark: Node = unit.get_node_or_null(MARK_NAME)
		if mark != null:
			mark.queue_free()
			mark.name = MARK_NAME + "Gone"


func _mark(unit: UnitBase) -> void:
	if unit.has_node(MARK_NAME):
		return
	var mark := Sprite2D.new()
	mark.name = MARK_NAME
	mark.texture = CommandIcons.get_icon("hurt")
	mark.scale = Vector2.ONE * MARK_SIZE / mark.texture.get_width()
	mark.position = Vector2(0, unit.get_health_bar_y() - MARK_SIZE * 0.75)
	mark.z_as_relative = false
	mark.z_index = UnitBase.HEALTH_BAR_Z
	unit.add_child(mark)


func _capture(codec: RefCounted) -> Dictionary:
	var rows: Array = []
	for row: Dictionary in _rows.values():
		var unit: UnitBase = row["unit"].get_ref() as UnitBase
		var home: BuildingBase = row["home"].get_ref() as BuildingBase
		if unit != null and home != null and unit.current_state != UnitBase.State.DEAD:
			var saved: Dictionary = {"unit": codec.encode(unit), "home": codec.encode(home), "at_home": row["at_home"], "seconds": row["seconds"]}
			if _legs.has(unit.get_instance_id()):
				var place: Vector2 = _legs[unit.get_instance_id()]["to"]
				saved["leg"] = [place.x, place.y]
			rows.append(saved)
	return {"rows": rows}


func _finalize(saved: Dictionary, codec: RefCounted) -> void:
	for entry: Variant in saved.get("rows", []):
		if not entry is Dictionary:
			continue
		var unit: UnitBase = codec.decode(entry.get("unit")) as UnitBase
		var home: BuildingBase = codec.decode(entry.get("home")) as BuildingBase
		if unit == null or home == null:
			continue
		rest([unit], home)
		_rows[unit.get_instance_id()]["at_home"] = bool(entry.get("at_home", false))
		_rows[unit.get_instance_id()]["seconds"] = float(entry.get("seconds", 0.0))
		var place: Variant = entry.get("leg")
		if place is Array and place.size() == 2:
			lead_around([unit], Vector2(float(place[0]), float(place[1])))
