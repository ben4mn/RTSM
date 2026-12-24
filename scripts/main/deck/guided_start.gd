class_name GuidedStart
extends DeckHandler
## The first match, `start:*`: first play, then build. One sentence and one
## glowing target at a time. A step is over as soon as the thing is done, however
## it was done, and one tap on Skip ends them all. Nothing else is ever held
## back. Running away is told once more when a fight goes badly. Afterwards it
## tells the FirstLessons. Solo matches only.

## Saved as numbers in main._guided_stage. Those below PICK_ARMY, but for
## FREE_PLAY, belong to an older guide: such a match begins with the first step
## here that is not done.
enum Stage { FREE_PLAY = 4, PICK_ARMY = 11, TAKE_SHRINE, SEE_TOWN, VILLAGERS, FIRST_FIGHT, WON, WARRIORS, RUN, HOW_TO_WIN }

const NEXT: Dictionary[int, int] = {
	Stage.PICK_ARMY: Stage.TAKE_SHRINE, Stage.TAKE_SHRINE: Stage.SEE_TOWN, Stage.SEE_TOWN: Stage.VILLAGERS, Stage.VILLAGERS: Stage.FIRST_FIGHT,
	Stage.FIRST_FIGHT: Stage.WON, Stage.WON: Stage.WARRIORS, Stage.WARRIORS: Stage.RUN, Stage.RUN: Stage.HOW_TO_WIN, Stage.HOW_TO_WIN: Stage.FREE_PLAY,
}
const SECTION := "first_steps"
const GOAL := "Destroy their last Town Center and you win. Or hold the Sacred Site."
const NEW_VILLAGERS := 2
const NEW_SOLDIERS := 3
const TIMES: Array[String] = ["", "", " twice", " three times"]
const NUMBERS: Array[String] = ["", "One", "Two", "Three"]
## With so few places left a House is due.
const FEW_PLACES := 4
## Quiet before the last sentence, in match seconds.
const GOAL_PAUSE := 5.0
## Running away, among GameManager.lessons_left while nobody needed it.
const FLEE := "run"
## So few have no business under the arrows of a town.
const SMALL_GROUP := 8
## The way back to the town is told while the first march lasts.
const MARCH_SECONDS := 40.0
## Without a fight at the shrine the guide goes on after this.
const FIGHT_SECONDS := 90.0
const WON_SECONDS := 4.0
## A fight goes badly when those in view have less than this of their health.
const BAD_HEALTH := 0.5
## How long a sentence stays that asks for nothing, or that nobody follows.
const READ_SECONDS := 12.0
const SITE_SECONDS := 2.0
## The first view is this far on the way from the town to the men.
const MEN_SHARE := 0.75
const GLIDE_SECONDS := 0.6
## The place to pull back to lies this far behind the men.
const BEHIND_TILES := 5.0
## A soldier on his way to a place this near to a shrine goes there, in tiles.
const SHRINE_TILES := 3.5
## Between two lessons, and between two looks for the next one.
const LESSON_PAUSE := 20.0
const LESSON_LOOK := 1.0
const POPS: Array[StringName] = [&"field:sacred", &"train:meet"]

var beacon := MapBeacon.new()
var visit: FirstVisit

var _text: String = ""
var _target: StringName = &""
## Villagers, with those in training, that end their step. 0: not known yet.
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
## The House was asked for, and for how long.
var _house_told: bool = false
var _house_read: float = 0.0
var _men_shown: bool = false
var _shrine_shown: bool = false
var _fight_shown: bool = false
var _shrine: Node2D
var _site_shown: bool = false
var _popped: Array[StringName] = []
var _lesson: Dictionary = {}
var _lesson_wait: float = 0.0


func ready() -> void:
	visit = FirstVisit.new(main)
	main.game_map.add_child(beacon)
	main.game_map.selection_mgr.order_given.connect(func(order: TapRules.Order, _on: Node2D) -> void: _ran = _ran or order in [TapRules.Order.RUN, TapRules.Order.HOME])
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
	if is_guiding():
		visit.tick()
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
	if main._guided_stage < Stage.PICK_ARMY:
		_go_on(Stage.PICK_ARMY)
	_read += DeckOrders.REFRESH_SECONDS if _text != "" else 0.0
	while is_guiding() and _is_done(main._guided_stage):
		_go_on(NEXT[main._guided_stage])
	if not is_guiding():
		return
	var step: Array = _say_house() if _wants_house() else _sentence(main._guided_stage)
	_show(step[0], step[1])


func _go_on(stage: int) -> void:
	main._guided_stage = stage
	_since = GameManager.game_time
	_read = 0.0
	_ran = false
	if stage == Stage.FREE_PLAY:
		_end()
		GameManager.lessons_left.assign(FirstLessons.ALL.filter(func(id: String) -> bool: return id != FirstLessons.HOUSE or not _house_told))
		if not _run_told:
			GameManager.lessons_left.append(FLEE)
		GameManager.save_preferences()
		_lesson_wait = LESSON_PAUSE
		_show("", &"")
		deck.say("Now it is your kingdom. The Guide is behind the pause button.", 6.0)


func _end() -> void:
	main._guided_stage = Stage.FREE_PLAY
	main._guided_opening_active = false
	visit.call_off()
	GameManager.guided_opening_enabled = false
	GameManager.lessons_left.clear()
	GameManager.save_preferences()


func _is_done(stage: int) -> bool:
	match stage:
		Stage.PICK_ARMY:
			return _picked_soldiers() > 0 or _is_shrine_taken()
		Stage.TAKE_SHRINE:
			return _is_shrine_taken()
		Stage.SEE_TOWN:
			return _is_town_seen() or GameManager.game_time - _since >= MARCH_SECONDS
		Stage.VILLAGERS:
			return _villagers() >= _villagers_goal or _offer(UnitData.UnitType.VILLAGER)["state"] == TrainOffers.State.ROOM
		Stage.FIRST_FIGHT:
			return visit.is_over() and (visit.came or _is_shrine_mine()) or GameManager.game_time - _since >= FIGHT_SECONDS
		Stage.WON:
			return not visit.won or _read >= WON_SECONDS
		Stage.WARRIORS:
			return _new_soldiers() >= NEW_SOLDIERS
		Stage.RUN:
			if _ran:
				_run_told = true
			return _ran or _read >= READ_SECONDS
		Stage.HOW_TO_WIN:
			return _read >= READ_SECONDS
	return false


## [what the line says, the card that glows]. One thing to do at a time: a
## step in two taps names the second one once the first is done.
func _sentence(stage: int) -> Array:
	match stage:
		Stage.PICK_ARMY:
			if _soldiers() == 0:
				return _say_shrine()
			if not _men_shown:
				_men_shown = true
				_show_men()
			return ["These Warriors are yours. Tap Army.", &"army:all"]
		Stage.TAKE_SHRINE:
			return _say_shrine()
		Stage.SEE_TOWN:
			return ["They are on their way. Tap See town.", &"pad:look" if deck.snapshot.get("look", "") == "town" else &""]
		Stage.VILLAGERS:
			return _say_training(UnitData.UnitType.VILLAGER, _villagers_goal - _villagers(), NEW_VILLAGERS)
		Stage.FIRST_FIGHT:
			return _say_fight()
		Stage.WON:
			return ["You won. The shrine and its wood are yours." if visit.shrine != null and visit.shrine.get_player_id() == 0 and visit.shrine.payments > 0 else "You won. Keep your men at the shrine.", &""]
		Stage.WARRIORS:
			return _say_training(UnitData.UnitType.INFANTRY, NEW_SOLDIERS - _new_soldiers(), NEW_SOLDIERS)
		Stage.RUN:
			return _say_run()
		Stage.HOW_TO_WIN:
			return _say_goal()
	return ["", &""]


## The other thumb taps while one holds the button. Without holds, or once the
## bar is open, only the next tap is named.
func _say_purchase(bar: StringName, title: String, times: String) -> String:
	var button := StringName("pad:%s" % bar)
	if deck.bar_name == bar:
		return "%sTap %s%s." % ["Keep holding. " if button in deck.held_ids() else "", title, times]
	return ("Hold %s and tap %s%s." if GameManager.hold_shortcuts_enabled else "Tap %s, then %s%s.") % [String(bar).capitalize(), title, times]


## A tap that came too early is remembered: nothing is left to do but wait.
func _say_waiting(id: StringName, title: String, cost: Dictionary) -> Array:
	if deck.snapshot.get("kept", &"") != id:
		return []
	var missing: Dictionary = ResourceManager.get_missing_resources(0, cost)
	return ["Your %s waits for %s. Then it comes by itself." % [title, "wood" if missing.keys() == ["wood"] else "food"], &""]


func _say_training(type: int, left: int, all: int) -> Array:
	var offer: Dictionary = _offer(type)
	var title: String = DeckWords.unit(type)
	var id: StringName = TrainOrders.id_of(type)
	match offer["state"]:
		TrainOffers.State.NO_TOWN:
			return ["", &""]
		TrainOffers.State.COMING:
			return ["Your %s is on its way." % DeckWords.building(offer["kind"]), &""]
		TrainOffers.State.BUILD:
			var card: StringName = BuildBar.id_of(offer["kind"])
			var waits: Array = _say_waiting(card, DeckWords.building(offer["kind"]), offer["cost"])
			return waits if not waits.is_empty() else ["Your Barracks is gone. " + _say_purchase(&"build", "Barracks", "").trim_prefix("Keep holding. "), card]
		TrainOffers.State.ROOM:
			return ["No room. Your House is on its way.", &""] if main._house_under_construction(0) else _say_house()
	var waiting: Array = _say_waiting(id, title, offer["cost"])
	if not waiting.is_empty():
		return waiting
	if left < all:
		return ["%s more %s." % [NUMBERS[left], title if left == 1 else DeckWords.units(type)], id]
	return [_say_purchase(&"train", title, TIMES[left]), id]


func _say_shrine() -> Array:
	if _soldiers() == 0:
		return ["Your soldiers fell. Train new Warriors." if _soldiers_coming() == 0 else "New soldiers are on their way.", &"train:infantry" if _soldiers_coming() == 0 else &""]
	if _picked_soldiers() == 0:
		return ["Tap Army. It picks your soldiers.", &"army:all"]
	var shrine: Node2D = _nearest_shrine()
	if shrine == null:
		return ["Tap the map. They march there and fight.", &""]
	if not _shrine_shown and deck.held_ids().is_empty():
		_shrine_shown = true
		_glide_to(shrine.global_position)
	if _shrine_shown and _read > GLIDE_SECONDS * 2.0 and not orders.is_in_view(shrine.global_position):
		return ["Tap the shrine on the small map to look.", &""]
	if shrine.get_player_id() == 1:
		return ["Tap the shrine. Take it from them.", &""]
	return ["Tap the shrine. The first side there gets its wood.", &""]


## It is won by standing there: nothing to do but look.
func _say_fight() -> Array:
	if not _is_shrine_taken() and not visit.is_near():
		return _say_shrine()
	if deck.snapshot.get("look", "") == "army" and _is_town_seen():
		return ["Watch your Warriors at the shrine. Tap See army.", &"pad:look"]
	if not _fight_shown and visit.shrine != null and deck.held_ids().is_empty() and _is_shrine_taken():
		# He may have looked while they still walk.
		_fight_shown = true
		if not orders.is_in_view(visit.shrine.global_position):
			_glide_to(visit.shrine.global_position)
	if visit.is_near():
		return ["Enemies! Your Warriors fight by themselves.", &""]
	if not visit.has_stood():
		return ["Your Warriors are coming. Wait for them here.", &""]
	return ["Your Warriors take the shrine. Let them stand there.", &""]


## Only while the place behind them can be seen does the time to read run.
func _say_run() -> Array:
	var says: Array = []
	if _soldiers() == 0 or deck.snapshot.get("fighting", false):
		says = ["", &""]
	elif _picked_soldiers() == 0:
		says = ["Learn to run away. Tap Army.", &"army:all"]
	elif not _behind_the_men().is_finite() and deck.snapshot.get("look", "") == "army":
		says = ["Learn to run away. Tap See army.", &"pad:look"]
	else:
		return ["Pull down behind your men: they run there. Pull up: they go there next.", &""]
	_read = 0.0
	return says


func _wants_house() -> bool:
	if _house_told or main._guided_stage < Stage.WARRIORS or deck.snapshot.get("fighting", false):
		return false
	_house_told = main._house_under_construction(0) or _house_read >= READ_SECONDS
	return not _house_told and is_house_due(deck.snapshot)


static func is_house_due(snapshot: Dictionary) -> bool:
	var places: int = snapshot.get("population_cap", 0)
	return places < int(snapshot.get("population_limit", 0)) and places - int(snapshot.get("population", 0)) <= FEW_PLACES


func _say_house() -> Array:
	_house_read += DeckOrders.REFRESH_SECONDS
	var title: String = DeckWords.building(BuildingData.BuildingType.HOUSE)
	var waits: Array = _say_waiting(&"build:house", title, BuildingData.get_building_cost(BuildingData.BuildingType.HOUSE, 0))
	if not waits.is_empty():
		return waits
	var says: String = _say_purchase(&"build", title, "")
	return [says if "Keep" in says else says + " Everyone needs a place to live.", &"build:house"]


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
		# The first fight is won by standing there.
		if _run_told or is_guiding() and visit.is_on() or not is_guiding() and FLEE not in GameManager.lessons_left:
			return false
		_run_from = _danger()
		if _run_from == "":
			return false
		deck.say("", 0.0)
		_run_told = true
		_ran = false
		_run_read = 0.0
		if FLEE in GameManager.lessons_left:
			GameManager.lessons_left.erase(FLEE)
			GameManager.save_preferences()
	_run_read += DeckOrders.REFRESH_SECONDS
	if _ran or _run_read >= READ_SECONDS or not deck.snapshot.get("fighting", false):
		_run_from = ""
		_show("", &"")
		return false
	if deck.snapshot.get("selection", {}).get("fighters", 0) == 0:
		_show("%s Pull down on Army to run home." % _run_from, &"army:all")
	else:
		_show("%s Pull down behind them to run there." % _run_from, &"")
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
	facts["house_due"] = is_house_due(deck.snapshot) and not main._house_under_construction(0)
	facts["shrine_full"] = main.game_map.shrines.any(func(each: Node2D) -> bool: return each.fill >= 1.0) and _soldiers() >= NEW_SOLDIERS and not _is_shrine_taken()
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
	elif _text != "" and is_guiding() and target == &"":
		if main._guided_stage == Stage.RUN:
			place = _behind_the_men()
			pull = true
		elif _text.begins_with("Tap the shrine") and _shrine_shown:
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


## They stand on one side of the town. Both can be seen from between them, clear
## of the buttons. Whoever has already moved the view keeps it.
func _show_men() -> void:
	var men: Array = main._player_units[0].filter(main._is_live_owned_fighter)
	var town: BuildingBase = main._player_town_center
	if GameManager.game_time < READ_SECONDS and is_instance_valid(town):
		_glide_to(town.global_position.lerp(PullBack.middle(men), MEN_SHARE))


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


func _soldiers() -> int:
	return int(deck.snapshot.get("fighters", 0))


func _picked_soldiers() -> int:
	return deck.snapshot.get("selection", {}).get("fighters", 0)


## Trained since the match began, with those in training.
func _new_soldiers() -> int:
	return main._match_learning.paid_army + _soldiers_coming()


func _soldiers_here() -> Array:
	return (orders.handlers[&"army"] as ArmyOrders).who()["here"]


func _soldiers_coming() -> int:
	var offers: Dictionary[int, Dictionary] = TrainOffers.survey(main)
	return int(offers[UnitData.UnitType.INFANTRY]["queued"]) + int(offers[UnitData.UnitType.ARCHER]["queued"]) + int(offers[UnitData.UnitType.CAVALRY]["queued"])


## The one the rival's first men walk to as well, while it is not yours.
func _nearest_shrine() -> Node2D:
	if is_instance_valid(_shrine) and _shrine.get_player_id() != 0:
		return _shrine
	var others: Array = main.game_map.shrines.filter(func(each: Variant) -> bool: return is_instance_valid(each) and each.get_player_id() != 0)
	var first: Node2D = visit.shrine if visit.shrine != null else Opening.nearest_shrine(main.game_map)
	_shrine = first if first in others else (null if others.is_empty() else others[0])
	return _shrine


func _is_town_seen() -> bool:
	var look: LookRules = (orders.handlers[&"pad"] as PadOrders).look
	return look.towns().any(func(town: BuildingBase) -> bool: return look.is_seen(town.global_position))


func _is_shrine_mine() -> bool:
	return main.game_map.shrines.any(func(each: Node2D) -> bool: return each.get_player_id() == 0 and each.get_capture_progress() >= 1.0)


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


## One is yours, or soldiers are there or on their way.
func _is_shrine_taken() -> bool:
	return main.game_map.shrines.any(func(each: Node2D) -> bool: return each.get_player_id() == 0 or visit.is_goal(each))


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
	return {"villagers": _villagers_goal, "since": _since, "run_told": _run_told, "house_told": _house_told, "visit": visit.capture()}


## A save from before this guide has no goal: it counts from now.
func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	_villagers_goal = int(saved.get("villagers", 0))
	_run_told = bool(saved.get("run_told", false))
	_house_told = bool(saved.get("house_told", false))
	visit.restore(saved.get("visit", {}))
	_since = float(saved.get("since", GameManager.game_time))
	_read = 0.0
