class_name GuidedStart
extends DeckHandler
## The first match, `start:*`: what wins, each thing when it is needed and by
## doing it. One sentence and one glowing target at a time. A step is over as soon
## as the thing is done, however it was done, and one tap on Skip ends them all.
## Nothing else is ever held back. Three moments are told in the middle of a
## match, once in a player's life: a soldier badly hurt, a fight that goes badly
## and a second order. Afterwards it tells the FirstLessons. Solo matches only.

## Saved as numbers in main._guided_stage. Those below PICK_ARMY, but for
## FREE_PLAY, belong to an older guide: such a match begins with the first step
## here that is not done.
enum Stage { FREE_PLAY = 4, PICK_ARMY = 11, TAKE_SHRINE, SEE_TOWN, VILLAGERS, ONE_WARRIOR, MEET, STOCK, FIRST_FIGHT, HOW_TO_WIN, LAST_WORD, WHERE }

const NEXT: Dictionary[int, int] = {
	Stage.PICK_ARMY: Stage.TAKE_SHRINE, Stage.TAKE_SHRINE: Stage.SEE_TOWN, Stage.SEE_TOWN: Stage.VILLAGERS, Stage.VILLAGERS: Stage.ONE_WARRIOR,
	Stage.ONE_WARRIOR: Stage.MEET, Stage.MEET: Stage.STOCK, Stage.STOCK: Stage.FIRST_FIGHT, Stage.FIRST_FIGHT: Stage.WHERE, Stage.WHERE: Stage.HOW_TO_WIN,
	Stage.HOW_TO_WIN: Stage.LAST_WORD, Stage.LAST_WORD: Stage.FREE_PLAY,
}
## Told when the moment comes, the most pressing first. Those that did not come
## stay in GameManager.lessons_left for the next match.
const HURT := "hurt"
const FLEE := "run"
## Attack all the way: a pull up.
const STORM := "storm"
const MOMENTS: Array[String] = [HURT, FLEE, STORM]
const SECTION := "first_steps"
const LAST_WORD := "Hold Army to pick everybody. All buttons by name: pause, Guide."
const SKIPPED := "No more lessons. All buttons by name: pause, Guide."
const NEW_VILLAGERS := 3
const NEW_SOLDIERS := 3
const TIMES: Array[String] = ["", "", " twice", " three times", " four times", " five times", " six times"]
const NUMBERS: Array[String] = ["", "One", "Two", "Three"]
## With so few places left a House is due.
const FEW_PLACES := 4
## Quiet before the last sentence, in match seconds.
const GOAL_PAUSE := 5.0
## The way back to the town is told while the first march lasts.
const MARCH_SECONDS := 40.0
## Without a fight at the shrine the guide goes on after this.
const FIGHT_SECONDS := 90.0
const WON_SECONDS := 4.0
## Between two enemies nobody fights for a moment: the sentence stays that long.
const FIGHT_REST := 1.5
## A step that asks for something and is ignored this long ends by itself.
const IGNORED_SECONDS := 40.0
## A fight goes badly when those in view have less than this of their health.
const BAD_HEALTH := 0.5
## So many orders on the map, and the next one can as well come after the last.
const ORDERS := 2
## How long a sentence stays that asks for nothing, or that nobody follows.
const READ_SECONDS := 12.0
## In a fight the eye belongs to the men.
const FIGHT_READ_SECONDS := 6.0
const GOAL_SECONDS := 8.0
const LAST_SECONDS := 7.0
## There is no wood or no room for the House beside the Barracks: a later match tells of it.
const WHERE_SECONDS := 45.0
## From the middle of the gold square, in world units.
const SQUARE_CORNERS: Array[Vector2] = [Vector2(-90, 0), Vector2(90, 0), Vector2(0, -50), Vector2(0, 50)]
const GLIDE_SECONDS := 0.6
const LOOKING_MSEC := 2000
## A soldier on his way to a place this near to a shrine goes there, in tiles.
const SHRINE_TILES := 3.5
const SITE_TILES := 6.0
## An armed enemy one sees this near to a soldier: nothing is won yet.
const NEAR_ENEMY_TILES := 10.0
## So much food lies idle while the next one could be in training: Villagers
## up to a good number, then Warriors, so many at a time.
const IDLE_FOOD := 300
const GOOD_VILLAGERS := 16
const SPEND_ON := 3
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
## Real seconds it has asked for something.
var _asked: float = 0.0
var _ran: bool = false
## The stock that is asked for, "" before that step.
var _stock: String = ""
## He did not want the shrine.
var _declined: bool = false
var _had_men: bool = false
var _won_told: bool = false
## He held Train and has let go of it.
var _held_train: bool = false
var _let_go: bool = false
var _won_left: float = 0.0
var _fight_left: float = 0.0
var _told: Array[String] = []
## The one of MOMENTS on the screen, or "".
var _moment: String = ""
var _moment_read: float = 0.0
## He has sent men at an enemy: nobody tells him how any more.
var _attacked: bool = false
## Orders on the map for soldiers, and whether one was to attack all the way.
var _orders: int = 0
var _stormed: bool = false
## The House was asked for, and for how long.
var _house_told: bool = false
var _house_read: float = 0.0
var _shrine_shown: bool = false
var _shown_at: int = 0
var _shrine: Node2D
## What the glide last did to the view.
var _glide_view := Vector2.INF
var _glide_touches: int = 0
var _touches: int = 0
var _looked_at: int = -LOOKING_MSEC
var _popped: Array[StringName] = []
var _lesson: Dictionary = {}
var _lesson_wait: float = 0.0
var _places: PlaceLessons
## The gold square lies on the map, and where the view went for it.
var _square_shown: bool = false
var _square_at := Vector2.INF


func ready() -> void:
	visit = FirstVisit.new(main)
	_places = PlaceLessons.new(self)
	main.game_map.add_child(beacon)
	_touches = main.game_map.get_camera_interaction_revision()
	main.game_map.selection_mgr.order_given.connect(func(order: TapRules.Order, _on: Node2D) -> void:
		_ran = _ran or order in [TapRules.Order.RUN, TapRules.Order.BACK]
		_stormed = _stormed or order == TapRules.Order.STORM
		if order in [TapRules.Order.MARCH, TapRules.Order.STORM, TapRules.Order.ATTACK]:
			_orders += 1
		_attacked = _attacked or order == TapRules.Order.ATTACK
		if _ran:
			_has_learned(FLEE)
		if _stormed:
			_has_learned(STORM))
	main.get_node("Resting").changed.connect(func() -> void:
		if _men().any(func(man: UnitBase) -> bool: return man.is_resting):
			_has_learned(HURT))
	if main.ext != null:
		main.ext.register_save(SECTION, _capture, func(_saved: Dictionary, _codec: RefCounted) -> void: pass, _restore)


func handle(id: StringName, args: Dictionary) -> void:
	if id != LessonPlate.BUTTON or args["kind"] != &"tap":
		return
	if _moment != "":
		_end_moment()
	elif is_guiding() and main._guided_stage == Stage.LAST_WORD:
		_go_on(Stage.FREE_PLAY)
	elif is_guiding():
		_end()
		_show("", &"")
		orders.refresh()  # The plate goes first: what stands on it is soon gone.
		deck.say(SKIPPED, LAST_SECONDS)
		return
	else:
		_close_lesson()
	_show("", &"")


func is_guiding() -> bool:
	return main._guided_opening_active and not NetworkSession.is_network_match()


## A sentence on the screen is about the soldiers in his hand.
func wants_soldiers() -> bool:
	return _moment != "" or is_guiding() and main._guided_stage in [Stage.PICK_ARMY, Stage.TAKE_SHRINE, Stage.FIRST_FIGHT]


## The gold square of a House is the matter of a lesson now.
func teaches_pair() -> bool:
	return is_guiding() and main._guided_stage == Stage.WHERE and _moment == "" or _lesson.get("id", "") == FirstLessons.PAIR


func tick() -> void:
	if NetworkSession.is_network_match():
		return
	if is_guiding():
		_note_look()
		visit.tick()
	if _teach_moment():
		return
	if is_guiding():
		_guide()
	else:
		_teach()


func add_to_snapshot(snapshot: Dictionary) -> void:
	snapshot["start"] = {"text": _text, "target": _target, "button": "Skip" if is_guiding() and _moment == "" and main._guided_stage != Stage.LAST_WORD else "OK", "quiet": is_guiding() and _text != ""}


# --- The steps ---

func _guide() -> void:
	_pop_new_buttons()
	_let_go = _let_go or _held_train and &"pad:train" not in deck.held_ids()
	_held_train = &"pad:train" in deck.held_ids()
	if _villagers_goal == 0:
		_villagers_goal = _villagers() + NEW_VILLAGERS
	if main._guided_stage < Stage.PICK_ARMY:
		_go_on(Stage.PICK_ARMY)
	if _text != "":
		_read += DeckOrders.REFRESH_SECONDS
		_asked += DeckOrders.REFRESH_SECONDS if _target != &"" or "Tap " in _text or "Pull " in _text else 0.0
	if _soldiers() > 0:
		_had_men = true
	elif _had_men:
		# The new ones are shown the way again.
		_had_men = false
		_shrine_shown = false
		_asked = 0.0
	while is_guiding() and _is_done(main._guided_stage):
		_go_on(NEXT[main._guided_stage])
	if not is_guiding():
		return
	var step: Array = _say_news()
	if step.is_empty():
		step = _say_house() if _wants_house() else _sentence(main._guided_stage)
	if step.size() > 2:
		_show_place(step[2])
	else:
		_show(step[0], step[1])
	if _won_left > 0.0:
		deck.say("", 0.0)  # Nothing else is said over it.


## What happens to his men comes before any step. [] when there is nothing.
func _say_news() -> Array:
	if visit.won and not _won_told and (_soldiers() == 0 or not _is_enemy_near()):
		_won_told = true
		_won_left = WON_SECONDS
	_won_left = _won_left - DeckOrders.REFRESH_SECONDS if _soldiers() > 0 else 0.0
	if _won_left > 0.0:
		return [_say_won(), &""]
	if main._guided_stage <= Stage.TAKE_SHRINE and not _is_fighting() or main._guided_stage > Stage.FIRST_FIGHT:
		return []
	if _soldiers() == 0:
		return _say_shrine()
	_fight_left = FIGHT_REST if _is_fighting() else _fight_left - DeckOrders.REFRESH_SECONDS
	if _fight_left <= 0.0:
		return []
	if not _is_enemy_seen():
		return ["Your men fight. Tap Army until you see them.", &"army:all"] if _is_fighting() and _soldiers_seen() == 0 else []
	if _attacked:
		return ["", &""]
	if _picked_soldiers() == 0:
		return ["Enemies! Tap Army, then one of them.", &"army:all"]
	return ["Enemies! Tap one, and they all attack him.", &""]


func _say_won() -> String:
	if visit.shrine != null and visit.shrine.get_player_id() == 0 and visit.shrine.payments > 0:
		return "You won. The shrine paid you %d %s." % [ShrineBonus.GIFT, visit.shrine.paid_kind]
	return "You won."


func _go_on(stage: int) -> void:
	main._guided_stage = stage
	_since = GameManager.game_time
	_read = 0.0
	_asked = 0.0
	_square_shown = false
	_square_at = Vector2.INF
	if stage == Stage.STOCK:
		_stock = _town()._scarcest()
	if stage == Stage.FREE_PLAY:
		_end()
		GameManager.lessons_left.assign(FirstLessons.ALL.filter(func(id: String) -> bool: return not (id == FirstLessons.HOUSE and _house_told or id == FirstLessons.PAIR and _places.is_pair_known())))
		for time: int in FirstLessons.SPEND_TIMES - 1:
			GameManager.lessons_left.append(FirstLessons.SPEND)
		GameManager.lessons_left.append_array(MOMENTS.filter(func(id: String) -> bool: return id not in _told))
		GameManager.save_preferences()
		_lesson_wait = LESSON_PAUSE
		_show("", &"")


func _end() -> void:
	main._guided_stage = Stage.FREE_PLAY
	main._guided_opening_active = false
	visit.call_off()
	GameManager.guided_opening_enabled = false
	GameManager.lessons_left.clear()
	GameManager.save_preferences()


func _is_done(stage: int) -> bool:
	if stage <= Stage.FIRST_FIGHT and _asked >= (READ_SECONDS if stage == Stage.TAKE_SHRINE and _are_men_away() else IGNORED_SECONDS):
		_declined = _declined or stage == Stage.TAKE_SHRINE
		return true
	match stage:
		Stage.PICK_ARMY:
			return _picked_soldiers() > 0 or _is_shrine_taken()
		Stage.TAKE_SHRINE:
			return _is_shrine_taken()
		Stage.SEE_TOWN:
			return _is_town_seen() or GameManager.game_time - _since >= MARCH_SECONDS
		Stage.VILLAGERS:
			return _villagers() >= _villagers_goal or _offer(UnitData.UnitType.VILLAGER)["state"] == TrainOffers.State.ROOM
		Stage.ONE_WARRIOR:
			return _new_soldiers() >= 1
		Stage.MEET:
			return main.rally_mode.mode == RallyMode.Mode.ARMY
		Stage.STOCK:
			return _town()._sent > 0
		Stage.FIRST_FIGHT:
			return _declined and not _is_shrine_taken() or visit.is_over() and (visit.came or _is_shrine_mine()) or GameManager.game_time - _since >= FIGHT_SECONDS
		Stage.WHERE:
			return _asked >= IGNORED_SECONDS or _is_pair_over() or not _square_shown and GameManager.game_time - _since >= WHERE_SECONDS and _text == ""
		Stage.HOW_TO_WIN:
			return _read >= GOAL_SECONDS
		Stage.LAST_WORD:
			return _read >= LAST_SECONDS or _is_site_a_goal()
	return false


## [what the line says, the card that glows]. One thing to do at a time: a
## step in two taps names the second one once the first is done.
func _sentence(stage: int) -> Array:
	match stage:
		Stage.PICK_ARMY:
			if _soldiers() == 0:
				return _say_shrine()
			return ["These Warriors are yours. Tap Army.", &"army:all"]
		Stage.TAKE_SHRINE:
			return _say_shrine()
		Stage.SEE_TOWN:
			return ["They are on their way. Tap See town." if _is_shrine_taken() and not _men_at_shrine() else "Tap See town.", &"pad:look"]
		Stage.VILLAGERS:
			return _say_training(UnitData.UnitType.VILLAGER, _villagers_goal - _villagers(), NEW_VILLAGERS)
		Stage.FIRST_FIGHT:
			return _say_fight()
		Stage.ONE_WARRIOR:
			return _say_training(UnitData.UnitType.INFANTRY, 1, 1)
		Stage.MEET:
			return [("Keep holding. " if &"pad:train" in deck.held_ids() else "") + "Tap Meet. New soldiers go to your army." if deck.bar_name == &"train" \
				else ("Hold Train and tap Meet." if _asks_to_hold() else "Tap Train, then Meet.") + " New soldiers go to your army.", TrainOrders.MEET]
		Stage.STOCK:
			return ["Tap %s: one more villager works there." % _stock.capitalize(), StringName("town:%s" % _stock.to_lower())]
		Stage.WHERE:
			var says: Dictionary = {} if _is_busy() else _places.pair()
			return ["", &""] if says.is_empty() else [says["text"], says["target"], says]
		Stage.HOW_TO_WIN:
			return _say_goal()
		Stage.LAST_WORD:
			return [LAST_WORD, &"army:all" if _soldiers() > 0 and _picked_soldiers() < _soldiers() else &""]
	return ["", &""]


## The other thumb taps while one holds the button. Without holds, or once the
## bar is open, only the next tap is named.
func _say_purchase(bar: StringName, title: String, times: String) -> String:
	var button := StringName("pad:%s" % bar)
	if deck.bar_name == bar:
		return "%sTap %s%s." % ["Keep holding. " if button in deck.held_ids() else "", title, times]
	return ("Hold %s and tap %s%s." if _asks_to_hold() else "Tap %s, then %s%s.") % [String(bar).capitalize(), title, times]


## Once in these steps: whoever has let go is not asked to hold it again.
func _asks_to_hold() -> bool:
	return GameManager.hold_shortcuts_enabled and not (_let_go and is_guiding() and main._guided_stage <= Stage.MEET)


## A tap that came too early is remembered: nothing is left to do but wait.
func _say_waiting(id: StringName, title: String, cost: Dictionary) -> Array:
	if id not in deck.snapshot.get("kept", []):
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
	if left < all and deck.bar_name == &"train":
		var one: String = title
		var more: String = DeckWords.units(type)
		if type == UnitData.UnitType.INFANTRY and not _are_all_warriors():
			one = "soldier"
			more = "soldiers"
		return ["%s more %s." % [NUMBERS[left], one if left == 1 else more], id]
	return [_say_purchase(&"train", title, TIMES[left]), id]


## Fewer than three would lose against the two who may wait there. A rival who
## is not Easy sends his own three at once.
func _needed() -> int:
	return NEW_SOLDIERS if main.ai_controller.difficulty == AIController.Difficulty.EASY else NEW_SOLDIERS * 2


func _say_shrine() -> Array:
	var have: int = _soldiers() + _soldiers_coming()
	if have == 0 and deck.bar_name != &"train" and deck.snapshot.get("kept", []).is_empty():
		return ["Your soldiers fell. " + _say_purchase(&"train", DeckWords.unit(UnitData.UnitType.INFANTRY), ""), &"train:infantry"]
	if have < _needed():
		_shrine_shown = false
		return _say_training(UnitData.UnitType.INFANTRY, _needed() - have, NEW_SOLDIERS)
	if _soldiers() < _needed():
		if main._guided_stage < Stage.VILLAGERS and _villagers() < _villagers_goal:
			return _say_training(UnitData.UnitType.VILLAGER, _villagers_goal - _villagers(), NEW_VILLAGERS)  # Meanwhile.
		return ["New Warriors are on their way.", &""]
	if _picked_soldiers() == 0:
		return ["Tap Army. It picks your soldiers.", &"army:all"]
	var shrine: Node2D = _nearest_shrine()
	if shrine == null:
		return ["Tap the map. They march there and fight.", &""]
	if not _shrine_shown and deck.held_ids().is_empty():
		if not deck.snapshot.get("fighting", false):
			_shrine_shown = true
			_shown_at = Time.get_ticks_msec()
			if not _has_looked_around():
				_glide_to(shrine.global_position)
	if _shrine_shown and Time.get_ticks_msec() - _shown_at > GLIDE_SECONDS * 2000.0 and not orders.is_in_view(shrine.global_position):
		return ["Tap the shrine on the small map: they march there.", &""]
	if shrine.get_player_id() == 1:
		return ["Tap the shrine. Take it from them.", &""]
	return ["Tap the shrine. The first side there gets %d %s." % [ShrineBonus.GIFT, ShrineBonus.prize_of(shrine, 0)], &""]


## Nothing to do for the shrine while they march there and stand in its ring.
func _say_fight() -> Array:
	if not _is_shrine_taken():
		return _say_shrine()
	var spend: Dictionary = {} if _is_fighting() else _idle_food()
	return ["", &""] if spend.is_empty() else [spend["says"], spend["target"]]


func _wants_house() -> bool:
	if _house_told or main._guided_stage == Stage.WHERE or main._guided_stage < Stage.FIRST_FIGHT or deck.snapshot.get("fighting", false):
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
	return ["Tap Homes to build a House. Everyone needs a place to live.", &"town:homes"]


func _say_goal() -> Array:
	if _is_busy() or GameManager.game_time - _since < GOAL_PAUSE:
		return ["", &""]
	return [(orders.handlers[&"field"] as FieldOrders).goal(), &""]


# --- In the middle of a match ---

## True while one of MOMENTS is on the screen. Each comes once, when it is
## needed, and ends when it was done or read, or when its moment is over.
func _teach_moment() -> bool:
	if _moment == "":
		for id: String in MOMENTS:
			if id not in _told and (is_guiding() or id in GameManager.lessons_left) and _is_moment(id):
				_begin_moment(id)
				break
		if _moment == "":
			return false
	_moment_read += DeckOrders.REFRESH_SECONDS
	if _moment_read >= (READ_SECONDS if _moment == STORM else FIGHT_READ_SECONDS) or _is_moment_over():
		_end_moment()
		_show("", &"")
		return false
	var says: Array = _say_moment()
	_show(says[0], says[1])
	return true


func _begin_moment(id: String) -> void:
	deck.say("", 0.0)
	_moment = id
	_moment_read = 0.0
	_ran = false
	_stormed = false
	_has_learned(id)


## Told, or done without being told: it never comes again.
func _has_learned(id: String) -> void:
	if id not in _told:
		_told.append(id)
	if id in GameManager.lessons_left:
		GameManager.lessons_left.erase(id)
		GameManager.save_preferences()


func _end_moment() -> void:
	_moment = ""
	_lesson_wait = LESSON_PAUSE


## A pull up means somebody: for whoever is in hand or has just left it.
func _can_add_order() -> bool:
	return _picked_soldiers() > 0 or main.game_map.selection_mgr.just_sent().any((orders.handlers[&"army"] as ArmyOrders).picker.is_fighter)


func _is_moment(id: String) -> bool:
	match id:
		HURT:
			return _badly_hurt() > 0
		FLEE:
			# The first fight is won by standing there.
			return not (is_guiding() and visit.is_near()) and _is_losing(_soldiers_here())
		STORM:
			return _orders >= ORDERS and not _stormed and _can_add_order() and not _is_busy() and deck.bar_name == &"" and (not is_guiding() or main._guided_stage >= Stage.FIRST_FIGHT)
	return false


func _is_moment_over() -> bool:
	match _moment:
		HURT:
			return _badly_hurt() == 0
		FLEE:
			return _ran or not deck.snapshot.get("fighting", false)
	return _stormed or not _can_add_order() or deck.snapshot.get("fighting", false)


func _say_moment() -> Array:
	match _moment:
		HURT:
			if deck.card(&"army:hurt").is_visible_in_tree():
				return ["Badly hurt! Tap Save hurt: he runs home and heals." if _badly_hurt() == 1 else "Badly hurt! Tap Save hurt: they run home and heal.", &"army:hurt"]
			return ["Badly hurt! Tap Army, then Save hurt.", &"army:all"]
		FLEE:
			if _picked_soldiers() == 0:
				return ["Losing a fight? Pull down on Army: they fall back.", &"army:all"]
			return ["Losing a fight? Pull down on your men: they fall back.", &""]
	main.game_map.selection_mgr.wait_for_next()
	return ["Pull up on a place: they attack everything on the way.", &""]


func _badly_hurt() -> int:
	return int(deck.snapshot.get("army", {}).get("hurt", 0)) if _soldiers_seen() > 0 else 0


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
			if now["text"] != _text and now.has("row"):
				_read = 0.0  # The next tap of the same lesson.
			_show_place(now)
	elif _lesson_wait <= 0.0 and not _is_busy() and deck.bar_name in [&"", &"train"]:
		_lesson_wait = LESSON_LOOK
		# In the open Train bar only the word on what to train is of use.
		var left: Array[String] = GameManager.lessons_left.filter(func(id: String) -> bool: return deck.bar_name == &"" or id == FirstLessons.SPEND)
		_lesson = FirstLessons.next(_facts(left), left)
		if not _lesson.is_empty():
			_read = 0.0
			GameManager.lessons_left.erase(_lesson["id"])
			GameManager.save_preferences()
			_square_at = Vector2.INF
			_show_place(_lesson)


func _close_lesson() -> void:
	_lesson = {}
	_lesson_wait = LESSON_PAUSE


## A raid you look at has no notice any more, but it still has its bell. A fight
## begins for the eye when they come, not with the first blow.
func _is_busy() -> bool:
	var field: Dictionary = deck.snapshot.get("field", {})
	return _is_enemy_seen() and _soldiers_seen() > 0 or deck.snapshot.get("fighting", false) or not field.get("raid", {}).is_empty() or field.get("bell", "") != ""


## Only what the lessons in `wanted` ask for: some of it takes a search.
func _facts(wanted: Array) -> Dictionary:
	var facts: Dictionary = {}
	var age: Dictionary = deck.snapshot.get("upgrades", {}).get("age", {})
	facts.merge({"bar": deck.bar_name, "age_ready": age.get("ready", false) and age.get("target", 0) == 2, "age_name": age.get("name", ""), "age_brings": " and ".join(str(age.get("brings", "")).rsplit(", ", true, 1)),
		"age_plans": " or ".join(PackedStringArray(age.get("plans", []).map(func(plan: Dictionary) -> String: return plan["name"])))})
	var site: Variant = main.game_map.sacred_site
	if FirstLessons.SITE in wanted and is_instance_valid(site):
		facts.merge({"wake": site.victory_wake_remaining(), "hold": site.victory_hold_time})
	if FirstLessons.ANSWER in wanted:
		facts["answer"] = (orders.handlers[&"train"] as TrainOrders).answer_in_sight()
	if FirstLessons.CAMP in wanted:
		facts["walkers"] = (orders.handlers[&"build"] as BuildOrders).long_walkers()
	if FirstLessons.PAIR in wanted:
		facts[FirstLessons.PAIR] = _places.pair()
	if FirstLessons.FIRST in wanted:
		facts[FirstLessons.FIRST] = _places.first()
	if FirstLessons.SPEND in wanted:
		facts["spend"] = _idle_food()
	facts["house_due"] = is_house_due(deck.snapshot) and not main._house_under_construction(0)
	facts["idle"] = int(deck.snapshot.get("workers", {}).get("idle", 0)) > 0 and main.game_map.selection_mgr.selected.is_empty()
	var full: Array = main.game_map.shrines.filter(func(each: Node2D) -> bool: return each.fill >= 1.0)
	facts["shrine_pays"] = ShrineBonus.kind_for(0) if full.is_empty() else ShrineBonus.prize_of(full[0], 0)
	facts["shrine_full"] = not full.is_empty() and _soldiers() >= NEW_SOLDIERS and not _is_shrine_taken()
	return facts


func _idle_food() -> Dictionary:
	var food: int = ResourceManager.get_resource(0, "food")
	var type: int = UnitData.UnitType.VILLAGER if _villagers() < GOOD_VILLAGERS else UnitData.UnitType.INFANTRY
	var offer: Dictionary = _offer(type)
	if food < IDLE_FOOD or offer["state"] != TrainOffers.State.READY or offer["queued"] >= SPEND_ON:
		return {}
	return {"food": food, "says": _say_purchase(&"train", DeckWords.unit(type), TIMES[SPEND_ON - offer["queued"]]), "target": TrainOrders.id_of(type)}


# --- What is shown ---

## A lesson that may speak of a place on the map: the view goes there once.
func _show_place(says: Dictionary) -> void:
	var place: Vector2 = says.get("place", Vector2.INF)
	if place.is_finite() and place != _square_at:
		_square_shown = true
		_square_at = place
		deck.say("", 0.0)  # "House is on its way" would stand over it.
		# The whole square, not half of it at the edge.
		var build: BuildOrders = orders.handlers[&"build"]
		if not SQUARE_CORNERS.all(func(corner: Vector2) -> bool: return build.is_in_sight(place + corner)):
			_glide_to(place)
	_show(says["text"], says["target"], place, says.get("row", false))


## He has a House beside his Barracks, or has seen the square and chose otherwise.
func _is_pair_over() -> bool:
	return _places.is_pair_known() or _square_shown and (orders.handlers[&"build"] as BuildOrders).fresh.offer.is_empty()


## The rows of Build and Upgrades reach to the middle of the screen: over them
## stands only what speaks of them (`row`). `at` wears the beacon.
func _show(text: String, target: StringName, at: Vector2 = Vector2.INF, row: bool = false) -> void:
	if not row and deck.bar_name in [&"build", &"upgrades"] and not String(target).begins_with("%s:" % deck.bar_name):
		text = ""
		target = &""
	_text = text
	# Something else may point for a moment (Homes, when there is no room).
	if is_guiding() and target != _target:
		# The next step is the best answer to the last one.
		deck.say("", 0.0)
	if deck.highlighted() != target and deck.highlighted() in [_target, &""]:
		deck.highlight(target)
	_target = target
	var place: Vector2 = at
	var pull: bool = false
	if _moment != "":
		pull = _moment == FLEE and target == &""
		place = _middle_of_the_picked() if pull else Vector2.INF
	elif _text != "" and is_guiding() and target == &"":
		if _text.begins_with("Tap the shrine") and _shrine_shown:
			var shrine: Node2D = _nearest_shrine()
			place = shrine.global_position if shrine != null else Vector2.INF
		elif main._guided_stage in [Stage.HOW_TO_WIN, Stage.LAST_WORD] and _won_left <= 0.0 and is_instance_valid(main.game_map.sacred_site):
			place = main.game_map.sacred_site.global_position
	beacon.point_to(place, pull)


func _pop_new_buttons() -> void:
	for id: StringName in POPS:
		if id not in _popped and deck.card(id).is_visible_in_tree():
			_popped.append(id)
			deck.card(id).pop()


## The view goes there, unless the player moves it himself meanwhile.
func _glide_to(place: Vector2) -> void:
	var map: Node2D = main.game_map
	var look: LookRules = (orders.handlers[&"pad"] as PadOrders).look
	_note_glide()
	var tween: Tween = main.create_tween().set_ignore_time_scale().set_trans(Tween.TRANS_SINE)
	tween.tween_method(func(at: Vector2) -> void:
		if _is_glide_undisturbed():
			look.show(at)
			_note_glide()
		else:
			tween.kill(), look.focus(), place, 0.01 if GameManager.reduced_motion else GLIDE_SECONDS)


func _note_glide() -> void:
	_glide_view = main.game_map.camera.position
	_glide_touches = main.game_map.get_camera_interaction_revision()


func _is_glide_undisturbed() -> bool:
	return main.game_map.camera.position == _glide_view and main.game_map.get_camera_interaction_revision() == _glide_touches


## He took the view somewhere a moment ago and is about to tap there.
func _has_looked_around() -> bool:
	_note_look()
	return Time.get_ticks_msec() - _looked_at < LOOKING_MSEC


func _note_look() -> void:
	var touches: int = main.game_map.get_camera_interaction_revision()
	if touches != _touches:
		_touches = touches
		_looked_at = Time.get_ticks_msec()


# --- Facts ---

func _offer(type: int) -> Dictionary:
	return TrainOffers.survey(main, (orders.handlers[&"build"] as BuildOrders).asked_types())[type]


func _town() -> TownOrders:
	return orders.handlers[&"town"]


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


func _soldiers_seen() -> int:
	return _men().filter(func(man: UnitBase) -> bool: return orders.is_in_view(man.global_position)).size()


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


func _men() -> Array:
	return main._player_units[0].filter(main._is_live_owned_fighter)


func _men_at_shrine() -> bool:
	return _men().any(func(man: UnitBase) -> bool:
		return main.game_map.shrines.any(func(each: Node2D) -> bool: return man.global_position.distance_to(each.global_position) <= FirstVisit.AT_SHRINE))


## They have something else to do than the shrine.
func _are_men_away() -> bool:
	return not _is_shrine_taken() and _men().any(func(man: UnitBase) -> bool: return man.current_state in [UnitBase.State.MOVING, UnitBase.State.ATTACKING])


func _is_fighting() -> bool:
	return visit.is_near() or _men().any(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.ATTACKING and is_instance_valid(man.attack_target))


func _is_enemy_near() -> bool:
	var men: Array = _men()
	return (orders.handlers[&"field"] as FieldOrders).armed_enemies().any(func(foe: UnitBase) -> bool:
		return foe.unit_type != UnitData.UnitType.SCOUT and men.any(func(man: UnitBase) -> bool: return FieldOrders.tiles_between(man.global_position, foe.global_position) <= NEAR_ENEMY_TILES))


func _is_enemy_seen() -> bool:
	return main._player_units[1].any(func(foe: Variant) -> bool:
		return is_instance_valid(foe) and foe.current_state != UnitBase.State.DEAD and orders.is_in_view(foe.global_position) and main.game_map.is_entity_visible_to_player(foe, 0))


func _are_all_warriors() -> bool:
	var offers: Dictionary[int, Dictionary] = TrainOffers.survey(main)
	return int(offers[UnitData.UnitType.ARCHER]["queued"]) + int(offers[UnitData.UnitType.CAVALRY]["queued"]) == 0 \
		and _men().all(func(man: UnitBase) -> bool: return man.unit_type == UnitData.UnitType.INFANTRY)


func _is_site_a_goal() -> bool:
	var site: Variant = main.game_map.sacred_site
	return is_instance_valid(site) and _men().any(func(man: UnitBase) -> bool: return man.current_state != UnitBase.State.IDLE and FieldOrders.tiles_between(man.move_target, site.global_position) <= SITE_TILES)


func _is_shrine_mine() -> bool:
	return main.game_map.shrines.any(func(each: Node2D) -> bool: return each.get_player_id() == 0 and each.get_capture_progress() >= 1.0)


## Where a finger can press on them. INF while none is in view.
func _middle_of_the_picked() -> Vector2:
	var men: Array = main.game_map.selection_mgr.selected.filter(func(one: Variant) -> bool: return main._is_live_owned_fighter(one) and orders.is_in_view(one.global_position))
	return Vector2.INF if men.is_empty() else PullBack.middle(men)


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
	return {"villagers": _villagers_goal, "since": _since, "told": _told.duplicate(), "stock": _stock, "orders": _orders, "house_told": _house_told, "declined": _declined, "visit": visit.capture()}


## A save from before this guide has no goal: it counts from now.
func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	_villagers_goal = int(saved.get("villagers", 0))
	_told.assign(saved.get("told", []))
	_stock = str(saved.get("stock", ""))
	_orders = int(saved.get("orders", 0))
	_house_told = bool(saved.get("house_told", false))
	_declined = bool(saved.get("declined", false))
	visit.restore(saved.get("visit", {}))
	_won_told = visit.won
	_since = float(saved.get("since", GameManager.game_time))
	_read = 0.0
