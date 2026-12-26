class_name FreshSite
extends RefCounted
## The building a tap on the row has just placed by itself. While the row is open
## the next tap on the map means "there instead": the site goes with its full price
## back, and the same villagers build it where the finger is.

const B := BuildingData.BuildingType
## So long a tap on a man of yours means the place where he stands.
const SECONDS := 6.0
## So long after it was placed a Tower can be moved with the row closed.
const TOWER_SECONDS := 20.0
## A tap farther from it than this means something else.
const TOWER_TILES := 12.0
## A source with a drop-off this near is a job, not a place for the Camp.
const SERVED_TILES := 6
## The free place may be this many tiles beside the finger.
const REACH := 6
const SOURCE_WORDS: Dictionary[String, String] = {"wood": "trees", "gold": "gold", "food": "berries",
	WildlifeData.DEER: "deer", WildlifeData.SHEEP: "sheep", WildlifeData.BOAR: "boar"}

## What the row places where it is safe and could do more beside a partner. A Camp
## and a Tower have better reasons for their place.
const OFFERED: Array[int] = [B.HOUSE, B.FARM, B.BARRACKS, B.ARCHERY_RANGE, B.STABLE, B.BLACKSMITH]

## The place beside a partner, from BuildSites.beside_partner, as long as the
## next tap can take it.
var offer: Dictionary = {}

## Weak: the orders hold this object.
var _owner: WeakRef
var _orders: BuildOrders:
	get: return _owner.get_ref()
var _main: Node2D
var _type: int = -1
var _tile: Vector2i
## Null online, until the map shows it.
var _site: WeakRef
var _builders: Array = []
var _placed: int = 0
## The Tower whose row has closed: {tile, site, builders, until}, or {}.
var _tower: Dictionary = {}


func _init(orders: BuildOrders) -> void:
	_owner = weakref(orders)
	_main = orders.main
	# On the pad and the small map he only looks, or opens another row.
	orders.deck.routed.connect(func(id: StringName, _args: Dictionary) -> void:
		if id != FieldMinimap.LOOK and not String(id).begins_with("pad:"):
			put_aside())


## `title`: what the line calls it, if not by the name of its card.
func begin(type: int, tile: Vector2i, site: BuildingBase, builders: Array, title: String = "", offers: bool = true) -> void:
	_tower = {}
	offer = {}
	_type = type
	_tile = tile
	_site = weakref(site) if site != null else null
	_builders = builders
	_placed = Time.get_ticks_msec()
	_main.game_map.add_child(SiteMark.new(_orders.sites.center_of(type, tile)))
	# With somebody in the hand the next tap is his order, without the row a job.
	if _orders.deck.bar_name != &"build" or not _main.game_map.selection_mgr.selected.is_empty():
		forget()
		return
	if offers and type in OFFERED and _orders.sites.partners_at(type, tile, site).is_empty():
		offer = _without_it(func() -> Dictionary: return _orders.sites.beside_partner(type))
	if not offer.is_empty() and type == B.HOUSE and (_orders.orders.handlers[&"start"] as GuidedStart).teaches_pair():
		return  # The lesson says it, and stays.
	if not offer.is_empty() and GameManager.neighbour_hints_left > 0 and _orders.is_in_sight(_orders.sites.center_of(type, offer["tile"])):
		GameManager.neighbour_hints_left -= 1
		GameManager.save_preferences()
		_orders.deck.say("Tap the gold square: the %s %s." % [DeckWords.building(offer["helped"]), NeighbourData.gain(offer["helped"])], TownOrders.WARN_SECONDS)
	elif GameManager.move_hints_left > 0 and not _waits() and (_orders.is_in_sight(_orders.sites.center_of(type, tile)) if type == B.RESOURCE_CAMP else _orders.orders.is_in_view(_orders.sites.center_of(type, tile))):
		GameManager.move_hints_left -= 1
		GameManager.save_preferences()
		_orders.deck.say("%s placed. Tap the map to move it." % (DeckWords.building(type) if title == "" else title))


func forget() -> void:
	_type = -1
	_tower = {}
	offer = {}


## The row has closed, or another card was tapped.
func put_aside() -> void:
	var until: int = _placed + int(TOWER_SECONDS * 1000.0)
	if _type == B.WATCH_TOWER and is_open():
		_tower = {"tile": _tile, "site": _site, "builders": _builders, "until": until}
	_type = -1
	offer = {}


## A tap on open ground that would only have been told "Nobody picked".
func move_tower(world: Vector2) -> bool:
	if _tower.is_empty() or Time.get_ticks_msec() >= int(_tower["until"]) \
			or FieldOrders.tiles_between(_orders.sites.center_of(B.WATCH_TOWER, _tower["tile"]), world) > TOWER_TILES:
		return false
	var kept: Dictionary = _tower
	_type = B.WATCH_TOWER
	_tile = kept["tile"]
	_site = kept["site"]
	_builders = kept["builders"]
	var moved: bool = move_to(world)
	# Not a new offer: it ends when the first one would have.
	_tower = {"tile": _tile, "site": _site, "builders": _builders, "until": kept["until"]} if moved else kept
	_type = -1
	return moved


func is_open() -> bool:
	return _type >= 0 and (building() != null or _site == null and (_orders.is_asked_at(_tile) or _waits()))


func is_just_placed() -> bool:
	return is_open() and Time.get_ticks_msec() - _placed < int(SECONDS * 1000.0)


## A Town Center has its place, and its price or a look at the ground is missing.
## Or the crew of a Camp still walks to trees it cannot see.
func _waits() -> bool:
	return _type == B.RESOURCE_CAMP and _site == null and _orders.is_crew_walking() or _type == B.TOWN_CENTER and _orders.orders.is_kept(BuildBar.id_of(_type))


## The site itself, null while the map does not show it yet.
func building() -> BuildingBase:
	if _site == null:
		for entry: Variant in _main._player_buildings[0]:
			if is_instance_valid(entry) and entry.building_type == _type and _main.game_map.world_to_tile(entry.global_position) == _tile:
				_site = weakref(entry)
	var site := _site.get_ref() as BuildingBase if _site != null else null
	return site if site != null and not site.is_queued_for_deletion() and site.state == BuildingBase.State.CONSTRUCTING and site.build_progress < TouchEconomy.MOVES_UNTIL else null


func is_it(node: Node2D) -> bool:
	return is_open() and node != null and node == building()


## The finger is on the very ground it has.
func stands_at(world: Vector2) -> bool:
	return is_open() and Rect2i(_tile, BuildSites.footprint_of(_type)).has_point(_main.game_map.world_to_tile(world))


## A tap on open ground. False: it means what it always meant.
func move_to(world: Vector2) -> bool:
	var map: Node2D = _main.game_map
	var spot: Vector2i = map.world_to_tile(world)
	if not is_open() or not map.fog_of_war.is_explored(map.clamp_tile_to_map(spot)):
		return false
	var wished: Vector2i = _orders.sites.tile_around(_type, world)
	# The whole square is one place, however the finger hits it.
	if not offer.is_empty() and Rect2i(offer["tile"], BuildSites.footprint_of(_type)).grow(1).has_point(spot):
		wished = offer["tile"]
	var tile: Vector2i = _without_it(func() -> Vector2i: return _orders.sites.snap(_type, wished, REACH))
	if tile == BuildSites.NONE and _waits() and _orders.sites.is_remembered(_type, wished):
		tile = wished
	if tile == BuildSites.NONE:
		_orders.deck.say(_without_it(func() -> String:
			_orders.sites.is_legal(_type, wished)
			return _orders.sites.why_not(_type, wished)))
		return true
	_move(tile, null, _news_of(tile))
	return true


## "House moves there.", or what it is good for beside its new neighbour.
func _news_of(tile: Vector2i) -> String:
	var title: String = DeckWords.building(_type)
	for partner: BuildingBase in _orders.sites.partners_at(_type, tile, building()):
		var helped: int = Neighbours.helped_of(_type, partner.building_type)
		return "%s moves. Then the %s %s." % [title, DeckWords.building(helped), NeighbourData.gain(helped)]
	return "%s moves there." % title


## A tap on trees, gold, berries or an animal: the Camp goes beside them, unless a
## drop-off is as near.
func move_beside(source: ResourceNode) -> bool:
	if not is_open() or _type != B.RESOURCE_CAMP or not _main.game_map.is_resource_target_visible_to_player(source, 0):
		return false
	var spot: Vector2i = _main.game_map.world_to_tile(source.global_position)
	var tile: Vector2i = _without_it(func() -> Vector2i: return _orders.sites.camp_place(spot))
	if tile == BuildSites.NONE:
		_orders.deck.say("No room for a Camp there.")
		return true
	var present: BuildingBase = _orders.sites.nearest_drop_off(spot, source.resource_type)
	if not _waits() and _gap(tile, spot) >= _gap_to(spot):
		_orders.deck.say("The Camp stands beside it already.")
		return true
	if present != null and present != building() and _gap(tile, spot) >= BuildSites._gap(Rect2i(_main.game_map.world_to_tile(present.global_position), present.footprint), Rect2i(spot, Vector2i.ONE)):
		_orders.deck.say("Your %s is as near. The Camp stays." % DeckWords.building(present.building_type))
		return true
	var animal := source as WildlifeNode
	_move(tile, source, "Camp moves to the %s." % SOURCE_WORDS[source.resource_type if animal == null else animal.kind])
	return true


func _gap_to(spot: Vector2i) -> int:
	return _gap(_tile, spot)


func _gap(tile: Vector2i, spot: Vector2i) -> int:
	return BuildSites._gap(Rect2i(tile, BuildSites.footprint_of(_type)), Rect2i(spot, Vector2i.ONE))


func _without_it(question: Callable) -> Variant:
	return TouchEconomy.of(_main).without(building(), question)


func _move(tile: Vector2i, source: ResourceNode, news: String) -> void:
	var type: int = _type
	if tile == _tile:
		return
	if _waits() and type == B.RESOURCE_CAMP:
		if _orders.turn_crew(tile, source, news):
			_orders.deck.note(news)
			GameManager.move_hints_left = 0
			GameManager.save_preferences()
		return
	if _waits():
		if _orders.place_town(tile, _builders):
			begin(type, tile, null, _builders)
			_orders.deck.note(news)
		return
	# The site that gives the card its name goes with the move.
	var kind: String = _orders.held_kind() if source == null else source.resource_type
	var moved: Dictionary = _orders.move_site(type, _tile, building(), _builders, tile, source)
	if moved.has("why"):
		_orders.deck.say(moved["why"])
		return
	# He knows it now.
	GameManager.move_hints_left = 0
	GameManager.save_preferences()
	begin(type, tile, moved["site"], moved["builders"], "", false)
	if type == B.RESOURCE_CAMP and kind != "":
		_orders.hold_camp(kind, moved["site"])
	_orders.deck.note(news)


## A ring that closes round the new site and an arrow over it.
class SiteMark extends Node2D:
	const SECONDS := 1.5
	const RING := 26.0
	const ARROW := Vector2(11, 14)
	const UP := 46.0

	var left: float = 1.0

	func _init(place: Vector2) -> void:
		name = "SiteMark"
		position = place
		z_index = 80

	func _process(delta: float) -> void:
		left -= delta / maxf(0.01, Engine.time_scale) / SECONDS
		if left <= 0.0:
			queue_free()
		queue_redraw()

	func _draw() -> void:
		var pixel: float = 1.0 / maxf(0.1, get_canvas_transform().x.length())
		VFX.draw_order_ring(self, Vector2.ZERO, RING * pixel, RING * pixel, left, OrderMarks.MARCH, pixel)
		var hop: float = 0.0 if GameManager.reduced_motion else absf(sin(left * TAU)) * 8.0
		var tip := Vector2(0, -(UP + hop) + ARROW.y)
		var shape := PackedVector2Array([tip * pixel, (tip + Vector2(-ARROW.x, -ARROW.y)) * pixel, (tip + Vector2(ARROW.x, -ARROW.y)) * pixel])
		draw_colored_polygon(shape, Color(OrderMarks.MARCH, minf(1.0, left * 3.0)))
		draw_polyline(PackedVector2Array([shape[0], shape[1], shape[2], shape[0]]), Color(VFX.MARK_INK, minf(1.0, left * 3.0)), 2.0 * pixel, true)
