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

var main: Node2D
var orders: DeckOrders
var resting: Resting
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
##   here     ready and in view, guards too, and the free ones of their group
##            who stand outside the view
func census() -> Dictionary:
	var sorted: Dictionary = {"all": [], "resting": [], "guards": [], "free": [], "here": []}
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
	return sorted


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


## Whom a tap on Army takes: the group in view, else every free one, else who
## stands at the Site.
func tapped(who: Dictionary) -> Array:
	for group: String in ["here", "free", "guards"]:
		if not who[group].is_empty():
			return who[group]
	return []


## Whom a tap on the button of a type takes, by the same rule.
func tapped_type(who: Dictionary, type: int) -> Array:
	for group: String in ["here", "free", "guards"]:
		var units: Array = who[group].filter(func(unit: UnitBase) -> bool: return unit.unit_type == type)
		if not units.is_empty():
			return units
	return []


## Everybody who can walk, those at the Site too: what a held Army button takes.
func everybody(who: Dictionary) -> Array:
	return who["free"] + who["guards"]


## {"units": Array, "line": String, "open": the sentence may go on with a help}.
func army(everyone: bool) -> Dictionary:
	var who: Dictionary = census()
	if who["all"].is_empty():
		return {"units": [], "line": "No soldiers yet. Train some first.", "open": false}
	var healing: int = who["resting"].size()
	var units: Array = everybody(who) if everyone else tapped(who)
	if units.is_empty():
		return {"units": [], "line": "All %d are healing. Tap one to pick him." % healing, "open": false}
	var guards_left: int = _without(who["guards"], units)
	if _without(who["free"], units) > 0:
		return {"units": units, "line": "%d here. Hold Army for %d." % [units.size(), everybody(who).size()], "open": false}
	if guards_left > 0:
		return {"units": units, "line": "%d picked. %d %s at the Site." % [units.size(), guards_left, "stays" if guards_left == 1 else "stay"], "open": false}
	return {"units": units, "line": "%d picked." % units.size() if healing == 0 else "%d ready, %d healing." % [units.size(), healing], "open": true}


## Who a single man with a name is, "" for anybody else.
static func hero_line(units: Array) -> String:
	if units.size() != 1 or not units[0] is UnitBase or units[0].hero_name.is_empty():
		return ""
	return "%s picked. %d kills." % [units[0].hero_name, units[0].kills]


## One type, as `army` does it.
func of_type(type: int) -> Dictionary:
	var who: Dictionary = census()
	var units: Array = tapped_type(who, type)
	if not units.is_empty():
		var hero: String = hero_line(units)
		return {"units": units, "line": hero if hero != "" else "%s picked." % name_of(type, units.size()), "open": hero == ""}
	var healing: int = _count(who["resting"], type)
	var inside: int = _count(main._player_units[0].filter(func(entry: Variant) -> bool:
		return main._is_live_owned_fighter(entry) and entry.current_state == UnitBase.State.GARRISONED), type)
	return {"units": [], "open": false, "line": "%s healing." % name_of(type, healing) if healing > 0 else \
		"%s inside a building." % name_of(type, inside) if inside > 0 else "No %s left." % DeckWords.PLAIN[type][1]}


## Of the group in view, those with a red health bar.
func hurt(who: Dictionary) -> Array:
	return who["here"].filter(func(unit: UnitBase) -> bool: return unit.hp <= unit.max_hp * UnitBase.RED_HEALTH_SHARE)


## What the pads draw from: {all, would: how many a tap on Army takes, hurt,
## whole: those are picked, types {type: {have, picked, would}}}
func numbers(who: Dictionary, picked: Array[Node2D]) -> Dictionary:
	var have: Dictionary[int, int] = _count_types(who["all"])
	var in_hand: Dictionary = {}
	for entry: Variant in picked:
		if is_fighter(entry):
			in_hand[entry] = true
	var held: Dictionary[int, int] = _count_types(in_hand.keys())
	var types: Dictionary = {}
	for type: int in TYPES:
		types[type] = {"have": have[type], "would": tapped_type(who, type).size(), "picked": held[type]}
	var taken: Array = tapped(who)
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
