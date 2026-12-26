class_name BuildOrders
extends DeckHandler
## Places buildings: `build:*`. One tap near home, one tap and a place on the
## map, or a drag from the card.

const B := BuildingData.BuildingType
const SECTION := "deck_build"
## A tap on the map may be this many tiles beside a place that fits.
const TAP_TILES := 2
## Picked soldiers this near (tiles) make it a forward building.
const FORWARD_TILES := 12.0
const FORWARD_BUILDERS := 2
## Only the nearest few are asked for a way, so a tap never stalls.
const REACH_CHECKS := 6
## Online the map shows a new building late; its place counts as taken so long.
const PENDING_MSEC := 4000
const CAMP_PLAN_MSEC := 1000
## For the lesson about Camps, which may wait for many matches.
const CAMP_LESSON_MSEC := 5000
## Another tap on the same card this soon after the last means the same one,
## but for the buildings one wants many of.
const AGAIN_MSEC := 800
const ONE_A_TAP: Array[int] = [B.HOUSE, B.FARM]
## The places of the other cards stay deaf this long once a card is lit.
const LIT_GUARD_MSEC := 600
## So often a building that waits for the enemies to leave looks for a place again.
const PEACE_MSEC := 1500
## Match seconds a crew may look for trees it once saw.
const WALK_SECONDS := 120.0
const WALK_KEY := &"build:walk"
## A second tap may land this far beside the first.
const FINGER := 24.0
const DRAG_FIRST := "Drag it onto the map"
## What the Camp card said until so long before the finger came down still counts.
const THUMB_MSEC := 1000
## The row opened again so soon after it closed still offers the same Camp.
const REOPENED_MSEC := 10000
## No press on a card is looked at for longer.
const PRESS_MSEC := 1000
## Match seconds a site stands without a builder before the notice row says so.
const DESERTED_SECONDS := 8.0

var sites: BuildSites
var waiting: Node2D
var _shown_waiting: Array = []
var ghost: BuildDrag
var marks: NeighbourMarks
## What a tap on the row placed by itself: the next tap on the map moves it.
var fresh: FreshSite
## While a pull up on a type button builds what is missing: those in the hand stay, and
## the next tap on the map is theirs.
var keeps_hand: bool = false
var _news := NewCards.new(_ages())

var _lit: StringName = &""
var _dragged: StringName = &""
## The finger has been outside the bar since the drag began.
var _left_bar: bool = false
var _line: String = ""
## Villagers who were picked when the bar opened.
var _picked_first: Array[Villager] = []
var _pending: Array[Dictionary] = []
var _plan: Dictionary = {}
var _plan_until: int = 0
## What the Camp card said as the row closed: {"plan", "until"}, or {}.
var _plan_before: Dictionary = {}
## The source a tap could send nobody to: {source: WeakRef, until}.
var _asked: Dictionary = {}
## A paid Camp whose crew still walks to trees it cannot see:
## {crew: Array, tile: Vector2i, paid: Dictionary, left: float}.
var _walk: Dictionary = {}
## Site key -> what its builders did before, as long as it can be undone.
var _site_crews: Dictionary[StringName, Array] = {}
## Sites that wait until their builder has finished the one before:
## {"site": WeakRef, "order": Array with his entry from WorkerMoves}.
var _next: Array[Dictionary] = []
## The building started last by a tap: {type, until, site: WeakRef or null online}.
var _just_now: Dictionary = {}
## The building started last, however: {type, tile, site, builders}.
var _started: Dictionary = {}
## This order waited for its price: the finger is somewhere else by now.
var _was_kept: bool = false
## Site id -> match time from which nobody built it; INF once it was told.
var _deserted: Dictionary[int, float] = {}
## Text in the notice row -> id of the site it means.
var _telling: Dictionary[String, int] = {}
## The Camp a tap has just placed: as long as it can be moved its card keeps the
## name. {"kind", "until", "site": WeakRef, or null while the map shows none}.
var _held: Dictionary = {}
## What the Camp card has offered since the row is open, the newest last:
## {"plan", "until": when another one took its place}.
var _offered: Array[Dictionary] = []
var _seconds_tile: Vector2i = BuildSites.NONE
var _seconds_text: String = ""
## What NeighbourMarks draws next.
var _links: Array[PackedVector2Array] = []
var _plates: Array[Dictionary] = []
## Buildings that had a helper at the last look, by instance id.
var _helped: Dictionary[int, bool] = {}
var _knows_pairs: bool = false


func ready() -> void:
	sites = BuildSites.new(main)
	ghost = BuildDrag.new(sites)
	fresh = FreshSite.new(self)
	main.game_map.add_child(ghost)
	marks = NeighbourMarks.new()
	main.game_map.add_child(marks)
	waiting = Node2D.new()
	waiting.name = "WaitingPlaces"
	waiting.z_index = BuildDrag.LAYER
	main.game_map.add_child(waiting)
	deck.bar_changed.connect(_on_bar_changed)
	main.home_attacked.connect(sites.note_raid)
	if main.ext != null:
		main.ext.register_save(SECTION, _capture, func(_saved: Dictionary, _codec: RefCounted) -> void: pass, _restore)


func handle(id: StringName, args: Dictionary) -> void:
	var kind: StringName = args["kind"]
	_was_kept = args.get("kept", false)
	if kind == &"tap":
		# A Camp that was paid for later never waits for a place on the map.
		if args.get("kept", false) and id == &"build:camp" and _camp_plan().is_empty():
			build_near_home(B.RESOURCE_CAMP)
		else:
			_tap(id, args)
	elif kind == &"drag_start":
		_begin_drag(id)
		_move_drag(id, args)
	elif kind == &"drag_move":
		_move_drag(id, args)
	elif kind == &"drop":
		_drop(id, args["position"])
	elif kind == &"drag_cancel" and id == _dragged:
		_bring_back(id)
	_was_kept = false


func on_selection(selected: Array[Node2D]) -> void:
	if not selected.is_empty():
		fresh.forget()


func tick() -> void:
	if _dragged != &"" and not deck.card(_dragged).is_held():
		_put_down()
	sites.note_enemies((orders.handlers[&"field"] as FieldOrders).armed_enemies())
	_look_for_threats()
	_advance_walk()
	_send_to_next()
	_watch_sites()
	_show_neighbours()
	_tell_new_pairs()
	_news.tick(deck.panel(&"build").cards.keys() if deck.bar_name == &"build" else [], DeckOrders.REFRESH_SECONDS)


## Gold lines from the building in the hand, or the one just placed or picked, to
## what it helps or is good for, and the square where the new one would help. In
## the hand every building it would help wears a plate with what it brings; an
## open row shows the pairs that stand already.
func _show_neighbours() -> void:
	_links.clear()
	_plates.clear()
	var square := PackedVector2Array()
	var picked: Array = main.game_map.selection_mgr.selected
	if _dragged != &"":
		if ghost.active and ghost.visible:
			_show_reach(ghost.current_building_type, ghost.tile, null, ghost.fits)
	elif fresh.is_open():
		_show_reach(fresh._type, fresh._tile, fresh.building(), true)
		if not fresh.offer.is_empty():
			var place := Rect2i(fresh.offer["tile"], BuildSites.footprint_of(fresh._type))
			square = NeighbourMarks.corners(place, main.game_map)
			_plates.append(CardPictures.pair(fresh.offer["helped"]).merged({"at": sites.center_of(fresh._type, place.position)}))
	elif deck.bar_name == &"build":
		for building: BuildingBase in main._player_buildings[0].filter(is_instance_valid):
			var helper: BuildingBase = Neighbours.helper_of(building)
			if helper != null:
				_link(Garrison.footprint_center(helper), Garrison.footprint_center(building), CardPictures.pair(building.building_type))
	elif picked.size() == 1 and picked[0] is BuildingBase and picked[0].player_owner == 0:
		_link_partners(picked[0].building_type, main.game_map.world_to_tile(picked[0].global_position), picked[0])
	marks.show_marks(_links.duplicate(), square, _plates.duplicate())


func _show_reach(type: int, tile: Vector2i, site: BuildingBase, fits: bool) -> void:
	var linked: Array[BuildingBase] = []
	if fits:
		linked = _link_partners(type, tile, site)
		var sources: Dictionary[String, ResourceNode] = sites.sources_at(type, tile, site)
		for kind: String in sources:
			_link(sites.center_of(type, tile), sources[kind].global_position, {"icon": CommandIcons.get_icon(kind), "text": ""})
	if _dragged == &"":
		return
	for partner: BuildingBase in sites.partners_for(type):
		if partner not in linked:
			_plates.append(CardPictures.pair(Neighbours.helped_of(type, partner.building_type)).merged({"at": Garrison.footprint_center(partner)}))


func _link_partners(type: int, tile: Vector2i, site: BuildingBase) -> Array[BuildingBase]:
	var partners: Array[BuildingBase] = sites.partners_at(type, tile, site)
	for partner: BuildingBase in partners:
		_link(sites.center_of(type, tile), Garrison.footprint_center(partner), CardPictures.pair(Neighbours.helped_of(type, partner.building_type)))
	return partners


func _link(from: Vector2, to: Vector2, plate: Dictionary) -> void:
	_links.append(PackedVector2Array([from, to]))
	_plates.append(plate.merged({"at": (from + to) * 0.5}))


## The moment a building gets its helper, what it gains rises from it. What a
## loaded match has is not new.
func _tell_new_pairs() -> void:
	var now: Dictionary[int, bool] = {}
	for building: BuildingBase in main._player_buildings[0].filter(is_instance_valid):
		if Neighbours.helper_of(building) == null:
			continue
		var id: int = building.get_instance_id()
		now[id] = true
		if _knows_pairs and not _helped.has(id) and orders.is_in_view(building.global_position):
			VFX.resource_float(main.get_tree(), Garrison.footprint_center(building) - Vector2(0, 40), CardPictures.pair(building.building_type)["text"], NeighbourMarks.GOLD, 26, "", 1.0)
	_helped = now
	_knows_pairs = true


## Enemy soldiers one sees, but for a Scout, and the raid that is told.
func _look_for_threats() -> void:
	var field: FieldOrders = orders.handlers[&"field"]
	var threats: Array[Vector2] = []
	for enemy: UnitBase in field.armed_enemies():
		if enemy.unit_type != UnitData.UnitType.SCOUT:
			threats.append(Vector2(main.game_map.world_to_tile(enemy.global_position)))
	if field._raid.has("place"):
		threats.append(Vector2(main.game_map.world_to_tile(field._raid["place"])))
	sites.threats = threats


## A source has just run dry: for a while the Camp is for more of the same.
func note_used_up(kind: String) -> void:
	sites.used_up = kind
	sites.used_up_at = GameManager.game_time
	_plan_before = {}
	# In an open row the card keeps its kind; the next opening offers the new one.
	_plan["outdated"] = true
	if deck.bar_name != &"build" or _camp_kind(_plan) in ["", kind]:
		_plan_until = 0


func add_to_snapshot(snapshot: Dictionary) -> void:
	snapshot["build"] = {"news": _news.is_waiting()}
	_show_waiting()
	if deck.bar_name != &"build":
		return
	var now: int = Time.get_ticks_msec()
	if sites.wish == "" and _plan_until == 0:
		var asked: ResourceNode = _asked_source()
		sites.wish_source = weakref(asked) if asked != null else null
		sites.wish = asked.resource_type if asked != null else _town().camp_asked_for()
	# What is shown stays under the finger until he buys here or it cannot be done.
	if now >= _plan_until and _dragged == &"" and not deck.card(&"build:camp").is_held() and (_plan_until == 0 or not sites.still_good(_plan)):
		_plan_until = now + CAMP_PLAN_MSEC
		var started: int = Time.get_ticks_usec() if PerfProbe.on else 0
		_plan = sites.camp_plan(orders.lacking())
		if PerfProbe.on:
			PerfProbe.add(&"build.camp_plan", started)
	_note_offer(now)
	var free: bool = _has_free_villager()
	var coming: Dictionary[int, int] = _count_coming()
	var states: Dictionary = {}
	for entry: Array in BuildBar.CARDS:
		states[entry[0]] = _state(entry[0], entry[2], snapshot, free, coming.get(entry[2], 0))
	snapshot["build"].merge({"cards": states, "line": _line if not _line.is_empty() else _hint(free), "asks": not _line.is_empty()})


## What was placed by hand and waits for its price stands there as a shadow.
func _show_waiting() -> void:
	var places: Array = orders.waiting_places()
	if places == _shown_waiting:
		return
	_shown_waiting = places
	for old: Node in waiting.get_children():
		waiting.remove_child(old)
		old.queue_free()
	for place: Array in places:
		waiting.add_child(BuildDrag.shadow(place[0], place[1], main.game_map))


# --- What the cards say ---

func _note_offer(now: int) -> void:
	if _is_camp_held():
		_offered.clear()
	elif _offered.is_empty() or not is_same(_offered.back()["plan"], _plan):
		if not _offered.is_empty():
			_offered.back()["until"] = now
		_offered.append({"plan": _plan, "until": Vector2i.MAX.x})


## When the thumb decided on what the Camp card said.
func _thumb_decided() -> int:
	return maxi(deck.card(&"build:camp")._pressed_at, Time.get_ticks_msec() - PRESS_MSEC) - THUMB_MSEC


## The card has turned under the thumb: what it said then is built. True when that
## cannot be done any more; then the line says what it is for now.
func _turned_under_thumb() -> bool:
	var decided: int = _thumb_decided()
	var place: int = _offered.find_custom(func(offer: Dictionary) -> bool:
		return offer["until"] > decided and _camp_kind(offer["plan"]) != "")
	var meant: Dictionary = _offered[place]["plan"] if place >= 0 else {}
	var now: Dictionary = _camp_plan()
	if meant.is_empty() or _camp_kind(meant) == _camp_kind(now):
		return false
	_offered.clear()
	if sites.still_good(meant):
		_plan = meant
		return false
	_plan = now
	if _camp_kind(now) == "":
		return false
	_say_next(now)
	return true


## What a plan makes the card say, "" for the plain Camp.
static func _camp_kind(plan: Dictionary) -> String:
	return plan.get("resource", "") if plan.get("kind", "") in ["beside", "move", "walk"] else ""


func _say_next(plan: Dictionary) -> void:
	deck.say("Next: a %s. Tap again to build it." % BuildBar.camp_name(plan["resource"]))


func _state(id: StringName, type: int, snapshot: Dictionary, free: bool, coming: int) -> Dictionary:
	if _age_needed(type) > int(snapshot["age"]):
		return {"visible": false}
	var cost: Dictionary = BuildingData.get_building_cost(type, 0)
	var bargain: bool = GameManager.pays_half_for_town(0)
	var state: Dictionary = {"visible": true, "fresh": _news.is_new(id) and not bargain,
		"wanted": bargain and type == B.TOWN_CENTER or sites.wish != "" and type == B.RESOURCE_CAMP, "cost": cost, "missing": {}, "note": "", "sign": null, "look": DeckCard.Look.NORMAL,
		"gift": id != _dragged and not Firsts.gift_of(type).is_empty() and Firsts.is_open(0), "badge": str(coming) if coming > 0 else ""}
	if type == B.RESOURCE_CAMP:
		var kind: String = _camp_kind(_plan) if id not in [_lit, _dragged] else ""
		if _is_camp_held() and id not in [_lit, _dragged]:
			kind = _held["kind"]
		state.merge({"caption": BuildBar.camp_name(kind), "accessibility_name": BuildBar.camp_name(kind),
			"badge": "", "leads_to": CommandIcons.get_icon(kind)}, true)
		(deck.panel(&"build") as BuildBar).camps_coming = coming
	if id == _lit or id == _dragged:
		state["look"] = DeckCard.Look.LIT
		if id == _dragged:
			state["note"] = "Cancel"
			state["sign"] = CommandIcons.get_icon("close")
	else:
		state["missing"] = ResourceManager.get_missing_resources(0, cost)
		if not free and _next_builder(type) == null:
			state["look"] = DeckCard.Look.GREY
		elif type == B.RESOURCE_CAMP and not _is_camp_held() and _plan_is_news() and _plan["glows"] and (state["missing"] as Dictionary).is_empty():
			state["look"] = DeckCard.Look.GOLD
	if type == B.HOUSE and _are_homes_full():
		state.merge({"look": DeckCard.Look.GREY, "note": "Full", "sign": CommandIcons.get_icon("population"), "missing": {}}, true)
	return state


func _hint(free: bool) -> String:
	if not free:
		return _nobody().get_slice(".", 0)
	if _is_camp_held():
		return ""
	if _plan.get("kind", "") == "drag":
		return _no_safe(_plan)
	if _plan_is_news() and ResourceManager.can_afford(0, BuildingData.get_building_cost(B.RESOURCE_CAMP, 0)):
		match _plan["kind"]:
			"move":
				return BuildSites.next_line(_plan)
			"walk":
				return "Drag the Camp to the next %s" % BuildSites.next_name(_plan) if NetworkSession.is_client() else BuildSites.next_line(_plan)
			"beside":
				return "A Camp saves %s a long walk" % _crew_name(_plan)
	return ""


## "3 villagers" while a Camp would save a crew a long walk and can be paid, or "".
func long_walkers() -> String:
	var now: int = Time.get_ticks_msec()
	if now >= _plan_until and deck.bar_name != &"build":
		_plan_until = now + CAMP_LESSON_MSEC
		_plan = sites.camp_plan(orders.lacking())
	if not _plan_is_news() or _plan["kind"] != "beside" or not ResourceManager.can_afford(0, BuildingData.get_building_cost(B.RESOURCE_CAMP, 0)):
		return ""
	return _crew_name(_plan)


## A tap serves a lone worker too, but nobody is told to pay a Camp for one.
## And never of the gold and wood Settlers need for their second town.
func _plan_is_news() -> bool:
	if GameManager.pays_half_for_town(0) and not _pays_both():
		return false
	return not _plan.is_empty() and (_plan["crew"] as Array).size() > 1 and (_plan["kind"] != "beside" or _plan["glows"])


func _pays_both() -> bool:
	var sum: Dictionary = BuildingData.get_building_cost(B.TOWN_CENTER, 0).duplicate()
	var camp: Dictionary = BuildingData.get_building_cost(B.RESOURCE_CAMP, 0)
	for kind: String in camp:
		sum[kind] = int(sum.get(kind, 0)) + int(camp[kind])
	return ResourceManager.can_afford(0, sum)


## Card -> the age it needs.
static func _ages() -> Dictionary:
	var ages: Dictionary = {}
	for entry: Array in BuildBar.CARDS:
		ages[entry[0]] = _age_needed(entry[2])
	return ages


static func _age_needed(type: int) -> int:
	return int(BuildingData.get_building_stats(type).get("age_required", 1))


static func _crew_name(plan: Dictionary) -> String:
	var count: int = (plan["crew"] as Array).size()
	return "%d villager%s" % [count, "" if count == 1 else "s"]


## Why this cannot be built at all now, or "".
func _refusal(type: int) -> String:
	if _age_needed(type) > GameManager.get_player_age(0):
		return DeckWords.comes(DeckWords.building(type), _age_needed(type))
	if type == B.HOUSE and _are_homes_full():
		return "You have all houses"
	var lack: Dictionary = ResourceManager.get_missing_resources(0, BuildingData.get_building_cost(type, 0))
	if not lack.is_empty():
		return "%s needs %s" % [DeckWords.building(type), DeckWords.more(lack)]
	if not _has_free_villager() and _next_builder(type) == null:
		return _nobody()
	return ""


## With what is on its way.
func _are_homes_full() -> bool:
	var places: int = int(GameManager.players[0]["population_cap"])
	var coming: Dictionary[int, int] = _count_coming()
	for type: int in coming:
		places += coming[type] * int(BuildingData.get_building_stats(type).get("pop_provided", 0))
	return places >= GameManager.get_player_population_limit(0)


## A Town Center gets its place first, and the place waits for the price.
func _waits_for_price(type: int) -> bool:
	return type == B.TOWN_CENTER and _age_needed(type) <= GameManager.get_player_age(0) and _has_free_villager()


## Says it, and turns the stocks that are too low red. With `keeps` a tap that
## lacks nothing but money is remembered.
func _refuse(type: int, keeps: bool = false) -> bool:
	var refusal: String = _refusal(type)
	if refusal.is_empty():
		return false
	var cost: Dictionary = BuildingData.get_building_cost(type, 0)
	var lack: Dictionary = ResourceManager.get_missing_resources(0, cost)
	if not lack.is_empty() and refusal == "%s needs %s" % [DeckWords.building(type), DeckWords.more(lack)]:
		if keeps and (_has_free_villager() or _next_builder(type) != null):
			var plan: Dictionary = _camp_plan() if type == B.RESOURCE_CAMP else {}
			orders.keep_tap(BuildBar.id_of(type), DeckWords.building(type) if plan.is_empty() else BuildBar.camp_name(plan.get("resource", "")), cost, KeptTap.SECONDS, {} if plan.is_empty() else {"camp": plan})
		else:
			orders.say_missing(DeckWords.building(type), lack)
		return true
	if _age_needed(type) <= GameManager.get_player_age(0):
		(orders.handlers[&"town"] as TownOrders).show_missing(ResourceManager.get_missing_resources(0, BuildingData.get_building_cost(type, 0)))
	deck.say(refusal)
	return true


# --- Taps ---

func _tap(id: StringName, args: Dictionary = {}) -> void:
	var type: int = BuildBar.type_of(id)
	if args.has("tile"):
		# What he could not know: berries or trees on the very spot.
		var tile: Vector2i = sites.snap(type, args["tile"], TAP_TILES)
		_build(type, tile if tile != BuildSites.NONE else args["tile"], (args["crew"] as Array).filter(_is_there))
	elif id == _lit:
		_put_down()
	elif type == B.WATCH_TOWER:
		if _is_again(type):
			_say_on_its_way(type)
		elif not _refuse(type, true) and not _build_tower():
			# One that waited for its price never takes the next tap on the map.
			if _was_kept:
				deck.say("No safe place for the Tower. Tap Build, then Tower.", TownOrders.WARN_SECONDS)
			else:
				_light(id)
	elif type not in [B.TOWN_CENTER, B.RESOURCE_CAMP]:
		build_near_home(type, true)
	elif type == B.RESOURCE_CAMP and _is_again(type):
		_say_on_its_way(type)
	elif type == B.RESOURCE_CAMP and not _was_kept and (_turn_card() or _turned_under_thumb()):
		pass
	elif _waits_for_price(type):
		if not _build_town():
			_light(id)
	elif _refuse(type, type == B.RESOURCE_CAMP and not str(_camp_plan().get("kind", "")).is_empty()):
		pass
	elif type == B.TOWN_CENTER:
		_light(id)
	else:
		_tap_camp(id, args.get("camp", {}))


## The card still names the Camp that has just been placed. When the next one would
## be for something else this tap only shows it, and nothing is paid unseen.
func _turn_card() -> bool:
	if not _is_camp_held(_thumb_decided()):
		return false
	var placed: String = _held["kind"]
	_held = {}
	_offered.clear()
	var next: Dictionary = _camp_plan()
	if next.get("kind", "") not in ["beside", "move", "walk"] or next["resource"] == placed:
		return false
	_say_next(next)
	return true


func hold_camp(kind: String, site: BuildingBase) -> void:
	if site != null:
		deck.undo.rename(_undo_key(site), BuildBar.camp_name(kind))
	_held = {"kind": kind, "until": Time.get_ticks_msec() + int(FreshSite.SECONDS * 1000.0), "site": weakref(site) if site != null else null}


func held_kind() -> String:
	return _held["kind"] if _is_camp_held() else ""


func _is_camp_held(at: int = Time.get_ticks_msec()) -> bool:
	if _held.is_empty() or at >= int(_held["until"]):
		return false
	if _held["site"] == null:
		return NetworkSession.is_client() or is_crew_walking()
	var site: Variant = _held["site"].get_ref()
	return site != null and not site.is_queued_for_deletion()


## One more Town Center where it is worth its price. False: there is no such
## place in sight, or nobody can get there, and the player chooses.
func _build_town() -> bool:
	var tile: Vector2i = TownPlaces.find(sites)
	return tile != BuildSites.NONE and not _choose_builders(B.TOWN_CENTER, tile).is_empty() and _by_itself(place_town(tile))


## A Tower where it is needed most. False: there is no such place, and the player
## chooses.
func _build_tower() -> bool:
	_look_for_threats()
	var place: Dictionary = sites.tower_place()
	if place.is_empty():
		return false
	if _by_itself(_build(B.WATCH_TOWER, place["tile"])):
		deck.say("Tower %s.%s" % [place["words"], " Tap the map to move it." if fresh.is_open() and not _was_kept else ""], TownOrders.WARN_SECONDS)
	return true


## At once in sight, else as soon as the builder sees the ground.
func place_town(tile: Vector2i, crew: Array = []) -> bool:
	return _build(B.TOWN_CENTER, tile, crew) if sites.is_seen(B.TOWN_CENTER, tile) else _send_ahead(B.TOWN_CENTER, tile, crew)


## One tap on House, Farm, Smithy or a military building. Homes and the card of
## a missing building on Train call it too. False when the line says why not.
func build_near_home(type: int, keeps: bool = false) -> bool:
	if _is_again(type):
		_say_on_its_way(type)
		return false
	if _refuse(type, keeps):
		return false
	_look_for_threats()
	var tile: Vector2i = sites.near_home(type, _pending_places())
	if tile == BuildSites.NONE:
		if _was_kept and sites.left_out:
			_wait_for_peace(type)
		else:
			deck.say("%s near home. %s." % ["No safe place" if sites.left_out else "No room", DRAG_FIRST])
		return false
	var builder: Villager = _next_builder(type)
	if builder != null and _picked_villagers().is_empty() and not _is_through_fight(builder, tile):
		return _by_itself(_build_next(type, tile, builder))
	return _by_itself(_build(type, tile))


## The price of a tap that waited is there now, but enemies stand wherever the building
## could be. It waits on for them to leave.
func _wait_for_peace(type: int) -> void:
	var look := {"next": Time.get_ticks_msec() + PEACE_MSEC, "is_safe": false}
	orders.keep_tap(BuildBar.id_of(type), DeckWords.building(type), BuildingData.get_building_cost(type, 0), KeptTap.SECONDS, {}, func() -> float:
		if not look["is_safe"] and Time.get_ticks_msec() >= look["next"]:
			look["next"] = Time.get_ticks_msec() + PEACE_MSEC
			_look_for_threats()
			look["is_safe"] = sites.near_home(type, _pending_places()) != BuildSites.NONE
		return 0.0 if look["is_safe"] else INF)
	deck.say("%s waits: enemies are near." % DeckWords.building(type))


## The row chose the place: the next tap on the map may choose another. `title`:
## what the line calls it.
func _by_itself(done: bool, title: String = "") -> bool:
	if done and not _was_kept and not _started.is_empty() and keeps_hand:
		deck.say("%s placed%s." % [DeckWords.building(_started["type"]), _where(_started["type"], _started["tile"])])
	elif done and not _started.is_empty():
		if not _was_kept:
			_empty_hand()
		var where: String = _where(_started["type"], _started["tile"])
		if where != "" and not _is_waiting(_started["site"]):
			deck.say("%s placed%s." % [DeckWords.building(_started["type"]), where])
		if not _was_kept:
			fresh.begin(_started["type"], _started["tile"], _started["site"], _started["builders"], title)
	_started = {}
	return done


## " at home" for one that stands off the screen, or "". A Camp has words of its own,
## and a Town Center founds a place that has no name yet.
func _where(type: int, tile: Vector2i) -> String:
	var place: Vector2 = sites.center_of(type, tile)
	return "" if type in [B.RESOURCE_CAMP, B.TOWN_CENTER] or orders.is_in_view(place) else " " + str((orders.handlers[&"field"] as FieldOrders)._name_place(place, false)["where"])


## Whoever places a building is done with those in his hand, but for a fight he watches.
func _empty_hand() -> void:
	var army := orders.handlers[&"army"] as ArmyOrders
	if main.game_map.selection_mgr.selected.any(func(one: Variant) -> bool: return is_instance_valid(one) and one is UnitBase) and not army.is_fight_watched():
		army.let_go("building placed")


## A building that upgrades wait for. A Camp goes where a crew has use of it,
## else near home like all others.
func build_needed(type: int) -> void:
	if type != B.RESOURCE_CAMP or str(_camp_plan().get("kind", "")) not in ["beside", "move"]:
		build_near_home(type, true)
	elif not _refuse(type, true):
		_tap_camp(&"build:camp")


## A burst of taps on one card is one building. Each tap makes it last longer.
## Every tap on House and Farm is one more.
func _is_again(type: int) -> bool:
	if type in ONE_A_TAP or _just_now.get("type", -1) != type or Time.get_ticks_msec() >= int(_just_now["until"]):
		return false
	var kept: WeakRef = _just_now["site"]
	if kept != null and (kept.get_ref() == null or kept.get_ref().is_queued_for_deletion() or kept.get_ref().state != BuildingBase.State.CONSTRUCTING):
		return false  # Undone, lost or ready.
	_just_now["until"] = Time.get_ticks_msec() + AGAIN_MSEC
	return true


func _note_started(type: int, site: BuildingBase) -> void:
	if type == B.RESOURCE_CAMP:
		_plan_until = 0
		_plan_before = {}
		_forget_wish()
	VoiceLines.sent("build")
	_just_now = {"type": type, "until": Time.get_ticks_msec() + AGAIN_MSEC, "site": weakref(site) if site != null else null}


## A tap on a source too far from home: for a while the Camp means this very one.
func ask_camp_at(source: ResourceNode) -> void:
	_asked = {"source": weakref(source), "until": Time.get_ticks_msec() + TownOrders.CAMP_ASKED_MSEC}
	sites.wish = ""
	_plan_until = 0
	_plan_before = {}


func _asked_source() -> ResourceNode:
	var kept: Variant = _asked["source"].get_ref() if Time.get_ticks_msec() < _asked.get("until", 0) else null
	return kept as ResourceNode if is_instance_valid(kept) and kept.remaining > 0 else null


func _forget_wish() -> void:
	_asked = {}
	sites.wish_source = null
	sites.wish = ""
	sites.used_up = ""
	_town().forget_camp()


func _say_on_its_way(type: int) -> void:
	deck.say("%s is on its way" % DeckWords.building(type))


func _light(id: StringName) -> void:
	_put_down()
	_lit = id
	_line = "Tap where the %s should stand." % DeckWords.building(BuildBar.type_of(id))
	deck.say("", 0.0)
	(deck.panel(&"build") as DeckBar).alone = id
	(deck.panel(&"build") as DeckBar).keep_closed(LIT_GUARD_MSEC)
	main.game_map.selection_mgr.deck_tap = _place_by_tap


func _place_by_tap(point: Vector2) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING or _lit == &"":
		return
	var type: int = BuildBar.type_of(_lit)
	var wished: Vector2i = sites.tile_around(type, world_at(point)) if world_at(point).is_finite() else BuildSites.NONE
	if wished == BuildSites.NONE:
		return
	var tile: Vector2i = sites.snap(type, wished, TAP_TILES)
	if tile == BuildSites.NONE and type == B.TOWN_CENTER and sites.is_remembered(type, wished):
		if _send_ahead(type, wished):
			_empty_hand()
		_go_on(point)
	elif tile == BuildSites.NONE:
		deck.say(sites.why_not(type, wished))
		ghost.flash(type, point, TAP_TILES)
	elif _build(type, tile):
		_empty_hand()
		_go_on(point)
	orders.refresh()


## A tap gave a building its place: the other cards are there again for the next
## one. Where the finger is, neither they nor the new site take a second tap.
func _go_on(point: Vector2) -> void:
	_put_down()
	deck.deafen_spot(point, FINGER)
	for card: DeckCard in deck.panel(&"build").cards.values():
		if card.touch_rect().grow(FINGER).has_point(point):
			card.ignore_presses(ControlDeck.LEAVE_MSEC)


## The cards come back where the finger has just been: only the one it had is
## not deaf, for one more or another try.
func _bring_back(id: StringName) -> void:
	_put_down()
	deck.panel(&"build").ignore_presses(DeckCard.TURN_MSEC)
	if id != &"":
		deck.card(id).ignore_presses(0)


## Ends whatever waits for a place.
func _put_down() -> void:
	_lit = &""
	_dragged = &""
	_line = ""
	(deck.panel(&"build") as DeckBar).alone = &""
	ghost.hide_ghost()
	main.game_map.selection_mgr.deck_tap = Callable()


func _on_bar_changed(bar: StringName) -> void:
	if _lit != &"":
		deck.say("%s not placed." % DeckWords.building(BuildBar.type_of(_lit)))
	_put_down()
	if not _offered.is_empty() and not _is_camp_held() and not _plan.has("outdated"):
		_plan_before = {"plan": _plan, "until": Time.get_ticks_msec() + REOPENED_MSEC}
	_offered.clear()
	_plan_until = 0
	_held = {}
	_picked_first.clear()
	if bar == &"build" and Time.get_ticks_msec() < int(_plan_before.get("until", 0)) and _town().camp_asked_for() == "" and sites.still_good(_plan_before["plan"]):
		_plan = _plan_before["plan"]
		_plan_until = Time.get_ticks_msec() + CAMP_PLAN_MSEC
	if bar != &"build":
		fresh.put_aside()
		sites.wish = ""
		sites.wish_source = null
	else:
		_plan_before = {}
		_picked_first = _picked_villagers()
		orders.refresh()


# --- Drags ---

func _begin_drag(id: StringName) -> void:
	_put_down()
	var type: int = BuildBar.type_of(id)
	if type < 0:
		return
	if not _waits_for_price(type) and _refuse(type):
		return
	_dragged = id
	_left_bar = false
	(deck.panel(&"build") as DeckBar).alone = id
	ghost.show_type(type)
	deck.say("", 0.0)


func _move_drag(id: StringName, args: Dictionary) -> void:
	if id != _dragged:
		return
	var point: Vector2 = args["position"]
	if not deck.panel(&"build").get_global_rect().has_point(point):
		_left_bar = true
	var line: String = ""
	if main.hud.get_minimap_world(point).is_finite():
		ghost.rest(point)
		line = DRAG_FIRST
	elif args.get("over_deck", false):
		ghost.rest(point)
		line = "Let go here to cancel"
	else:
		ghost.follow(point)
		ghost.modulate.a = 1.0 if _left_bar else 0.5
		line = _drag_line(BuildBar.type_of(id)) if _left_bar else DRAG_FIRST
	_show_neighbours()
	if line != _line:
		_line = line
		orders.refresh()


func _drag_line(type: int) -> String:
	if not ghost.fits:
		return ghost.reason
	if type == B.TOWN_CENTER and not sites.is_seen(type, ghost.tile):
		return "%s: let go to send a builder" % DeckWords.building(type)
	for partner: BuildingBase in sites.partners_at(type, ghost.tile):
		var helped: int = Neighbours.helped_of(type, partner.building_type)
		return "%s: the %s %s" % [DeckWords.building(type), DeckWords.building(helped), NeighbourData.gain(helped)]
	if not _is_forward(type, ghost.tile):
		return "%s: let go to build" % DeckWords.building(type)
	if ghost.tile != _seconds_tile:
		_seconds_tile = ghost.tile
		_seconds_text = _arrival(type, ghost.tile, _choose_builders(type, ghost.tile))
	return _seconds_text


func _drop(id: StringName, point: Vector2) -> void:
	if id != _dragged:
		return
	var type: int = BuildBar.type_of(id)
	var tile: Vector2i = ghost.tile
	var fits: bool = ghost.fits and ghost.visible
	var reason: String = ghost.reason
	var on_map: bool = _left_bar and not main.hud.get_minimap_world(point).is_finite()
	if on_map and fits and type == B.TOWN_CENTER and not sites.is_seen(type, tile):
		_send_ahead(type, tile)
		_bring_back(id)
		return
	if on_map and fits and _build(type, tile):
		_bring_back(id)
		return
	_bring_back(id)
	if not on_map:
		deck.say(DRAG_FIRST)
	elif not fits:
		deck.say(reason if not reason.is_empty() else "It does not fit there")


# --- Building ---

## With `crew_only` nobody else is asked, whoever is picked now, and without
## `news` nothing is said.
func _build(type: int, tile: Vector2i, crew: Array = [], news: String = "", crew_only: bool = false) -> bool:
	if not sites.is_legal(type, tile):
		deck.say(sites.why_not(type, tile))
		return false
	var cost: Dictionary = BuildingData.get_building_cost(type, 0)
	if _waits_for_price(type) and not ResourceManager.can_afford(0, cost):
		orders.keep_tap(BuildBar.id_of(type), DeckWords.building(type), cost, KeptTap.SECONDS, {"tile": tile, "crew": crew})
		_started = {"type": type, "tile": tile, "site": null, "builders": crew}
		return true
	# The other thumb may have spent the money since the card was taken up.
	if _refuse(type):
		return false
	var builders: Array[Villager] = _nearest_able(crew, main.game_map.tile_to_world(tile), BuildSites.footprint_of(type), 1) if crew_only else _choose_builders(type, tile, crew)
	if builders.is_empty():
		deck.say("No villager can get there" if _has_free_villager() else _nobody())
		return false
	if _is_forward(type, tile):
		news = _arrival(type, tile, builders)
	var site: BuildingBase = null
	if NetworkSession.is_client():
		var world: Vector2 = main.game_map.tile_to_world(tile)
		if not NetworkSession.send_command("place", {"type": type, "position": [world.x, world.y], "ids": NetworkSession.selection_ids(builders)}):
			deck.say(DeckWords.NOT_SENT)
			return false
		_pending.append({"place": Rect2i(tile, BuildSites.footprint_of(type)), "until": Time.get_ticks_msec() + PENDING_MSEC, "builders": builders, "type": type})
		_started = {"type": type, "tile": tile, "site": null, "builders": builders}
		VFX.move_indicator(main.get_tree(), sites.center_of(type, tile))
	else:
		site = _place_solo(type, tile, builders, crew)
		if site == null:
			deck.say("It does not fit there any more")
			return false
	var middle: Vector2 = sites.center_of(type, tile)
	_note_started(type, site)
	if _picked_villagers().any(func(worker: Villager) -> bool: return worker in builders):
		# He has his order. While this bar is open he is still the first to be asked.
		main.game_map.selection_mgr.deselect_all()
	if not news.is_empty():
		deck.say(news)
	elif not crew_only:
		_say_on_its_way(type)
	return true


## Ground that was seen once: a builder walks there, and the site is paid and
## begun when he sees the place. Until then Undo calls it off.
func _send_ahead(type: int, tile: Vector2i, crew: Array = []) -> bool:
	if _refusal(type) == _nobody():
		deck.say(_nobody())
		return false
	if not orders.has_room(BuildBar.id_of(type)):
		return false
	var builders: Array[Villager] = _choose_builders(type, tile, crew.filter(_is_there))
	if builders.is_empty():
		deck.say("No villager can get there")
		return false
	var place: Vector2 = sites.center_of(type, tile)
	if NetworkSession.is_client():
		if not NetworkSession.send_command("move", {"position": [place.x, place.y], "ids": NetworkSession.selection_ids(builders)}):
			deck.say(DeckWords.NOT_SENT)
			return false
	else:
		for worker: Villager in builders:
			worker.command_move(place)
		main._supersede_worker_orders(0, builders)
	var title: String = DeckWords.building(type)
	orders.keep_tap(BuildBar.id_of(type), title, BuildingData.get_building_cost(type, 0), WALK_SECONDS, {"tile": tile, "crew": builders}, _seconds_to_sight.bind(type, tile))
	_started = {"type": type, "tile": tile, "site": null, "builders": builders}
	deck.say("%s: the builder goes there first" % title)
	return true


## Nobody knows how long the builder walks.
func _seconds_to_sight(type: int, tile: Vector2i) -> float:
	return 0.0 if sites.is_seen(type, tile) else INF


static func _is_there(worker: Variant) -> bool:
	return is_instance_valid(worker) and _can_work(worker)


## One more of a kind that is being built: the same villager does it next, so
## no tap takes a second one from his work. Solo only; the server knows no
## such order.
func _build_next(type: int, tile: Vector2i, builder: Villager) -> bool:
	var site: BuildingBase = _place_solo(type, tile, [], [])
	if site == null:
		deck.say("It does not fit there any more")
		return false
	var order: Array[Dictionary] = _moves().note_orders([builder])
	_moves().seal_orders(order)
	_next.append({"site": weakref(site), "order": order})
	_note_started(type, site)
	deck.say("%s%s is next for the same builder" % [DeckWords.building(type), _where(type, tile)])
	return true


## Who builds one of this kind now and has the fewest waiting for him, or null.
## A Farm needs a farmer of its own.
func _next_builder(type: int) -> Villager:
	if type in [B.FARM, B.TOWN_CENTER, B.WATCH_TOWER, B.RESOURCE_CAMP] or NetworkSession.is_client():
		return null
	var best: Villager = null
	var fewest: int = 0
	for worker: Villager in _moves().villagers():
		if not worker.has_active_build_order() or worker.build_target.building_type != type or worker.build_target.state != BuildingBase.State.CONSTRUCTING:
			continue
		var waiting: int = _next.filter(func(entry: Dictionary) -> bool: return entry["order"][0]["worker"].get_ref() == worker).size()
		if best == null or waiting < fewest:
			best = worker
			fewest = waiting
	return best


## Who has finished goes on to the site that waits for him, the oldest first.
## With a newer order of the player he does not, and the notice row tells of it.
func _send_to_next() -> void:
	for entry: Dictionary in _next.duplicate():
		var site := entry["site"].get_ref() as BuildingBase
		if site == null or not FoundationRescue._foundation(site, 0) or WorkerMoves.still_ours(entry["order"]).is_empty() \
				or not FoundationRescue.needs_builder(site):
			_next.erase(entry)
			continue
		var worker: Villager = entry["order"][0]["worker"].get_ref()
		if _can_work(worker) and not _is_building(worker):
			worker.command_build(site)
			_next.erase(entry)


func _is_waiting(site: BuildingBase) -> bool:
	return _next.any(func(entry: Dictionary) -> bool: return entry["site"].get_ref() == site)


func _place_solo(type: int, tile: Vector2i, builders: Array[Villager], crew: Array) -> BuildingBase:
	var hands: Array = builders.duplicate()
	for worker: Villager in crew:
		if worker not in hands:
			hands.append(worker)
	return _start_site(type, tile, builders, hands, _moves().note_orders(hands))


## `before` is what the villagers did when the player gave the order; Undo
## sends each one back to it unless he has a newer order.
func _start_site(type: int, tile: Vector2i, builders: Array[Villager], hands: Array, before: Array[Dictionary]) -> BuildingBase:
	var economy: TouchEconomy = TouchEconomy.of(main)
	var cost: Dictionary = BuildingData.get_building_cost(type, 0)
	var site: BuildingBase = economy.start_site(type, tile)
	if site == null:
		return null
	for worker: Villager in builders:
		worker.command_build(site)
	main._supersede_worker_orders(0, hands)
	_moves().seal_orders(before)
	var key: StringName = _undo_key(site)
	_site_crews[key] = before
	var kept: WeakRef = weakref(site)
	deck.undo.push(DeckWords.building(type), UndoStack.SECONDS, func() -> bool:
		var site_now: Variant = kept.get_ref()
		if site_now == null or site_now.is_queued_for_deletion() or site_now.state != BuildingBase.State.CONSTRUCTING:
			return false
		var back: Array[Dictionary] = WorkerMoves.still_ours(before)
		economy._undo_placement(kept, tile, cost)
		_moves().put_back(back)
		return true, key)
	site.construction_complete.connect(func(_done: Variant = null) -> void: deck.undo.remove(key), CONNECT_ONE_SHOT)
	for old: StringName in _site_crews.keys():
		if not deck.undo.has(old):
			_site_crews.erase(old)
	_started = {"type": type, "tile": tile, "site": site, "builders": builders}
	return site


## The site goes, with its full price back, and the same villagers build one at
## `tile`. With `source` that is where they work afterwards. One Undo takes back
## the whole building. {"site", "builders"}, or {"why": nothing has changed}.
func move_site(type: int, from: Vector2i, site: BuildingBase, crew: Array, tile: Vector2i, source: ResourceNode) -> Dictionary:
	var place: Vector2 = main.game_map.tile_to_world(tile)
	var footprint: Vector2i = BuildSites.footprint_of(type)
	var online: bool = NetworkSession.is_client()
	var next: Array = _next.filter(func(entry: Dictionary) -> bool: return site != null and entry["site"].get_ref() == site)
	if not online:
		crew = _moves().villagers().filter(func(worker: Villager) -> bool: return worker.build_target == site)
	crew = crew.filter(_is_there)
	var builders: Array[Villager] = _nearest_able(crew, place, footprint, crew.size())
	if builders.is_empty() and next.is_empty():
		builders = _choose_builders(type, tile)
	if builders.is_empty() and next.is_empty():
		return {"why": "No villager can get there"}
	var cuts: bool = source != null and not (source is WildlifeNode and source.is_fighting())
	if online:
		if cuts:
			_gather_online(source, builders)
		if not NetworkSession.send_command("move_site", {"type": type, "from": [from.x, from.y], "position": [place.x, place.y], "ids": NetworkSession.selection_ids(builders)}):
			return {"why": DeckWords.NOT_SENT}
		_pending = _pending.filter(func(entry: Dictionary) -> bool: return entry["place"].position != from)
		_pending.append({"place": Rect2i(tile, footprint), "until": Time.get_ticks_msec() + PENDING_MSEC, "builders": builders, "type": type})
		return {"site": null, "builders": builders}
	var before: Array[Dictionary] = []
	before.assign(WorkerMoves.still_ours(_site_crews.get(_undo_key(site), [] as Array[Dictionary])))
	for worker: Villager in builders:
		if not before.any(func(entry: Dictionary) -> bool: return entry["worker"].get_ref() == worker):
			before.append_array(_moves().note_orders([worker]))
	deck.undo.remove(_undo_key(site))
	TouchEconomy.of(main).lift_site(site, from)
	if cuts:
		for worker: Villager in builders:
			worker.command_gather(source)
	var moved: BuildingBase = _start_site(type, tile, builders, before.map(func(entry: Dictionary) -> Villager: return entry["worker"].get_ref()), before)
	TouchEconomy.of(main).release_builders(crew)
	for entry: Dictionary in next:
		entry["site"] = weakref(moved)
	_note_started(type, moved)
	return {"site": moved, "builders": builders}


func _gather_online(source: ResourceNode, crew: Array) -> bool:
	var animal := source as WildlifeNode
	return main._dispatch_network_units("gather" if animal == null else "hunt", NetworkSession.target_payload(source) if animal == null else {"wid": animal.wildlife_id}, crew)


## Online: ordered there, and the map does not show it yet.
func is_asked_at(tile: Vector2i) -> bool:
	return _pending_places().any(func(place: Rect2i) -> bool: return place.position == tile)


static func _undo_key(site: BuildingBase) -> StringName:
	return StringName("site:%d" % site.get_instance_id())


## What villagers did before, kept in one way for every order.
func _moves() -> WorkerMoves:
	return _town().moves


func _town() -> TownOrders:
	return orders.handlers[&"town"]


func _count_coming() -> Dictionary[int, int]:
	var coming: Dictionary[int, int] = {}
	for type: int in asked_types():
		coming[type] = coming.get(type, 0) + 1
	for entry: Variant in main._player_buildings[0]:
		if is_instance_valid(entry) and entry.state == BuildingBase.State.CONSTRUCTING and not entry.is_queued_for_deletion():
			coming[entry.building_type] = coming.get(entry.building_type, 0) + 1
	return coming


## Building types ordered online that the map does not show yet.
func asked_types() -> Array:
	_pending_places()
	return _pending.map(func(entry: Dictionary) -> int: return entry["type"])


func _pending_places() -> Array[Rect2i]:
	var now: int = Time.get_ticks_msec()
	_pending = _pending.filter(func(entry: Dictionary) -> bool: return int(entry["until"]) > now)
	var places: Array[Rect2i] = []
	for entry: Dictionary in _pending:
		places.append(entry["place"])
	return places


# --- Who builds ---

## The picked villagers, else for a forward building the nearest two, else an
## idle one, else the nearest of the job with the most villagers. `crew` is
## asked before all others who were not picked.
func _choose_builders(type: int, tile: Vector2i, crew: Array = []) -> Array[Villager]:
	var place: Vector2 = main.game_map.tile_to_world(tile)
	var footprint: Vector2i = BuildSites.footprint_of(type)
	var picked: Array[Villager] = _picked_villagers()
	if picked.is_empty():
		picked = _picked_first.filter(func(worker: Variant) -> bool: return is_instance_valid(worker))
	picked = picked.filter(func(worker: Villager) -> bool: return not _is_building(worker) and _can_work(worker))
	var chosen: Array[Villager] = _nearest_able(picked, place, footprint, picked.size())
	if not chosen.is_empty():
		return chosen
	var groups: Array[Array] = _free_villagers()
	if not crew.is_empty():
		groups.push_front(crew.filter(func(worker: Villager) -> bool: return not _is_building(worker)))
	elif _is_forward(type, tile):
		var all: Array = []
		for group: Array in groups:
			all.append_array(group)
		return _nearest_able(all, place, footprint, FORWARD_BUILDERS)
	groups = sites.nearest_first(groups, place)
	# Whose way leads through a fight goes only when there is nobody else.
	for safe: bool in [true, false]:
		for group: Array in groups:
			chosen = _nearest_able(group.filter(func(worker: Villager) -> bool: return not safe or not _is_through_fight(worker, tile)), place, footprint, 1)
			if not chosen.is_empty():
				return chosen
		if sites.threats.is_empty():
			break
	return chosen


func _is_through_fight(worker: Villager, tile: Vector2i) -> bool:
	return sites.is_way_threatened(main.game_map.world_to_tile(worker.global_position), tile)


func _picked_villagers() -> Array[Villager]:
	var picked: Array[Villager] = []
	for node: Variant in main.game_map.selection_mgr.selected:
		if is_instance_valid(node) and node is Villager and node.player_owner == 0:
			picked.append(node)
	return picked


func _nearest_able(group: Array, place: Vector2, footprint: Vector2i, count: int) -> Array[Villager]:
	var able: Array[Villager] = []
	var near: Array = group.duplicate()
	near.sort_custom(func(a: Villager, b: Villager) -> bool:
		return a.global_position.distance_squared_to(place) < b.global_position.distance_squared_to(place))
	for worker: Villager in near.slice(0, maxi(REACH_CHECKS, count)):
		if main._can_ai_builder_reach(worker, place, footprint):
			able.append(worker)
			if able.size() == count:
				break
	return able


## Idle first, then each job, the one with the most villagers first and in it
## those on fields or with a full load last, then hunters and who has more to do
## than one thing. The last one on a job is only asked while nobody builds at all.
func _free_villagers() -> Array[Array]:
	var idle: Array = []
	var jobs: Dictionary = {}
	var loaded: Dictionary = {}
	var last: Array = []
	var sent: Array = []
	var on_job: Dictionary = {}
	var building: bool = false
	_pending_places()
	for entry: Dictionary in _pending:
		sent.append_array(entry["builders"])
	var ready: Array[Villager] = []
	for worker: Villager in _moves().villagers():
		if not _can_work(worker):
			continue
		if _is_building(worker) or worker in sent or is_last_walker(worker):
			building = true
			continue
		ready.append(worker)
		var task: String = worker.get_economy_task()
		on_job[task] = on_job.get(task, 0) + 1
	for worker: Villager in ready:
		var job: String = worker.get_economy_task()
		if building and not job.is_empty() and on_job[job] == 1:
			continue
		if worker.current_state == UnitBase.State.IDLE:
			idle.append(worker)
		elif job.is_empty():
			last.append(worker)
		elif NetworkSession.is_client() or FoundationRescue.available(worker):
			jobs.get_or_add(job, []).append(worker)
		elif worker.queued_orders.is_empty() and not (is_instance_valid(worker.gather_target) and worker.gather_target is WildlifeNode and worker.gather_target.is_fighting()):
			loaded.get_or_add(job, []).append(worker)
		else:
			last.append(worker)
	var groups: Array[Array] = [idle]
	var by_size: Array = on_job.keys()
	by_size.sort_custom(func(a: String, b: String) -> bool: return on_job[a] > on_job[b])
	for job: String in by_size:
		for hands: Dictionary in [jobs, loaded]:
			if hands.has(job):
				groups.append(hands[job])
	groups.append(last)
	return groups


## Why there is nobody to send.
func _nobody() -> String:
	for entry: Variant in main._player_units[0]:
		if is_instance_valid(entry) and entry is Villager and entry.current_state == UnitBase.State.GARRISONED:
			return "Your villagers are inside. Call them out."
	if _moves().villagers().any(func(worker: Villager) -> bool: return _can_work(worker) and not _is_building(worker)):
		return "The last one on each job stays. Train a villager."
	return "Everyone is building. Train a villager."


func _has_free_villager() -> bool:
	return _free_villagers().any(func(group: Array) -> bool: return not group.is_empty())


static func _can_work(worker: Villager) -> bool:
	return worker.is_inside_tree() and not worker.is_queued_for_deletion() and worker.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] \
		and not bool(worker.get_meta("network_recovering", worker.is_auto_recovering()))


static func _is_building(worker: Villager) -> bool:
	return bool(worker.get_meta("network_building", worker.has_active_build_order()))


## A building beside picked soldiers whom one can see.
func _is_forward(type: int, tile: Vector2i) -> bool:
	var middle: Vector2 = sites.center_of(type, tile)
	for node: Variant in main.game_map.selection_mgr.selected:
		if is_instance_valid(node) and main._is_live_owned_fighter(node) and orders.is_in_view(node.global_position) \
				and node.global_position.distance_to(middle) <= FORWARD_TILES * BuildSites.TILE_WALK:
			return true
	return false


func _arrival(type: int, tile: Vector2i, builders: Array[Villager]) -> String:
	if builders.is_empty():
		return "No villager can get there"
	var seconds: float = INF
	for worker: Villager in builders:
		var spot: Vector2 = worker.global_position
		var length: float = 0.0
		for corner: Vector2 in main.game_map.get_building_work_world_path(spot, main.game_map.tile_to_world(tile), BuildSites.footprint_of(type), Villager.BUILD_APPROACH_DISTANCE):
			length += spot.distance_to(corner)
			spot = corner
		seconds = minf(seconds, length / maxf(1.0, worker.speed))
	if seconds < 1.0:
		return "%s: the builder is there" % DeckWords.building(type)
	return "%s in %d s" % ["Builders arrive" if builders.size() > 1 else "Builder arrives", ceili(seconds)]


## Sends the nearest free villager to a site nobody works on. While the site
## itself can still be undone that one Undo takes back both. False: nobody went.
func send_builder(site: BuildingBase) -> bool:
	var offers: Array = FoundationRescue._actions(site, 0) if is_instance_valid(site) else []
	if offers.is_empty():
		deck.say("A builder is on the way")
		return false
	var reason: String = offers[0]["disabled_reason"]
	if not reason.is_empty():
		deck.say({"Bell active": "The bell rings. Villagers stay inside.", "No route": "No villager can get there"}.get(reason, _nobody()))
		return false
	var hands: Array[Villager] = _moves().villagers()
	var before: Array[Dictionary] = _moves().note_orders(hands)
	main._on_building_action_requested(site, offers[0]["id"])
	VoiceLines.sent("build")
	if NetworkSession.is_client():
		return true
	var key: StringName = _undo_key(site)
	if deck.undo.has(key):
		var sent: Array[Dictionary] = before.filter(func(entry: Dictionary) -> bool: return entry["worker"].get_ref().build_target == site)
		main._supersede_worker_orders(0, sent.map(func(entry: Dictionary) -> Villager: return entry["worker"].get_ref()))
		_moves().seal_orders(sent)
		WorkerMoves.join(_site_crews[key], sent)
	return not FoundationRescue.needs_builder(site)


## A paid site whose builder died or was called away is easy to forget. The
## notice row says it once each time, and a tap there leads to Send builder.
func _watch_sites() -> void:
	var notices: NoticeRules = (orders.handlers[&"field"] as FieldOrders).notices
	var alone: Dictionary[int, float] = {}
	for entry: Variant in main._player_buildings[0]:
		if not is_instance_valid(entry) or not FoundationRescue._foundation(entry, 0) or not FoundationRescue.needs_builder(entry):
			continue
		var site := entry as BuildingBase
		var id: int = site.get_instance_id()
		alone[id] = _deserted.get(id, GameManager.game_time)
		var text: String = "%s has no builder" % DeckWords.building(site.building_type)
		if _is_waiting(site) or site.is_selected or _telling.get(text, 0) == id and not notices.is_rested(text):
			alone[id] = INF
		elif GameManager.game_time - alone[id] >= DESERTED_SECONDS and notices.is_rested(text) and _telling.get(text, id) == id:
			_telling[text] = id
			notices.offer(text, "build", NoticeRules.OTHER, "", _show_site.bind(weakref(site)))
	for text: String in _telling.keys():
		if not alone.has(_telling[text]):
			notices.forget(text)
			_telling.erase(text)
		elif alone[_telling[text]] == INF and notices.is_rested(text):
			_telling.erase(text)
	_deserted = alone


func _show_site(kept: WeakRef) -> void:
	var site := kept.get_ref() as BuildingBase
	if site == null or not FoundationRescue._foundation(site, 0):
		return
	main.game_map.selection_mgr.select_single(site)
	var look: LookRules = (orders.handlers[&"pad"] as PadOrders).look
	if not look.is_seen(site.global_position):
		look.show(site.global_position)


# --- Camps ---

## Build with its Camp at the next source of this kind.
func offer_camp(kind: String) -> void:
	deck.close_bar()
	_plan_before = {}
	sites.wish = kind
	deck.open_bar(&"build")


## In the open row what its card shows, as long as that can be done.
func _camp_plan() -> Dictionary:
	return _plan if deck.bar_name == &"build" and sites.still_good(_plan) else sites.camp_plan(orders.lacking())


## `named`: the Camp its card named when a tap that waited for its price was made, or {}.
func _tap_camp(id: StringName, named: Dictionary = {}) -> void:
	var plan: Dictionary = named if sites.still_good(named) else _camp_plan()
	_plan_until = 0
	var title: String = BuildBar.camp_name(plan.get("resource", ""))
	match str(plan.get("kind", "")):
		"beside":
			if _by_itself(_build(B.RESOURCE_CAMP, plan["tile"], plan["crew"], _placed(title, plan, "beside %s" % _crew_name(plan))), title):
				hold_camp(plan["resource"], _last_site())
		"move":
			if _by_itself(_move_crew(plan, _placed(title, plan, BuildSites.next_line(plan).trim_prefix("Camp "))), title):
				hold_camp(plan["resource"], _last_site())
		"walk":
			if NetworkSession.is_client():
				_light(id)
				_line = "Drag it to the next %s" % BuildSites.next_name(plan)
			else:
				_send_crew_ahead(plan)
		"drag":
			_light(id)
			_line = _no_safe(plan)
		_:
			_light(id)
			_line = sites.why_no_camp()


static func _no_safe(plan: Dictionary) -> String:
	return "No safe %s near. Place the Camp yourself." % BuildSites.next_name(plan)


## Null online.
func _last_site() -> BuildingBase:
	return _just_now["site"].get_ref() if _just_now.get("site") != null else null


## "Gold camp placed." One the player cannot see says where.
func _placed(title: String, plan: Dictionary, where: String) -> String:
	var place: Vector2 = sites.center_of(B.RESOURCE_CAMP, plan["tile"])
	if is_in_sight(place):
		return "%s placed." % title
	var is_behind_map: bool = (deck.geometry.get("minimap", Rect2()) as Rect2).has_point(main.get_viewport().get_canvas_transform() * place)
	return "%s placed %s." % [title, "under the small map" if is_behind_map else where]


## On the screen, and no button lies over it.
func is_in_sight(place: Vector2) -> bool:
	return orders.is_in_view(place) and not deck.covers(main.get_viewport().get_canvas_transform() * place)


func _move_crew(plan: Dictionary, news: String) -> bool:
	var crew: Array = plan["crew"]
	if NetworkSession.is_client():
		return (crew.is_empty() or plan["source"] is WildlifeNode and plan["source"].is_fighting() or _gather_online(plan["source"], crew)) and _build(B.RESOURCE_CAMP, plan["tile"], crew, news)
	var before: Array[Dictionary] = _moves().note_orders(crew)
	# They cut first in name: the builder then goes back to these trees himself.
	if not (plan["source"] is WildlifeNode and plan["source"].is_fighting()):
		for worker: Villager in crew:
			worker.command_gather(plan["source"])
	var builders: Array[Villager] = _choose_builders(B.RESOURCE_CAMP, plan["tile"], crew)
	var hands: Array = crew.duplicate()
	for worker: Villager in builders:
		if worker not in hands:
			hands.append(worker)
			before.append_array(_moves().note_orders([worker]))
	if builders.is_empty() or _start_site(B.RESOURCE_CAMP, plan["tile"], builders, hands, before) == null:
		_moves().seal_orders(before)
		_moves().send_back(before)
		deck.say("No villager can get there")
		return false
	_note_started(B.RESOURCE_CAMP, _started["site"])
	deck.say(news)
	return true


## The trees lie out of sight: pay now, walk there, build on arrival.
func _send_crew_ahead(plan: Dictionary) -> void:
	if not _walk.is_empty():
		deck.say("A crew is on its way to build one already")
		return
	var crew: Array = plan["crew"]
	var before: Array[Dictionary] = _moves().note_orders(crew)
	var paid: Dictionary = BuildingData.get_building_cost(B.RESOURCE_CAMP, 0)
	if not ResourceManager.try_spend(0, paid):
		return
	_forget_wish()
	for worker: Villager in crew:
		worker.command_gather_last_observed(plan["resource"], plan["trees"], plan["source"], false)
	main._supersede_worker_orders(0, crew)
	_moves().seal_orders(before)
	_begin_walk({"crew": crew.duplicate(), "before": before, "tile": main.game_map.world_to_tile(plan["trees"]), "paid": paid, "left": WALK_SECONDS, "resource": plan["resource"]}, before)
	if not _was_kept:
		_empty_hand()
		fresh.begin(B.RESOURCE_CAMP, _walk["tile"], null, crew)
		hold_camp(plan["resource"], null)
	deck.say("%s: the %s there first" % [BuildBar.camp_name(plan["resource"]), "builder goes" if crew.size() == 1 else "crew goes"])


## Without him the paid Camp is called off: no other job takes him.
func is_last_walker(worker: Villager) -> bool:
	return not _walk.is_empty() and (_walk["crew"] as Array).filter(func(one: Variant) -> bool:
		return is_instance_valid(one) and _can_work(one)) == [worker]


func is_crew_walking() -> bool:
	return not _walk.is_empty() and not NetworkSession.is_client()


## The crew that walks to its trees builds the Camp at `tile` instead, and works
## at `source` there. False: the line says why not, and it walks on.
func turn_crew(tile: Vector2i, source: ResourceNode, news: String) -> bool:
	var crew: Array = (_walk["crew"] as Array).filter(_is_there)
	if _nearest_able(crew, main.game_map.tile_to_world(tile), BuildSites.footprint_of(B.RESOURCE_CAMP), 1).is_empty():
		deck.say("No villager can get there")
		return false
	var before: Array[Dictionary] = []
	before.assign(_walk.get("before", []))
	var kind: String = held_kind() if source == null else source.resource_type
	_end_walk("")
	_moves().send_back(before)
	var done: bool = _by_itself(_build(B.RESOURCE_CAMP, tile, crew, news, true)) if source == null \
		else _by_itself(_move_crew({"crew": crew, "tile": tile, "source": source, "resource": source.resource_type}, news))
	if done and kind != "":
		hold_camp(kind, _last_site())
	return done


func _begin_walk(walk: Dictionary, before: Array[Dictionary]) -> void:
	_walk = walk
	deck.undo.push(BuildBar.camp_name(walk["resource"]), WALK_SECONDS, func() -> void:
		_end_walk("")
		_moves().send_back(before), WALK_KEY)


## Calls the waiting Camp off and gives its price back.
func _end_walk(reason: String) -> void:
	if _walk.is_empty():
		return
	ResourceManager.refund(0, _walk["paid"])
	_walk = {}
	deck.undo.remove(WALK_KEY)
	if not reason.is_empty():
		deck.say(reason)


func _advance_walk() -> void:
	if _walk.is_empty():
		return
	_walk["left"] = float(_walk["left"]) - DeckOrders.REFRESH_SECONDS * Engine.time_scale
	var crew: Array = (_walk["crew"] as Array).filter(func(worker: Variant) -> bool:
		return is_instance_valid(worker) and _can_work(worker) and worker.get_economy_task() == _walk.get("resource", "wood"))
	if crew.is_empty() or float(_walk["left"]) <= 0.0:
		_end_walk("Camp called off. You got the wood back.")
		return
	if not main.game_map.is_tile_visible_to_player(_walk["tile"]):
		return
	var tile: Vector2i = sites.camp_place(_walk["tile"])
	if tile == BuildSites.NONE:
		_end_walk("No room for a Camp there. You got the wood back.")
		return
	var place: int = maxi(deck.undo.place_of(WALK_KEY), 0)
	var kind: String = _walk.get("resource", "wood")
	# The price is paid already; it only passes through the bank.
	_end_walk("")
	# It was ordered a while ago: neither its words nor its Undo come before
	# those of what the player does now.
	var before: Dictionary = deck.undo.newest()
	var done: bool = _build(B.RESOURCE_CAMP, tile, crew, "" if deck.is_saying() or main.game_map.selection_mgr.picked_kind() == TapRules.Picked.SOLDIERS else "The crew builds its Camp now", true)
	if done and _last_site() != null:
		deck.undo.rename(_undo_key(_last_site()), BuildBar.camp_name(kind))
	if not is_same(deck.undo.newest(), before):
		deck.undo.sink_newest(place)


func _capture(codec: RefCounted) -> Dictionary:
	var next: Array = []
	for entry: Dictionary in _next:
		var worker: Villager = entry["order"][0]["worker"].get_ref()
		var site := entry["site"].get_ref() as BuildingBase
		if site != null and is_instance_valid(worker):
			next.append({"site": codec.encode(site), "worker": codec.encode(worker)})
	if _walk.is_empty():
		return {"next": next}
	return {"next": next, "crew": codec.encode(_walk["crew"].filter(func(worker: Variant) -> bool: return is_instance_valid(worker))),
		"tile": _walk["tile"], "paid": _walk["paid"].duplicate(), "left": _walk["left"], "resource": _walk.get("resource", "wood")}


func _restore(saved: Dictionary, codec: RefCounted) -> void:
	for entry: Variant in saved.get("next", []):
		var site: BuildingBase = codec.decode(entry.get("site")) as BuildingBase if entry is Dictionary else null
		var worker: Villager = codec.decode(entry.get("worker")) as Villager if site != null else null
		if worker != null:
			var order: Array[Dictionary] = _moves().note_orders([worker])
			_moves().seal_orders(order)
			_next.append({"site": weakref(site), "order": order})
	if not saved.get("crew") is Array or not saved.get("tile") is Vector2i or not saved.get("paid") is Dictionary:
		return
	var crew: Array = (codec.decode(saved["crew"]) as Array).filter(func(worker: Variant) -> bool: return is_instance_valid(worker) and worker is Villager)
	_begin_walk({"crew": crew, "tile": saved["tile"], "paid": saved["paid"], "left": clampf(float(saved.get("left", WALK_SECONDS)), 0.0, WALK_SECONDS), "resource": str(saved.get("resource", "wood"))}, [])
