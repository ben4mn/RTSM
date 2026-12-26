class_name FieldOrders
extends DeckHandler
## Everything around the pads: the minimap, the Sacred chip, pause, and what
## the notice row says. Orders are `field:*`.

## How long after the last hit a raid still counts as going on.
const RAID_SECONDS := 8.0
## And how long after the last raider whom one has seen there is dead or gone.
const OVER_SECONDS := 1.0
## One raider alone calls for no bell, unless he went for a villager so short a time ago.
const STRIKES_SECONDS := 3.0
## Hits closer together than this are one raid, in tiles.
const RAID_TILES := 9.0
## Villagers or buildings hit this near to a Town Center: a raid on that town.
const TOWN_TILES := 18.0
## Soldiers who fight this near to one fight for the town too.
const TOWN_FIGHT_TILES := 14.0
const SITE_TILES := 6.0
## A blow this near to a building of yours, with no villager about, struck it.
const BUILDING_TILES := 4.0
## Whoever stands this near to a raider belongs to the same fight.
const FIGHT_TILES := 5.0
## So high above its middle a building ends.
const ROOF := 80.0
## Two enemies this near to a town put its villagers in danger, also before the
## first hit.
const DANGER_TILES := 9.0
const DANGER_ENEMIES := 2
## A longer step than this between two looks is a loaded match: what is new in
## it is no news.
const JUMP_SECONDS := 3.0
## The site is being lost if its hold fell this short a time ago.
const FALL_SECONDS := 1.0
## A hint older than this is no help any more.
const HINT_SECONDS := 60.0
## One short buzz for a new raid you do not see.
const BUZZ_MSEC := 80
const GOAL_SECONDS := 8.0
## Older small news is not told any more.
const ASIDE_MSEC := 5000
const TAKEN_SECONDS := 6.0
## The Sacred Site is yours and open, and nobody has stood in the ring for so long. Not
## told again for a while: in a fight people step in and out.
const EMPTY_SECONDS := 1.0
const EMPTY_TOLD_SECONDS := 20.0
## So often in a match, after a tap on the small map has sent somebody, the line says
## how to look there instead.
const HELP_LOOKS := 2
## A tap on the small map only looks when those in hand have had an order. One more on
## the same place, this long after it, sends them there.
const AGAIN_MSEC := 150
const AGAIN_ENDS_MSEC := 10000
## Against so many times those who are at a raid Army is offered to call the others.
const TOO_FEW := 1.5
const GONE := "They are gone."
## After a tap on a raid its card leads back for so long.
const BACK_MSEC := 10000
## When its card has just turned to another raid a tap means the one before.
const TURNED_MSEC := 500
const MARCH := preload("res://scripts/main/attack_march_cohesion.gd")
## A new wait is told, not the same one twice.
const WAIT_TOLD_SECONDS := 3.0
const NO_FIGHT := "Scouts do not fight."
const PLAN_ICONS: Dictionary[String, String] = {"raiders": "attack", "settlers": "build", "besiegers": "attack", "guardians": "sacred"}

var notices := NoticeRules.new()

## {place: Vector2, at: game seconds, struck: bool, struck_at: of the last blow}, one for
## each raid on villagers or buildings. Not struck: he is in the town and has hit nobody yet.
var _hits: Array[Dictionary] = []
## {key, rank, place, view, count, where, also, other, keys} of the raid in the notice
## row, or {}. `also` names a second place that is attacked now, `other` is the raid
## there, `keys` are those of all raids that are news.
var _raid: Dictionary = {}
## {"raid", "until": msec} of the one its card showed before, or {}.
var _raid_before: Dictionary = {}
## The keys of all raids now, also of those in view.
var _raid_keys: Array = []
## The raid that was in the row last, for a tap that comes too late.
var _last_raid: Dictionary = {}
## What a tap on a raid led away from, or {}: {"focus": the place in the middle of
## the view, "people": [{"unit": weak reference, "sent": you have sent him elsewhere
## since}], "ordered": they had had an order, "raids": the keys told by then,
## "until": msec}.
var _back: Dictionary = {}
var _waited_at: float = -INF
## "hide", "work" or "", and the town whose bell it is (null: no bell rang).
var _bell: String = ""
## Villagers with more enemy soldiers near them than guards (RaidWarning).
var _threatened: Array[UnitBase] = []
var _bell_town: BuildingBase
var _bell_now: bool = false
## Town -> when a raider there last went for a villager.
var _strikes_at: Dictionary[int, float] = {}
var _news: Array[Dictionary] = []
var _ticked_at: int = 0
## [text, action, game seconds] of a hint that waits for the end of a fight.
var _hint: Array = []
## [text, msec] of small news that waits for a free line; the newest.
var _aside: Array = []
## When the Sacred Site became yours and the line has not told so yet (msec).
var _taken_at: int = -ASIDE_MSEC - 1
var _wake: float = INF
## How far the site is held, and when that last fell.
var _hold: float = 0.0
var _hold_fell_at: float = -INF
var _empty_since: float = INF
var _empty_told: float = -INF
var _age: int = 0
var _played: float = 0.0
## The Sacred Site was fully yours at the last look.
var _held: bool = false
var _goal_told: bool = false
## How many Town Centers of yours and of theirs had fallen at the last look.
var _towns_fallen: Array[int] = [0, 0]
## Where the picked people were last sent.
var _sent_to := Vector2i.ZERO
## Whoever is in hand as a finger lands on the small map goes there when it lifts.
var _sends_on_lift: bool = false
var _looks_told: int = 0
## The tap that has only looked, or {}: its finger (see _touch_small_map) and {"goal", "who":
## those in hand, "msec"}.
var _looked: Dictionary = {}
## The finger that is down is the second one there.
var _is_again: bool = false
## And where it sends them: beside the mark the first one has shown, still that mark.
var _again_to := Vector2.INF
## Where the small map is sending somebody just now.
var _sending_to := Vector2.INF


func ready() -> void:
	main.home_attacked.connect(_note_hit)
	main.game_map.selection_mgr.move_command.connect(func(tile: Vector2i) -> void: _sent_to = tile)
	main.game_map.selection_mgr.order_given.connect(_on_order_given)
	deck.register_handler(&"news", orders.carry_out.bind(self))
	main.hud.notice_router = tell
	main.hud.notice_retirer = func(text: String) -> void: notices.forget(NoticeRules.sort(text)["text"])
	_age = GameManager.get_player_age(0)
	_ticked_at = Time.get_ticks_msec()
	var small_map := deck.panel(ControlDeck.MINIMAP_AREA) as FieldMinimap
	small_map.pulled_by = func(stroke: PullRules.Stroke) -> TapRules.Order: return main.game_map.selection_mgr.small_pull(stroke, _army().is_button_held())
	small_map.hand_at = _army().hand_at
	small_map.sends_scout = main.game_map.selection_mgr.is_scout_in_hand
	small_map.enemy_at = func(point: Vector2) -> bool: return main.game_map.selection_mgr.enemy_at(point) != null


func handle(id: StringName, args: Dictionary) -> void:
	match id:
		&"field:look":
			_touch_small_map(args["kind"], main.hud.get_minimap_world(args["position"]), main.hud.get_minimap_world(args.get("goal", args["position"])),
				{"at": args.get("at", Vector2.INF), "marked": args.get("marked", false), "pressed": args.get("pressed", 0)})
			return
	if args["kind"] != &"tap":
		return
	var now: int = Time.get_ticks_msec()
	match id:
		&"field:pause":
			main._on_pause_requested()
		&"field:sacred":
			var site: Variant = main.game_map.sacred_site
			if is_instance_valid(site):
				_look_at(site.global_position)
				deck.say(SacredChip.sentence(site.get_status(), deck.snapshot.get("selection", {}).get("fighters", 0)))
		&"field:raid":
			if _back.is_empty():
				_go_to_raid(_raid_before["raid"] if now < int(_raid_before.get("until", 0)) else _raid)
			else:
				_go_back()
		&"field:bell":
			_answer_bell()
		OfferCard.ACCEPT:
			_flag().accept()
		&"news:first", &"news:second":
			(deck.panel(&"notices") as NoticeLane).act(id)


## With the Scout or soldiers you have just picked in hand, or a thumb on Army or a type
## button, a tap sends them to `goal` when the finger lifts, in a fight too, and a stroke
## up or down says "attack all the way" or "run there". A drag, and every other tap, looks at
## `place`. Soldiers who have had their order go with the second tap on the same place.
## `finger`: {"at": where on the small map it landed, "marked": `goal` is a mark there,
## "pressed": when}.
func _touch_small_map(kind: StringName, place: Vector2, goal: Vector2, finger: Dictionary = {}) -> void:
	if not place.is_finite():
		return
	if kind in [&"pull_up", &"pull_down"]:
		_army().finish_press()
		_sending_to = goal
		_army().pull_to(PullRules.Stroke.UP if kind == &"pull_up" else PullRules.Stroke.DOWN, goal)
		_sending_to = Vector2.INF
		return
	if kind == &"down" or kind == &"tap" and _army().is_button_held():
		_is_again = false
		_sends_on_lift = _can_send(goal)
		if not _sends_on_lift and _could_send_again():
			_is_again = _is_same_place(goal, finger)
			_sends_on_lift = _is_again
			_again_to = _looked["goal"] if _is_again and _looked["marked"] and not finger["marked"] else goal
			if not _is_again:
				# It shows where they would go.
				place = goal
				var hand: Array[Node2D] = main.game_map.selection_mgr.selected.duplicate()
				_looked = finger.merged({"goal": goal, "who": hand, "msec": Time.get_ticks_msec()})
				_army().note_look()
				var count: int = hand.filter(_army().picker.is_fighter).size()
				deck.say("Tap there again: %d %s." % [count, "goes" if count == 1 else "go"])
	if kind == &"drag_move":
		_looked = {}
	if kind == &"drag_move" or not _sends_on_lift:
		if kind != &"tap":
			(orders.handlers[&"pad"] as PadOrders).look.show(place, true)
		if kind == &"drag_move":
			_looks_told = HELP_LOOKS
	elif kind == &"tap":
		if _is_again:
			goal = _again_to
		_army().finish_press()
		_sending_to = goal
		if main.game_map.selection_mgr.is_scout_in_hand():
			main.game_map.selection_mgr.send_scout(goal)
		else:
			_army().send_to(goal)
		_sending_to = Vector2.INF
		if _looks_told < HELP_LOOKS and not _is_again:
			_looks_told += 1
			_aside = ["Drag the small map to look.", Time.get_ticks_msec()]


## Soldiers are in hand whom one more tap may send.
func _could_send_again() -> bool:
	var selection: SelectionManager = main.game_map.selection_mgr
	return not selection.deck_tap.is_valid() and selection.picked_kind() == TapRules.Picked.SOLDIERS


## The tap before has looked here, and the same people are in hand, or who is left of them.
## Beside a mark it means the mark; another mark is another place, but the mark of a
## fight wanders with every hit.
func _is_same_place(goal: Vector2, finger: Dictionary) -> bool:
	if _looked.is_empty():
		return false
	var ago: int = int(finger["pressed"]) - int(_looked["msec"])
	if ago < AGAIN_MSEC or ago > AGAIN_ENDS_MSEC or not main.game_map.selection_mgr.selected.all(func(node: Variant) -> bool: return node in _looked["who"]):
		return false
	if tiles_between(goal, _looked["goal"]) <= SITE_TILES:
		return true
	return finger["at"].distance_to(_looked["at"]) <= FieldMinimap.SAME_PLACE and not (_looked["marked"] and finger["marked"])


## A tap on the small map, at `goal`, sends somebody. While a building waits for its place
## it looks for that.
func _can_send(goal: Vector2 = Vector2.INF) -> bool:
	var selection: SelectionManager = main.game_map.selection_mgr
	return not selection.deck_tap.is_valid() and (selection.is_scout_in_hand() or _army().can_send(goal) or _army().is_button_held())


## Everything the match announces comes through here.
## `action`: what a tap on the notice does, if anything. A hint waits for the
## end of a fight you watch; the newest one counts.
func tell(text: String, action: Callable = Callable(), hint: bool = false) -> void:
	if hint and deck.snapshot.get("fighting", false):
		_hint = [text, action, GameManager.game_time]
		return
	var said: Dictionary = NoticeRules.sort(text)
	var site: Variant = main.game_map.sacred_site
	if said["rank"] == NoticeRules.SACRED and is_instance_valid(site):
		if site.victory_wake_remaining() > SacredChip.NEAR_SECONDS:
			return
		if said["text"] == NoticeRules.THEY_HOLD:
			said["note"] = "They win in %s" % SacredChip.clock(site.get_status()["remaining"])
	match said["to"]:
		NoticeRules.To.LANE:
			notices.offer(said["text"], said["icon"], said["rank"], said["note"], action if said["place"] else Callable())
		NoticeRules.To.LINE:
			deck.say(said["text"])
		NoticeRules.To.ASIDE:
			if deck.is_saying():
				_aside = [said["text"], Time.get_ticks_msec()]
			else:
				deck.say(said["text"])


func add_to_snapshot(snapshot: Dictionary) -> void:
	var alarms: Array[Vector2] = []
	for hit: Dictionary in _hits:
		alarms.append(hit["place"])
	snapshot["field"] = {"clock": SacredChip.clock(floorf(GameManager.game_time)), "sacred": _sacred(),
		"raid": _raid if _back.is_empty() else {}, "back": _back_words(), "bell": _bell, "bell_now": _bell_now, "news": _news, "alarms": alarms,
		"fights": _fights(), "towns": _army()._their_towns(), "camps": _army()._their_towns(BuildingData.BuildingType.RESOURCE_CAMP), "sends": _can_send(),
		"offer": _flag().offer() if _flag() != null else "", "behind_map": _is_fight_behind_map()}


## Soldiers of yours who strike a man, or enemies who can, stand behind the small map.
func _is_fight_behind_map() -> bool:
	var small_map := deck.panel(ControlDeck.MINIMAP_AREA) as FieldMinimap
	var screen: Transform2D = main.get_viewport().get_canvas_transform()
	var is_hidden: Callable = func(unit: UnitBase) -> bool: return small_map.hides(screen * (unit.get_visual_position() + ArmyPicker.BODY))
	return armed_enemies().any(is_hidden) or main._player_units[0].any(func(entry: Variant) -> bool:
		return main._is_live_owned_fighter(entry) and entry.current_state == UnitBase.State.ATTACKING and is_instance_valid(entry.attack_target) and is_hidden.call(entry))


## Where soldiers of yours were hit lately, for a tap on the small map beside it.
func _fights() -> Array:
	if main._battlefield_feedback == null:
		return []
	return main._battlefield_feedback.fronts.filter(func(front: Dictionary) -> bool: return GameManager.game_time - float(front["last_hit"]) <= RAID_SECONDS) \
		.map(func(front: Dictionary) -> Vector2: return front["position"])


## Somebody strikes your villagers or buildings, or walks through your town.
func is_raided() -> bool:
	return not _hits.is_empty()


func tick() -> void:
	var now: int = Time.get_ticks_msec()
	# A pause, or a phone that slept, is not time to read a notice.
	var passed: int = mini(now - _ticked_at, 500)
	_ticked_at = now
	_hits = _hits.filter(func(hit: Dictionary) -> bool: return GameManager.game_time - float(hit["at"]) <= RAID_SECONDS)
	var enemies: Array[UnitBase] = armed_enemies()
	_threatened = RaidWarning.threatened(main._player_units[0], enemies, main._player_units[0])
	_follow_raiders(enemies)
	_hits = _hits.filter(func(hit: Dictionary) -> bool: return not _is_over(hit, hit["place"], hit["at"], enemies))
	# What a thumb already presses keeps its meaning until it lifts.
	if not deck.card(&"field:raid").is_held():
		var shown: Dictionary = _raid
		var before: String = shown.get("key", "")
		_raid = _find_raid(enemies)
		if before != "" and not _raid.is_empty() and _raid["key"] != before:
			_raid_before = {"raid": shown, "until": now + TURNED_MSEC}
		_look_at_back()
		if not _raid.is_empty() and _back.is_empty():
			_last_raid = _raid
			if _raid["key"] != before and notices.is_rested(_raid["key"]) and (OS.has_feature("mobile") or OS.has_feature("web")):
				Input.vibrate_handheld(BUZZ_MSEC)
			notices.note_shown(_raid["key"])
	if not deck.card(&"field:bell").is_held():
		_find_bell(enemies)
	var loaded: bool = absf(GameManager.game_time - _played) > JUMP_SECONDS
	_played = GameManager.game_time
	if loaded:
		_hits.clear()
		_hold_fell_at = -INF
		_wake = INF
		_age = GameManager.get_player_age(0)
		_held = _is_held()
		_back = {}
	_watch_site()
	_watch_age()
	_watch_towns(loaded)
	_tell_goal()
	_tell_waits()
	if not _hint.is_empty() and not deck.snapshot.get("fighting", false):
		if GameManager.game_time - float(_hint[2]) <= HINT_SECONDS and not loaded:
			tell(_hint[0], _hint[1])
		_hint = []
	if not _aside.is_empty() and (not deck.is_saying() or loaded):
		if now - int(_aside[1]) <= ASIDE_MSEC and not loaded:
			deck.say(_aside[0])
		_aside = []
	var free: Array[int] = (deck.panel(&"notices") as NoticeLane).places(not _raid.is_empty() or not _back.is_empty() or _bell == "hide", _bell != "")
	_news = notices.advance(passed, deck.snapshot.get("fighting", false), free)


## Distance on the ground in tiles: the field is seen from an angle.
static func tiles_between(a: Vector2, b: Vector2) -> float:
	return on_ground(a - b).length()


## A step in the world as a step on the ground, in tiles.
static func on_ground(step: Vector2) -> Vector2:
	var flat: Vector2 = step / Vector2(MapData.TILE_WIDTH, MapData.TILE_HEIGHT)
	return Vector2(flat.x + flat.y, flat.y - flat.x)


## The rival's white flag; null online.
func _flag() -> Node:
	return main.get_node_or_null("WhiteFlag")


# --- Looking ---

func _look_at(place: Vector2) -> void:
	(orders.handlers[&"pad"] as PadOrders).look.show(place)


func _sacred() -> Dictionary:
	var site: Variant = main.game_map.sacred_site
	if not is_instance_valid(site):
		return {}
	var status: Dictionary = site.get_status()
	# After a fight the site still says "contested" while the winner takes it,
	# and "capturing" while your half-made hold runs out with nobody there.
	if GameManager.game_time - _hold_fell_at <= FALL_SECONDS:
		if status["phase"] == "contested":
			status["phase"] = "neutralizing"
		elif status["phase"] == "capturing" and status["owner"] == 0:
			status["phase"] = "unguarded"
	status["wake_total"] = SkirmishData.get_sacred_wake_seconds(GameManager.get_match_mode())
	return status


func _watch_site() -> void:
	var site: Variant = main.game_map.sacred_site
	if not is_instance_valid(site):
		return
	if site.capture_progress < _hold:
		_hold_fell_at = GameManager.game_time
	_hold = site.capture_progress
	if _is_held() and not _held:
		_taken_at = Time.get_ticks_msec()
	_held = _is_held()
	# It waits until the answer to your last tap has been read.
	if _held and not deck.is_saying() and Time.get_ticks_msec() - _taken_at <= ASIDE_MSEC:
		deck.say(SacredChip.taken(site.get_status()), TAKEN_SECONDS)
		_taken_at = -ASIDE_MSEC - 1
	_watch_ring(site)
	var wake: float = site.victory_wake_remaining()
	if is_finite(_wake):
		if _wake > SacredChip.NEAR_SECONDS and wake <= SacredChip.NEAR_SECONDS and wake > 0.0:
			tell("Sacred Site opens in %s. Hold it to win." % SacredChip.clock(SacredChip.NEAR_SECONDS))
	_wake = wake


func _watch_ring(site: Node2D) -> void:
	if site.owning_player != 0 or site.get_status()["phase"] != "unguarded" or site.victory_timer <= 0.0:
		_empty_since = INF
		return
	_empty_since = minf(_empty_since, GameManager.game_time)
	if GameManager.game_time - _empty_since >= EMPTY_SECONDS and absf(GameManager.game_time - _empty_told) > EMPTY_TOLD_SECONDS:
		_empty_told = GameManager.game_time
		tell("Sacred Site empty", _look_at.bind(site.global_position))


## A Town Center fell and the match goes on: how many still stand. Theirs gets a fanfare.
func _watch_towns(loaded: bool) -> void:
	var fallen: Array = main._stats[0].get("fallen_towns", [[0, 0], [0, 0]])
	for side: int in 2:
		var count: int = int(fallen[side][0])
		var standing: int = int(fallen[side][1])
		if count > _towns_fallen[side] and not loaded:
			tell("%s Town Center fell. %s" % ["Your" if side == 0 else "Their", "1 more stands" if standing == 1 else "%d more stand" % standing], _look_at_their_town)
			AudioManager.play_ui("sacred_lost" if side == 0 else "age_up")
		_towns_fallen[side] = count


## The nearest one of theirs one has seen.
func _look_at_their_town() -> void:
	var here: Vector2 = main.game_map.camera.position
	var towns: Array[Vector2] = _army()._their_towns()
	if towns.is_empty():
		deck.say("You have not found it yet.")
		return
	towns.sort_custom(func(a: Vector2, b: Vector2) -> bool: return tiles_between(a, here) < tiles_between(b, here))
	_look_at(towns[0])


func _is_held() -> bool:
	var site: Variant = main.game_map.sacred_site
	return is_instance_valid(site) and site.owning_player == 0 and site.capture_progress >= 1.0


## Once, as the match begins. The guided start says it in its last sentence.
func _tell_goal() -> void:
	if _goal_told:
		return
	_goal_told = true
	if GameManager.game_time < JUMP_SECONDS and not main._guided_opening_active:
		deck.say(goal(), GOAL_SECONDS)


## Nothing on the map shows their town before it is found: the sentence does.
func goal() -> String:
	var wake: float = SkirmishData.get_sacred_wake_seconds(GameManager.get_match_mode())
	return "Their Town Center is far %s. Destroy it, or hold the Sacred Site%s." % ["right" if _is_home_left() else "left", " from " + SacredChip.clock(wake) if wake > 0.0 else ""]


func _is_home_left() -> bool:
	return not is_instance_valid(main._player_town_center) or main._player_town_center.global_position.x < main.game_map.sacred_site.global_position.x


## Those ahead on a march stop before the goal: that is no order that got lost.
func _tell_waits() -> void:
	var who: Vector2i = MARCH.who_waits_now(main)
	if who.x == 0:
		return
	if absf(GameManager.game_time - _waited_at) > WAIT_TOLD_SECONDS:
		deck.say("%d wait%s for the other%s." % [who.x, "s" if who.x == 1 else "", "" if who.y == 1 else " %d" % who.y])
	_waited_at = GameManager.game_time


func _on_order_given(order: TapRules.Order, _target: Node2D) -> void:
	_looked = {}
	if _sending_to.is_finite() and order != TapRules.Order.NONE:
		(deck.panel(ControlDeck.MINIMAP_AREA) as FieldMinimap).plant_flag(_sending_to)
	var picker: Node2D = main.game_map.selection_mgr
	for entry: Dictionary in _back.get("people", []):
		entry["sent"] = entry["sent"] or entry["unit"].get_ref() in picker.selected
	if order == TapRules.Order.WALK and picker._enemy_near(main.game_map.tile_to_world(_sent_to)) != null \
			and picker.selected.any(func(unit: Node2D) -> bool: return unit is UnitBase and unit.unit_type == UnitData.UnitType.SCOUT):
		deck.say(NO_FIGHT)


## Your new age does not wait for the end of a fight: after it, it is old news.
func _watch_age() -> void:
	var age: int = GameManager.get_player_age(0)
	if age > _age:
		var plan: Dictionary = Plans.of(0, age) if TechData.AGE_PLANS.has(age) else {}
		notices.offer("You reached %s" % DeckWords.AGES[age], "age_up", NoticeRules.FALL, UpgradeText.age_brings(age) if plan.is_empty() else Plans.words(plan))
		if _age > 0 and age == 2 and GameManager.first_hints_left > 0 and Firsts.is_open(0) and (NetworkSession.is_network_match() or FirstLessons.FIRST not in GameManager.lessons_left):
			GameManager.first_hints_left -= 1
			GameManager.save_preferences()
			notices.offer("What do you build first?", "build", NoticeRules.PLAN, "Range: cheaper Archers. Stable: cheaper Riders. Smithy: +1 damage.")
	_age = age


## Stands for the news that the rival has reached the age.
func tell_plan(player: int, plan: String) -> void:
	if player == 0 or plan.is_empty():
		return
	var rival: String = main.named_rival()
	var note: String = ""
	match plan:
		"raiders":
			note = "Watch your workers"
		"settlers":
			note = "They may build a second town" if rival.is_empty() else "A second town is coming"
			if not NetworkSession.is_network_match() and main.ai_controller._second_town_delay() < 0.0:
				note = ""
		"besiegers":
			note = "Siege comes. Riders beat it."
		"guardians":
			note = "%s the Site in %s" % ["They hold" if rival.is_empty() else "He holds", TechData.GUARDIANS_CLOCK]
	notices.offer("%s chose %s" % ["The rival" if rival.is_empty() else "The " + rival, Plans.describe(plan)["name"]],
		PLAN_ICONS[plan], NoticeRules.PLAN, note)


## The gift of a first Range, Stable or Smithy, yours or theirs.
func tell_first(player: int, gift: Dictionary) -> void:
	if not gift.is_empty():
		notices.offer(gift["name"] if player == 0 else "Their %s" % Plans.in_a_sentence(gift["name"]), "research", NoticeRules.PLAN, gift["line"] if player == 0 else gift["their_line"])


# --- Raids ---

func _note_hit(place: Vector2, struck: bool = true) -> void:
	for hit: Dictionary in _hits:
		if tiles_between(hit["place"], place) <= RAID_TILES:
			hit["place"] = place
			hit["at"] = GameManager.game_time
			hit["struck"] = hit["struck"] or struck
			if struck:
				hit["struck_at"] = GameManager.game_time
			return
	_hits.append({"place": place, "at": GameManager.game_time, "struck": struck, "struck_at": GameManager.game_time if struck else -INF})


## A raid on a town begins with the first enemy who fights and enters it, goes
## on while one of them is there, and is where he is.
func _follow_raiders(enemies: Array[UnitBase]) -> void:
	for town: BuildingBase in _towns():
		var inside: Array[UnitBase] = enemies.filter(func(enemy: UnitBase) -> bool:
			return enemy.unit_type != UnitData.UnitType.SCOUT and tiles_between(enemy.global_position, town.global_position) <= TOWN_TILES)
		if inside.is_empty():
			continue
		var raided: bool = false
		for hit: Dictionary in _hits:
			var place: Vector2 = hit["place"]
			if tiles_between(place, town.global_position) > TOWN_TILES:
				continue
			raided = true
			var nearest: UnitBase = inside.reduce(func(best: UnitBase, enemy: UnitBase) -> UnitBase:
				return enemy if enemy.global_position.distance_squared_to(place) < best.global_position.distance_squared_to(place) else best)
			if tiles_between(nearest.global_position, place) <= RAID_TILES:
				hit["at"] = GameManager.game_time
				hit["place"] = nearest.global_position
		if not raided:
			_note_hit(inside[0].global_position, false)


## Whoever struck there was seen, and is dead, or has left the town's reach (the place,
## where no town is), for a moment already. One who slips into the dark near by counts.
func _is_over(attack: Dictionary, place: Vector2, last_hit: float, enemies: Array[UnitBase]) -> bool:
	if last_hit > float(attack.get("over_at", INF)) + OVER_SECONDS:
		attack.erase("over_at")
	var town: BuildingBase = _town_at(place, TOWN_TILES)
	var in_reach: Callable = func(enemy: UnitBase) -> bool:
		return tiles_between(enemy.global_position, place) <= RAID_TILES if town == null else tiles_between(enemy.global_position, town.global_position) <= TOWN_TILES
	var there: Array[UnitBase] = enemies.filter(func(enemy: UnitBase) -> bool: return enemy.unit_type != UnitData.UnitType.SCOUT and in_reach.call(enemy))
	# Each with the place where he was seen last.
	var known: Dictionary = attack.get("raiders", {})
	var left: Dictionary = {}
	for id: int in known:
		var raider: UnitBase = instance_from_id(id) as UnitBase
		if raider == null:
			if _may_hide(known[id]):
				left[id] = known[id]
		elif raider.current_state != UnitBase.State.DEAD and in_reach.call(raider) and not _is_in_sight(raider.global_position):
			left[id] = raider.global_position
	for enemy: UnitBase in there:
		left[enemy.get_instance_id()] = enemy.global_position
	attack["raiders"] = left
	if not left.is_empty():
		attack.erase("over_at")
	elif not known.is_empty():
		attack["over_at"] = GameManager.game_time
	return GameManager.game_time - float(attack.get("over_at", INF)) >= OVER_SECONDS


## A guest loses an enemy's picture when he falls, and also when he steps into the dark.
func _may_hide(place: Vector2) -> bool:
	return NetworkSession.is_client() and [Vector2(64, 32), Vector2(-64, 32), Vector2(64, -32), Vector2(-64, -32)].any(func(step: Vector2) -> bool: return not _is_in_sight(place + step))


func _town_at(place: Vector2, reach: float) -> BuildingBase:
	var best: BuildingBase = null
	for town: BuildingBase in _towns():
		var far: float = tiles_between(town.global_position, place)
		if far <= reach and (best == null or far < tiles_between(best.global_position, place)):
			best = town
	return best


## The attack you do not see: on a town first, then on villagers elsewhere,
## then on soldiers. The one that is already shown stays while it goes on. A
## battle of your soldiers that you looked at is not told again for a while.
func _find_raid(enemies: Array[UnitBase]) -> Dictionary:
	var shown: String = _raid.get("key", "")
	var raids: Array[Dictionary] = []
	for hit: Dictionary in _hits:
		raids.append(_name_place(hit["place"], false))
	# Of a raid in view he may stand outside the picture or under a button.
	var seen: Array[Dictionary] = _hits.filter(func(hit: Dictionary) -> bool: return _is_shown(hit["place"]))
	for villager: UnitBase in _threatened:
		if not seen.any(func(hit: Dictionary) -> bool: return tiles_between(hit["place"], villager.global_position) <= RAID_TILES):
			raids.append(_name_place(villager.global_position, false).merged({"feared": true}))
	for front: Dictionary in main._battlefield_feedback.fronts:
		if GameManager.game_time - float(front["last_hit"]) <= RAID_SECONDS and main._battlefield_feedback._front_kind(front["target"]) == "BATTLE" \
				and not _is_over(front, front["position"], front["last_hit"], enemies):
			raids.append(_name_place(front["position"], true))
	_raid_keys = raids.map(func(raid: Dictionary) -> String: return raid["key"])
	raids = raids.filter(func(raid: Dictionary) -> bool:
		if _is_shown(raid["place"]):
			notices.note_shown(raid["key"])
			return false
		return true)
	for raid: Dictionary in raids:
		var near: Array[UnitBase] = _enemies_there(enemies, raid["place"])
		raid["enemies"] = near.size()
		# The edge of a battle you watch is no news, nor are workers out there whom nobody
		# has struck, while you see who comes near them.
		raid["watched"] = (raid["soldiers"] or raid.has("feared") and raid["rank"] > 0) and near.any(func(enemy: UnitBase) -> bool: return orders.is_in_view(enemy.global_position))
	raids = raids.filter(func(raid: Dictionary) -> bool: return not raid["watched"])
	raids.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["rank"] != b["rank"]:
			return a["rank"] < b["rank"]
		if a["key"] != b["key"]:
			return a["key"] == shown or b["key"] != shown and a["key"] < b["key"]
		return a["enemies"] > b["enemies"])
	var fresh: Array[Dictionary] = raids.filter(func(raid: Dictionary) -> bool: return raid["key"] == shown or not raid["soldiers"] or notices.is_rested(raid["key"]))
	if fresh.is_empty():
		return {}
	var best: Dictionary = fresh[0]
	best["keys"] = fresh.map(func(raid: Dictionary) -> String: return raid["key"])
	best["count"] = "Attack" if best["enemies"] == 0 else ("1 enemy" if best["enemies"] == 1 else "%d enemies" % best["enemies"])
	var other: int = raids.find_custom(func(raid: Dictionary) -> bool: return raid["key"] != best["key"])
	if other >= 0:
		best["also"] = "also " + raids[other]["where"]
		best["other"] = raids[other]
	return best


## Behind a button you do not see them.
func _is_shown(place: Vector2) -> bool:
	return main._battlefield_feedback._is_on_screen(place) and not deck.covers(main.game_map.get_viewport().get_canvas_transform() * place)


## Those near the place, and who stands beside one of them.
static func _enemies_there(enemies: Array[UnitBase], place: Vector2) -> Array[UnitBase]:
	var near: Array[UnitBase] = enemies.filter(func(enemy: UnitBase) -> bool: return tiles_between(enemy.global_position, place) <= RAID_TILES)
	return enemies.filter(func(enemy: UnitBase) -> bool:
		return enemy in near or near.any(func(other: UnitBase) -> bool: return tiles_between(other.global_position, enemy.global_position) <= FIGHT_TILES))


func _name_place(place: Vector2, soldiers: bool) -> Dictionary:
	var town: BuildingBase = _town_at(place, TOWN_FIGHT_TILES if soldiers else TOWN_TILES)
	if town != null:
		return {"key": _key_of(town), "rank": 0, "place": place, "soldiers": soldiers, "where": "at " + town_name(_towns().find(town))}
	if not soldiers:
		return {"key": "raid:villagers", "rank": 1, "place": place, "soldiers": false, "where": "at your " + _struck_there(place)}
	var site: Variant = main.game_map.sacred_site
	if is_instance_valid(site) and tiles_between(site.global_position, place) <= SITE_TILES:
		return {"key": "raid:site", "rank": 2, "place": place, "soldiers": true, "where": "at the Sacred Site"}
	for shrine: Node2D in main.game_map.shrines:
		if tiles_between(shrine.global_position, place) <= SITE_TILES:
			var name: String = ShrineBonus.name_of(shrine, main.game_map.shrines)
			return {"key": "raid:" + name, "rank": 2, "place": place, "soldiers": true, "where": "at the " + name}
	var building: BuildingBase = _building_at(place, SITE_TILES)
	return {"key": "raid:army", "rank": 3, "place": place, "soldiers": true, "where": "at your " + (_soldiers_at(place) if building == null else DeckWords.building(building.building_type))}


static func _key_of(town: BuildingBase) -> String:
	return "raid:%d" % town.get_instance_id()


## "workers", or "Barracks" when that stands there alone.
func _struck_there(place: Vector2) -> String:
	var building: BuildingBase = _building_at(place, BUILDING_TILES)
	if building == null or main._player_units[0].any(func(unit: Variant) -> bool:
			return is_instance_valid(unit) and unit is Villager and unit.current_state != UnitBase.State.DEAD and tiles_between(unit.global_position, place) <= BUILDING_TILES):
		return "workers"
	return DeckWords.building(building.building_type)


func _building_at(place: Vector2, reach: float) -> BuildingBase:
	var best: BuildingBase = null
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry is BuildingBase and entry.state != BuildingBase.State.DESTROYED:
			var away: float = tiles_between(Garrison.footprint_center(entry), place)
			if away <= reach:
				reach = away
				best = entry
	return best


## "2 Riders", "Rider", "7 soldiers": your men in a fight out there.
func _soldiers_at(place: Vector2) -> String:
	var types: Array[int] = []
	for entry: Variant in main._player_units[0]:
		if main._is_live_owned_fighter(entry) and tiles_between(entry.global_position, place) <= RAID_TILES:
			types.append(entry.unit_type)
	if types.is_empty():
		return "soldiers"
	if types.any(func(type: int) -> bool: return type != types[0]):
		return "%d soldiers" % types.size()
	return DeckWords.unit(types[0]) if types.size() == 1 else "%d %s" % [types.size(), DeckWords.units(types[0])]


static func town_name(index: int) -> String:
	return "home" if index == 0 else ["2nd", "3rd"][index - 1] + " town" if index < 3 else "%dth town" % (index + 1)


## Shows the enemies and picks the group one then sees, but nobody who marches off to
## somewhere else. Without any, what is picked stays picked, and so does whom you have
## just picked, unless they fight or as many stand there: you want them there. When those
## there are too few Army calls the others. It leads to the place in the headline, or,
## when that is in view already, to the other one.
func _go_to_raid(raid: Dictionary) -> void:
	if raid.is_empty():
		deck.say(_what_it_came_to())
		return
	if _is_shown(raid["place"]) and raid.has("other"):
		raid = raid["other"]
	var just_picked: Array = main.game_map.selection_mgr.selected.filter(_army().picker.is_fighter)
	if not _army().can_send() or ArmyPicker._is_fighting(just_picked):
		just_picked = []
	_remember_way_back([raid["key"]])
	var raider: UnitBase = _raider_at(raid)
	_look_at(raid["place"] if raider == null else _middle_of_fight(raider))
	if raider == null and _is_in_sight(raid["place"]):
		deck.say(_what_it_came_to())
		return
	var who: Dictionary = _army().picker.census()
	var there: Array[Node2D] = []
	there.assign(_who_helps(who["here"], raid["place"]))
	if there.is_empty():
		deck.say(_who_could_come())
		_army().expect_call()
		return
	if just_picked.size() > there.size() and not ArmyPicker.are_all_in(just_picked, there):
		if just_picked.any(func(unit: UnitBase) -> bool: return unit in there):
			deck.note("%d picked.%s" % [just_picked.size(), ArmyPicker.HELP_TAP])
		else:
			deck.say(_who_could_come())
		return
	main.game_map.selection_mgr.select_many(there)
	_army().note_pick()
	var called: Array = ArmyPicker._without(ArmyOrders._who_is_called(who), there)
	if raid["enemies"] >= there.size() * TOO_FEW and called.size() >= ArmyPicker.GROUP_LEAST:
		_army().expect_call()
		deck.say("%d here. Tap Army to call %d." % [there.size(), called.size()])
	else:
		deck.note("1 soldier here is picked" if there.size() == 1 else "%d soldiers here are picked" % there.size())


## Those of `here` who are not on a march to somewhere else, if there are any.
static func _who_helps(here: Array, place: Vector2) -> Array:
	var staying: Array = here.filter(func(unit: UnitBase) -> bool:
		return not (unit.current_state == UnitBase.State.MOVING and unit.attack_move) or tiles_between(unit.move_target, place) <= ArmyPicker.PASSING_TILES)
	return here if staying.is_empty() else staying


## "North shrine: they lost 3, you none.", or only that they are gone.
func _what_it_came_to() -> String:
	if _last_raid.is_empty() or main._fight_report == null:
		return GONE
	var fallen: String = main._fight_report.tell_fallen(_last_raid["place"])
	if fallen.is_empty():
		return GONE
	var where: String = _last_raid["where"].trim_prefix("at the ")
	return "%s: %s." % [where.left(1).to_upper() + where.substr(1), fallen]


# --- The way back from a raid ---

## See town, tapped or hit by a slip while they fight: the card leads back to them, as
## after a raid. A raid that is on keeps its card.
func keep_way_back() -> void:
	if _raid.is_empty():
		_remember_way_back([])


func _remember_way_back(told: Array) -> void:
	var people: Array[Dictionary] = []
	for node: Node2D in main.game_map.selection_mgr.selected:
		if node is UnitBase and node.player_owner == 0:
			people.append({"unit": weakref(node), "sent": false})
	_back = {"focus": (orders.handlers[&"pad"] as PadOrders).look.focus(), "people": people, "ordered": _army().had_order(),
		"raids": told + _raid_keys, "until": Time.get_ticks_msec() + BACK_MSEC}
	# The second tap of a quick thumb was meant for the raid.
	deck.card(&"field:raid").ignore_presses(ControlDeck.LEAVE_MSEC)


## It goes when its time is over, when the old place is in view again, and for a raid
## that was not told yet. It stays when somebody else is picked: he does one thing here
## and then goes back.
func _look_at_back() -> void:
	if _back.is_empty():
		return
	if Time.get_ticks_msec() >= int(_back["until"]) or (orders.handlers[&"pad"] as PadOrders).look.is_seen(_back["focus"]) \
			or _raid.get("keys", []).any(func(key: String) -> bool: return key not in _back["raids"]):
		_back = {}


## Whoever has not been sent elsewhere by you, nor home to heal.
func _people_before() -> Array[Node2D]:
	var people: Array[Node2D] = []
	for entry: Dictionary in _back["people"]:
		var unit: UnitBase = entry["unit"].get_ref() as UnitBase
		if unit != null and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] and not entry["sent"] and not _army().resting.is_resting(unit):
			people.append(unit)
	return people


## {"note"} of the card that leads back, or {} without one.
func _back_words() -> Dictionary:
	if _back.is_empty():
		return {}
	var soldiers: int = _people_before().filter(_army().picker.is_fighter).size()
	return {"note": "also " + _raid["where"] if not _raid.is_empty() and _raid["key"] != _back["raids"].front() else "" if soldiers == 0 else "to %d soldier%s" % [soldiers, "" if soldiers == 1 else "s"]}


## The view and the people from before the tap on the raid.
func _go_back() -> void:
	var look: LookRules = (orders.handlers[&"pad"] as PadOrders).look
	var people: Array[Node2D] = _people_before()
	var ordered: bool = _back["ordered"]
	look.show(_back["focus"])
	_back = {}
	main.game_map.selection_mgr.select_many(people)
	_army().note_pick(ordered)
	deck.note("%d picked." % people.size() if not people.is_empty() else "")
	# They went on with what they do.
	var soldiers: Array[UnitBase] = []
	soldiers.assign(people.filter(_army().picker.is_fighter))
	if not soldiers.is_empty() and not soldiers.any(func(unit: UnitBase) -> bool: return look.is_seen(unit.global_position)):
		look.show_soldiers(soldiers)


## The middle of those who fight around him and what they strike, from head to foot, when
## it all fits into the free part of the screen, else his own.
func _middle_of_fight(raider: UnitBase) -> Vector2:
	var him: Rect2 = _picture_of(raider)
	var fight: Rect2 = him
	for enemy: UnitBase in armed_enemies():
		if tiles_between(enemy.global_position, raider.global_position) <= FIGHT_TILES:
			fight = fight.merge(_picture_of(enemy))
			for struck: Variant in [enemy.attack_target, enemy.attack_building_target]:
				if is_instance_valid(struck) and tiles_between(Garrison.footprint_center(struck) if struck is BuildingBase else struck.global_position, raider.global_position) <= FIGHT_TILES:
					fight = fight.merge(_picture_of(struck))
	var room: Vector2 = (orders.handlers[&"pad"] as PadOrders).look.free_part().size / main.game_map.camera.zoom.x
	return fight.get_center() if fight.size.x <= room.x and fight.size.y <= room.y else him.get_center()


## Where he, or a building up to its roof, is drawn, in the world.
static func _picture_of(node: Node2D) -> Rect2:
	if node is BuildingBase:
		return Rect2(Garrison.footprint_center(node), Vector2.ZERO).expand(Garrison.footprint_center(node) - Vector2(0.0, ROOF))
	return Rect2(node.global_position + FightView.FIGURE.position, FightView.FIGURE.size)


## The one of them who stands nearest to what he strikes, else nearest to the
## place, also when they have gone on a little. Null when none is seen there.
## One in a town is an enemy in that town.
func _raider_at(raid: Dictionary) -> UnitBase:
	var place: Vector2 = raid["place"]
	var best: UnitBase = null
	var least: Array = []
	for enemy: UnitBase in armed_enemies():
		var from_place: float = tiles_between(enemy.global_position, place)
		if from_place > RAID_TILES * 2.0 or raid["rank"] == 0 and _name_place(enemy.global_position, false)["key"] != raid["key"]:
			continue
		var struck: Node2D = enemy.attack_target if is_instance_valid(enemy.attack_target) else enemy.attack_building_target if is_instance_valid(enemy.attack_building_target) else null
		var score: Array = [int(from_place > RAID_TILES), int(struck == null), from_place if struck == null else tiles_between(enemy.global_position, struck.global_position)]
		if best == null or score < least:
			best = enemy
			least = score
	return best


func _is_in_sight(place: Vector2) -> bool:
	return main.game_map.is_tile_visible_to_player(main.game_map.world_to_tile(place), 0)


## Nobody fights at the raid: how to bring those who are elsewhere.
func _who_could_come() -> String:
	var picked: int = deck.snapshot.get("selection", {}).get("fighters", 0)
	if picked > 0:
		return "%s far away. Tap an enemy to call %s." % (["Your soldier is", "him"] if picked == 1 else ["Your %d are" % picked, "them"])
	var who: Dictionary = _army().picker.census()
	var ready: int = who["free"].size()
	if ready == 0 and not who["guards"].is_empty():
		return "Your soldiers are at %s. Tap Army to call them." % _army().picker.where(who["guards"])
	if ready == 0:
		return "No soldiers to send. Train some or hide the villagers."
	return "No soldiers here. Tap Army to call %d." % ready


# --- The bell ---

func _find_bell(enemies: Array[UnitBase]) -> void:
	# Who was called to a shelter already needs no bell.
	var uncalled: Array[UnitBase] = _threatened.filter(func(villager: UnitBase) -> bool: return villager._garrison_target == null or villager._hiding)
	_bell = ""
	_bell_town = null
	# Until those who hide are out it means nothing else.
	var ringing: BuildingBase = _ringing(true)
	for town: BuildingBase in _towns():
		if ringing != null:
			break
		if Garrison.accepts(town) and not town.bell_active and (_is_refuge(town, uncalled) or (_in_danger(town, enemies) or _is_told_of(town)) and not _is_harmless(town, enemies) and _has_villagers_out(town)):
			_bell = "hide"
			_bell_town = town
			_bell_now = true
			return
	if ringing == null:
		ringing = _ringing(false)
	if ringing != null:
		_bell = "work"
		_bell_town = ringing
		_bell_now = not _is_raided(ringing) and not _in_danger(ringing, enemies) and not _is_refuge(ringing, _threatened)
	elif _waiting() > 0:
		_bell = "work"
		_bell_now = true


## A shelter whose bell rings, a Town Center first. `with_villagers`: one where they
## hide or run to, also those kept inside after the bell while raiders hold their work.
func _ringing(with_villagers: bool) -> BuildingBase:
	var shelters: Array[BuildingBase] = _towns()
	shelters.append_array(Garrison._towers(0))
	for shelter: BuildingBase in shelters:
		if Garrison.accepts(shelter) and (Garrison.kept_at(shelter) > 0 if with_villagers else shelter.bell_active):
			return shelter
	return null


## The notice names this town: the bell comes with it.
func _is_told_of(town: BuildingBase) -> bool:
	return _raid.get("key", "") == _key_of(town)


## While raiders are in the town, "Back to work" is there but does not glow.
func _is_raided(town: BuildingBase) -> bool:
	return _hits.any(func(hit: Dictionary) -> bool: return tiles_between(hit["place"], town.global_position) <= TOWN_TILES)


func _in_danger(town: BuildingBase, enemies: Array[UnitBase]) -> bool:
	for hit: Dictionary in _hits:
		if hit["struck"] and Garrison.tile_distance(town, hit["place"]) <= Garrison.BELL_RADIUS_TILES:
			return true
	var near: int = 0
	for enemy: UnitBase in enemies:
		if tiles_between(enemy.global_position, town.global_position) <= DANGER_TILES:
			near += 1
	return near >= DANGER_ENEMIES


## One raider who lets the villagers be, or none any more.
func _is_harmless(town: BuildingBase, enemies: Array[UnitBase]) -> bool:
	var there: Array[UnitBase] = enemies.filter(func(enemy: UnitBase) -> bool:
		return enemy.unit_type != UnitData.UnitType.SCOUT and tiles_between(enemy.global_position, town.global_position) <= TOWN_TILES)
	if there.any(func(enemy: UnitBase) -> bool: return enemy.current_state == UnitBase.State.ATTACKING and (_is_villager_near(enemy) if NetworkSession.is_client() else is_instance_valid(enemy.attack_target) and enemy.attack_target is Villager)):
		_strikes_at[town.get_instance_id()] = GameManager.game_time
	if there.is_empty():
		return _hits.any(func(hit: Dictionary) -> bool: return hit.has("over_at") and _town_at(hit["place"], TOWN_TILES) == town)
	# The only one in sight strikes nobody, and yet blows fall: there are more in the dark.
	if there[0].current_state != UnitBase.State.ATTACKING and _hits.any(func(hit: Dictionary) -> bool:
			return GameManager.game_time - float(hit["struck_at"]) <= STRIKES_SECONDS and _town_at(hit["place"], TOWN_TILES) == town):
		return false
	return there.size() == 1 and absf(GameManager.game_time - _strikes_at.get(town.get_instance_id(), -INF)) > STRIKES_SECONDS


## A guest is not told whom he strikes.
func _is_villager_near(enemy: UnitBase) -> bool:
	return main._player_units[0].any(func(unit: Variant) -> bool:
		return is_instance_valid(unit) and unit is Villager and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] and tiles_between(unit.global_position, enemy.global_position) <= FIGHT_TILES)


func _is_refuge(town: BuildingBase, villagers: Array[UnitBase]) -> bool:
	var towns: Array[BuildingBase] = _towns()
	return villagers.any(func(villager: UnitBase) -> bool: return RaidWarning.refuge(villager, towns) == town)


func _has_villagers_out(town: BuildingBase) -> bool:
	for entry: Variant in main._player_units[0]:
		if is_instance_valid(entry) and entry is Villager and entry.current_state != UnitBase.State.DEAD \
				and entry.current_state != UnitBase.State.GARRISONED and Garrison.tile_distance(town, entry.global_position) <= Garrison.BELL_RADIUS_TILES:
			return true
	return false


## Villagers who ran from an enemy and still wait, once the town is safe.
func _waiting() -> int:
	var economy: TouchEconomy = TouchEconomy.of(main)
	if economy == null:
		return 0
	var count: int = economy._waiting_count
	return count if count >= TouchEconomy.OFFER_MIN_IDLE or deck.snapshot.get("workers", {}).get("recovering", 0) > 0 else 0


func _answer_bell() -> void:
	if _bell == "hide" and is_instance_valid(_bell_town):
		Garrison.request_bell(main, _bell_town, false)
	elif _bell == "work" and is_instance_valid(_bell_town):
		Garrison.request_release(_bell_town)
	elif _bell == "work":
		TouchEconomy.of(main).request_back_to_work()
	deck.card(&"field:bell").ignore_presses(Garrison.BELL_REPEAT_MSEC)


# --- Facts ---

func _army() -> ArmyOrders:
	return orders.handlers[&"army"]


func _towns() -> Array[BuildingBase]:
	return (orders.handlers[&"pad"] as PadOrders).look.towns()


## The enemies one can see who fight.
func armed_enemies() -> Array[UnitBase]:
	var armed: Array[UnitBase] = []
	for enemy: UnitBase in main.game_map.get_visible_enemy_units_for_player(0):
		if is_instance_valid(enemy) and enemy.current_state != UnitBase.State.DEAD and enemy.damage > 0.0 \
				and (not enemy is Villager or enemy.current_state == UnitBase.State.ATTACKING):
			armed.append(enemy)
	return armed


## A man of theirs, but no Scout, or a building of theirs, also one that is only
## remembered, stands where a finger can reach it.
func is_enemy_seen() -> bool:
	for enemy: UnitBase in main.game_map.get_visible_enemy_units_for_player(0):
		if is_instance_valid(enemy) and enemy.current_state != UnitBase.State.DEAD and enemy.unit_type != UnitData.UnitType.SCOUT and _is_in_reach(enemy.global_position):
			return true
	return main.game_map._ensure_fog_memory().buildings.values().any(func(record: Dictionary) -> bool:
		var footprint: Vector2i = BuildingData.get_building_stats(int(record.type)).get("footprint", Vector2i.ONE)
		return int(record.owner) != 0 and _is_in_reach(main.game_map.tile_to_world_float(Vector2(record.tile) + Vector2(footprint - Vector2i.ONE) * 0.5)))


func _is_in_reach(place: Vector2) -> bool:
	return orders.is_in_view(place) and not deck.owns_point(main.get_viewport().get_canvas_transform() * place)
