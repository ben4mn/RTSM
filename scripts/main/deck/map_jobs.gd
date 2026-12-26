class_name MapJobs
extends DeckHandler
## With nobody picked the map is a list of jobs: tap one, and the right people
## go: those with nothing to do, and when there are none, one from the job with
## the most hands. Far from home nobody goes: a Camp comes first. Undo takes it back. Who was sent is
## never picked by it.

const STRATEGY := preload("res://scripts/managers/strategy_controller.gd")
const SHRINE_PX := 34.0
const SIGN_PX := 8.0
const SHRINE_MEN := 3
## Fewer than three do not go where enemies stand this near to the shrine.
const SHRINE_ENEMY_TILES := 7.0
## The mark in the dark goes when the Scout is this near to it.
const THERE_TILES := 2.0
## A building this large takes two for its repair.
const BIG_TILES := 9
## No repair while an enemy soldier is this near, or a hit fell there lately.
const ATTACK_TILES := 9.0
## After a raid at most so many leave their work for repairs.
const REPAIR_GATHERERS := 3
## Online the people follow a moment after the order.
const PENDING_MSEC := 2500
const HELP_ENEMY := 2
## With soldiers in hand the finger has to be on the thing itself, or this near.
const ON_IT_PX := 14.0
## Farther from your Town Centers and Camps nobody leaves his work for it, and
## soldiers who are sent there march.
const HOME_TILES := 14.0
## Who works this near to a source works there.
const AT_IT_TILES := 3.0
## Idle soldiers come from this far for a boar.
const HUNT_TILES := 24.0
## So long the way there and the fight take about.
const HUNT_MSEC := 15000
## A second tap this soon is a finger that bounced.
const BOUNCE_MSEC := 150
## What the map notes as done so near to the end of a job is that job.
const SAME_MSEC := 50
const DARK_HINT := "Tap the dark: your Scout rides there."
## So near to a button or the small map a finger on the dark may have slipped off it.
const SLIP := 24.0
const SLIP_WORDS := "Near a button. Tap farther out to send your Scout."
## The hint is for the first minute, once the goal has been read.
const HINT_FROM := FieldOrders.GOAL_SECONDS + 2.0
const HINT_UNTIL := 60.0
const HINT_SECONDS := 8.0
const WORK_WORDS: Dictionary[String, Array] = {"wood": ["cuts wood", "cut wood"], "gold": ["mines gold", "mine gold"], "food": ["gathers food", "gather food"],
	WildlifeData.DEER: ["hunts the deer", "hunt the deer"], WildlifeData.SHEEP: ["takes the sheep", "take the sheep"],
	WildlifeData.BOAR: ["carves the boar", "carve the boar"]}

static var _enemies_told: int = 0

## Where the Scout rides, and the order that sent him there.
var mark := GoalMark.new()
var _scout: WeakRef
var _scout_orders: int = 0
var _sent_at: int = 0
var _hint_told: bool = false
## Since when nobody guides the player, in match seconds.
var _free_since: float = 0.0
## Building id -> until when somebody asked to repair it counts as on his way (online).
var _asked: Dictionary[int, int] = {}
## Online: the boar enough soldiers were sent at, and how long that counts.
var _hunted: Dictionary = {}
## Somebody hit the town, and no repair has been offered since.
var _was_raided: bool = false
## The last "nobody can go": {"job", "place", "line"}.
var _refused: Dictionary = {}
## The soldier who stood before the source of the last tap: a double tap means him.
var _before_it: WeakRef
## Whom that tap sent, from `note_orders`, the job they left, "" when idle, its Undo, the
## source and when.
var _sent_there: Dictionary = {}


func ready() -> void:
	main.game_map.selection_mgr.bare_tap = tap
	main.game_map.selection_mgr.job_tap = tap_with_soldiers
	main.game_map.selection_mgr.again_tap = _tap_again
	main.game_map.add_child(mark)


func tick() -> void:
	_follow_scout()
	_tell_dark()
	_offer_repairs()
	_take_back_refusal()


# --- One tap ---

## A tap on the map with nobody picked. `found` is what lies under it as
## SelectionManager._find_under says. False: the tap means what it always meant.
func tap(found: Dictionary, world: Vector2) -> bool:
	var selection: SelectionManager = main.game_map.selection_mgr
	_before_it = null
	_sent_there = {}
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return false
	if found["under"] != TapRules.Under.ENEMY and deck.was_x_here(selection._world_to_screen(world)):
		return true
	if _call_out(world):
		return true
	var army: ArmyOrders = orders.handlers[&"army"]
	var seen: Dictionary = selection.building_seen_at(world) if found["under"] == TapRules.Under.GROUND else {}
	if not seen.is_empty() and army.send_near({"kind": &"march", "place": world, "seen": seen}):
		orders.refresh()
		return true
	# Right after an order only a man or a building of his is meant for certain.
	if selection.let_go_recently() and found["under"] != TapRules.Under.ENEMY:
		return false
	if army.went_just_now() and found["under"] not in [TapRules.Under.OWN_UNIT, TapRules.Under.OWN_BUILDING, TapRules.Under.ENEMY]:
		army.say_nobody(true)
		return true
	var done: bool = _do(found, world, selection)
	if done:
		_end_tap()
	return done


## The bell or the number above a building where villagers hide: they come out and
## work, also in a raid. Soldiers inside stay.
func _call_out(world: Vector2) -> bool:
	for entry: Variant in main._player_buildings[0]:
		if not is_instance_valid(entry) or not entry.has_meta("garrison_badge"):
			continue
		var badge: Garrison.Badge = entry.get_meta("garrison_badge") as Garrison.Badge
		if not is_instance_valid(badge) or not badge.is_at(world, main.game_map.selection_mgr._screen_px_to_world_radius(SIGN_PX)):
			continue
		var out: int = Garrison.request_release(entry)
		if out > 0:
			deck.note("%d villager%s back to work." % [out, " goes" if out == 1 else "s go"])
		elif not NetworkSession.is_client() and not badge.bell:
			return false
		_end_tap()
		return true
	return false


## The same tap in peace with soldiers in hand, right on gold, food, an animal or
## a Farm near home: the job is done as if nobody were picked, and the soldiers
## stay. A tree is ground for them, and where nobody can be sent they march there.
func tap_with_soldiers(world: Vector2) -> bool:
	var selection: SelectionManager = main.game_map.selection_mgr
	_before_it = null
	_sent_there = {}
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return false
	var found: Dictionary = selection._find_under(world, true, TapRules.Picked.NOTHING, null)
	# Beside the house the ground behind the sign is a place to march to.
	if found["under"] == TapRules.Under.OWN_BUILDING and _call_out(world):
		return true
	var job: Node2D = found["node"]
	if job is Villager and _source_behind(job, world, selection) != null:
		job = _source_behind(job, world, selection)
	if job == null:
		job = _nearest_at(world, WildlifeDirector.of(main.game_map).nodes.filter(_is_stray), selection.touch_resource_hit_radius_px)
	if job is WildlifeNode and job.is_fighting() and _is_on(job, world):
		var men: Array = selection.selected.filter(BoarHunt.can_hunt)
		if not men.is_empty() and _send_hunters(job, men):
			# They have their order.
			selection.deselect_all()
			var hunters: Array[Node2D] = []
			hunters.assign(men)
			selection.keep_sent(hunters)
			orders.refresh()
			return true
	var place: bool = job is BuildingBase and job.player_owner == 0 and job.provides_food and job.state == BuildingBase.State.ACTIVE
	if not place and not (job is ResourceNode and job.resource_type in ["food", "gold"] and _is_on(job, world)) or not is_near_home(job.global_position) \
			or WorkerMoves._near_danger(main.game_map.world_to_tile(job.global_position), _moves()._dangers()):
		return false
	var done: bool = false
	if place:
		done = _send_farmer(job)
	elif _is_stray(job):
		done = (_nearest_scout(world) != null or not _idle_near(world).is_empty()) and _fetch(job)
	else:
		done = _work_at(job)
		if not done and job is WildlifeNode:
			selection.told.emit(job)
			done = true
	if done:
		_end_tap()
	return done


## The same place once more, `after` the first tap was done. Quickly on somebody who
## stood before the source it means him, else it is one more villager.
func _tap_again(world: Vector2, after: int) -> bool:
	if absi(main.game_map.selection_mgr._done_msec - int(_sent_there.get("at", 0))) > SAME_MSEC:
		return false  # The tap before was an order for others.
	if after <= SelectionManager.SECOND_TAP_MSEC and _before_it != null:
		_pick_who_stands_there()
		return false
	var source := _sent_there["source"].get_ref() as Node2D if _sent_there.has("source") else null
	if source == null or GameManager.current_state != GameManager.GameState.PLAYING or Time.get_ticks_msec() - int(_sent_there["at"]) < BOUNCE_MSEC:
		return false
	if source is BuildingBase:
		deck.say("One villager works a Farm.")
		return true
	var now: ResourceNode = _source_at(world, main.game_map.selection_mgr)
	if source.remaining <= 0 or source is WildlifeNode and source.is_fighting() or now != null and now.resource_type != source.resource_type:
		return false
	if not _work_at(source) and not _tell_why(source):
		deck.say("%d villagers work there already." % _count_at(source) if _count_at(source) >= WorkFinder.MOST_AT_ONE else "Everybody works on %s already." % source.resource_type)
	_end_tap()
	return true


func _end_tap() -> void:
	_sent_there["undo"] = deck.undo.newest()
	orders.refresh()
	_sent_there["at"] = Time.get_ticks_msec()


func is_near_home(place: Vector2) -> bool:
	return main._player_buildings[0].any(func(entry: Variant) -> bool:
		return is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE and entry.building_type in [BuildingData.BuildingType.TOWN_CENTER, BuildingData.BuildingType.RESOURCE_CAMP] \
			and FieldOrders.tiles_between(entry.global_position, place) <= HOME_TILES)


func _is_on(thing: Node2D, world: Vector2) -> bool:
	return thing.global_position.distance_to(world) <= main.game_map.selection_mgr._screen_px_to_world_radius(ON_IT_PX) \
		or thing._sprite != null and thing._sprite.is_pixel_opaque(thing._sprite.to_local(world))


func _do(found: Dictionary, world: Vector2, selection: SelectionManager) -> bool:
	var node: Node2D = found["node"]
	var under: TapRules.Under = found["under"]
	var away: float = INF if node == null else 0.0 if node is BuildingBase else node.global_position.distance_to(world)
	if node is UnitBase:
		away = selection._unit_figure_distance(node, world)
	# Whoever of yours stands on it hides neither a shrine nor the Sacred Site.
	var guest: bool = under == TapRules.Under.OWN_UNIT and node is UnitBase
	var full: Array = main.game_map.shrines.filter(func(one: Variant) -> bool: return main._battlefield_feedback.is_gift_at(one, world))
	if not full.is_empty() and under != TapRules.Under.ENEMY:
		return _take_shrine(full[0])
	var shrine: Node2D = _nearest_at(world, main.game_map.shrines, SHRINE_PX)
	if shrine != null and (guest and shrine.get_player_id() != 0 or shrine.global_position.distance_to(world) < away):
		return _take_shrine(shrine)
	if guest and main.game_map.sacred_site.get_player_id() != 0 and _nearest_at(world, [main.game_map.sacred_site], SHRINE_PX) != null:
		return _take_site(main.game_map.sacred_site)
	if under == TapRules.Under.ENEMY:
		return _tell_enemy(node)
	if guest and _build().fresh.is_just_placed() and (node is Villager or _walks_past(node, selection)):
		return _move_fresh(world, selection)
	if guest:
		var source: ResourceNode = _source_behind(node, world, selection)
		if source != null:
			# A villager there is part of the work: one more tap is one more villager.
			_before_it = null if node is Villager else weakref(node)
			if not (_build().fresh.move_beside(source) or _work_at(source) or _tell_why(source)):
				selection.told.emit(source)
			return true
	if node is Villager:
		# At his tree the finger may mean the tree.
		var resource := selection._get_resource_at(world, true) as ResourceNode
		return resource != null and resource.global_position.distance_to(world) < away and (_build().fresh.move_beside(resource) or _work_at(resource))
	var sheep: Node2D = _nearest_at(world, WildlifeDirector.of(main.game_map).nodes.filter(_is_stray), selection.touch_resource_hit_radius_px)
	if sheep != null and sheep.global_position.distance_to(world) < away:
		return _fetch(sheep)
	if node is ResourceNode:
		return _build().fresh.move_beside(node) or _work_at(node) or _tell_why(node)
	match under:
		TapRules.Under.OWN_BUILDING:
			if _build().fresh.is_it(node):
				return true
			return _send_builder(node) or _send_farmer(node)  # Else its bar opens as always.
		TapRules.Under.SITE:
			return _take_site(node)
		TapRules.Under.GROUND:
			var site: Node2D = _nearest_at(world, [main.game_map.sacred_site], selection.touch_building_hit_radius_px)
			if site != null:
				return _take_site(site)
			# The edge of its picture is the gold, too. Trees stand high.
			var source: ResourceNode = null if _build().fresh.is_open() else _source_at(world, selection)
			if source != null and source.resource_type != "wood":
				return _work_at(source) or _tell_why(source)
			return _build().fresh.move_to(world) or source == null and _build().fresh.move_tower(world) or _ride_into_dark(world)
	return false


## The next tap means "there instead", whoever stands under the finger.
func _move_fresh(world: Vector2, selection: SelectionManager) -> bool:
	var fresh: FreshSite = _build().fresh
	if fresh.stands_at(world):
		return true
	var source := selection._get_resource_at(world, true) as ResourceNode
	return source != null and (fresh.move_beside(source) or _work_at(source)) or fresh.move_to(world)


## The source on whose picture the finger lies, when `man` before it only works
## there or walks past, or the finger is beside him, or null: then it means him.
func _source_behind(man: UnitBase, world: Vector2, selection: SelectionManager) -> ResourceNode:
	var source: ResourceNode = _source_at(world, selection)
	if source == null:
		return null
	if man is Villager and man.get_economy_task() == source.resource_type and FieldOrders.tiles_between(man.global_position, source.global_position) <= AT_IT_TILES:
		return source
	var on_him: bool = selection._is_touch_on_unit_body(man, world)
	if source.resource_type == "wood":
		# Woods are large: a soldier who is hit himself is meant there.
		return source if _walks_past(man, selection) and (man is Villager or not on_him) else null
	return source if _walks_past(man, selection) or not on_him and selection.is_peace() else null


func _walks_past(man: UnitBase, selection: SelectionManager) -> bool:
	return man.current_state == UnitBase.State.MOVING and (man is Villager or selection.is_peace())


func _source_at(world: Vector2, selection: SelectionManager) -> ResourceNode:
	var best := selection._get_resource_at(world, true) as ResourceNode
	if best != null and _is_on(best, world):
		return best
	best = null
	for entry: Node in main.get_tree().get_nodes_in_group("resources"):
		var source := entry as ResourceNode
		if source != null and _is_on(source, world) and selection._is_resource_target_valid_for_local_player(source) \
				and (best == null or source.global_position.distance_squared_to(world) < best.global_position.distance_squared_to(world)):
			best = source
	return best


func _pick_who_stands_there() -> void:
	var man := _before_it.get_ref() as UnitBase if _before_it != null else null
	_before_it = null
	if man != null and man.is_inside_tree() and man.current_state != UnitBase.State.DEAD:
		# He was meant from the start: nobody leaves his work for it.
		if _sent_there.has("entries") and is_same(_sent_there["undo"], deck.undo.newest()):
			_moves().take_back(_sent_there["entries"], _sent_there["from"])
			_sent_there = {}
		main.game_map.selection_mgr.select_single(man)
		orders.refresh()


## At every next House of his the hand is empty again: the soldiers who are there
## take it. Nobody there: how it is done.
func _tell_enemy(enemy: Node2D) -> bool:
	if (orders.handlers[&"army"] as ArmyOrders).send_near({"kind": &"attack", "place": enemy.global_position, "node": enemy}):
		return true
	if _enemies_told >= HELP_ENEMY:
		return false
	_enemies_told += 1
	deck.say("Enemy %s. Tap Army, then %s." % [enemy.get_unit_type(), "him"] if enemy is UnitBase else "Enemy %s. Tap Army, then tap it." % enemy.building_name)
	return true


# --- The Scout ---

## The dark goes on behind the edge of the map and looks the same there: a tap
## on it means the nearest place inside. A finger that slipped off a button, or came too
## late for one, sends nobody.
func _ride_into_dark(world: Vector2) -> bool:
	var map: Node2D = main.game_map
	var tile: Vector2i = map.world_to_tile(world)
	var inside: Vector2i = map.clamp_tile_to_map(tile)
	if map.fog_of_war.is_explored(inside):
		if tile != inside:
			deck.say("The map ends there.")
		return tile != inside
	var at: Vector2 = main.get_viewport().get_canvas_transform() * world
	if deck.was_card_at(at):
		return true
	if deck.is_beside_card(at, SLIP):
		deck.say(SLIP_WORDS)
		return true
	var scout: UnitBase = _nearest_scout(world)
	if scout == null:
		_say_no_scout()
		return true
	if _send_scout(scout, inside, "The Scout is on his way.") and not GameManager.scout_hint_done:
		GameManager.scout_hint_done = true
		GameManager.save_preferences()
	return true


func _nearest_scout(world: Vector2) -> UnitBase:
	var nearest: UnitBase = null
	for unit: Variant in main._player_units[0]:
		if is_instance_valid(unit) and unit.unit_type == UnitData.UnitType.SCOUT and unit.is_inside_tree() and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] \
				and (nearest == null or unit.global_position.distance_squared_to(world) < nearest.global_position.distance_squared_to(world)):
			nearest = unit
	return nearest


func _send_scout(scout: UnitBase, tile: Vector2i, news: String) -> bool:
	if not _march([scout], tile, false, "Scout", &"jobs:scout", "scout"):
		return false
	_scout = weakref(scout)
	_scout_orders = scout.orders_given
	_sent_at = Time.get_ticks_msec()
	mark.global_position = main.game_map.tile_to_world(tile)
	mark.show()
	deck.note(news)
	return true


## The mark stays until he is there, stands, or has another order.
func _follow_scout() -> void:
	if not mark.visible:
		return
	var scout := _scout.get_ref() as UnitBase
	mark.visible = scout != null and scout.current_state != UnitBase.State.DEAD and scout.orders_given == _scout_orders \
		and FieldOrders.tiles_between(scout.global_position, mark.global_position) > THERE_TILES \
		and (scout.current_state == UnitBase.State.MOVING or NetworkSession.is_client() and Time.get_ticks_msec() - _sent_at < PENDING_MSEC)


## The bar of a Town Center shows the card that trains one.
func _say_no_scout() -> void:
	var town: BuildingBase = null
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE and UnitData.UnitType.SCOUT in entry.trainable_units:
			var queue := entry.get_production_queue() as ProductionQueue
			if queue != null and UnitData.UnitType.SCOUT in queue.queue:
				deck.say("A Scout is in training.")
				return
			town = entry if town == null else town
	if main._player_units[0].any(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit.unit_type == UnitData.UnitType.SCOUT and unit.current_state == UnitBase.State.GARRISONED):
		deck.say("Your Scout is inside. Call him out.")
		return
	if town != null:
		main.game_map.selection_mgr.select_single(town)
	deck.say("No Scout. A Town Center trains one.")


## Once in a match, and never again after he has done it.
func _tell_dark() -> void:
	if _hint_told or GameManager.scout_hint_done:
		return
	if (orders.handlers[&"start"] as GuidedStart).is_guiding():
		_free_since = GameManager.game_time
		return
	var gone: float = GameManager.game_time - _free_since
	if gone > HINT_UNTIL:
		_hint_told = true
	elif gone >= HINT_FROM and not deck.is_saying() and deck.bar_name == &"" and main.game_map.selection_mgr.selected.is_empty() \
			and deck.snapshot.get("start", {}).get("text", "") == "" and not deck.snapshot.get("fighting", false) and _nearest_scout(Vector2.ZERO) != null:
		_hint_told = true
		deck.say(DARK_HINT, HINT_SECONDS)


# --- Villagers ---

func _work_at(source: ResourceNode) -> bool:
	var animal := source as WildlifeNode
	if not is_near_home(source.global_position) and not _build().sites.has_drop_off(main.game_map.world_to_tile(source.global_position), source.resource_type, FreshSite.SERVED_TILES):
		_build().ask_camp_at(source)
		deck.say("Too far from home. Build a Camp there first.")
		return true
	if animal != null and animal.is_fighting():
		return _hunt(animal)
	var map: Node2D = main.game_map
	var seen: Dictionary = {}
	if not map.is_resource_target_visible_to_player(source, 0):
		seen = map.fog_memory.nearest_remembered_resource(source.resource_type, source.global_position, 0)
		if NetworkSession.is_client() or seen.get("tile", Vector2i.MAX) != map.world_to_tile(source.global_position):
			return false
	var room: int = maxi(0, WorkFinder.MOST_AT_ONE - _count_at(source))
	var workers: Array[Villager] = _idle_near(source.global_position).slice(0, room)
	var spared: Dictionary = {}
	if workers.is_empty() and room > 0:
		spared = _spare(source.resource_type, source.global_position, workers)
	if workers.is_empty():
		return false
	if WorkerMoves._near_danger(map.world_to_tile(source.global_position), _moves()._dangers()):
		deck.say("Enemies are too near. Nobody goes there.")
		return true
	_send_gatherers(source, workers, "hunt" if animal != null else "gather", {"wid": animal.wildlife_id} if animal != null else NetworkSession.target_payload(source),
		seen, WORK_WORDS[animal.kind if animal != null else source.resource_type], spared)
	return true


## Nobody went though there was room and nobody can be spared: why.
func _tell_why(source: ResourceNode) -> bool:
	if _count_at(source) >= WorkFinder.MOST_AT_ONE or _moves().villagers().all(func(worker: Villager) -> bool: return worker.get_economy_task() == source.resource_type) \
			or _has_somebody(source.resource_type, source.global_position):
		return false
	_refused = {"job": source.resource_type, "place": source.global_position, "line": _build()._nobody()}
	deck.say(_refused["line"])
	return true


func _has_somebody(job: String, place: Vector2) -> bool:
	return not _idle_near(place).is_empty() or not _moves().spare(job, place).is_empty()


## A new villager came out meanwhile: the numbers above say that one can go, so the
## line no longer says that nobody can.
func _take_back_refusal() -> void:
	if _refused.is_empty():
		return
	if deck.line_shown() != _refused["line"]:
		_refused = {}
	elif _has_somebody(_refused["job"], _refused["place"]):
		_refused = {}
		deck.say("", 0.0)


## Up to three idle soldiers, else as many villagers as win cleanly.
func _hunt(boar: WildlifeNode) -> bool:
	var place: Vector2 = boar.global_position
	if WorkerMoves._near_danger(main.game_map.world_to_tile(place), _moves()._dangers()):
		deck.say("Enemies are too near. Nobody goes there.")
		return true
	if WildlifeDirector.of(main.game_map).hunt.after(boar, 0) >= BoarHunt.PARTY or _hunted.get("wid", -1) == boar.wildlife_id and Time.get_ticks_msec() < _hunted["until"]:
		deck.say("Your soldiers hunt it already.")
		return true
	var free: Array = _picker().census()["free"]
	var hunt: BoarHunt = WildlifeDirector.of(main.game_map).hunt
	var men: Array = (_idle_men(free) + free.filter(func(unit: UnitBase) -> bool: return hunt.is_walking_back(unit) and unit.queued_orders.is_empty())).filter(func(unit: UnitBase) -> bool:
		return BoarHunt.can_hunt(unit) and FieldOrders.tiles_between(unit.global_position, place) <= HUNT_TILES)
	if not men.is_empty():
		men.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(place) < b.global_position.distance_squared_to(place))
		return _send_hunters(boar, men.slice(0, BoarHunt.PARTY))
	var party: Array[Villager] = []
	for group: Array in _build()._free_villagers():
		party.append_array(_build()._nearest_able(group, place, Vector2i.ONE, WildlifeData.BOAR_SAFE_VILLAGERS - party.size()))
		if party.size() >= WildlifeData.BOAR_SAFE_VILLAGERS:
			break
	if party.size() < WildlifeData.BOAR_SAFE_VILLAGERS:
		deck.say("A boar takes 3 soldiers or 4 villagers.")
	elif _send_gatherers(boar, party, "hunt", {"wid": boar.wildlife_id}, {}, ["", ""]):
		deck.note("%d villagers hunt the boar." % party.size())
	return true


func _send_hunters(boar: WildlifeNode, men: Array) -> bool:
	var before: Array[Dictionary] = _note_places(men)
	if NetworkSession.is_client():
		if not main._dispatch_network_units("hunt", {"wid": boar.wildlife_id}, men):
			deck.say(DeckWords.NOT_SENT)
			return true
		if men.size() >= BoarHunt.PARTY:
			_hunted = {"wid": boar.wildlife_id, "until": Time.get_ticks_msec() + HUNT_MSEC}
	elif WildlifeDirector.of(main.game_map).hunt.send(men, boar) == 0:
		return false
	else:
		_push_walk_back(before, "%d to boar" % men.size(), &"")
	VoiceLines.went(men, TapRules.Order.MARCH)
	VFX.gather_indicator(main.get_tree(), boar.global_position)
	_note("boar", men)
	deck.note("%s %s the boar." % [_name(men), "hunts" if men.size() == 1 else "hunt"])
	return true


## Nobody is idle: puts the one who can best leave his work for it into `workers`.
func _spare(job: String, place: Vector2, workers: Array[Villager]) -> Dictionary:
	var spared: Dictionary = _moves().spare(job, place)
	if not spared.is_empty():
		workers.append(spared["worker"])
	return spared


## `op` and `payload` are the order as a server takes it, `seen` what is
## remembered of a place in the fog, `spared` who left his work for it.
func _send_gatherers(source: Node2D, workers: Array[Villager], op: String, payload: Dictionary, seen: Dictionary, words: Array, spared: Dictionary = {}) -> bool:
	var sent: Array[Villager] = workers
	var before: Array[Dictionary] = []
	if NetworkSession.is_client():
		if not main._dispatch_network_units(op, payload, workers):
			deck.say(DeckWords.NOT_SENT)
			return false
		if spared.is_empty():
			_moves().note_sent(workers, source.get_resource_type())
	else:
		before = _moves().note_orders(workers)
		sent = workers.filter(func(worker: Villager) -> bool:
			return worker.command_gather(source) if seen.is_empty() else worker.command_gather_last_observed(source.get_resource_type(), seen["position"], seen["id"], false))
		if sent.is_empty():
			deck.say("No villager can get there")
			return false
		before = before.filter(func(entry: Dictionary) -> bool: return entry["worker"].get_ref() in sent)
		main._supersede_worker_orders(0, sent)
		_moves().seal_orders(before)
		_sent_there = {"entries": before, "from": spared.get("source", "")}
		if spared.is_empty():
			deck.undo.push("%d to %s" % [sent.size(), source.get_resource_type().capitalize()], UndoStack.SECONDS, _moves().send_back.bind(before))
	_sent_there["source"] = weakref(source)
	VFX.gather_indicator(main.get_tree(), source.global_position)
	VoiceLines.sent(source.get_resource_type())
	_note(source.get_resource_type(), sent)
	if not spared.is_empty():
		deck.say(_moves().note_spare(source.get_resource_type(), spared, before))
		return true
	deck.note("1 idle villager %s." % words[0] if sent.size() == 1 else "%d idle villagers %s." % [sent.size(), words[1]])
	return true


func _is_stray(animal: Variant) -> bool:
	return is_instance_valid(animal) and animal is WildlifeNode and animal.kind == WildlifeData.SHEEP and animal.is_alive() and animal.owner_id < 0 and animal.visible


## Whoever comes near a stray sheep makes it his, and it walks home by itself.
func _fetch(sheep: WildlifeNode) -> bool:
	var tile: Vector2i = main.game_map.world_to_tile(sheep.global_position)
	var scout: UnitBase = _nearest_scout(sheep.global_position)
	if scout != null:
		_send_scout(scout, tile, "The Scout fetches the sheep.")
		return true
	var idle: Array[Villager] = _idle_near(sheep.global_position).slice(0, 1)
	if idle.is_empty():
		deck.say("A stray sheep. Send somebody to it.")
	elif _march(idle, tile, false, "1 to sheep", &"", "sheep"):
		deck.note("1 idle villager fetches the sheep.")
	return true


## For Food when nothing else is left: a stray sheep in sight near home, if somebody
## is free to fetch it.
func fetch_sheep() -> bool:
	for sheep: Node2D in WildlifeDirector.of(main.game_map).nodes.filter(_is_stray):
		if is_near_home(sheep.global_position) and (_nearest_scout(sheep.global_position) != null or not _idle_near(sheep.global_position).is_empty()):
			return _fetch(sheep)
	return false


func _idle_near(place: Vector2) -> Array[Villager]:
	var idle: Array[Villager] = _moves().villagers().filter(func(worker: Villager) -> bool:
		return STRATEGY._worker_source(worker) == "idle" and BuildOrders._can_work(worker) and not BuildOrders._is_building(worker) and not _moves().is_sent(worker))
	idle.sort_custom(func(a: Villager, b: Villager) -> bool: return a.global_position.distance_squared_to(place) < b.global_position.distance_squared_to(place))
	return idle


## How many work there already. A guest is not told, he sees them stand there.
func _count_at(source: Node2D) -> int:
	return _moves().villagers().filter(func(worker: Villager) -> bool:
		if NetworkSession.is_client():
			return worker.get_economy_task() == source.get_resource_type() and FieldOrders.tiles_between(worker.global_position, source.global_position) <= 1.5
		return worker.has_active_gather_order() and worker.gather_target == source).size()


## False: somebody builds there, or nobody can, and its bar opens.
func _send_builder(building: BuildingBase) -> bool:
	if building.player_owner != 0 or building.state != BuildingBase.State.CONSTRUCTING or _build()._is_waiting(building):
		return false
	if not FoundationRescue.needs_builder(building):
		return not NetworkSession.is_client() and _call_builder_back(building)
	if not _build().send_builder(building):
		return false
	MatchDiary.note("map job build")
	deck.note("1 villager builds the %s." % DeckWords.building(building.building_type))
	return true


## Its builder ran from enemies and waits somewhere: he goes back to it now.
func _call_builder_back(site: BuildingBase) -> bool:
	var crew: Array[Villager] = _moves().villagers().filter(func(worker: Villager) -> bool: return worker.has_active_build_order() and worker.build_target == site)
	if crew.is_empty() or not crew.all(func(worker: Villager) -> bool: return worker.is_auto_recovering()):
		return false
	if WorkerMoves._near_danger(main.game_map.world_to_tile(site.global_position), _moves()._dangers()):
		deck.say("Enemies are too near. Nobody goes there.")
		return false
	MatchDiary.note("map job build")
	for worker: Villager in crew:
		worker.command_build(site)
	main._supersede_worker_orders(0, crew)
	VoiceLines.sent("build")
	deck.say("The builder goes back to it.")
	return true


## A Farm nobody works on gets the nearest idle villager, else one from another job.
func _send_farmer(farm: BuildingBase) -> bool:
	if farm.player_owner != 0 or not farm.provides_food or farm.state != BuildingBase.State.ACTIVE or not farm.is_available_to_worker() or _count_at(farm) > 0:
		return false
	var worker: Array[Villager] = _idle_near(farm.global_position).slice(0, 1)
	var spared: Dictionary = _spare("food", farm.global_position, worker) if worker.is_empty() else {}
	if worker.is_empty() or WorkerMoves._near_danger(main.game_map.world_to_tile(farm.global_position), _moves()._dangers()):
		return false
	_send_gatherers(farm, worker, "gather", NetworkSession.target_payload(farm), {}, ["works the Farm", "work the Farm"], spared)
	return true


# --- Repairs ---

## What the Repair card of a building says, or {} without one:
## {"note", "why": why nobody goes, "" when somebody can}.
func repair_offer(building: BuildingBase) -> Dictionary:
	if building.player_owner != 0 or not Garrison.needs_repair(building) or _is_under_attack(building):
		return {}
	if _is_attended(building):
		return {"note": "At work", "why": "They repair it already." if ResourceManager.get_resource(0, "wood") > 0 else "Repairs need wood."}
	if Garrison.is_town_ringing(main._player_buildings[0]):
		return {"note": "Send", "why": "The bell rings. Villagers stay inside."}
	if ResourceManager.get_resource(0, "wood") <= 0:
		return {"note": "Send", "why": "Repairs need wood."}
	return {"note": "Send", "why": "" if _build()._has_free_villager() else _build()._nobody()}


## The Repair card: one villager, two for a large building.
func repair(building: BuildingBase) -> void:
	var offer: Dictionary = repair_offer(building)
	if offer.is_empty():
		return
	if offer["why"] != "":
		deck.say(offer["why"])
		return
	var entries: Array[Dictionary] = []
	var count: int = _send_repair(building, 2 if building.footprint.x * building.footprint.y >= BIG_TILES else 1, REPAIR_GATHERERS, entries)
	if count == 0:
		deck.say(_nobody_went())
		return
	_keep_repair(entries, count)
	deck.note("%s for %d wood." % ["1 villager repairs it" if count == 1 else "%d villagers repair it" % count, ceili((building.max_hp - building.hp) / Garrison.REPAIR_HP_PER_WOOD)])


## Everything damaged at home, the worst first, one villager each.
func repair_all() -> void:
	var damaged: Array[BuildingBase] = _damaged()
	var wanted: int = damaged.size()
	var reason: String = "" if damaged.is_empty() else repair_offer(damaged[0]).get("why", "")
	if damaged.is_empty() or reason != "":
		deck.say(reason if reason != "" else "Nothing to repair now.")
		return
	var entries: Array[Dictionary] = []
	var sent: int = 0
	var gatherers: int = REPAIR_GATHERERS
	for building: BuildingBase in damaged:
		var idle: int = _idle_near(building.global_position).size()
		var gone: int = _send_repair(building, 1, gatherers, entries)
		sent += gone
		if idle == 0:
			gatherers -= gone
	if sent == 0:
		deck.say(_nobody_went())
		return
	_keep_repair(entries, sent)
	_forget_offer()
	var who: String = "1 villager repairs" if sent == 1 else "%d villagers repair" % sent
	deck.say("%s. The other %d wait." % [who, wanted - sent] if sent < wanted - 1 else "%s. One building waits." % who if sent < wanted else "%s." % who)


## Sends up to `count`, idle ones first and at most `gatherers` from their work.
func _send_repair(building: BuildingBase, count: int, gatherers: int, entries: Array[Dictionary]) -> int:
	var groups: Array[Array] = _build()._free_villagers()
	var crew: Array[Villager] = []
	for index: int in groups.size():
		var most: int = count - crew.size() if index == 0 else mini(count - crew.size(), gatherers)
		if most > 0:
			var able: Array[Villager] = _build()._nearest_able(groups[index], building.global_position, building.footprint, most)
			crew.append_array(able)
			gatherers -= able.size() if index > 0 else 0
	if crew.is_empty():
		return 0
	if NetworkSession.is_client():
		if not main._dispatch_network_units("build", NetworkSession.target_payload(building), crew):
			return 0
	else:
		var before: Array[Dictionary] = _moves().note_orders(crew)
		if Garrison.order_repair(crew, building) == 0:
			return 0
		main._supersede_worker_orders(0, crew)
		_moves().seal_orders(before)
		entries.append_array(before)
	_asked[building.get_instance_id()] = Time.get_ticks_msec() + PENDING_MSEC
	return crew.size()


func _nobody_went() -> String:
	return DeckWords.NOT_SENT if NetworkSession.is_client() and NetworkSession.state != "playing" else "No villager can get there"


func _keep_repair(entries: Array[Dictionary], count: int) -> void:
	VoiceLines.sent("repair")
	MatchDiary.note("repair %d villagers" % count)
	if not entries.is_empty():
		deck.undo.push("Repair", UndoStack.SECONDS, func() -> bool: return _moves().put_back(WorkerMoves.still_ours(entries)))


func _is_attended(building: BuildingBase) -> bool:
	if Garrison.is_being_repaired(building):
		return true
	if NetworkSession.is_client():
		return Time.get_ticks_msec() < _asked.get(building.get_instance_id(), 0)
	return _moves().villagers().any(func(worker: Villager) -> bool: return worker.has_active_build_order() and worker.build_target == building)


func _is_under_attack(building: BuildingBase) -> bool:
	var field: FieldOrders = orders.handlers[&"field"]
	var place: Vector2 = Garrison.footprint_center(building)
	return field._hits.any(func(hit: Dictionary) -> bool: return FieldOrders.tiles_between(hit["place"], place) <= ATTACK_TILES) \
		or field.armed_enemies().any(func(enemy: UnitBase) -> bool: return enemy.unit_type != UnitData.UnitType.SCOUT and FieldOrders.tiles_between(enemy.global_position, place) <= ATTACK_TILES)


## Damaged, and nobody is at it: the worst first.
func _damaged() -> Array[BuildingBase]:
	var damaged: Array[BuildingBase] = []
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and Garrison.needs_repair(entry) and not _is_attended(entry):
			damaged.append(entry)
	damaged.sort_custom(func(a: BuildingBase, b: BuildingBase) -> bool: return float(a.hp) / a.max_hp < float(b.hp) / b.max_hp)
	return damaged


## After a raid, once: what it broke, and a tap mends it.
func _offer_repairs() -> void:
	var field: FieldOrders = orders.handlers[&"field"]
	if field._hits.any(func(hit: Dictionary) -> bool: return hit["struck"]):
		if not _was_raided:
			_was_raided = true
			_forget_offer()
		return
	if not _was_raided or not field._hits.is_empty() or deck.snapshot.get("fighting", false):
		return
	_was_raided = false
	var damaged: Array[BuildingBase] = _damaged()
	if not damaged.is_empty() and not damaged.any(_is_under_attack):
		field.notices.offer(_repair_text(damaged.size()), "repair", NoticeRules.OTHER, "Tap: repair", repair_all)


## The notice that offers repairs goes: they are on their way, or the next raid is here.
func _forget_offer() -> void:
	for count: int in range(1, 100):
		(orders.handlers[&"field"] as FieldOrders).notices.forget(_repair_text(count))


static func _repair_text(count: int) -> String:
	return "1 building is damaged" if count == 1 else "%d buildings are damaged" % count


# --- Soldiers ---

func _take_shrine(shrine: Node2D) -> bool:
	if shrine.get_player_id() == 0 and shrine.fill < 1.0:
		deck.say("%d %s here in %d s." % [ShrineBonus.GIFT, ShrineBonus.prize_of(shrine, 0), ceili(ShrineBonus.seconds_until_full(shrine))])
		return true
	if _is_somebody_coming(shrine):
		deck.say("Your soldiers are on their way.")
		return true
	var place: Vector2 = shrine.global_position
	var men: Array = _idle_men(_picker().census()["free"])
	men.sort_custom(func(a: UnitBase, b: UnitBase) -> bool: return a.global_position.distance_squared_to(place) < b.global_position.distance_squared_to(place))
	men = men.slice(0, SHRINE_MEN)
	var guarded: bool = (orders.handlers[&"field"] as FieldOrders).armed_enemies().any(func(enemy: UnitBase) -> bool: return FieldOrders.tiles_between(enemy.global_position, place) <= SHRINE_ENEMY_TILES)
	if men.is_empty() or guarded and men.size() < SHRINE_MEN:
		deck.say("%d %s, nobody free." % [ShrineBonus.GIFT, ShrineBonus.prize_of(shrine, 0)] if shrine.fill >= 1.0 and not guarded else "Send 3 soldiers to take it.")
	elif _march(men, main.game_map.world_to_tile(place), true, "%d to shrine" % men.size(), &"", "shrine"):
		deck.note("%s %s the shrine." % [_name(men), "takes" if men.size() == 1 else "take"])
	return true


## All who stand idle in the group with the most of them. One man alone would only
## be killed there.
func _take_site(site: Node2D) -> bool:
	if site.victory_wake_remaining() > 0.0:
		deck.say("Sacred Site. It opens in %s." % SacredChip.clock(site.victory_wake_remaining()))
		return true
	if site.get_player_id() == 0:
		return false
	if _is_somebody_coming(site):
		deck.say("Your soldiers are on their way.")
		return true
	var who: Dictionary = _picker().census()
	if who["free"].is_empty():
		return false
	var men: Array = []
	for group: Dictionary in who["groups"]:
		var idle: Array = _idle_men(group["men"].filter(func(unit: UnitBase) -> bool: return unit in who["free"]))
		men = idle if idle.size() > men.size() else men
	if men.size() < SHRINE_MEN:
		deck.say("Tap Army, then the Sacred Site.")
	elif _march(men, main.game_map.world_to_tile(site.global_position), true, "%d to Site" % men.size(), &"", "site"):
		deck.note("%s march to the Sacred Site." % _name(men))
	return true


## Nobody who guards a shrine of yours either.
func _idle_men(units: Array) -> Array:
	return units.filter(func(unit: UnitBase) -> bool:
		return unit.current_state == UnitBase.State.IDLE and unit.queued_orders.is_empty() and not main.game_map.shrines.any(func(shrine: Node2D) -> bool:
			return shrine.get_player_id() == 0 and unit.global_position.distance_to(shrine.global_position) <= shrine.get_capture_radius_world()))


func _is_somebody_coming(site: Node2D) -> bool:
	return main._player_units[0].any(func(unit: Variant) -> bool:
		return _picker().is_fighter(unit) and unit.current_state == UnitBase.State.MOVING and unit.move_target.distance_to(site.global_position) <= site.get_capture_radius_world())


static func _name(men: Array) -> String:
	var type: int = men[0].unit_type
	return ArmyPicker.name_of(type, men.size()) if men.all(func(unit: UnitBase) -> bool: return unit.unit_type == type) else "%d soldiers" % men.size()


# --- Inside ---

## The nearest of these under the finger, if the player sees it: the Sacred Site
## shows through the dark. The map itself finds neither shrines, nor stray
## sheep, nor the site in the fog.
func _nearest_at(world: Vector2, places: Array, px: float) -> Node2D:
	var reach: float = main.game_map.selection_mgr._screen_px_to_world_radius(px)
	var nearest: Node2D = null
	for place: Variant in places:
		if not is_instance_valid(place) or place != main.game_map.sacred_site and not main.game_map.fog_of_war.is_explored(main.game_map.world_to_tile(place.global_position)):
			continue
		var away: float = place.global_position.distance_to(world)
		if away <= reach:
			reach = away
			nearest = place
	return nearest


## `fighting`: they fight whom they meet on the way. Undo sends each one back
## to where he stood, or on to where he went. Online there is none. `job`: for the
## diary. False: the order did not go out, and he was told.
func _march(units: Array, tile: Vector2i, fighting: bool, label: String, key: StringName, job: String) -> bool:
	var before: Array[Dictionary] = _note_places(units)
	if main._dispatch_unit_movement(units, tile, false, false, fighting) == 0:
		deck.say(DeckWords.NOT_SENT)
		return false
	VoiceLines.went(units, TapRules.Order.MARCH if fighting else TapRules.Order.WALK)
	_note(job, units)
	if not NetworkSession.is_client():
		_push_walk_back(before, label, key)
	return true


func _note_places(units: Array) -> Array[Dictionary]:
	var before: Array[Dictionary] = []
	for unit: UnitBase in units:
		before.append({"unit": weakref(unit), "place": unit.move_target if unit.current_state == UnitBase.State.MOVING else unit.global_position})
	return before


func _push_walk_back(before: Array[Dictionary], label: String, key: StringName) -> void:
	for entry: Dictionary in before:
		entry["orders"] = entry["unit"].get_ref().orders_given
	deck.undo.push(label, UndoStack.SECONDS, _walk_back.bind(before), key)


## Somebody has his order: the next tap on the ground moves no building.
func _note(job: String, units: Array) -> void:
	_build().fresh.forget()
	MatchDiary.note("map job " + job if job == "scout" else "map job %s %d %s" % [job, units.size(), "villagers" if units[0] is Villager else "soldiers"])


func _walk_back(before: Array[Dictionary]) -> bool:
	var went: bool = false
	for entry: Dictionary in before:
		var unit := entry["unit"].get_ref() as UnitBase
		if unit != null and unit.current_state != UnitBase.State.DEAD and unit.orders_given == entry["orders"]:
			unit.command_move(entry["place"])
			went = true
	return went


func _picker() -> ArmyPicker:
	return (orders.handlers[&"army"] as ArmyOrders).picker


func _build() -> BuildOrders:
	return orders.handlers[&"build"]


func _moves() -> WorkerMoves:
	return _build()._moves()


## A small ring over the dark, of one size at every zoom.
class GoalMark extends Node2D:
	const PX := 13.0

	func _init() -> void:
		z_index = 79
		hide()

	func _process(_delta: float) -> void:
		if visible:
			queue_redraw()

	func _draw() -> void:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5) / maxf(0.1, get_canvas_transform().get_scale().x))
		draw_circle(Vector2.ZERO, PX * 0.35, OrderMarks.MARCH)
		draw_arc(Vector2.ZERO, PX, 0.0, TAU, 32, OrderMarks.MARCH, 3.0, true)
