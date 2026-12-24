class_name ArmyPicker
extends RefCounted
## Who a button picks, and the sentence that says who was left out.
## It reads the soldiers, never what is picked now.

const TYPES: Array[int] = [UnitData.UnitType.ARCHER, UnitData.UnitType.CAVALRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.SIEGE]
## Up from the feet: a man whose body shows at the bottom edge counts as seen.
const BODY := Vector2(0, -20)
const HELP_TAP := " Tap a place or an enemy."
const HELP_PULL := " On the map: press a place and pull up. They go there next."
## While you watch a fight.
const HELP_RUN := " Pull down on them: they fall back."
## A free man this near to somebody who is taken belongs to the same group.
const GROUP_TILES := 8.0
const ANY_TYPE := -1
## A man or two at the edge are no army: a tap on Army then takes the largest group.
const GROUP_LEAST := 3
## Of the taken: enough of them in view. Of the army: those in view are meant.
const NEAR_SHARE := 1.0 / 3.0
## With a smaller share of the taken this near to each other the line says so.
const TOGETHER_SHARE := 2.0 / 3.0

var main: Node2D
var orders: DeckOrders
var resting: Resting
## (men) -> bool: the view shows somewhere to send them, so it stays.
var is_goal: Callable = func(_men: Array) -> bool: return false
## Who came to stand at the Sacred Site. He keeps his post while he fights there
## by himself, until you give him an order.
var _posts: Dictionary[int, bool] = {}


func setup(for_main: Node2D, for_orders: DeckOrders, for_resting: Resting) -> void:
	main = for_main
	orders = for_orders
	resting = for_resting


## Everybody sorted once:
##   all      living fighters on the field
##   resting  sent home to heal
##   guards   ready, stand in the ring of the Sacred Site without a newer order
##   free     ready and no guard, wherever they are
##   here     ready and on the screen, guards too, and the free ones of their
##            group who stand outside
##   groups   guards and free by who stands together: [{men, seen, fights}],
##            the largest first. `seen`: those no button lies on
func census() -> Dictionary:
	var sorted: Dictionary = {"all": [], "resting": [], "guards": [], "free": [], "here": [], "groups": [], "tapped": {}}
	var site: Variant = main.game_map.sacred_site
	var reach: float = site.get_capture_radius_world() if is_instance_valid(site) else 0.0
	var outside: Array[UnitBase] = []
	var posts: Dictionary[int, bool] = {}
	var view: Rect2 = _view()
	for entry: Variant in main._player_units[0]:
		if not is_fighter(entry):
			continue
		sorted["all"].append(entry)
		var id: int = entry.get_instance_id()
		if reach > 0.0 and _is_at_post(entry, site.global_position, reach):
			posts[id] = true
		if resting.is_resting(entry):
			sorted["resting"].append(entry)
			continue
		var guard: bool = posts.has(id)
		sorted["guards" if guard else "free"].append(entry)
		if is_seen(entry, view):
			sorted["here"].append(entry)
		elif not guard:
			outside.append(entry)
	_posts = posts
	add_group(sorted["here"], outside)
	sorted["groups"] = _groups(sorted["free"], sorted["guards"])
	return sorted


func _groups(free: Array, guards: Array) -> Array[Dictionary]:
	var on_guard: Dictionary = {}
	for unit: UnitBase in guards:
		on_guard[unit] = true
	var look: LookRules = (orders.handlers[&"pad"] as PadOrders).look
	var covers: Array[Rect2] = look.covers()
	var field: Rect2 = look.field()
	var screen: Transform2D = main.get_viewport().get_canvas_transform()
	var groups: Array[Dictionary] = []
	for men: Array in split(free + guards):
		var seen: Dictionary = {}
		var guard_seen: bool = false
		for unit: UnitBase in men:
			if LookRules.is_clear(screen * (unit.get_visual_position() + BODY), field, covers):
				seen[unit] = true
				guard_seen = guard_seen or on_guard.has(unit)
		# Who only passes by the Sacred Site does not take its guards along.
		var held: Array = men.filter(func(unit: UnitBase) -> bool: return on_guard.has(unit))
		if not guard_seen and not held.is_empty() and (not seen.is_empty() or held.size() * 2 <= men.size()):
			groups.append({"men": held, "seen": {}, "fights": _is_fighting(held)})
			men = men.filter(func(unit: UnitBase) -> bool: return not on_guard.has(unit))
		groups.append({"men": men, "seen": seen, "fights": _is_fighting(men)})
	groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["men"].size() > b["men"].size())
	return groups


static func _is_fighting(men: Array) -> bool:
	return men.any(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.ATTACKING)


## By who stands within GROUP_TILES of whom.
static func split(units: Array) -> Array[Array]:
	var left: Array = units.duplicate()
	var spots: PackedVector2Array = []
	for unit: UnitBase in left:
		spots.append(FieldOrders.on_ground(unit.global_position))
	var found: Array[Array] = []
	while not left.is_empty():
		var group: Array = [left.pop_back()]
		var places: PackedVector2Array = [spots[-1]]
		spots.resize(spots.size() - 1)
		var next: int = 0
		while next < group.size():
			var place: Vector2 = places[next]
			next += 1
			for index: int in range(left.size() - 1, -1, -1):
				if place.distance_squared_to(spots[index]) <= GROUP_TILES * GROUP_TILES:
					group.append(left[index])
					places.append(spots[index])
					left.remove_at(index)
					spots.remove_at(index)
		found.append(group)
	return found


func _is_at_post(unit: UnitBase, site: Vector2, reach: float) -> bool:
	match unit.current_state:
		UnitBase.State.IDLE:
			return unit.global_position.distance_to(site) <= reach
		UnitBase.State.ATTACKING:
			# Sent there to fight, he holds the Site as well while he stands in its ring.
			return unit.global_position.distance_to(site) <= reach or _posts.has(unit.get_instance_id()) and not unit._forced_attack
		UnitBase.State.MOVING:  # Back from a short chase.
			return (_posts.has(unit.get_instance_id()) or unit.global_position.distance_to(site) <= reach) and unit.move_target.distance_to(site) <= reach
	return false


func is_on_screen(unit: UnitBase) -> bool:
	return is_seen(unit, _view())


func _view() -> Rect2:
	var viewport: Viewport = main.get_viewport()
	return viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()


## `view` is the part of the world on the screen.
func is_seen(unit: UnitBase, view: Rect2) -> bool:
	var feet: Vector2 = unit.get_visual_position()
	return view.has_point(feet) or view.has_point(feet + BODY)


## Moves everybody from `outside` who stands near one of `taken`, then who
## stands near those, until nobody is added.
static func add_group(taken: Array, outside: Array[UnitBase]) -> void:
	var next: int = 0
	while next < taken.size() and not outside.is_empty():
		var place: Vector2 = taken[next].global_position
		next += 1
		for index: int in range(outside.size() - 1, -1, -1):
			if FieldOrders.tiles_between(place, outside[index].global_position) <= GROUP_TILES:
				taken.append(outside[index])
				outside.remove_at(index)


func is_fighter(entry: Variant) -> bool:
	return main._is_live_owned_fighter(entry) and entry.current_state != UnitBase.State.GARRISONED


## Whom a tap takes, of one type or of all: {men, near}. A group that fights in
## view, else the largest that fights elsewhere, else those in view when they are
## a good part of the army, else the largest group. For Army a man or two who
## fight by themselves are no fight. `near`: enough of them are in view. The
## answer is kept in `who`: the buttons ask for it several times.
func tapped(who: Dictionary, type: int = ANY_TYPE) -> Dictionary:
	if not who["tapped"].has(type):
		who["tapped"][type] = _tapped(who, type)
	return who["tapped"][type]


func _tapped(who: Dictionary, type: int) -> Dictionary:
	var all: int = 0
	var all_seen: int = 0
	var in_view: Array = []
	var best: Dictionary = {}
	var highest: Array[int] = []
	for group: Dictionary in who["groups"]:
		var men: Array = of(group["men"], type)
		if men.is_empty():
			continue
		var seen: int = of(group["seen"].keys(), type).size()
		all += men.size()
		all_seen += seen
		if seen > 0:
			in_view.append_array(men)
		var fights: bool = group["fights"] and (type != ANY_TYPE or men.size() >= GROUP_LEAST)
		var rank: Array[int] = [int(fights), int(fights and seen > 0), men.size()]
		if best.is_empty() or rank > highest:
			highest = rank
			best = {"men": men, "near": seen >= men.size() * NEAR_SHARE}
	if best.is_empty():
		return {"men": [], "near": false}
	if highest[0] == 0 and all_seen > 0 and all_seen >= all * NEAR_SHARE:
		return {"men": in_view, "near": true}
	return best


## Enough of these men stand where no button lies on them.
func is_near(who: Dictionary, men: Array) -> bool:
	var seen: int = 0
	for unit: UnitBase in men:
		seen += int(who["groups"].any(func(group: Dictionary) -> bool: return group["seen"].has(unit)))
	return seen >= men.size() * NEAR_SHARE


static func are_all_in(units: Array, others: Array) -> bool:
	if units.size() > others.size():
		return false
	var known: Dictionary = {}
	for unit: UnitBase in others:
		known[unit] = true
	return units.all(func(unit: UnitBase) -> bool: return known.has(unit))


static func of(units: Array, type: int) -> Array:
	return units if type == ANY_TYPE else units.filter(func(unit: UnitBase) -> bool: return unit.unit_type == type)


## The groups a third tap goes round, the largest first.
func rounds(who: Dictionary, type: int) -> Array[Array]:
	var found: Array[Array] = []
	for group: Dictionary in who["groups"]:
		var men: Array = of(group["men"], type)
		if men.size() >= GROUP_LEAST:
			found.append(men)
	found.sort_custom(func(a: Array, b: Array) -> bool: return a.size() > b.size())
	return found


## "7 here, 10 on the way." when many of them are not where most are, else "".
## `shown`: the view goes to them.
func apart(units: Array, shown: bool) -> String:
	if units.size() < GROUP_LEAST:
		return ""
	var men: Array[UnitBase] = []
	men.assign(units)
	var middle: Vector2 = LookRules.thickest(men)
	var others: Array = men.filter(func(unit: UnitBase) -> bool: return FieldOrders.tiles_between(unit.global_position, middle) > GROUP_TILES)
	var there: int = men.size() - others.size()
	if there >= men.size() * TOGETHER_SHARE:
		return ""
	var walking: int = others.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING).size()
	return "%d %s, %d %s." % [there, "here" if shown or _view().has_point(middle) else "together", others.size(), "on the way" if walking * 2 >= others.size() else "elsewhere"]


## Everybody who can walk, those at the Site too: what a held Army button takes.
func everybody(who: Dictionary) -> Array:
	return who["free"] + who["guards"]


## {"units": Array, "line": String, "open": the sentence may go on with a help,
## "stays": the view does not go to them}.
func army(everyone: bool) -> Dictionary:
	var who: Dictionary = census()
	if who["all"].is_empty():
		return {"units": [], "line": "No soldiers yet. Train some first.", "open": false, "stays": true}
	var healing: int = who["resting"].size()
	var tap: Dictionary = tapped(who)
	var units: Array = everybody(who) if everyone else tap["men"]
	var stays: bool = everyone or tap["near"] or is_goal.call(units)
	if units.is_empty():
		return {"units": [], "line": "All %d are healing. Tap one to pick him." % healing, "open": false, "stays": true}
	var spread: String = apart(units, not stays)
	if spread != "":
		return {"units": units, "line": spread, "open": false, "stays": stays}
	var guards_left: int = _without(who["guards"], units)
	if _without(who["free"], units) > 0:
		return {"units": units, "line": "%d %s. Hold Army for %d." % [units.size(), "picked" if stays and not tap["near"] else "here", everybody(who).size()], "open": false, "stays": stays}
	if guards_left > 0:
		return {"units": units, "line": "%d picked. %d %s at the Site." % [units.size(), guards_left, "stays" if guards_left == 1 else "stay"], "open": false, "stays": stays}
	return {"units": units, "line": "%d picked." % units.size() if healing == 0 else "%d ready, %d healing." % [units.size(), healing], "open": true, "stays": stays}


## Who a single man with a name is, "" for anybody else.
static func hero_line(units: Array) -> String:
	if units.size() != 1 or not units[0] is UnitBase or units[0].hero_name.is_empty():
		return ""
	return "%s picked. %d kills." % [units[0].hero_name, units[0].kills]


## One type, as `army` does it.
func of_type(type: int, everyone: bool = false) -> Dictionary:
	var who: Dictionary = census()
	var tap: Dictionary = tapped(who, type)
	var units: Array = of(everybody(who), type) if everyone else tap["men"]
	var stays: bool = everyone or tap["near"] or is_goal.call(units)
	if not units.is_empty():
		var hero: String = hero_line(units)
		var spread: String = apart(units, not stays)
		return {"units": units, "line": hero if hero != "" else spread if spread != "" else "%s picked." % name_of(type, units.size()), "open": hero + spread == "", "stays": stays}
	var healing: int = _count(who["resting"], type)
	var inside: int = _count(main._player_units[0].filter(func(entry: Variant) -> bool:
		return main._is_live_owned_fighter(entry) and entry.current_state == UnitBase.State.GARRISONED), type)
	return {"units": [], "open": false, "stays": true, "line": "%s healing." % name_of(type, healing) if healing > 0 else \
		"%s inside a building." % name_of(type, inside) if inside > 0 else "No %s left." % DeckWords.PLAIN[type][1]}


## Of the group in view, those with a red health bar.
func hurt(who: Dictionary) -> Array:
	return who["here"].filter(func(unit: UnitBase) -> bool: return unit.hp <= unit.max_hp * UnitBase.RED_HEALTH_SHARE)


## What the pads draw from: {all, would: how many a tap on Army takes, hurt,
## whole: those are picked, types {type: {have, picked, would, whole}}}
func numbers(who: Dictionary, picked: Array[Node2D]) -> Dictionary:
	var have: Dictionary[int, int] = _count_types(who["all"])
	var in_hand: Dictionary = {}
	for entry: Variant in picked:
		if is_fighter(entry):
			in_hand[entry] = true
	var held: Dictionary[int, int] = _count_types(in_hand.keys())
	var types: Dictionary = {}
	for type: int in TYPES:
		var men: Array = tapped(who, type)["men"]
		var known: int = men.filter(func(unit: UnitBase) -> bool: return in_hand.has(unit)).size()
		types[type] = {"have": have[type], "would": men.size(), "picked": held[type], "whole": known > 0 and known == men.size()}
	var taken: Array = tapped(who)["men"]
	return {"all": who["all"].size(), "would": taken.size(), "picked": in_hand.size(), "hurt": hurt(who).size(), "types": types,
		"whole": not taken.is_empty() and taken.all(func(unit: UnitBase) -> bool: return in_hand.has(unit))}


func _count_types(units: Array) -> Dictionary[int, int]:
	var count: Dictionary[int, int] = {}
	for type: int in TYPES:
		count[type] = 0
	for unit: UnitBase in units:
		if count.has(unit.unit_type):
			count[unit.unit_type] += 1
	return count


static func name_of(type: int, count: int) -> String:
	return "%d %s" % [count, DeckWords.PLAIN[type][0 if count == 1 else 1]]


func _count(units: Array, type: int) -> int:
	return units.reduce(func(sum: int, unit: UnitBase) -> int: return sum + int(unit.unit_type == type), 0)


func _without(units: Array, taken: Array) -> int:
	var known: Dictionary = {}
	for unit: UnitBase in taken:
		known[unit] = true
	return units.reduce(func(sum: int, unit: UnitBase) -> int: return sum + int(not known.has(unit)), 0)
