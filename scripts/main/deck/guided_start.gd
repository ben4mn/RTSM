class_name GuidedStart
extends DeckHandler
## The first match: one sentence and one glowing target at a time, `start:*`.
## A step is over as soon as the thing is done, however it was done, and one
## tap on Skip ends them all. Nothing else is ever held back. Running away is
## told once, over any step, when a fight goes badly. Afterwards it tells the
## five FirstLessons. Solo matches only.

## Saved as numbers in main._guided_stage: the first five keep their values.
## TRAIN_SCOUT and MOVE_MILITARY are only found in old saves.
enum Stage { GATHER_FOOD, BUILD_HOUSE, TRAIN_SCOUT, MOVE_MILITARY, FREE_PLAY,
	SEND_TO_WOOD, BUILD_BARRACKS, TRAIN_WARRIORS, TAKE_SHRINE, PULL_BACK, HOW_TO_WIN }

const NEXT: Dictionary[int, int] = {
	Stage.GATHER_FOOD: Stage.BUILD_HOUSE, Stage.BUILD_HOUSE: Stage.SEND_TO_WOOD, Stage.TRAIN_SCOUT: Stage.SEND_TO_WOOD,
	Stage.MOVE_MILITARY: Stage.SEND_TO_WOOD, Stage.SEND_TO_WOOD: Stage.BUILD_BARRACKS, Stage.BUILD_BARRACKS: Stage.TRAIN_WARRIORS,
	Stage.TRAIN_WARRIORS: Stage.TAKE_SHRINE, Stage.TAKE_SHRINE: Stage.PULL_BACK, Stage.PULL_BACK: Stage.HOW_TO_WIN, Stage.HOW_TO_WIN: Stage.FREE_PLAY,
}
const SECTION := "first_steps"
const GOAL := "To win, destroy their last Town Center or hold the Sacred Site."
const NEW_VILLAGERS := 2
const CUTTERS := 2
## As many go when the wood for the Barracks was spent on something else.
const MORE_CUTTERS := 4
const SOLDIERS := 3
## The goal, as the first sentence of the match.
const GOAL_SECONDS := 4.0
## Quiet between the first march and the last sentence, in match seconds.
const GOAL_PAUSE := 20.0
## Running away, among GameManager.lessons_left while nobody needed it.
const RUN := "run"
## So few have no business under the arrows of a town.
const SMALL_GROUP := 8
## The way back is told while the first march lasts.
const MARCH_SECONDS := 40.0
## A fight goes badly when those in view have less than this of their health.
const BAD_HEALTH := 0.5
## How long a sentence stays that asks for nothing, or that nobody follows.
const READ_SECONDS := 12.0
const SITE_SECONDS := 2.0
const GLIDE_SECONDS := 0.6
## The place to pull back to lies this far behind the men.
const BEHIND_TILES := 5.0
## A soldier on his way to a place this near to a shrine goes there, in tiles.
const SHRINE_TILES := 3.5
## Between two lessons, and between two looks for the next one.
const LESSON_PAUSE := 20.0
const LESSON_LOOK := 1.0
const POPS: Array[StringName] = [&"army:all", &"field:sacred", &"train:meet"]

var beacon := MapBeacon.new()

var _text: String = ""
var _target: StringName = &""
## Villagers, with those in training, that end the first step. 0: not known yet.
var _villagers_goal: int = 0
## Game time when this step began.
var _since: float = 0.0
## Real seconds its sentence has been on the screen.
var _read: float = 0.0
var _ran: bool = false
var _run_told: bool = false
## What they run from, "" while the lesson is not on the screen.
var _run_from: String = ""
var _run_read: float = 0.0
var _shrine_shown: bool = false
var _shrine: Node2D
var _site_shown: bool = false
var _popped: Array[StringName] = []
var _lesson: Dictionary = {}
var _lesson_wait: float = 0.0


func ready() -> void:
	main.game_map.add_child(beacon)
	main.game_map.selection_mgr.order_given.connect(func(order: TapRules.Order, _on: Node2D) -> void: _ran = _ran or order == TapRules.Order.RUN)
	if main.ext != null:
		main.ext.register_save(SECTION, _capture, func(_saved: Dictionary, _codec: RefCounted) -> void: pass, _restore)


func handle(id: StringName, args: Dictionary) -> void:
	if id != LessonPlate.BUTTON or args["kind"] != &"tap":
		return
	if _run_from != "":
		_run_from = ""
	elif is_guiding():
		_end()
		deck.say("No more lessons. The Guide is behind the pause button.")
	else:
		_close_lesson()
	_show("", &"")


func is_guiding() -> bool:
	return main._guided_opening_active and not NetworkSession.is_network_match()


func tick() -> void:
	if NetworkSession.is_network_match():
		return
	if _teach_running():
		return
	if is_guiding():
		_guide()
	else:
		_teach()


func add_to_snapshot(snapshot: Dictionary) -> void:
	snapshot["start"] = {"text": _text, "button": "Skip" if is_guiding() and _run_from == "" else "OK", "quiet": is_guiding() and _target != &""}


# --- The steps ---

func _guide() -> void:
	_pop_new_buttons()
	if _villagers_goal == 0:
		_villagers_goal = _villagers() + NEW_VILLAGERS
	_read += DeckOrders.REFRESH_SECONDS if _text != "" else 0.0
	while is_guiding() and _is_done(main._guided_stage):
		_go_on(NEXT[main._guided_stage])
	if not is_guiding():
		return
	var step: Array = _sentence(main._guided_stage)
	_show(step[0], step[1])


func _go_on(stage: int) -> void:
	main._guided_stage = stage
	_since = GameManager.game_time
	_read = 0.0
	if stage == Stage.FREE_PLAY:
		_end()
		GameManager.lessons_left.assign(FirstLessons.ALL if _run_told else FirstLessons.ALL + [RUN])
		GameManager.save_preferences()
		_lesson_wait = LESSON_PAUSE
		_show("", &"")
		deck.say("Now it is your kingdom. The Guide is behind the pause button.", 6.0)


func _end() -> void:
	main._guided_stage = Stage.FREE_PLAY
	main._guided_opening_active = false
	GameManager.guided_opening_enabled = false
	GameManager.lessons_left.clear()
	GameManager.save_preferences()


func _is_done(stage: int) -> bool:
	match stage:
		Stage.TRAIN_SCOUT, Stage.MOVE_MILITARY:
			return true
		Stage.GATHER_FOOD:
			# Without room for more people a House is the next step anyway.
			return _villagers() >= _villagers_goal or _offer(UnitData.UnitType.VILLAGER)["state"] == TrainOffers.State.ROOM
		Stage.BUILD_HOUSE:
			return main._has_player_building_started(0, BuildingData.BuildingType.HOUSE)
		Stage.SEND_TO_WOOD:
			return _cutters() >= CUTTERS
		Stage.BUILD_BARRACKS:
			return main._has_player_building_started(0, BuildingData.BuildingType.BARRACKS)
		Stage.TRAIN_WARRIORS:
			return _soldiers() + _soldiers_coming() >= SOLDIERS
		Stage.TAKE_SHRINE:
			return _is_shrine_taken()
		Stage.PULL_BACK:
			# The way back is told while the march lasts.
			return GameManager.game_time - _since >= MARCH_SECONDS or _read > 0.0 and (deck.snapshot.get("look", "") != "town" or not _soldiers_here().is_empty())
		Stage.HOW_TO_WIN:
			return _read >= READ_SECONDS
	return false


## [what the line says, the card that glows]. One thing to do at a time: a
## step in two taps names the second one once the first is done.
func _sentence(stage: int) -> Array:
	match stage:
		Stage.GATHER_FOOD:
			return _say_villagers()
		Stage.BUILD_HOUSE:
			var missing: String = _missing(BuildingData.get_building_cost(BuildingData.BuildingType.HOUSE, 0))
			return ["Tap Homes to build a House. Everyone needs a place to live." if missing.is_empty() else "A House needs %s." % missing, &"town:homes"]
		Stage.SEND_TO_WOOD:
			return ["Tap Wood twice. Two villagers go and chop." if _cutters() == 0 else "Tap Wood. One more villager goes and chops.", &"town:wood"]
		Stage.BUILD_BARRACKS:
			var missing: String = _missing(BuildingData.get_building_cost(BuildingData.BuildingType.BARRACKS, 0))
			if not missing.is_empty():
				if _cutters() < MORE_CUTTERS:
					return ["A Barracks needs %s. Tap Wood to send more villagers." % missing, &"town:wood"]
				return ["A Barracks needs %s. Your villagers are on it." % missing, &""]
			return ["Tap Barracks. Your soldiers come from there." if deck.bar_name == &"build" else "Soldiers come from a Barracks. Tap Build, then Barracks.", &"build:barracks"]
		Stage.TRAIN_WARRIORS:
			return _say_warriors()
		Stage.TAKE_SHRINE:
			return _say_shrine()
		Stage.PULL_BACK:
			return ["They are on their way. Tap See town to go back home.", &"pad:look"] if deck.snapshot.get("look", "") == "town" else ["", &""]
		Stage.HOW_TO_WIN:
			return _say_goal()
	return ["", &""]


func _say_villagers() -> Array:
	if _read < GOAL_SECONDS and GameManager.game_time < READ_SECONDS and deck.bar_name == &"":
		return [GOAL, &""]
	var offer: Dictionary = _offer(UnitData.UnitType.VILLAGER)
	if offer["state"] == TrainOffers.State.PRICE:
		return ["The next Villager needs %s. Wait for it." % DeckWords.more(offer["missing"]), &""]
	var left: int = _villagers_goal - _villagers()
	if left < NEW_VILLAGERS:
		return ["Good. One more Villager.", &"train:villager"]
	if deck.bar_name == &"train":
		return ["Tap Villager twice. They bring in food, wood and gold.", &"train:villager"]
	return ["Tap Train, then Villager. They bring in food, wood and gold.", &"train:villager"]


func _say_warriors() -> Array:
	var offer: Dictionary = _offer(UnitData.UnitType.INFANTRY)
	var title: String = DeckWords.unit(UnitData.UnitType.INFANTRY)
	match offer["state"]:
		TrainOffers.State.COMING:
			return ["They build your Barracks. Drag the map to look around.", &""]
		TrainOffers.State.BUILD:
			return ["Your Barracks is gone. Tap Build, then Barracks.", &"build:barracks"]
		TrainOffers.State.ROOM:
			if main._house_under_construction(0):
				return ["No room for soldiers yet. Your House is on its way.", &""]
			return ["No room for soldiers. Tap Homes to build a House.", &"town:homes"]
		TrainOffers.State.PRICE:
			var lack: Dictionary = offer["missing"]
			var kind: String = "food" if int(lack.get("food", 0)) > 0 else "wood"
			return ["The next %s needs %s. Tap %s to send help." % [title, DeckWords.more(lack), kind.capitalize()], StringName("town:" + kind)]
	var have: int = _soldiers() + _soldiers_coming()
	var how: String = "hold %s until you have three" % title
	if not GameManager.hold_shortcuts_enabled:
		how = "tap %s until you have three" % title
	if have > 0:
		return ["%d of %d. %s." % [have, SOLDIERS, "One more" if SOLDIERS - have == 1 else "Two more"], &"train:infantry"]
	return ["%s." % (how.left(1).to_upper() + how.substr(1)) if deck.bar_name == &"train" else "Tap Train, then %s." % how, &"train:infantry"]


func _say_shrine() -> Array:
	var ready_now: int = _soldiers()
	if ready_now == 0 and _soldiers_coming() == 0:
		return ["Your soldiers fell. Tap Train for new ones.", &"train:infantry"]
	if ready_now < SOLDIERS and _soldiers_coming() > 0:
		return ["%d of %d soldiers are ready. They gather at home." % [ready_now, mini(SOLDIERS, ready_now + _soldiers_coming())], &""]
	if deck.snapshot.get("selection", {}).get("fighters", 0) == 0:
		return ["Tap Army. It picks your soldiers.", &"army:all"]
	var shrine: Node2D = _nearest_shrine()
	if shrine == null:
		return ["Now tap the map. They march there and fight.", &""]
	if not _shrine_shown:
		_shrine_shown = true
		_glide_to(shrine.global_position)
	return ["Now tap the shrine. They march there and it pays you gold.", &""]


func _say_goal() -> Array:
	if deck.snapshot.get("fighting", false) or GameManager.game_time - _since < GOAL_PAUSE:
		return ["", &""]
	if not _site_shown and deck.held_ids().is_empty():
		_site_shown = true
		_show_site()
	return [GOAL, &""]


# --- Running away ---

## True while this lesson is on the screen. It comes once, in the fight that
## needs it, and ends when they run, when it was read or when the fight is over.
func _teach_running() -> bool:
	if _run_from == "":
		if _run_told or not is_guiding() and RUN not in GameManager.lessons_left:
			return false
		_run_from = _danger()
		if _run_from == "":
			return false
		deck.say("", 0.0)
		_run_told = true
		_ran = false
		_run_read = 0.0
		if RUN in GameManager.lessons_left:
			GameManager.lessons_left.erase(RUN)
			GameManager.save_preferences()
	_run_read += DeckOrders.REFRESH_SECONDS
	if _ran or _run_read >= READ_SECONDS or not deck.snapshot.get("fighting", false):
		_run_from = ""
		_show("", &"")
		return false
	if deck.snapshot.get("selection", {}).get("fighters", 0) == 0:
		_show("%s Press Army and pull down. They run home." % _run_from, &"army:all")
	else:
		_show("%s Press the ground behind them and pull down. They run there." % _run_from, &"")
	return true


func _danger() -> String:
	if not deck.snapshot.get("fighting", false):
		return ""
	var here: Array = _soldiers_here()
	if here.is_empty():
		return ""
	if here.size() < SMALL_GROUP and here.any(_is_under_arrows):
		return "Arrows hit them."
	return "Losing a fight?" if _is_losing(here) else ""


func _is_under_arrows(unit: UnitBase) -> bool:
	return unit.hp < unit.max_hp and main._player_buildings[1].any(func(entry: Variant) -> bool:
		return is_instance_valid(entry) and entry.state == BuildingBase.State.ACTIVE and entry.tower_attack_range > 0.0 \
			and entry.global_position.distance_to(unit.global_position) <= entry.tower_attack_range)


# --- After the first match ---

func _teach() -> void:
	if GameManager.lessons_left.is_empty() and _lesson.is_empty():
		return
	_lesson_wait -= DeckOrders.REFRESH_SECONDS
	if not _lesson.is_empty():
		_read += DeckOrders.REFRESH_SECONDS
		var now: Dictionary = {} if _is_busy() or _read >= READ_SECONDS else FirstLessons.tell(_lesson["id"], _facts([_lesson["id"]]))
		if now.is_empty():
			_close_lesson()
			_show("", &"")
		else:
			_show(now["text"], now["target"])
	elif _lesson_wait <= 0.0 and not _is_busy():
		_lesson_wait = LESSON_LOOK
		_lesson = FirstLessons.next(_facts(GameManager.lessons_left), GameManager.lessons_left)
		if not _lesson.is_empty():
			_read = 0.0
			GameManager.lessons_left.erase(_lesson["id"])
			GameManager.save_preferences()
			_show(_lesson["text"], _lesson["target"])


func _close_lesson() -> void:
	_lesson = {}
	_lesson_wait = LESSON_PAUSE


func _is_busy() -> bool:
	return deck.snapshot.get("fighting", false) or not (deck.snapshot.get("field", {}) as Dictionary).get("raid", {}).is_empty()


## Only what the lessons in `wanted` ask for: some of it takes a search.
func _facts(wanted: Array) -> Dictionary:
	var facts: Dictionary = {"hurt": deck.snapshot.get("army", {}).get("hurt", 0), "squad_up": deck.snapshot.get("selection", {}).get("fighters", 0) > 0}
	var age: Dictionary = deck.snapshot.get("upgrades", {}).get("age", {})
	facts.merge({"bar": deck.bar_name, "age_ready": age.get("ready", false) and age.get("target", 0) == 2, "age_name": age.get("name", ""), "age_brings": " and ".join(str(age.get("brings", "")).rsplit(", ", true, 1))})
	var site: Variant = main.game_map.sacred_site
	if FirstLessons.SITE in wanted and is_instance_valid(site):
		facts.merge({"wake": site.victory_wake_remaining(), "hold": SkirmishData.get_sacred_target(GameManager.get_match_mode())})
	if FirstLessons.ANSWER in wanted:
		facts["answer"] = (orders.handlers[&"train"] as TrainOrders).answer_in_sight()
	if FirstLessons.CAMP in wanted:
		facts["walkers"] = (orders.handlers[&"build"] as BuildOrders).long_walkers()
	return facts


# --- What is shown ---

func _show(text: String, target: StringName) -> void:
	_text = text
	# Something else may point for a moment (Homes, when there is no room).
	if is_guiding() and target != _target:
		# The next step is the best answer to the last one.
		deck.say("", 0.0)
	if deck.highlighted() != target and deck.highlighted() in [_target, &""]:
		deck.highlight(target)
	_target = target
	var place := Vector2.INF
	var pull: bool = false
	if _run_from != "":
		place = _behind_the_men() if target == &"" else Vector2.INF
		pull = true
	elif _text != "" and is_guiding():
		if main._guided_stage == Stage.TAKE_SHRINE and _shrine_shown and deck.snapshot.get("selection", {}).get("fighters", 0) > 0:
			var shrine: Node2D = _nearest_shrine()
			place = shrine.global_position if shrine != null else Vector2.INF
		elif main._guided_stage == Stage.HOW_TO_WIN and is_instance_valid(main.game_map.sacred_site):
			place = main.game_map.sacred_site.global_position
	beacon.point_to(place, pull)


func _pop_new_buttons() -> void:
	for id: StringName in POPS:
		if id not in _popped and deck.card(id).is_visible_in_tree():
			_popped.append(id)
			deck.card(id).pop()


func _glide_to(place: Vector2) -> Tween:
	var look: LookRules = (orders.handlers[&"pad"] as PadOrders).look
	var tween: Tween = main.create_tween().set_ignore_time_scale().set_trans(Tween.TRANS_SINE)
	tween.tween_method(look.show, main.game_map.camera.position, place, 0.01 if GameManager.reduced_motion else GLIDE_SECONDS)
	return tween


## There, two seconds, and back, unless the player has moved the view himself.
func _show_site() -> void:
	var site: Variant = main.game_map.sacred_site
	if not is_instance_valid(site) or orders.is_in_view(site.global_position):
		return
	var before: Vector2 = main.game_map.camera.position
	var tween: Tween = _glide_to(site.global_position)
	var there: Array[int] = [0]
	tween.tween_callback(func() -> void: there[0] = main.game_map.get_camera_interaction_revision())
	tween.tween_interval(SITE_SECONDS)
	tween.tween_callback(func() -> void:
		if main.game_map.get_camera_interaction_revision() == there[0]:
			_glide_to(before))


# --- Facts ---

func _offer(type: int) -> Dictionary:
	return TrainOffers.survey(main, (orders.handlers[&"build"] as BuildOrders).asked_types())[type]


func _villagers() -> int:
	return main._player_units[0].filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit is Villager and unit.current_state != UnitBase.State.DEAD).size() \
		+ int(_offer(UnitData.UnitType.VILLAGER)["queued"])


func _cutters() -> int:
	return int(deck.snapshot.get("workers", {}).get("wood", 0))


func _soldiers() -> int:
	return int(deck.snapshot.get("fighters", 0))


func _soldiers_here() -> Array:
	return (orders.handlers[&"army"] as ArmyOrders).picker.census()["here"]


func _soldiers_coming() -> int:
	var offers: Dictionary[int, Dictionary] = TrainOffers.survey(main)
	return int(offers[UnitData.UnitType.INFANTRY]["queued"]) + int(offers[UnitData.UnitType.ARCHER]["queued"]) + int(offers[UnitData.UnitType.CAVALRY]["queued"])


## " more" amounts that a price lacks, or "".
func _missing(cost: Dictionary) -> String:
	return DeckWords.more(ResourceManager.get_missing_resources(0, cost))


## The one nearest to your soldiers that is not yours yet. Both lie equally far
## from the town, so the first choice stays.
func _nearest_shrine() -> Node2D:
	if is_instance_valid(_shrine) and _shrine.get_player_id() != 0:
		return _shrine
	var from: Vector2 = (orders.handlers[&"pad"] as PadOrders).look.army_place()
	var best: Node2D = null
	for shrine: Node2D in main.game_map.shrines:
		if is_instance_valid(shrine) and shrine.get_player_id() != 0 and (best == null or not from.is_finite()
				or shrine.global_position.distance_squared_to(from) < best.global_position.distance_squared_to(from)):
			best = shrine
	_shrine = best
	return best


## Between the picked soldiers and home, where a finger can press.
func _behind_the_men() -> Vector2:
	var army: ArmyOrders = orders.handlers[&"army"]
	var men: Array = main.game_map.selection_mgr.selected.filter(army.picker.is_fighter)
	var town: BuildingBase = army.home_for(PullBack.middle(men)) if not men.is_empty() else null
	if town == null:
		return Vector2.INF
	var middle: Vector2 = PullBack.middle(men)
	var way: float = FieldOrders.tiles_between(middle, town.global_position)
	var place: Vector2 = middle.lerp(town.global_position, minf(0.5, BEHIND_TILES / maxf(way, 0.01)))
	return place if orders.is_in_view(place) else Vector2.INF


## One is yours, or soldiers are on their way to one.
func _is_shrine_taken() -> bool:
	for shrine: Node2D in main.game_map.shrines:
		if shrine.get_player_id() == 0:
			return true
		for entry: Variant in main._player_units[0]:
			if main._is_live_owned_fighter(entry) and entry.current_state != UnitBase.State.IDLE \
					and FieldOrders.tiles_between(entry.move_target, shrine.global_position) <= SHRINE_TILES:
				return true
	return false


## You watch a fight in which your men are nearly dead, or more of them fell.
func _is_losing(here: Array) -> bool:
	for fight: Dictionary in main._fight_report.get_open_fights():
		if int(fight["lost"]) > int(fight["down"]):
			return true
	var health: float = 0.0
	var full: float = 0.0
	for unit: UnitBase in here:
		health += unit.hp
		full += unit.max_hp
	return full > 0.0 and health < full * BAD_HEALTH


# --- Saves ---

func _capture(_codec: RefCounted) -> Dictionary:
	return {"villagers": _villagers_goal, "since": _since, "run_told": _run_told}


## A save from before this guide has no goal: it counts from now.
func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	_villagers_goal = int(saved.get("villagers", 0))
	_run_told = bool(saved.get("run_told", false))
	_since = float(saved.get("since", GameManager.game_time))
	_read = 0.0
