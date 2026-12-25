extends Node
## Staged fights on an emptied real map: does a player who gives orders do
## better than one who only walks in? Real units, routes, sight, wind-ups and
## arrows, stepped by hand at the game's 20 thinks a second, many fights in one
## process. Every policy meets the same seeds, so fights compare in pairs.
##   Godot --headless --path . tools/bench_fights.tscn -- --seeds=10 --only=mix,horse
##     --policies=walk,focus --out=/tmp/fights.json
## tools/bench_fights.py runs several of these and prints the table.

const GAME_MAP: PackedScene = preload("res://scenes/map/game_map.tscn")
const HOUSE: PackedScene = preload("res://scenes/buildings/house.tscn")
const PLANNER: Script = preload("res://scripts/main/group_order_planner.gd")
const MARCH: Script = preload("res://scripts/main/attack_march_cohesion.gd")
const W: int = UnitData.UnitType.INFANTRY
const A: int = UnitData.UnitType.ARCHER
const H: int = UnitData.UnitType.CAVALRY
const S: int = UnitData.UnitType.SIEGE
const SCENES: Dictionary = {
	W: preload("res://scenes/units/infantry.tscn"),
	A: preload("res://scenes/units/archer.tscn"),
	H: preload("res://scenes/units/cavalry.tscn"),
	S: preload("res://scenes/units/siege.tscn"),
}
## mine, enemy: [Warriors, Archers, Horsemen, Siege]. Plain soldiers without a
## kingdom ability, except "french": mine are Chevaliers that can charge.
const FIGHTS: Dictionary = {
	"mix": {"mine": [4, 4, 0, 0], "enemy": [4, 4, 0, 0], "policies": ["walk", "focus", "counter", "pull", "save"]},
	"archers": {"mine": [0, 8, 0, 0], "enemy": [0, 8, 0, 0], "policies": ["walk", "focus", "pull", "save"]},
	"warriors": {"mine": [8, 0, 0, 0], "enemy": [8, 0, 0, 0], "policies": ["walk", "focus", "pull", "save"]},
	"full": {"mine": [5, 5, 5, 0], "enemy": [5, 5, 5, 0], "policies": ["walk", "focus", "counter", "flank", "pull", "save"]},
	"battle": {"mine": [12, 9, 4, 0], "enemy": [12, 9, 4, 0], "policies": ["walk"]},
	"outnumbered": {"mine": [4, 4, 0, 0], "enemy": [6, 6, 0, 0], "policies": ["walk", "focus", "counter", "pull", "save"]},
	"horse": {"mine": [0, 4, 4, 0], "enemy": [4, 4, 0, 0], "policies": ["walk", "focus", "counter", "flank"]},
	"chevaliers": {"mine": [0, 0, 8, 0], "enemy": [8, 0, 0, 0], "french": true, "policies": ["walk", "charge", "hitrun"]},
	"chevaliers_v_a": {"mine": [0, 0, 6, 0], "enemy": [0, 10, 0, 0], "french": true, "policies": ["walk", "charge"]},
	"chevaliers_v_w": {"mine": [0, 0, 8, 0], "enemy": [11, 0, 0, 0], "french": true, "policies": ["walk", "charge"]},
	"chevaliers_v_wa": {"mine": [0, 0, 8, 0], "enemy": [5, 5, 0, 0], "french": true, "policies": ["walk", "charge"]},
	"chevaliers_mix": {"mine": [4, 0, 5, 0], "enemy": [5, 5, 0, 0], "french": true, "policies": ["walk", "charge"]},
	"bows": {"mine": [0, 8, 0, 0], "enemy": [12, 0, 0, 0], "policies": ["walk", "focus", "kite"]},
	# Equal cost, both sides walk in: the counter table as it plays, in a small
	# and a large fight, and with half ("mid") or all ("late")
	# of the upgrades on both sides.
	"w_v_a": {"mine": [11, 0, 0, 0], "enemy": [0, 10, 0, 0], "policies": ["walk"]},
	"w_v_a_big": {"mine": [16, 0, 0, 0], "enemy": [0, 15, 0, 0], "policies": ["walk"]},
	"a_v_h": {"mine": [0, 10, 0, 0], "enemy": [0, 0, 8, 0], "policies": ["walk"]},
	"a_v_h_big": {"mine": [0, 15, 0, 0], "enemy": [0, 0, 12, 0], "policies": ["walk"]},
	"h_v_w": {"mine": [0, 0, 8, 0], "enemy": [11, 0, 0, 0], "policies": ["walk"]},
	"h_v_w_big": {"mine": [0, 0, 12, 0], "enemy": [16, 0, 0, 0], "policies": ["walk"]},
	"h_v_s": {"mine": [0, 0, 8, 0], "enemy": [0, 0, 0, 3], "policies": ["walk"]},
	"s_v_w": {"mine": [0, 0, 0, 3], "enemy": [11, 0, 0, 0], "policies": ["walk"]},
	"a_v_s": {"mine": [0, 10, 0, 0], "enemy": [0, 0, 0, 3], "policies": ["walk"]},
	"w_v_a_mid": {"mine": [11, 0, 0, 0], "enemy": [0, 10, 0, 0], "upgrades": 1, "policies": ["walk"]},
	"w_v_a_late": {"mine": [11, 0, 0, 0], "enemy": [0, 10, 0, 0], "upgrades": 2, "policies": ["walk"]},
	"a_v_h_mid": {"mine": [0, 10, 0, 0], "enemy": [0, 0, 8, 0], "upgrades": 1, "policies": ["walk"]},
	"a_v_h_late": {"mine": [0, 10, 0, 0], "enemy": [0, 0, 8, 0], "upgrades": 2, "policies": ["walk"]},
	"h_v_w_mid": {"mine": [0, 0, 8, 0], "enemy": [11, 0, 0, 0], "upgrades": 1, "policies": ["walk"]},
	"h_v_w_late": {"mine": [0, 0, 8, 0], "enemy": [11, 0, 0, 0], "upgrades": 2, "policies": ["walk"]},
	"h_v_s_mid": {"mine": [0, 0, 8, 0], "enemy": [0, 0, 0, 3], "upgrades": 1, "policies": ["walk"]},
	"h_v_s_late": {"mine": [0, 0, 8, 0], "enemy": [0, 0, 0, 3], "upgrades": 2, "policies": ["walk"]},
	# One side has bought a better line ("better": owner -> type) and the other
	# has the price of it in plain soldiers, or in an upgrade of its own.
	"maa_v_a": {"mine": [10, 0, 0, 0], "enemy": [0, 13, 0, 0], "better": {0: W}, "policies": ["walk"]},
	"maa_v_a_big": {"mine": [20, 0, 0, 0], "enemy": [0, 23, 0, 0], "better": {0: W}, "policies": ["walk"]},
	"maa_v_w": {"mine": [10, 0, 0, 0], "enemy": [14, 0, 0, 0], "better": {0: W}, "policies": ["walk"]},
	"maa_v_w_big": {"mine": [20, 0, 0, 0], "enemy": [24, 0, 0, 0], "better": {0: W}, "policies": ["walk"]},
	"maa_v_h": {"mine": [10, 0, 0, 0], "enemy": [0, 0, 10, 0], "better": {0: W}, "policies": ["walk"]},
	"maa_v_h_big": {"mine": [20, 0, 0, 0], "enemy": [0, 0, 18, 0], "better": {0: W}, "policies": ["walk"]},
	"x_v_maa": {"mine": [0, 10, 0, 0], "enemy": [11, 0, 0, 0], "better": {0: A, 1: W}, "policies": ["walk"]},
	"x_v_maa_big": {"mine": [0, 20, 0, 0], "enemy": [22, 0, 0, 0], "better": {0: A, 1: W}, "policies": ["walk"]},
	"x_v_h": {"mine": [0, 10, 0, 0], "enemy": [0, 0, 11, 0], "better": {0: A}, "policies": ["walk"]},
	"x_v_h_big": {"mine": [0, 20, 0, 0], "enemy": [0, 0, 19, 0], "better": {0: A}, "policies": ["walk"]},
	# Warriors alone against as much money in Warriors and Archers who stand
	# ready ("awaits"), and against half as many again.
	"crowd": {"mine": [24, 0, 0, 0], "enemy": [12, 11, 0, 0], "awaits": true, "policies": ["walk"]},
	"crowd_more": {"mine": [24, 0, 0, 0], "enemy": [16, 14, 0, 0], "awaits": true, "policies": ["walk"]},
	"crowd_late": {"mine": [24, 0, 0, 0], "enemy": [11, 10, 0, 0], "awaits": true, "better": {1: A}, "policies": ["walk"]},
	# How a crowd stands: read "room", "hidden" and "stacked". "yard": round a House.
	"crowd14": {"mine": [6, 4, 4, 0], "enemy": [6, 4, 4, 0], "policies": ["walk"]},
	"crowd20": {"mine": [8, 6, 6, 0], "enemy": [8, 6, 6, 0], "policies": ["walk"]},
	"riders": {"mine": [0, 0, 10, 0], "enemy": [0, 0, 10, 0], "policies": ["walk"]},
	"horde": {"mine": [24, 20, 16, 0], "enemy": [24, 20, 16, 0], "policies": ["walk"]},
	"yard14": {"mine": [6, 4, 4, 0], "enemy": [6, 4, 4, 0], "yard": true, "policies": ["walk"]},
	"yard20": {"mine": [8, 6, 6, 0], "enemy": [8, 6, 6, 0], "yard": true, "policies": ["walk"]},
	# Soldiers sent at one building: seconds until it falls.
	"raze": {"mine": [12, 0, 0, 0], "enemy": [0, 0, 0, 0], "building": true, "policies": ["walk"]},
}
const COUNTERS: Dictionary = {W: H, A: W, H: A}
const TICK: float = 1.0 / 60.0
const THINK_TICKS: int = 3
const LIMIT: float = 80.0
const HUMAN_DELAY: float = 0.35
const CONTACT: float = 100.0

var _map: Node2D
var _holder: Node2D
var _center: Vector2
var _units: Array[UnitBase] = []
var _building: BuildingBase = null
var _fight_name: String = ""
var _clock: float = 0.0
var _last_hit: float = 0.0
var _pending: Array[Dictionary] = []
var _memory: Dictionary = {}


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var options: Dictionary = {"seeds": "10", "first": "1", "only": "", "policies": "", "out": ""}
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--") and "=" in argument:
			var parts: PackedStringArray = argument.substr(2).split("=", true, 1)
			options[parts[0]] = parts[1]
	AudioManager.set_all_enabled(false)
	GameManager.set_process(false)
	get_tree().current_scene = null
	UnitBase.presentation_enabled = false
	await _build_field()
	var rows: Array[Dictionary] = []
	var started: int = Time.get_ticks_msec()
	for fight: String in FIGHTS:
		if not str(options.only).is_empty() and fight not in str(options.only).split(","):
			continue
		for policy: String in FIGHTS[fight].policies:
			if not str(options.policies).is_empty() and policy not in str(options.policies).split(","):
				continue
			for offset: int in int(options.seeds):
				rows.append(await _fight(fight, policy, int(options.first) + offset))
	print("[FIGHTS] %d in %.1f s" % [rows.size(), (Time.get_ticks_msec() - started) / 1000.0])
	if not str(options.out).is_empty():
		var file: FileAccess = FileAccess.open(str(options.out), FileAccess.WRITE)
		file.store_string(JSON.stringify(rows))
	get_tree().quit(0 if not rows.is_empty() else 1)


func _build_field() -> void:
	GameManager.initialize_game(2)
	GameManager.selected_map_seed = 101
	GameManager.set("selected_map_archetype", 0)
	GameManager.current_state = GameManager.GameState.PLAYING
	_map = GAME_MAP.instantiate() as Node2D
	add_child(_map)
	await get_tree().process_frame
	_freeze(_map)
	# Neither side is "the local player": both use live sight.
	(_map.get_node("FogOfWar") as FogManager).owning_player = -1
	for y: int in MapData.MAP_HEIGHT:
		for x: int in MapData.MAP_WIDTH:
			_map.pathfinding.update_tile(Vector2i(x, y), MapData.TileType.GRASS)
	_holder = _map.get_node("UnitsContainer")
	_center = _map.tile_to_world(Vector2i(MapData.MAP_WIDTH / 2, MapData.MAP_HEIGHT / 2))


func _freeze(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child: Node in node.get_children():
		_freeze(child)


func _fight(fight: String, policy: String, seed_value: int) -> Dictionary:
	seed(seed_value)
	_fight_name = fight
	var setup: Dictionary = FIGHTS[fight]
	GameManager.selected_civilization = CivilizationData.Civilization.CROWNLANDS
	GameManager.selected_opponent_civilization = CivilizationData.Civilization.VERDANT_LEAGUE if setup.has("french") else CivilizationData.Civilization.CROWNLANDS
	GameManager.initialize_game(2)
	GameManager.current_state = GameManager.GameState.PLAYING
	var upgrades: int = int(setup.get("upgrades", 0))
	for owner: int in 2:
		for type: int in COUNTERS:
			GameManager.set_modifier(owner, UnitData.tier_modifier_key(type), mini(upgrades + 1, UnitData.get_max_tier(type)))
		if (setup.get("better", {}) as Dictionary).has(owner):
			GameManager.set_modifier(owner, UnitData.tier_modifier_key(setup.better[owner]), 2)
		GameManager.set_modifier(owner, "attack", upgrades)
		GameManager.set_modifier(owner, "armor", upgrades)
	_units.clear()
	_pending.clear()
	_memory = {"pulled": {}, "target": null, "group": {}, "phase": "", "at": 0.0, "kite": {}, "saved": {}}
	_clock = 0.0
	_last_hit = 0.0
	_building = null
	# Swap sides by seed so neither processing order nor map direction favours one.
	var facing: float = 1.0 if seed_value % 2 == 0 else -1.0
	_spawn_army(0, setup.mine, -facing)
	_spawn_army(1, setup.enemy, facing)
	if setup.has("building") or setup.has("yard"):
		_spawn_building()
	var started_value: Array[float] = [_value(0), _value(1)]
	var idle_near: float = 0.0
	var alive_seconds: float = 0.0
	var room: PackedFloat32Array = []
	var crowd := Vector3.ZERO
	var razes: bool = setup.has("building")
	if _building != null:
		for unit: UnitBase in _alive(0):
			unit.command_attack_building(_building)
	if not razes:
		if _building == null:
			_march(0)
		if not setup.has("awaits"):
			_march(1)
	var tick: int = 0
	while _clock < LIMIT:
		_clock = tick * TICK
		if tick % 6 == 0:
			_play(policy)
			_run_pending()
		for offset: int in _units.size():
			var index: int = offset if tick % 2 == 0 else _units.size() - 1 - offset
			var unit: Variant = _units[index]
			if (index + tick) % THINK_TICKS == 0 and is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD:
				unit._process(TICK * THINK_TICKS)
		_land_blows()
		tick += 1
		if tick % 30 == 0:
			await get_tree().process_frame
			room.append_array(_room())
			crowd += _crowd()
			for unit: UnitBase in _alive(0):
				alive_seconds += 0.5
				if unit.current_state == UnitBase.State.IDLE and _nearest(unit.global_position, _alive(1), 128.0) != null:
					idle_near += 0.5
			# Survivors that lost sight of each other look for the rest.
			if not razes and _clock - _last_hit > 5.0 and _clock > 12.0:
				_last_hit = _clock
				for owner: int in 2:
					_march(owner)
		if razes:
			if not is_instance_valid(_building) or _building.state == BuildingBase.State.DESTROYED:
				break
		elif _staying(0).is_empty() or _alive(1).is_empty():
			break
	var row: Dictionary = {
		"fight": fight, "policy": policy, "seed": seed_value, "seconds": snappedf(_clock, 0.1),
		"start": started_value, "left": [_value(0), _value(1)], "health": [_health_value(0), _health_value(1)],
		"idle": snappedf(idle_near / maxf(1.0, alive_seconds), 0.001), "room": snappedf(Array(room).reduce(func(sum: float, one: float) -> float: return sum + one, 0.0) / maxf(1.0, room.size()), 0.1), "gap": _smallest_gap() if razes else -1.0,
		"hidden": snappedf(crowd.y / maxf(1.0, crowd.x), 0.001), "stacked": snappedf(crowd.z / maxf(1.0, crowd.x), 0.001),
		"sent_home": _memory.saved.size(), "got_home": _alive(0).size() - _staying(0).size(),
	}
	for unit: Variant in _units:
		if is_instance_valid(unit): unit.free()
	for child: Node in _holder.get_children():
		child.free()
	if is_instance_valid(_building):
		_map.remove_building_obstacle(_map.world_to_tile(_building.global_position), _building.footprint)
		_building.free()
	await get_tree().process_frame
	return row


## World units from each man at grips with somebody to the next man of either side.
func _room() -> PackedFloat32Array:
	var gaps: PackedFloat32Array = []
	var living: Array[UnitBase] = _alive(0) + _alive(1)
	for unit: UnitBase in living:
		if unit.current_state == UnitBase.State.ATTACKING and UnitBattleSense._is_fighting(unit):
			var nearest: float = INF
			for other: UnitBase in living:
				if other != unit:
					nearest = minf(nearest, unit.global_position.distance_to(other.global_position))
			gaps.append(nearest)
	return gaps


## Of the men within reach of a fight (x): how many are hidden by more than half
## behind somebody (y), and how many share their place with a friend (z).
func _crowd() -> Vector3:
	var sum := Vector3.ZERO
	var living: Array[UnitBase] = _alive(0) + _alive(1)
	for unit: UnitBase in living:
		if _nearest(unit.global_position, _alive(1 - unit.player_owner), CONTACT) == null:
			continue
		sum.x += 1.0
		var body: Rect2 = _body(unit)
		var hidden: bool = false
		var stacked: bool = false
		for other: UnitBase in living:
			if other == unit:
				continue
			hidden = hidden or other.global_position.y >= unit.global_position.y and body.intersection(_body(other)).get_area() > body.get_area() * 0.5
			stacked = stacked or other.player_owner == unit.player_owner and other.global_position.distance_to(unit.global_position) < UnitBattleSense.STACKED
		sum += Vector3(0.0, float(hidden), float(stacked))
	return sum


## Where his figure is drawn, about.
func _body(unit: UnitBase) -> Rect2:
	var size: Vector2 = Vector2(48.0, 52.0) if unit.unit_type == H else Vector2(26.0, 44.0)
	return Rect2(unit.global_position - Vector2(size.x * 0.5, size.y), size)


# --- Orders -------------------------------------------------------------------

func _march(owner: int) -> void:
	var foes: Array[UnitBase] = _alive(1 - owner)
	if foes.is_empty() or _alive(owner).is_empty():
		return
	_order_ground(_staying(owner), _mean(foes), true)


## Who still fights: soldiers sent home for good do not count.
func _staying(owner: int) -> Array[UnitBase]:
	return _alive(owner).filter(func(unit: UnitBase) -> bool: return not _memory.saved.has(unit.get_instance_id()))


func _order_ground(units: Array[UnitBase], at: Vector2, attack: bool) -> void:
	if units.is_empty():
		return
	var orders: Array[Dictionary] = PLANNER.plan(_map, units, _map.world_to_tile(at), _alive(units[0].player_owner), units[0].player_owner)
	for order: Dictionary in orders:
		var unit: UnitBase = order.unit
		if attack:
			unit.command_attack_move_path(order.path) if order.path.size() > 1 else unit.command_attack_move(order.destination)
		else:
			unit.command_move_path(order.path) if order.path.size() > 1 else unit.command_move(order.destination)
			UnitBattleSense.run(unit)
	if not attack:
		return
	MARCH.attach_group(orders, true)


## The player sees something now and the order lands a human reaction later.
func _soon(action: Callable) -> void:
	_pending.append({"at": _clock + HUMAN_DELAY, "do": action})


func _run_pending() -> void:
	var due: Array[Dictionary] = _pending.filter(func(entry: Dictionary) -> bool: return entry.at <= _clock)
	_pending = _pending.filter(func(entry: Dictionary) -> bool: return entry.at > _clock)
	for entry: Dictionary in due:
		(entry.do as Callable).call()


func _play(policy: String) -> void:
	var mine: Array[UnitBase] = _alive(0)
	var foes: Array[UnitBase] = _alive(1)
	if mine.is_empty() or foes.is_empty() or policy == "walk":
		return
	if policy == "flank":
		_play_flank(mine, foes)
		return
	var contact: bool = mine.any(func(unit: UnitBase) -> bool: return _nearest(unit.global_position, foes, CONTACT) != null)
	if not contact and policy != "hitrun":
		return
	match policy:
		"focus":
			_keep_target("all", mine, foes)
		"counter":
			for type: int in COUNTERS:
				_keep_target(type, _of(mine, type), _of(foes, COUNTERS[type]))
		"pull":
			for unit: UnitBase in mine:
				if unit.hp < unit.max_hp * 0.35 and not _memory.pulled.has(unit.get_instance_id()):
					_memory.pulled[unit.get_instance_id()] = true
					var away: Vector2 = unit.global_position + (_mean(mine) - _mean(foes)).normalized() * 110.0
					_soon(func() -> void:
						if is_instance_valid(unit): _run_to(unit, away))
					# Once nobody chases it any more it comes back.
					_pending.append({"at": _clock + 3.0, "do": func() -> void:
						if is_instance_valid(unit) and not _alive(1).is_empty(): unit.command_attack_move(_mean(_alive(1)))})
		"save":
			_play_save(mine, foes)
		"charge":
			_play_charge(mine)
		"kite":
			_play_kite(mine, foes)
		"hitrun":
			_play_hitrun(mine, foes, contact)


## One tap on the nearest enemy of `foes`; another tap when it is dead.
func _keep_target(key: Variant, group: Array[UnitBase], foes: Array[UnitBase]) -> void:
	var held: Variant = _memory.group.get(key)
	if group.is_empty() or foes.is_empty() or (is_instance_valid(held) and held.current_state != UnitBase.State.DEAD):
		return
	var target: UnitBase = _nearest(_mean(group), foes, INF)
	_memory.group[key] = target
	_soon(func() -> void:
		for unit: Variant in group:
			if is_instance_valid(unit) and is_instance_valid(target): UnitBattleSense.order_attack(unit, target, group))


func _play_flank(mine: Array[UnitBase], foes: Array[UnitBase]) -> void:
	var riders: Array[UnitBase] = _of(mine, H)
	var bows: Array[UnitBase] = _of(foes, A)
	if riders.is_empty() or bows.is_empty():
		return
	if _memory.phase == "":
		_memory.phase = "ride"
		_memory.at = _clock
		var side: Vector2 = (_mean(foes) - _mean(mine)).orthogonal().normalized()
		_order_ground(riders, _mean(foes) + side * 170.0, false)
	elif _memory.phase == "ride":
		if _mean(riders).distance_to(_mean(bows)) < 190.0 or _clock - _memory.at > 8.0:
			_memory.phase = "strike"
	else:
		_keep_target(H, riders, bows)


## The Save hurt button, pressed as soon as somebody's health bar turns red:
## they run home for good.
func _play_save(mine: Array[UnitBase], foes: Array[UnitBase]) -> void:
	var home: Vector2 = _center + (_mean(mine) - _mean(foes)).normalized() * 700.0
	for unit: UnitBase in mine:
		if unit.hp <= unit.max_hp * 0.35 and not _memory.saved.has(unit.get_instance_id()):
			_memory.saved[unit.get_instance_id()] = true
			_soon(func() -> void:
				if is_instance_valid(unit): _run_to(unit, home))


func _run_to(unit: UnitBase, place: Vector2) -> void:
	unit.command_move(place)
	UnitBattleSense.run(unit)


## Step back from a Warrior in reach, then shoot again.
func _play_kite(mine: Array[UnitBase], foes: Array[UnitBase]) -> void:
	if _clock < float(_memory.at):
		return
	var close: int = 0
	for unit: UnitBase in mine:
		if _nearest(unit.global_position, foes, 44.0) != null: close += 1
	if close * 3 < mine.size():
		return
	_memory.at = _clock + 2.6
	var away: Vector2 = _mean(mine) + (_mean(mine) - _mean(foes)).normalized() * 90.0
	_soon(func() -> void: _order_ground(_alive(0), away, false))
	_pending.append({"at": _clock + HUMAN_DELAY + 1.3, "do": _march.bind(0)})


## Tap an enemy whom the rested riders can charge, whenever there is one near.
func _play_charge(mine: Array[UnitBase]) -> void:
	if _clock >= float(_memory.get("charge_at", 0.0)) and UnitAbilities.can_charge(mine):
		_memory["charge_at"] = _clock + 1.0
		_soon(func() -> void:
			var riders: Array[UnitBase] = _alive(0).filter(func(unit: UnitBase) -> bool: return UnitAbilities.can_charge([unit]))
			var prey: Array[UnitBase] = _alive(1).filter(func(unit: UnitBase) -> bool: return not UnitAbilities.stops_charge(unit))
			var target: UnitBase = _nearest(_mean(riders), prey, UnitAbilities.CHARGE_REACH + 60.0) if not riders.is_empty() else null
			if target != null: UnitBattleSense.send_at(riders, target))


## Ride in, strike for two seconds, ride out until rested, three times.
func _play_hitrun(mine: Array[UnitBase], foes: Array[UnitBase], contact: bool) -> void:
	var touching: bool = mine.any(func(unit: UnitBase) -> bool: return _nearest(unit.global_position, foes, 30.0) != null)
	if _memory.phase == "" and contact:
		_play_charge(mine)
	if _memory.phase == "" and touching:
		_memory.phase = "strike"
		_memory.at = _clock + 2.2
	elif _memory.phase == "strike" and _clock >= _memory.at and int(_memory.get("cycles", 0)) < 3:
		_memory.phase = "out"
		_memory["cycles"] = int(_memory.get("cycles", 0)) + 1
		_memory.at = _clock + 11.0
		_order_ground(mine, _mean(foes) + (_mean(mine) - _mean(foes)).normalized() * 420.0, false)
	elif _memory.phase == "out" and _clock >= _memory.at:
		_memory.phase = ""
		_march(0)


# --- Field --------------------------------------------------------------------

func _spawn_army(owner: int, counts: Array, side: float) -> void:
	# Warriors in front, then Horsemen, Archers and Siege, five to a rank.
	var rank: int = 0
	for slot: int in [0, 2, 1, 3]:
		var type: int = [W, A, H, S][slot]
		for index: int in counts[slot]:
			var column: int = index % 5
			var at := Vector2(side * (170.0 + 38.0 * (rank + index / 5)), (column - 2) * 36.0)
			at += Vector2(randf_range(-7.0, 7.0), randf_range(-7.0, 7.0))
			var unit: UnitBase = SCENES[type].instantiate() as UnitBase
			unit.player_owner = owner
			unit.position = _center + at
			_holder.add_child(unit)
			unit.set_process(false)
			if not FIGHTS[_fight_name].has("french"):
				unit._ability_kind = UnitAbilities.Kind.NONE
			elif unit._ability_kind == UnitAbilities.Kind.CHARGE:
				unit._ability_ready = true
			unit.attack_landed.connect(func(_a: UnitBase, _d: UnitBase, _loss: float, _c: float) -> void: _last_hit = _clock)
			_units.append(unit)
		rank += ceili(int(counts[slot]) / 5.0)


func _spawn_building() -> void:
	_building = HOUSE.instantiate() as BuildingBase
	_building.player_owner = 1
	_building.position = _center
	_map.get_node("BuildingsContainer").add_child(_building)
	_building.set_process(false)
	_building.complete_instantly()
	_map.place_building_obstacle(_map.world_to_tile(_center), _building.footprint)


func _land_blows() -> void:
	for child: Node in _holder.get_children():
		if child.has_method("advance_committed_hit"):
			child.call("advance_committed_hit")
			child.free()
		elif child.has_method("advance_projectile"):
			child.set_process(false)
			child.call("advance_projectile", TICK)
			if bool(child.get("finished")):
				child.free()


func _alive(owner: int) -> Array[UnitBase]:
	var result: Array[UnitBase] = []
	for unit: Variant in _units:
		if is_instance_valid(unit) and unit.player_owner == owner and unit.current_state != UnitBase.State.DEAD:
			result.append(unit)
	return result


func _of(units: Array[UnitBase], type: int) -> Array[UnitBase]:
	return units.filter(func(unit: UnitBase) -> bool: return unit.unit_type == type)


func _mean(units: Array[UnitBase]) -> Vector2:
	var sum := Vector2.ZERO
	for unit: UnitBase in units: sum += unit.global_position
	return sum / maxf(1.0, units.size())


func _nearest(from: Vector2, units: Array[UnitBase], radius: float) -> UnitBase:
	var best: UnitBase = null
	for unit: UnitBase in units:
		var distance: float = unit.global_position.distance_to(from)
		if distance < radius:
			radius = distance
			best = unit
	return best


func _price(unit: UnitBase) -> float:
	var total: float = 0.0
	for amount: Variant in UnitData.UNITS[unit.unit_type].cost.values(): total += float(amount)
	return total


func _value(owner: int) -> float:
	return _alive(owner).reduce(func(sum: float, unit: UnitBase) -> float: return sum + _price(unit), 0.0)


func _health_value(owner: int) -> float:
	return snappedf(_alive(owner).reduce(func(sum: float, unit: UnitBase) -> float: return sum + _price(unit) * unit.hp / unit.max_hp, 0.0), 0.1)


func _smallest_gap() -> float:
	var smallest: float = INF
	var mine: Array[UnitBase] = _alive(0)
	for first: int in mine.size():
		for second: int in range(first + 1, mine.size()):
			smallest = minf(smallest, mine[first].global_position.distance_to(mine[second].global_position))
	return snappedf(smallest, 0.1)
