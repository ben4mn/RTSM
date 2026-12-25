extends "res://tools/deck_fixture.gd"
## A tap on the ground is a march that fights. It is a run only out of a fight,
## away from everybody in it: three taps out of real matches, and what lies
## between them.

const T := UnitData.UnitType
const S := UnitBase.State

var _sel: SelectionManager
var _field: Vector2


func _init() -> void:
	screen = Vector2i(867, 669)
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_tap_run"
	map.fog_of_war.reveal_all()
	_sel = map.selection_mgr
	_field = _open_field()
	await _step_back_of_archers()
	await _riders_past_the_others()
	await _a_good_escape()
	await _no_fight_no_run()


## Archers behind their Warriors get a tap three tiles behind them: they go on shooting.
func _step_back_of_archers() -> void:
	var archers: Array[Node2D] = []
	for index: int in 8:
		archers.append(place(T.ARCHER, 0, _field + Vector2((index % 4) * 18 - 27, (index / 4) * 16 - 8)))
	var others: Array[Node2D] = [_foe(Vector2(13, 55))]
	for index: int in 10:
		others.append(_foe(Vector2(65 + (index % 5) * 14, 95 + (index / 5) * 18)))
	await _tap_from(archers, Vector2(-126, -21))
	expect(archers.all(_marches), "a step back in a fight makes them run")
	expect(line() == "8 march and fight." and _marks().plate_shown() == "", "it says '%s', plate '%s'" % [line(), _marks().plate_shown()])
	remove(archers + others)


## At grips they get a tap far away, past more enemies: a few Riders by themselves run
## there, men on foot do not.
func _riders_past_the_others() -> void:
	var others: Array[Node2D] = []
	for offset: Vector2 in [Vector2(22, -8), Vector2(26, 14), Vector2(18, 28), Vector2(-10, -119), Vector2(5, -119), Vector2(22, -125)]:
		others.append(_foe(offset))
	for type: int in [T.CAVALRY, T.INFANTRY]:
		var men: Array[Node2D] = [place(type, 0, _field), place(type, 0, _field + Vector2(0, 20))]
		await _ready_with(men)
		expect(_leads_away(Vector2(555, -441)) == (type == T.CAVALRY), "%s: a way through the others is %s way out" % [T.find_key(type), "no" if type == T.CAVALRY else "a"])
		remove(men)
	remove(others)


## Three Warriors among five, and a tap nine tiles behind them.
func _a_good_escape() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(14, 12)), place(T.INFANTRY, 0, _field + Vector2(-14, 10))]
	var others: Array[Node2D] = []
	for offset: Vector2 in [Vector2(-40, 10), Vector2(50, 10), Vector2(10, 50), Vector2(115, 5), Vector2(232, -10)]:
		others.append(_foe(offset))
	await _tap_from(men, Vector2(-210, -180))
	expect(men.all(_runs), "three among five do not get out: %s" % [men.map(func(unit: UnitBase) -> int: return unit.current_state)])
	expect(line().begins_with("3 run") and _marks().plate_shown() == "3 run", "it says '%s', plate '%s'" % [line(), _marks().plate_shown()])
	# The same way with an enemy standing where it leads.
	_stop(men)
	others.append(_foe(Vector2(-62, -66)))
	await wait(0.4)
	await _tap_from(men, Vector2(-160, -130))
	expect(men.all(_marches), "they run into an enemy without fighting")
	# To the side.
	remove([others.pop_back()])
	_sel.select_many(men)
	for man: UnitBase in men:
		man.command_attack(others[0])
	expect(not _leads_away(Vector2(30, -90)), "a short way along the enemies is no way out")
	remove(men + others)


func _no_fight_no_run() -> void:
	var men: Array[Node2D] = [place(T.INFANTRY, 0, _field), place(T.INFANTRY, 0, _field + Vector2(14, 12))]
	# He stands five tiles away and fights nobody.
	var other: UnitBase = _foe(Vector2(240, 0))
	await _tap_from(men, Vector2(-210, -60))
	expect(men.all(_marches), "nobody fights and they run")
	expect(line() != "2 march and fight.", "nobody fights and it says so")
	remove(men + ([other] as Array[Node2D]))


# --- Helpers ---

func _tap_from(men: Array[Node2D], way: Vector2) -> void:
	await _ready_with(men)
	tap_at(screen_of(_field + way))


func _leads_away(way: Vector2) -> bool:
	return (main.deck_orders.handlers[&"army"] as ArmyOrders)._runners(_field + way).size() == _sel.selected.size()


func _ready_with(men: Array[Node2D]) -> void:
	await look_at_place(_field)
	_sel.select_many(men)
	await frames(3)
	snap()


func _marks() -> OrderMarks:
	return (main.deck_orders.handlers[&"army"] as ArmyOrders).marks


func _runs(unit: UnitBase) -> bool:
	return unit.current_state == S.MOVING and not unit.attack_move


func _marches(unit: UnitBase) -> bool:
	return unit.attack_move or unit.current_state == S.ATTACKING


func _stop(men: Array) -> void:
	for unit: UnitBase in men:
		unit.command_stop()


## An enemy who does nothing and does not fall.
func _foe(offset: Vector2) -> UnitBase:
	var foe: UnitBase = place(T.INFANTRY, 1, _field + offset)
	foe.damage = 1.0
	foe.max_hp = 9999.0
	foe.hp = 9999.0
	foe.command_stop()
	return foe


func _open_field() -> Vector2:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for far: int in range(16, 40, 2):
		for side: int in range(-14, 15, 2):
			var tile: Vector2i = home + Vector2i(far + side, -far + side)
			var clear: bool = true
			for x: int in range(-7, 8):
				for y: int in range(-3, 4):
					clear = clear and map.is_tile_walkable(tile + Vector2i(x + y, -x + y))
			if clear and FieldOrders.tiles_between(map.tile_to_world(tile), map.sacred_site.global_position) > 14.0:
				return map.tile_to_world(tile)
	expect(false, "no open field")
	return tc.global_position
