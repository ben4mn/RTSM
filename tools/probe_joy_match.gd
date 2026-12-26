extends Node
## One headless AI-vs-AI skirmish for tools/joy_match_report.py.
## Player 0 is a second AIController attached with `main.attach_seat_ai`, so
## both seats build, train and age up through exactly the same transactions
## (the opponent's). Driving seat 0 through the human placement path instead
## gave it no stalled-foundation recovery and a different new-villager rule,
## which showed up as a seat bias. Nothing is granted or injected; observation
## reuses scripts/managers/dev_hooks.gd. `--swap=1` plays the two kingdoms from
## the other seats, for seat-fairness checks.

const DEV_HOOKS := preload("res://scripts/managers/dev_hooks.gd")
const WAVE_TRACKER := preload("res://tools/attack_wave_tracker.gd")
const RUSHER := preload("res://tools/rusher_policy.gd")
const OPENING_PLANS := preload("res://tools/opening_plans.gd")
const SAMPLE_SECONDS: float = 60.0
const FLOAT_SAMPLE_SECONDS: float = 5.0

var options: Dictionary = {"seed": "100", "difficulty": "1", "civ": "0", "opp": "1", "map": "0", "pop": "100", "max-seconds": "1800", "output": "", "swap": "0", "difficulty1": "-1", "plan0": "0", "plan1": "0", "passive0": "0", "age-plan0": "", "age-plan1": "", "wipe": "", "press": "", "trace": "0", "think": "", "rusher0": "0", "open0": "", "open1": ""}
var match_scene: Node
var bot: AIController
var hooks: Node
var registered: Dictionary = {}
var timeline: Array[Dictionary] = []
var float_sum: Array[Dictionary] = [{}, {}]
var float_peak: Array[int] = [0, 0]
var float_samples: int = 0
## Every five seconds [second, villagers and soldiers of seat 0, the same of seat 1].
var growth: Array = []
## Every five seconds [second, soldiers of seat 0 at the other side's town, Camp or villagers, the same of seat 1].
var abroad: Array = []
## Every five seconds [second, villagers of seat 0 inside a shelter, idle, the same of seat 1].
var sheltered: Array = []
## Every paid upgrade, with the soldiers alive at that moment.
var research: Array[Dictionary] = []
## Raid squads sent out, per player.
var raids: Array[int] = [0, 0]
## [second, player, shrine] of each payment, [second, player, to the Sacred Site] of each last charge.
var shrine_wood: Array = []
var charges: Array = []
## [second, what, men, soldiers of the player in his town] whenever the gentle rival changes his mind.
var breaths: Array = []
## [second, "villager" or "building"] of what the other seat struck in the town of seat 0, once a second.
var town_hits: Array = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	for argument: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if parts.size() == 2 and options.has(parts[0]):
			options[parts[0]] = parts[1]
	var difficulty: int = clampi(int(options["difficulty"]), 0, 2)
	var max_seconds: float = float(options["max-seconds"])
	# Pin every match preference so saved player settings cannot leak in.
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	var swap: bool = int(options["swap"]) == 1
	GameManager.selected_civilization = CivilizationData.normalize(int(options["opp" if swap else "civ"]))
	GameManager.selected_opponent_civilization = CivilizationData.normalize(int(options["civ" if swap else "opp"]))
	# `difficulty1` gives seat 1 its own level (Easy-vs-Hard checks).
	var seat_one_difficulty: int = clampi(int(options["difficulty1"]), 0, 2) if int(options["difficulty1"]) >= 0 else difficulty
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	GameManager.selected_difficulty = seat_one_difficulty
	GameManager.selected_population_limit = SkirmishData.normalize_population_limit(int(options["pop"]))
	GameManager.selected_map_seed = int(options["seed"])
	GameManager.selected_map_archetype = MapData.normalize_archetype(int(options["map"]))
	# The second AIController arrives a few frames after the match has started.
	get_tree().node_added.connect(_watch_town)
	match_scene = load("res://scenes/main/main.tscn").instantiate()
	add_child(match_scene)
	for frame: int in range(900):
		if match_scene.get("_building_placement") != null:
			break
		await get_tree().process_frame
	var game_map: Node2D = match_scene.game_map
	bot = AIController.new()
	bot.player_id = 0
	bot.enemy_id = 1
	bot.difficulty = difficulty
	bot.game_map = game_map
	bot.map_generator = game_map.map_generator
	bot.pathfinding = game_map.pathfinding
	match_scene.add_child(bot)
	# `plan0` and `plan1` name a rival (rival_plan.gd), 0 keeps the standard clocks.
	# `passive0` leaves seat 0 to its two starting villagers.
	var passive: bool = int(options["passive0"]) == 1
	if not passive:
		match_scene.attach_seat_ai(bot)
	bot._plan.id = int(options["plan0"])
	match_scene.ai_controller._plan.id = int(options["plan1"])
	if options["rusher0"] == "1":
		RUSHER.install(bot)
	for seat: int in 2:
		if options["open%d" % seat] != "":
			OPENING_PLANS.install([bot, match_scene.ai_controller][seat], options["open%d" % seat])
	bot._last_stand.main = match_scene
	AIController._TRACE = AIController._TRACE or options["trace"] == "1"
	for seat: int in 2:
		if options["age-plan%d" % seat] != "":
			AIController.PLAN_HABITS.forced[seat] = options["age-plan%d" % seat]
	for index: int in game_map.shrines.size():
		game_map.shrines[index].paid.connect(func(player: int) -> void: shrine_wood.append([snappedf(GameManager.game_time, 0.1), player, index]))
	match_scene.ai_controller.ai_last_charge.connect(func() -> void: charges.append([snappedf(GameManager.game_time, 0.1), 1, match_scene.ai_controller._last_stand.to_site]))
	bot.ai_last_charge.connect(func() -> void: charges.append([snappedf(GameManager.game_time, 0.1), 0, bot._last_stand.to_site]))
	# `think=slices|whole` measures what the rival's decisions cost, "whole" as before they were spread over frames.
	if options["think"] != "":
		PerfProbe.on = true
		bot._thinking.costs.clear()
		if options["think"] == "whole":
			for controller: AIController in [bot, match_scene.ai_controller]:
				controller._decision_timer.timeout.disconnect(controller._on_decision_due)
				controller._decision_timer.timeout.connect(controller._on_decision_tick)
	hooks = DEV_HOOKS.new()
	match_scene.add_child(hooks)
	hooks.bind(match_scene)
	hooks.watch_ai(bot, 0)
	var tracker := WAVE_TRACKER.new()
	match_scene.add_child(tracker)
	tracker.watch(bot)
	tracker.watch(match_scene.ai_controller)
	var spawn: Vector2i = game_map.map_generator.spawn_positions[0]
	if not passive:
		bot.start_ai(spawn, game_map.tile_to_world(spawn))
	GameManager.research_started.connect(_note_research)
	for controller: AIController in [bot, match_scene.ai_controller]:
		controller.ai_answers.connect(func(kind: int, against: int) -> void: hooks.log_event("answer", {"player": controller.player_id, "unit": hooks.unit_name(kind), "against": hooks.unit_name(against)}))
		controller.ai_attack_launched.connect(func(units: Array, _target: Vector2) -> void: raids[controller.player_id] += int(units == controller._raid_units))
	var started_usec: int = Time.get_ticks_usec()
	var flag_at: float = -1.0
	var next_sample: float = SAMPLE_SECONDS
	var next_float: float = FLOAT_SAMPLE_SECONDS
	# `wipe=180,300`: all soldiers of seat 1 fall at these seconds. `press=100:5,150:8`:
	# so many Warriors of seat 0 come out of nowhere for its town. Both with `passive0`.
	var wipes: Array = Array(str(options["wipe"]).split(",", false))
	var presses: Array = Array(str(options["press"]).split(",", false))
	while GameManager.current_state == GameManager.GameState.PLAYING and GameManager.game_time < max_seconds:
		if not wipes.is_empty() and GameManager.game_time >= float(wipes[0]):
			wipes.pop_front()
			for unit: UnitBase in match_scene.ai_controller._get_fighting_units():
				unit.take_damage(unit.max_hp * 100.0)
		if not presses.is_empty() and GameManager.game_time >= float(presses[0]):
			_press(int(str(presses.pop_front()).get_slice(":", 1)))
		if flag_at < 0.0 and match_scene.ai_controller._last_stand.is_offered():
			flag_at = GameManager.game_time
		_note_gentle(match_scene.ai_controller)
		if GameManager.game_time >= next_float:
			next_float += FLOAT_SAMPLE_SECONDS
			_sample_float()
		if GameManager.game_time >= next_sample:
			next_sample += SAMPLE_SECONDS
			timeline.append(_sample())
		await get_tree().process_frame
	var wall_seconds: float = float(Time.get_ticks_usec() - started_usec) / 1000000.0
	var final: Dictionary = hooks.snapshot()
	var finished: bool = GameManager.current_state == GameManager.GameState.GAME_OVER
	var players: Array[Dictionary] = []
	for player_id: int in [0, 1]:
		var player: Dictionary = final.players[player_id]
		var average: Dictionary = {}
		for resource: String in float_sum[player_id]:
			average[resource] = snappedf(float(float_sum[player_id][resource]) / maxf(1.0, float(float_samples)), 0.1)
		players.append({"civ": player.civ, "age": player.age, "age_times": player.age_times, "final_resources": player.resources,
			"final_units": player.units, "final_buildings": player.buildings, "units_lost": player.units_lost, "units_killed": player.units_killed,
			"buildings_lost": player.buildings_lost, "resources_gathered": player.resources_gathered,
			"average_float": average, "peak_float": float_peak[player_id], "totals": player.totals,
			"plan": Plans.of(player_id).get("name", ""), "loot": match_scene.raid_loot.earned[player_id], "raids": raids[player_id],
			"hired": match_scene.hire.hired[player_id], "army_trained": match_scene._stats[player_id]["army_trained"],
			"abilities": (UnitAbilities.telemetry.get(player_id, {}) as Dictionary).duplicate()})
	var sacred_events: Array = hooks.events.filter(func(event: Dictionary) -> bool: return str(event.type).begins_with("sacred_"))
	var report: Dictionary = {
		"seed": final.seed, "map": final.map, "difficulty": difficulty, "difficulty_seat1": seat_one_difficulty, "swap": swap, "population_limit": final.population_limit,
		"winner": hooks.winner if finished else -1,
		"win_reason": str(match_scene.get("_victory_reason")) if finished else "unresolved at %ds" % int(max_seconds),
		"length_seconds": snappedf(GameManager.game_time, 0.1), "wall_seconds": snappedf(wall_seconds, 0.1),
		"speedup": snappedf(GameManager.game_time / maxf(0.001, wall_seconds), 0.1),
		"first_combat_time": final.first_combat_time, "first_building_lost_time": final.first_building_lost_time,
		"players": players, "timeline": timeline, "growth": growth, "abroad": abroad, "sheltered": sheltered, "sacred_events": sacred_events, "sacred_final": final.get("sacred_site", {}),
		"events": hooks.events, "research": research, "waves": tracker.rows(), "shrine_arrivals": tracker.shrine_arrivals,
		"plans": [int(options["plan0"]), int(options["plan1"])], "passive0": passive, "shrine_wood": shrine_wood, "last_charges": charges, "breaths": breaths, "town_hits": town_hits, "thinking": bot._thinking.costs, "white_flag_time": snappedf(flag_at, 0.1),
	}
	var file: FileAccess = FileAccess.open(str(options["output"]), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report))
		file.close()
	print("[JOY_MATCH] seed=%s winner=%d reason=%s length=%.0fs wall=%.0fs" % [str(final.seed), int(report.winner), report.win_reason, GameManager.game_time, wall_seconds])
	Engine.time_scale = 1.0
	match_scene.free()
	get_tree().quit()


func _watch_town(node: Node) -> void:
	if node is Villager or node is BuildingBase:
		_watch_hits.call_deferred(node)


func _watch_hits(node: Node) -> void:
	if is_instance_valid(node) and int(node.get("player_owner")) == 0:
		node.damage_received.connect(_note_town_hit)


func _note_town_hit(victim: Node2D, _hp_loss: Variant) -> void:
	var row: Array = [int(GameManager.game_time), "villager" if victim is Villager else "building"]
	var town: Vector2 = match_scene.game_map.tile_to_world(match_scene.game_map.map_generator.spawn_positions[0])
	if row not in town_hits and not (victim is Villager and victim.wildlife_hit) and UnitBattleSense.tiles_on_ground(victim.global_position - town) <= NEAR_TOWN_TILES:
		town_hits.append(row)


func _press(count: int) -> void:
	var town: Vector2i = match_scene.game_map.map_generator.spawn_positions[1]
	var ids: Array = hooks._cmd_spawn([], {"unit": "infantry", "count": count, "player": 0, "near": [town.x, town.y + 20]}).get("ids", [])
	for id: int in ids:
		(instance_from_id(id) as UnitBase).command_attack_move(match_scene.game_map.tile_to_world(town))


func _note_gentle(rival: AIController) -> void:
	var gentle: RefCounted = rival._gentle
	var now: String = "sally" if not gentle.sally.is_empty() else "gather" if gentle.is_gathering() else ""
	now += "+visit" if gentle.visiting else ""
	if now != str(breaths[-1][1] if not breaths.is_empty() else ""):
		breaths.append([snappedf(GameManager.game_time, 0.1), now, rival._get_fighting_units().size(), rival._raid_units.size(), gentle.sally.size(), gentle._foes_in_town().size()])


func _note_research(player_id: int, _building: Node2D, research_id: String, _duration: float) -> void:
	var army: Dictionary = {}
	for unit: UnitBase in match_scene._player_units[player_id]:
		if is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD and not unit is Villager:
			army[unit.unit_type] = int(army.get(unit.unit_type, 0)) + 1
	research.append({"t": snappedf(GameManager.game_time, 0.1), "player": player_id, "id": research_id, "army": army})


## A visit: soldiers of one seat in the other's town, after 15 s without any.
const TOWN_TILES: float = 14.0
const NEAR_TOWN_TILES: float = 16.0
var _in_town_at: Array[float] = [-INF, -INF]


func _note_visits() -> void:
	var spawns: Array = match_scene.game_map.map_generator.spawn_positions
	for player_id: int in [0, 1]:
		var town: Vector2 = match_scene.game_map.tile_to_world(spawns[1 - player_id])
		var men: Array = match_scene._player_units[player_id].filter(func(unit: Variant) -> bool:
			return is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD and unit.damage > 0.0 and unit.unit_type not in [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT] and UnitBattleSense.tiles_on_ground(unit.global_position - town) <= TOWN_TILES)
		if men.is_empty():
			continue
		if GameManager.game_time - _in_town_at[player_id] > 15.0:
			hooks.log_event("visit", {"player": player_id, "units": men.size()})
		_in_town_at[player_id] = GameManager.game_time


func _sample_float() -> void:
	_note_visits()
	float_samples += 1
	var row: Array = [int(GameManager.game_time)]
	for player_id: int in [0, 1]:
		var living: Array = match_scene._player_units[player_id].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.current_state != UnitBase.State.DEAD and unit.unit_type != UnitData.UnitType.SCOUT)
		var villagers: int = living.filter(func(unit: UnitBase) -> bool: return unit is Villager).size()
		row.append_array([villagers, living.size() - villagers])
	growth.append(row)
	abroad.append([row[0], _count_abroad(0), _count_abroad(1)])
	var inside: Array = [row[0]]
	for player_id: int in [0, 1]:
		for state: int in [UnitBase.State.GARRISONED, UnitBase.State.IDLE]:
			inside.append(match_scene._player_units[player_id].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit is Villager and unit.current_state == state).size())
	sheltered.append(inside)
	if options["trace"] == "1":
		_print_field()
	for player_id: int in [0, 1]:
		var banked: Dictionary = ResourceManager.get_all_resources(player_id)
		var total: int = 0
		for resource: String in banked:
			total += int(banked[resource])
			float_sum[player_id][resource] = int(float_sum[player_id].get(resource, 0)) + int(banked[resource])
		float_sum[player_id]["total"] = int(float_sum[player_id].get("total", 0)) + total
		float_peak[player_id] = maxi(float_peak[player_id], total)


## Soldiers on the other side's half within reach of what they came for.
const ABROAD_REACH: float = 420.0


func _count_abroad(player_id: int) -> int:
	var spawns: Array = match_scene.game_map.map_generator.spawn_positions
	var home: Vector2 = match_scene.game_map.tile_to_world(spawns[player_id])
	var town: Vector2 = match_scene.game_map.tile_to_world(spawns[1 - player_id])
	var goals: Array = match_scene._player_buildings[1 - player_id].filter(func(building: Variant) -> bool: return is_instance_valid(building) and building.state != BuildingBase.State.DESTROYED)
	goals.append_array(match_scene._player_units[1 - player_id].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit is Villager and unit.is_inside_tree() and unit.current_state != UnitBase.State.DEAD))
	return _soldiers(player_id).filter(func(unit: UnitBase) -> bool:
		return unit.global_position.distance_to(town) < unit.global_position.distance_to(home) and goals.any(func(goal: Node2D) -> bool: return goal.global_position.distance_to(unit.global_position) <= ABROAD_REACH)).size()


func _soldiers(player_id: int) -> Array:
	return match_scene._player_units[player_id].filter(func(unit: Variant) -> bool:
		return is_instance_valid(unit) and unit.is_inside_tree() and unit.current_state != UnitBase.State.DEAD and unit.damage > 0.0 and not unit is Villager and unit.unit_type != UnitData.UnitType.SCOUT)


## For the trace: how far from the town of seat 1 the soldiers of both stand, and what its villagers do.
func _print_field() -> void:
	var town: Vector2 = match_scene.game_map.tile_to_world(match_scene.game_map.map_generator.spawn_positions[1])
	var ways: Array = [0, 1].map(func(player_id: int) -> Array:
		var row: Array = _soldiers(player_id).map(func(unit: UnitBase) -> int: return int(unit.global_position.distance_to(town)))
		row.sort()
		return row)
	print("[FIELD] t=%d foe %s | own %s | in/idle %s" % [int(GameManager.game_time), str(ways[0].slice(0, 14)), str(ways[1]), str(sheltered[-1].slice(3))])


func _sample() -> Dictionary:
	var state: Dictionary = hooks.snapshot()
	var site: Dictionary = state.get("sacred_site", {})
	var sample: Dictionary = {"t": int(round(GameManager.game_time)), "players": [],
		"sacred": {"phase": site.get("phase", ""), "owner": site.get("owner", -1), "remaining": snappedf(float(site.get("remaining", 0.0)), 0.1)}}
	for player: Dictionary in state.players:
		var army: Dictionary = (player.units as Dictionary).duplicate()
		army.erase("villager")
		sample.players.append({"villagers": player.villagers, "idle_villagers": player.idle_villagers, "military": army, "age": player.age,
			"pop": player.pop, "pop_cap": player.pop_cap, "resources": player.resources, "gathered": (player.totals.gathered as Dictionary).duplicate(),
			"buildings": player.buildings, "army_trained": match_scene._stats[sample.players.size()]["army_trained"], "hired": match_scene.hire.hired[sample.players.size()],
			"work": _work(sample.players.size())})
	return sample


## Villagers per resource, and how many tiles their work lies from the nearest drop-off.
func _work(player_id: int) -> Dictionary:
	var rows: Dictionary = {}
	var depots: Array = get_tree().get_nodes_in_group("dropoff_buildings").filter(func(depot: Node) -> bool: return depot.player_owner == player_id)
	for unit: UnitBase in match_scene._player_units[player_id]:
		if not is_instance_valid(unit) or not unit is Villager or unit.current_state == UnitBase.State.DEAD:
			continue
		var task: String = (unit as Villager).get_economy_task()
		var row: Array = rows.get_or_add(task, [0, 0.0])
		var place: Vector2 = unit.gather_target.global_position if is_instance_valid(unit.gather_target) else unit.global_position
		var nearest: float = INF
		for depot: Node2D in depots:
			nearest = minf(nearest, WildlifeData.tile_distance(place, depot.global_position))
		row[1] = snappedf((float(row[1]) * int(row[0]) + minf(nearest, 99.0)) / (int(row[0]) + 1), 0.1)
		row[0] = int(row[0]) + 1
	return rows
