class_name Firsts
extends Node
## The first Range, Stable or Smithy a kingdom finishes brings a gift for the
## whole match (TechData.FIRST_DEFS), and no later one does. The gift is a
## finished research, so it is saved and sent like one. The other side learns
## of it when it sees such a building.

const SECTION := "firsts"
const LOOK_SECONDS := 0.5

var main: Node
## Per seat: it knows the gift of the other side.
var known: Array[bool] = [false, false]
var _look_left: float = 0.0
## Client: what the last snapshot said of [own, theirs], null before the first.
var _told: Variant = null


static func install(target_main: Node) -> void:
	var firsts := Firsts.new()
	firsts.name = "Firsts"
	firsts.main = target_main
	target_main.add_child(firsts)
	target_main.ext.register_save(SECTION, func(_codec: RefCounted) -> Dictionary: return {"known": firsts.known.duplicate()},
		func(saved: Dictionary, _codec: RefCounted) -> void: firsts.known.assign(saved["known"]))
	target_main.ext.register_snapshot(SECTION, firsts._snapshot_for, firsts._apply_snapshot)


## The gift of this side, a row of TechData.FIRST_DEFS, or {}.
static func of(player_id: int) -> Dictionary:
	for definition: Dictionary in TechData.FIRST_DEFS:
		if GameManager.has_research(player_id, definition["id"]):
			return definition
	return {}


## The next Range, Stable or Smithy of this side would be its first: none stands and
## none is being built.
static func is_open(player_id: int) -> bool:
	return of(player_id).is_empty() and not GameManager.get_player_buildings(player_id).any(func(entry: Node2D) -> bool: return not gift_of(entry.building_type).is_empty())


## The gift this building would bring, or {}.
static func gift_of(building_type: int) -> Dictionary:
	for definition: Dictionary in TechData.FIRST_DEFS:
		if int(definition["building_type"]) == building_type:
			return definition
	return {}


## Authority only, for every building that is finished. A save from before this
## rule may hold such a building already: then there is no first any more.
static func note_finished(target_main: Node, building: BuildingBase) -> void:
	var gift: Dictionary = gift_of(building.building_type)
	var player_id: int = building.player_owner
	if gift.is_empty() or NetworkSession.is_client() or not of(player_id).is_empty():
		return
	for other: Variant in target_main._player_buildings[player_id]:
		if is_instance_valid(other) and other != building and other.state == BuildingBase.State.ACTIVE and not gift_of(other.building_type).is_empty():
			return
	GameManager.grant_research(player_id, gift["id"])
	if player_id == 0 and not NetworkSession.server_mode:
		_tell(target_main, 0)


func _process(delta: float) -> void:
	_look_left -= delta
	if _look_left > 0.0 or NetworkSession.is_client() or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	_look_left = LOOK_SECONDS
	for seat: int in ([0, 1] if NetworkSession.server_mode else [0]):
		if not known[seat] and _is_seen_by(seat):
			known[seat] = true
			if not NetworkSession.server_mode:
				_tell(main, 1)


func _is_seen_by(seat: int) -> bool:
	var gift: Dictionary = of(1 - seat)
	return not gift.is_empty() and main._player_buildings[1 - seat].any(func(entry: Variant) -> bool:
		return is_instance_valid(entry) and entry.building_type == gift["building_type"] and entry.state == BuildingBase.State.ACTIVE and main.game_map.is_entity_visible_to_player(entry, seat))


static func _tell(target_main: Node, player_id: int) -> void:
	if target_main.get("deck_orders") != null:
		(target_main.deck_orders.handlers[&"field"] as FieldOrders).tell_first(player_id, of(player_id))


# --- Network ---

func _snapshot_for(slot: int) -> String:
	return str(of(1 - slot)["id"]) if known[slot] else ""


## What the first snapshot of a page brings is old news. The own gift came with
## the own research.
func _apply_snapshot(data: Variant) -> void:
	if data is String and gift_of_id(data):
		GameManager.complete_research(1, data)
	var now: Array = [not of(0).is_empty(), not of(1).is_empty()]
	if _told is Array:
		for player_id: int in 2:
			if now[player_id] and not _told[player_id]:
				_tell(main, player_id)
	_told = now


static func gift_of_id(id: String) -> bool:
	return TechData.FIRST_DEFS.any(func(definition: Dictionary) -> bool: return definition["id"] == id)
