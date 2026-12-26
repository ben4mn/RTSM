class_name NewSoldiers
extends RefCounted
## New soldiers do not walk to a far army one by one. They wait beside the
## building they came from until some are together, and set out as one march.
## Where they go is the business of RallyMode, or of the building's own flag;
## online the match server keeps them, for both players. Who was sent home to heal
## goes back to the army in the same way; those the player's own device keeps.

const SECTION := "new_soldiers"
const TOGETHER := 3
const WAIT_SECONDS := 12.0
## Nobody waits when the army stands this near, in tiles.
const NEAR_TILES := 12.0
## Who waits this near to each other leaves together.
const GROUP_TILES := 14.0
## Enemies this near to those who wait are fought first.
const FIGHT_TILES := 12.0
## The waiting place lies so many tiles from the building, toward the army.
const PLACE_TILES := 3.0
const LOOK_SECONDS := 0.4
const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")

var _main: Node2D
## {"unit": WeakRef, "producer": WeakRef, "orders": his count of orders, "since": game seconds,
## "healed": true for one who goes back as soon as he is}
var _waiting: Array[Dictionary] = []
var _next_look: float = 0.0
## Where the army of those who healed stands: [when it was looked for, the place].
var _army_place: Array = [-1.0, Vector2.INF]


static func install(main: Node2D) -> void:
	var soldiers := NewSoldiers.new()
	soldiers._main = main
	main.new_soldiers = soldiers
	main.ext.register_save(SECTION, soldiers._capture, func(_saved: Dictionary, _codec: RefCounted) -> void: pass, soldiers._finalize)


## A newborn soldier. False when he goes at once, which is not done here.
func hold(unit: UnitBase, producer: BuildingBase) -> bool:
	if unit.unit_type not in RallyMode.SOLDIERS or not UnitBattleSense.keeps_post(unit) or _main._seat_ai.has(unit.player_owner) or not producer.rally_orders.is_empty():
		return false
	var row: Dictionary = {"unit": weakref(unit), "producer": weakref(producer), "orders": unit.orders_given, "since": GameManager.game_time}
	var place: Vector2 = _place_of(row)
	if not _is_far(unit, place) or (_is_solo() and _main.rally_mode.is_home(place)):
		return false
	_main._issue_production_rally(unit, _waiting_place(unit, producer, place))
	row["orders"] = unit.orders_given
	_waiting.append(row)
	_next_look = 0.0
	return true


## He has rested at home. While Meet says "At army" he goes back to it once he is
## healed, unless the player picks him before that.
func rejoin(unit: UnitBase) -> void:
	if _main.rally_mode.mode != RallyMode.Mode.ARMY or unit.unit_type not in RallyMode.SOLDIERS or unit.player_owner != 0:
		return
	var row: Dictionary = {"unit": weakref(unit), "producer": weakref(unit), "orders": unit.orders_given, "since": GameManager.game_time, "healed": true}
	var place: Vector2 = _place_of(row)
	if _is_far(unit, place) and not _main.rally_mode.is_home(place):
		_waiting.append(row)
		_next_look = 0.0


func is_waiting(unit: UnitBase) -> bool:
	return _waiting.any(func(row: Dictionary) -> bool: return row["unit"].get_ref() == unit and row["orders"] == unit.orders_given)


func advance() -> void:
	var now: float = GameManager.game_time
	if _waiting.is_empty() or now < _next_look and _next_look - now <= LOOK_SECONDS:
		return
	_next_look = now + LOOK_SECONDS
	# A new order, or death, and he waits no more.
	_waiting = _waiting.filter(func(row: Dictionary) -> bool:
		var unit: UnitBase = row["unit"].get_ref() as UnitBase
		return unit != null and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] and unit.orders_given == row["orders"] \
			and not (row.has("healed") and (unit.is_selected or _main.rally_mode.mode != RallyMode.Mode.ARMY)))
	var looked: Array[Dictionary] = []
	for row: Dictionary in _waiting.duplicate():
		if row not in _waiting or row in looked:
			continue
		if _is_hurt(row):
			row["since"] = now
			continue
		var group: Array[Dictionary] = _group_of(row)
		looked.append_array(group)
		if _fights(group) or _is_town_raided(row["unit"].get_ref()):
			continue
		var unit: UnitBase = row["unit"].get_ref()
		var place: Vector2 = _place_of(row)
		if group.size() >= TOGETHER or now - float(row["since"]) >= WAIT_SECONDS or now < float(row["since"]) or not _is_far(unit, place) or (_asks_meet(row) and _main.rally_mode.is_home(place)):
			_set_out(group, place)


## Everybody who waits beside the man of `row` for the same place. The one who
## waits longest comes first in the list.
func _group_of(row: Dictionary) -> Array[Dictionary]:
	var unit: UnitBase = row["unit"].get_ref()
	var place: Vector2 = _place_of(row)
	return _waiting.filter(func(other: Dictionary) -> bool:
		var man: UnitBase = other["unit"].get_ref()
		return man.player_owner == unit.player_owner and not _is_hurt(other) and _tiles(man.global_position, unit.global_position) <= GROUP_TILES \
			and (other == row or _place_of(other).distance_to(place) <= RallyMode.MOVED_ON))


## His rest is over before he is healed: a strong man needs longer.
static func _is_hurt(row: Dictionary) -> bool:
	var unit: UnitBase = row["unit"].get_ref()
	return row.has("healed") and unit.hp < unit.max_hp * Resting.HEALED_SHARE


## Enemies at home: those who wait go for them, and leave when it is over.
func _fights(group: Array[Dictionary]) -> bool:
	var first: UnitBase = group[0]["unit"].get_ref()
	var enemies: Array = _main.game_map.get_visible_enemy_units_for_player(first.player_owner).filter(func(enemy: UnitBase) -> bool:
		return Marching.is_threat(enemy, first.player_owner) and _tiles(enemy.global_position, first.global_position) <= FIGHT_TILES)
	if enemies.is_empty():
		return false
	for row: Dictionary in group:
		var unit: UnitBase = row["unit"].get_ref()
		# Online the server lets whoever stands there join in.
		if unit.current_state == UnitBase.State.IDLE and not NetworkSession.is_client():
			enemies.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(unit.global_position) < b.global_position.distance_squared_to(unit.global_position))
			unit.command_attack_move(enemies[0].global_position)
			row["orders"] = unit.orders_given
	return true


## Enemies strike at the town he waits in, though not beside him. Nobody leaves it then:
## TownWatch sends whoever is needed.
func _is_town_raided(unit: UnitBase) -> bool:
	var enemies: Array = []
	for entry: Variant in _main._player_buildings[unit.player_owner]:
		if not is_instance_valid(entry) or entry.building_type != BuildingData.BuildingType.TOWN_CENTER or entry.state != BuildingBase.State.ACTIVE \
				or _tiles(entry.global_position, unit.global_position) > TownWatch.TOWN_TILES:
			continue
		if enemies.is_empty():
			enemies = _main.game_map.get_visible_enemy_units_for_player(unit.player_owner).filter(Marching.is_threat.bind(unit.player_owner))
		if enemies.any(func(enemy: UnitBase) -> bool: return _tiles(enemy.global_position, entry.global_position) <= TownWatch.TOWN_TILES):
			return true
	return false


func _set_out(group: Array[Dictionary], place: Vector2) -> void:
	if NetworkSession.is_client():
		_waiting = _waiting.filter(func(row: Dictionary) -> bool: return row not in group)
		if place.is_finite() and _main._dispatch_network_units("attack_move", {"position": [place.x, place.y]}, group.map(func(row: Dictionary) -> UnitBase: return row["unit"].get_ref())):
			_say_healed(group.size())
		return
	var healed: int = 0
	var sent: Array[Dictionary] = []
	for row: Dictionary in group:
		_waiting.erase(row)
		var unit: UnitBase = row["unit"].get_ref()
		var producer: BuildingBase = row["producer"].get_ref() as BuildingBase
		var goes: bool = false
		if place.is_finite():
			goes = _main._issue_production_rally(unit, place) if _has_flag(producer) else _main.rally_mode.join(unit, place)
		if goes:
			sent.append({"unit": unit})
			healed += int(row.has("healed"))
	MARCH.attach_group(sent)
	_say_healed(healed)


func _say_healed(count: int) -> void:
	if count > 0 and not _main.hud.deck.is_saying():
		_main.hud.deck.note("%d healed, back to the army." % count)


## Where he is to go now; Vector2.INF: nowhere.
func _place_of(row: Dictionary) -> Vector2:
	var unit: UnitBase = row["unit"].get_ref()
	var producer: BuildingBase = row["producer"].get_ref() as BuildingBase
	if _has_flag(producer):
		return producer.rally_point
	if row.has("healed"):
		# It is the same for all of them, and dear to find.
		if _army_place[0] != GameManager.game_time:
			_army_place = [GameManager.game_time, _main.rally_mode.place_now(unit)]
		return _army_place[1]
	return _main.rally_mode.place_now(unit) if _asks_meet(row) else Vector2.INF


func _asks_meet(row: Dictionary) -> bool:
	return _is_solo() or row.has("healed")


func _is_solo() -> bool:
	return _main.deck_orders != null and not NetworkSession.is_network_match()


static func _has_flag(producer: BuildingBase) -> bool:
	return is_instance_valid(producer) and producer.has_custom_rally_point()


static func _is_far(unit: UnitBase, place: Vector2) -> bool:
	return place.is_finite() and _tiles(unit.global_position, place) > NEAR_TILES


static func _tiles(from: Vector2, to: Vector2) -> float:
	return UnitBattleSense.tiles_on_ground(to - from)


## With those who wait already, else before the building.
func _waiting_place(unit: UnitBase, producer: BuildingBase, place: Vector2) -> Vector2:
	for row: Dictionary in _waiting:
		var man: UnitBase = row["unit"].get_ref() as UnitBase
		if man != null and man.player_owner == unit.player_owner and _tiles(man.global_position, unit.global_position) <= GROUP_TILES:
			return man.move_target if man.current_state == UnitBase.State.MOVING else man.global_position
	var middle := Vector2(_main.game_map.world_to_tile(producer.global_position)) + Vector2(producer.footprint) * 0.5
	var toward: Vector2 = middle.direction_to(Vector2(_main.game_map.world_to_tile(place)))
	return _main.game_map.tile_to_world(_main.game_map.clamp_tile_to_map(Vector2i(middle + toward * (PLACE_TILES + producer.footprint.x * 0.5))))


func _capture(codec: RefCounted) -> Dictionary:
	var rows: Array = []
	for row: Dictionary in _waiting:
		var unit: UnitBase = row["unit"].get_ref() as UnitBase
		if unit != null and is_waiting(unit) and unit.current_state != UnitBase.State.DEAD:
			var saved: Dictionary = {"unit": codec.encode(unit), "producer": codec.encode(row["producer"].get_ref()), "since": row["since"]}
			if row.has("healed"):
				saved["healed"] = true
			rows.append(saved)
	return {"rows": rows}


func _finalize(saved: Dictionary, codec: RefCounted) -> void:
	for entry: Variant in saved.get("rows", []):
		var unit: UnitBase = codec.decode(entry.get("unit")) as UnitBase if entry is Dictionary else null
		if unit != null:
			var producer: Variant = codec.decode(entry.get("producer"))
			_waiting.append({"unit": weakref(unit), "producer": weakref(producer) if producer is BuildingBase else weakref(unit), "orders": unit.orders_given, "since": float(entry.get("since", 0.0))})
			if entry.get("healed", false):
				_waiting[-1]["healed"] = true
