class_name FieldOrders
extends DeckHandler
## Everything around the pads: the minimap, the Sacred chip, pause, and what
## the notice row says. Orders are `field:*`.

## How long after the last hit a raid still counts as going on.
const RAID_SECONDS := 8.0
## Hits closer together than this are one raid, in tiles.
const RAID_TILES := 9.0
## Villagers or buildings hit this near to a Town Center: a raid on that town.
const TOWN_TILES := 18.0
## Soldiers who fight this near to one fight for the town too.
const TOWN_FIGHT_TILES := 14.0
const SITE_TILES := 6.0
## Two enemies this near to a town put villagers in danger before the first hit.
const DANGER_TILES := 9.0
const DANGER_ENEMIES := 2
## The camera leans this far from a raid towards the town, so both are seen.
const LEAN := 140.0
## A longer step than this between two looks is a loaded match: what is new in
## it is no news.
const JUMP_SECONDS := 3.0
## The site is being lost if its hold fell this short a time ago.
const FALL_SECONDS := 1.0
## A hint older than this is no help any more.
const HINT_SECONDS := 60.0
## One short buzz for a new raid you do not see.
const BUZZ_MSEC := 80

var notices := NoticeRules.new()

## {place: Vector2, at: game seconds}, one for each raid on villagers or buildings.
var _hits: Array[Dictionary] = []
## {key, rank, place, view, count, where, also} of the raid in the notice row,
## or {}. `also` names a second place that is attacked now.
var _raid: Dictionary = {}
## "hide", "work" or "", and the town whose bell it is (null: no bell rang).
var _bell: String = ""
## Villagers with more enemy soldiers near them than guards (RaidWarning).
var _threatened: Array[UnitBase] = []
var _bell_town: BuildingBase
var _bell_now: bool = false
var _news: Array[Dictionary] = []
var _ticked_at: int = 0
## [text, action, game seconds] of a hint that waits for the end of a fight.
var _hint: Array = []
var _wake: float = INF
## How far the site is held, and when that last fell.
var _hold: float = 0.0
var _hold_fell_at: float = -INF
var _age: int = 0
var _played: float = 0.0


func ready() -> void:
	main.home_attacked.connect(_note_hit)
	deck.register_handler(&"news", orders.carry_out.bind(self))
	main.hud.notice_router = tell
	main.hud.notice_retirer = func(text: String) -> void: notices.forget(NoticeRules.sort(text)["text"])
	_age = GameManager.get_player_age(0)
	_ticked_at = Time.get_ticks_msec()


func handle(id: StringName, args: Dictionary) -> void:
	match id:
		&"field:look":
			var place: Vector2 = main.hud.get_minimap_world(args["position"])
			if place.is_finite():
				_look_at(place)
			return
	if args["kind"] != &"tap":
		return
	match id:
		&"field:pause":
			main._on_pause_requested()
		&"field:sacred":
			var site: Variant = main.game_map.sacred_site
			if is_instance_valid(site):
				_look_at(site.global_position)
				deck.say(SacredChip.sentence(site.get_status(), deck.snapshot.get("selection", {}).get("fighters", 0)))
		&"field:raid":
			_go_to_raid()
		&"field:bell":
			_answer_bell()
		OfferCard.ACCEPT:
			_flag().accept()
		&"news:first", &"news:second":
			(deck.panel(&"notices") as NoticeLane).act(id)


## Everything the match announces comes through here.
## `action`: what a tap on the notice does, if anything. A hint waits for the
## end of a fight you watch; the newest one counts.
func tell(text: String, action: Callable = Callable(), hint: bool = false) -> void:
	if hint and deck.snapshot.get("fighting", false):
		_hint = [text, action, GameManager.game_time]
		return
	var said: Dictionary = NoticeRules.sort(text)
	var site: Variant = main.game_map.sacred_site
	if said["rank"] == NoticeRules.SACRED and is_instance_valid(site) and site.victory_wake_remaining() > SacredChip.NEAR_SECONDS:
		return
	match said["to"]:
		NoticeRules.To.LANE:
			notices.offer(said["text"], said["icon"], said["rank"], said["note"], action if said["rank"] == NoticeRules.FIGHT else Callable())
		NoticeRules.To.LINE:
			deck.say(said["text"])


func add_to_snapshot(snapshot: Dictionary) -> void:
	var alarms: Array[Vector2] = []
	for hit: Dictionary in _hits:
		alarms.append(hit["place"])
	snapshot["field"] = {"clock": SacredChip.clock(floorf(GameManager.game_time)), "sacred": _sacred(),
		"raid": _raid, "bell": _bell, "bell_now": _bell_now, "news": _news, "alarms": alarms,
		"offer": _flag().offer() if _flag() != null else ""}


func tick() -> void:
	var now: int = Time.get_ticks_msec()
	# A pause, or a phone that slept, is not time to read a notice.
	var passed: int = mini(now - _ticked_at, 500)
	_ticked_at = now
	_hits = _hits.filter(func(hit: Dictionary) -> bool: return GameManager.game_time - float(hit["at"]) <= RAID_SECONDS)
	var enemies: Array[UnitBase] = armed_enemies()
	_threatened = RaidWarning.threatened(main._player_units[0], enemies, main._player_units[0])
	# What a thumb already presses keeps its meaning until it lifts.
	if not deck.card(&"field:raid").is_held():
		var before: String = _raid.get("key", "")
		_raid = _find_raid(enemies)
		if not _raid.is_empty() and _raid["key"] != before and (OS.has_feature("mobile") or OS.has_feature("web")):
			Input.vibrate_handheld(BUZZ_MSEC)
	if not deck.card(&"field:bell").is_held():
		_find_bell(enemies)
	var loaded: bool = absf(GameManager.game_time - _played) > JUMP_SECONDS
	_played = GameManager.game_time
	if loaded:
		_hits.clear()
		_hold_fell_at = -INF
		_wake = INF
		_age = GameManager.get_player_age(0)
	_watch_site()
	_watch_age()
	if not _hint.is_empty() and not deck.snapshot.get("fighting", false):
		if GameManager.game_time - float(_hint[2]) <= HINT_SECONDS and not loaded:
			tell(_hint[0], _hint[1])
		_hint = []
	_news = notices.advance(passed, deck.snapshot.get("fighting", false), (deck.panel(&"notices") as NoticeLane).room())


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
	if (status["phase"] == "contested" or status["phase"] == "capturing" and status["owner"] == 0) and GameManager.game_time - _hold_fell_at <= FALL_SECONDS:
		status["phase"] = "neutralizing"
	status["wake_total"] = SkirmishData.get_sacred_wake_seconds(GameManager.get_match_mode())
	return status


func _watch_site() -> void:
	var site: Variant = main.game_map.sacred_site
	if not is_instance_valid(site):
		return
	if site.capture_progress < _hold:
		_hold_fell_at = GameManager.game_time
	_hold = site.capture_progress
	var wake: float = site.victory_wake_remaining()
	if is_finite(_wake):
		if _wake > SacredChip.NEAR_SECONDS and wake <= SacredChip.NEAR_SECONDS and wake > 0.0:
			tell("Sacred Site opens in %s. Hold it to win." % SacredChip.clock(SacredChip.NEAR_SECONDS))
	_wake = wake


func _watch_age() -> void:
	var age: int = GameManager.get_player_age(0)
	if age > _age:
		notices.offer("You reached %s" % DeckWords.AGES[age], "age_up", NoticeRules.AGE, UpgradeText.age_brings(age))
	_age = age


# --- Raids ---

func _note_hit(place: Vector2) -> void:
	for hit: Dictionary in _hits:
		if tiles_between(hit["place"], place) <= RAID_TILES:
			hit["place"] = place
			hit["at"] = GameManager.game_time
			return
	_hits.append({"place": place, "at": GameManager.game_time})


## The attack you do not see: on a town first, then on villagers elsewhere,
## then on soldiers. The one that is already shown stays while it goes on. One
## that you looked at is not told again for a while.
func _find_raid(enemies: Array[UnitBase]) -> Dictionary:
	var shown: String = _raid.get("key", "")
	var raids: Array[Dictionary] = []
	for hit: Dictionary in _hits:
		raids.append(_name_place(hit["place"], false))
	for villager: UnitBase in _threatened:
		raids.append(_name_place(villager.global_position, false))
	for front: Dictionary in main._battlefield_feedback.fronts:
		if GameManager.game_time - float(front["last_hit"]) <= RAID_SECONDS and main._battlefield_feedback._front_kind(front["target"]) == "BATTLE":
			raids.append(_name_place(front["position"], true))
	raids = raids.filter(func(raid: Dictionary) -> bool:
		if main._battlefield_feedback._is_on_screen(raid["place"]):
			notices.note_shown(raid["key"])
			return false
		return true)
	for raid: Dictionary in raids:
		var near: Array[UnitBase] = enemies.filter(func(enemy: UnitBase) -> bool: return tiles_between(enemy.global_position, raid["place"]) <= RAID_TILES)
		raid["enemies"] = near.size()
		# The edge of a battle you watch is no news.
		raid["watched"] = raid["soldiers"] and near.any(func(enemy: UnitBase) -> bool: return orders.is_in_view(enemy.global_position))
	raids = raids.filter(func(raid: Dictionary) -> bool: return not raid["watched"])
	raids.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["rank"] != b["rank"]:
			return a["rank"] < b["rank"]
		if a["key"] != b["key"]:
			return a["key"] == shown or b["key"] != shown and a["key"] < b["key"]
		return a["enemies"] > b["enemies"])
	var fresh: int = raids.find_custom(func(raid: Dictionary) -> bool: return raid["key"] == shown or notices.is_rested(raid["key"]))
	if fresh < 0:
		return {}
	var best: Dictionary = raids[fresh]
	best["count"] = "Attack" if best["enemies"] == 0 else ("1 enemy" if best["enemies"] == 1 else "%d enemies" % best["enemies"])
	var other: int = raids.find_custom(func(raid: Dictionary) -> bool: return raid["key"] != best["key"])
	if other >= 0:
		best["also"] = "also " + raids[other]["where"]
	return best


func _name_place(place: Vector2, soldiers: bool) -> Dictionary:
	var towns: Array[BuildingBase] = _towns()
	var nearest: int = -1
	for index: int in towns.size():
		var far: float = tiles_between(towns[index].global_position, place)
		if far <= (TOWN_FIGHT_TILES if soldiers else TOWN_TILES) and (nearest < 0 or far < tiles_between(towns[nearest].global_position, place)):
			nearest = index
	if nearest >= 0:
		return {"key": "raid:%d" % towns[nearest].get_instance_id(), "rank": 0, "place": place, "soldiers": soldiers, "where": "at " + town_name(nearest),
			"view": place + (towns[nearest].global_position - place).limit_length(LEAN)}
	if not soldiers:
		return {"key": "raid:villagers", "rank": 1, "place": place, "soldiers": false, "where": "at your workers"}
	var site: Variant = main.game_map.sacred_site
	if is_instance_valid(site) and tiles_between(site.global_position, place) <= SITE_TILES:
		return {"key": "raid:site", "rank": 2, "place": place, "soldiers": true, "where": "at the Site"}
	return {"key": "raid:army", "rank": 3, "place": place, "soldiers": true, "where": "at your army"}


static func town_name(index: int) -> String:
	return "home" if index == 0 else ["2nd", "3rd"][index - 1] + " town" if index < 3 else "%dth town" % (index + 1)


## Looks there and picks the group one then sees, as Army does. Without any,
## what is picked stays picked.
func _go_to_raid() -> void:
	if _raid.is_empty():
		return
	_look_at(_raid.get("view", _raid["place"]))
	main.game_map.camera.force_update_scroll()
	var there: Array[Node2D] = []
	there.assign((orders.handlers[&"army"] as ArmyOrders).picker.census()["here"])
	if there.is_empty():
		deck.say(_who_could_come())
		return
	main.game_map.selection_mgr.select_many(there)
	deck.say("1 soldier here is picked" if there.size() == 1 else "%d soldiers here are picked" % there.size())


## Nobody fights at the raid: how to bring those who are elsewhere.
func _who_could_come() -> String:
	var picked: int = deck.snapshot.get("selection", {}).get("fighters", 0)
	if picked > 0:
		return "%s far away. Tap an enemy to call %s." % (["Your soldier is", "him"] if picked == 1 else ["Your %d are" % picked, "them"])
	var who: Dictionary = (orders.handlers[&"army"] as ArmyOrders).picker.census()
	var ready: int = who["free"].size() if not who["free"].is_empty() else who["guards"].size()
	if ready == 0:
		return "No soldiers to send. Train some or hide the villagers."
	return "No soldiers here. Tap Army to call %d." % ready


# --- The bell ---

func _find_bell(enemies: Array[UnitBase]) -> void:
	# Who runs for a shelter already needs no bell.
	var uncalled: Array[UnitBase] = _threatened.filter(func(villager: UnitBase) -> bool: return villager._garrison_target == null)
	_bell = ""
	_bell_town = null
	var ringing: BuildingBase = null
	for town: BuildingBase in _towns():
		if not Garrison.accepts(town):
			continue
		if town.bell_active:
			ringing = town if ringing == null else ringing
		elif _is_refuge(town, uncalled) or _in_danger(town, enemies) and _has_villagers_out(town):
			_bell = "hide"
			_bell_town = town
			_bell_now = true
			return
	if ringing != null:
		_bell = "work"
		_bell_town = ringing
		_bell_now = not _in_danger(ringing, enemies) and not _is_refuge(ringing, _threatened)
	elif _waiting() > 0:
		_bell = "work"
		_bell_now = true


func _in_danger(town: BuildingBase, enemies: Array[UnitBase]) -> bool:
	for hit: Dictionary in _hits:
		if Garrison.tile_distance(town, hit["place"]) <= Garrison.BELL_RADIUS_TILES:
			return true
	var near: int = 0
	for enemy: UnitBase in enemies:
		if tiles_between(enemy.global_position, town.global_position) <= DANGER_TILES:
			near += 1
	return near >= DANGER_ENEMIES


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
		Garrison.request_bell(main, _bell_town, true)
	elif _bell == "work":
		TouchEconomy.of(main).request_back_to_work()
	deck.card(&"field:bell").ignore_presses(Garrison.BELL_REPEAT_MSEC)


# --- Facts ---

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
