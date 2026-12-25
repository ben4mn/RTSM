class_name Hire
extends RefCounted
## One soldier for gold alone, from the second age on: the kind your kingdom is
## known for. He is there a few seconds later, whatever the queues hold, and at
## a Town Center that is attacked if there is one. Each
## hire makes the next one dearer; the price comes back down with time.
## One instance per match, `main.hire`. A client shows what the server sends.

const BASE_PRICE := 100
const PRICE_STEP := 25
const FALL_SECONDS := 30.0
const ARRIVAL_SECONDS := 5.0
const AGE := 2
const NO_PLACE := "Build a Barracks first"
const NOT_NOW := "Not now"
const SECTION := "hire"
const COMMAND := "hire"
const UNDO_COMMAND := "hire_undo"
const KINDS: Dictionary = {
	CivilizationData.Civilization.CROWNLANDS: UnitData.UnitType.CAVALRY,
	CivilizationData.Civilization.VERDANT_LEAGUE: UnitData.UnitType.ARCHER,
	CivilizationData.Civilization.SUNSTRIDE_CLANS: UnitData.UnitType.CAVALRY,
}
## What a client may send besides the order itself.
const PACKET_KEYS: Array[String] = ["op", "command", "sequence", "match", "id", "price"]

static var _live: WeakRef

## Soldiers hired and arrived, per player.
var hired: Array[int] = [0, 0]

var _main: Node
var _steps: Array[int] = [0, 0]
var _fall_left: Array[float] = [0.0, 0.0]
## Per player, oldest first: {"id", "left", "paid", "reservation"}.
var _coming: Array[Array] = [[], []]
var _next_id: int = 1


static func install(main: Node) -> void:
	var hire := Hire.new()
	hire._main = main
	main.hire = hire
	_live = weakref(hire)
	main.ext.register_command(COMMAND, func(owner: int, packet: Dictionary, _units: Array, _target: Node2D, _place: Vector2) -> String: return hire.buy(owner, int(packet.get("price", 0))), _valid_packet)
	main.ext.register_command(UNDO_COMMAND, func(owner: int, packet: Dictionary, _units: Array, _target: Node2D, _place: Vector2) -> String: return hire.undo(owner, int(packet.get("id", 0))), _valid_packet)
	main.ext.register_snapshot(SECTION, hire._snapshot_for, hire._apply_snapshot)
	main.ext.register_save(SECTION, hire._capture, hire._restore)


## The running match's own, for the rival; null without a match.
static func live() -> Hire:
	return _live.get_ref() as Hire if _live != null else null


static func kind_of(player_id: int) -> int:
	return KINDS[CivilizationData.for_player(player_id)]


func price(player_id: int) -> int:
	return BASE_PRICE + PRICE_STEP * _steps[player_id]


# --- For the interface: the player on this screen ---

## {"price", "falls_in" (seconds until it is one step cheaper, 0 at the lowest),
## "reason" ("" when he can be hired now), "kind" (UnitData.UnitType),
## "coming" ([{"id", "left"}], oldest first)}
func state(player_id: int = 0) -> Dictionary:
	return {"price": price(player_id), "falls_in": _fall_left[player_id], "reason": blocked_reason(player_id), "kind": kind_of(player_id),
		"coming": _coming[player_id].map(func(man: Dictionary) -> Dictionary: return {"id": man["id"], "left": man["left"]})}


## Hires one, solo and online, at the price shown. "" or the reason why not.
func order() -> String:
	if not NetworkSession.is_client():
		return buy(0)
	var reason: String = blocked_reason(0)
	if reason.is_empty() and not NetworkSession.send_command(COMMAND, {"price": price(0)}):
		return DeckWords.NOT_SENT
	return reason


## Takes back the one with this id, or the newest shown, while he is still on his way.
func take_back(id: int = 0) -> String:
	if id <= 0 and not _coming[0].is_empty():
		id = _coming[0].back()["id"]
	if not NetworkSession.is_client():
		return undo(0, id)
	return "" if NetworkSession.send_command(UNDO_COMMAND, {"id": id}) else DeckWords.NOT_SENT


# --- The rules ---

func blocked_reason(player_id: int) -> String:
	var reason: String = other_reason(player_id)
	if not reason.is_empty():
		return reason
	var missing: Dictionary = ResourceManager.get_missing_resources(player_id, {"gold": price(player_id)})
	return "" if missing.is_empty() else "Needs %s" % DeckWords.more(missing)


## Why not, apart from the gold.
func other_reason(player_id: int) -> String:
	if GameManager.current_state != GameManager.GameState.PLAYING or player_id not in [0, 1] or GameManager.players[player_id].get("is_defeated", false):
		return NOT_NOW
	if GameManager.get_player_age(player_id) < AGE:
		return "Needs %s" % DeckWords.AGES[AGE]
	if _place_for(player_id) == null:
		return NO_PLACE
	if not GameManager.can_reserve_population(player_id, _room_for(player_id)):
		return "Build a House first" if int(GameManager.players[player_id]["population_cap"]) < GameManager.get_player_population_limit(player_id) else "Your town is full"
	return ""


## `most`: what the buyer saw. A second tap before the new price arrived buys nothing.
func buy(player_id: int, most: int = price(player_id)) -> String:
	var reason: String = blocked_reason(player_id)
	if not reason.is_empty():
		return reason
	var paid: int = price(player_id)
	if paid > most:
		return "Costs %d gold now" % paid
	var reservation: int = GameManager.reserve_population(player_id, _room_for(player_id))
	# He counts before the gold goes: whoever hears of the payment sees the new price.
	var man: Dictionary = {"id": _next_id, "left": ARRIVAL_SECONDS, "paid": paid, "reservation": reservation}
	_next_id += 1
	_coming[player_id].append(man)
	_raise(player_id)
	if not ResourceManager.try_spend(player_id, {"gold": paid}):
		_drop(player_id, man)
		return NOT_NOW
	return ""


func undo(player_id: int, id: int) -> String:
	for man: Dictionary in _coming[player_id]:
		if man["id"] == id:
			_drop(player_id, man)
			ResourceManager.refund(player_id, {"gold": man["paid"]})
			return ""
	return "He is already here"


## Authority only, with match seconds.
func advance(delta: float) -> void:
	for player_id: int in 2:
		if _steps[player_id] > 0:
			_fall_left[player_id] -= delta
			while _steps[player_id] > 0 and _fall_left[player_id] <= 0.0:
				_steps[player_id] -= 1
				_fall_left[player_id] = _fall_left[player_id] + FALL_SECONDS if _steps[player_id] > 0 else 0.0
		for man: Dictionary in _coming[player_id].duplicate():
			man["left"] -= delta
			if man["left"] <= 0.0 and not _arrive(player_id, man):
				undo(player_id, man["id"])


func _raise(player_id: int) -> void:
	if _steps[player_id] == 0:
		_fall_left[player_id] = FALL_SECONDS
	_steps[player_id] += 1


## Off the list, with his place in town and his price step.
func _drop(player_id: int, man: Dictionary) -> void:
	_coming[player_id].erase(man)
	GameManager.release_population_reservation(man["reservation"])
	_steps[player_id] = maxi(0, _steps[player_id] - 1)
	if _steps[player_id] == 0:
		_fall_left[player_id] = 0.0


func _arrive(player_id: int, man: Dictionary) -> bool:
	var door: Dictionary = _door(player_id)
	if door.is_empty() or not GameManager.consume_population_reservation(man["reservation"]):
		return false
	if not _step_out(player_id, kind_of(player_id), door):
		GameManager.remove_population(player_id, _room_for(player_id))
		return false
	_coming[player_id].erase(man)
	hired[player_id] += 1
	return true


## Men who come with a plan: at once and for nothing, room in town or not.
func bring(player_id: int, kind: int, count: int) -> void:
	var room: int = int(UnitData.UNITS[kind]["pop_cost"])
	for index: int in count:
		var door: Dictionary = _door(player_id, kind)
		if door.is_empty():
			return
		GameManager.add_population(player_id, room, true)
		if not _step_out(player_id, kind, door):
			GameManager.remove_population(player_id, room)
			return


## Where a new man steps out: {"building", "attacked", "place"}, {} without a way
## out. Men of a plan (`brought`) come out of a Town Center where nothing trains soldiers.
func _door(player_id: int, brought: int = -1) -> Dictionary:
	var building: BuildingBase = _place_for(player_id, brought)
	if building == null:
		return {}
	var attacked: BuildingBase = _attacked_town(player_id)
	if attacked != null:
		building = attacked
	var egress: Dictionary = _main._resolve_production_egress(building)
	return {"building": building, "attacked": attacked != null, "place": egress["world_position"]} if egress.get("valid", false) else {}


## His place in town is taken already.
func _step_out(player_id: int, kind: int, door: Dictionary) -> bool:
	var unit: UnitBase = _main._spawn_unit(kind, player_id, door["place"], null, true)
	if unit == null:
		return false
	if not door["attacked"]:
		_main._send_out_soldier(unit, door["building"])
	else:
		_main._count_trained(unit)  # He stays and fights here.
		unit.command_attack_move(door["building"].global_position)
		if player_id == 0:
			AudioManager.play_sfx("unit_trained")
	return true


## The Town Center with enemies beside it, or null: that is where he is needed.
func _attacked_town(player_id: int) -> BuildingBase:
	for entry: Variant in _main._player_buildings[player_id]:
		if is_instance_valid(entry) and entry.building_type == BuildingData.BuildingType.TOWN_CENTER and entry.state == BuildingBase.State.ACTIVE \
				and Garrison._armed_enemy_near(entry, Garrison.ALL_CLEAR_RADIUS_TILES):
			return entry
	return null


## The building that trains him, else any that trains soldiers.
func _place_for(player_id: int, brought: int = -1) -> BuildingBase:
	var kind: int = kind_of(player_id) if brought < 0 else brought
	var other: BuildingBase = null
	var town: BuildingBase = null
	for entry: Variant in _main._player_buildings[player_id]:
		if not is_instance_valid(entry) or entry.state != BuildingBase.State.ACTIVE or entry.is_queued_for_deletion():
			continue
		if kind in entry.trainable_units:
			return entry
		if other == null and entry.trainable_units.any(func(type: int) -> bool: return type in RallyMode.SOLDIERS):
			other = entry
		elif other == null and brought >= 0 and entry.building_type == BuildingData.BuildingType.TOWN_CENTER:
			town = entry
	return other if other != null else town


static func _room_for(player_id: int) -> int:
	return int(UnitData.UNITS[kind_of(player_id)]["pop_cost"])


# --- Network: the price and the wait go to their owner only ---

static func _valid_packet(packet: Dictionary) -> bool:
	return packet.keys().all(func(key: String) -> bool: return key in PACKET_KEYS) \
		and ["id", "price"].all(func(key: String) -> bool: return not packet.has(key) or NetworkSession._whole_number(packet[key]))


func _snapshot_for(slot: int) -> Dictionary:
	return {"steps": _steps[slot], "fall": snappedf(_fall_left[slot], 0.1),
		"coming": _coming[slot].map(func(man: Dictionary) -> Array: return [man["id"], snappedf(man["left"], 0.1), man["paid"]])}


func _apply_snapshot(data: Variant) -> void:
	if not data is Dictionary:
		return
	_steps[0] = maxi(0, int(data.get("steps", 0)))
	_fall_left[0] = float(data.get("fall", 0.0))
	_coming[0] = []
	for row: Array in data.get("coming", []):
		_coming[0].append({"id": int(row[0]), "left": float(row[1]), "paid": int(row[2]), "reservation": -1})


# --- Save ---

func _capture(_codec: RefCounted) -> Dictionary:
	return {"steps": _steps.duplicate(), "fall": _fall_left.duplicate(), "coming": _coming.duplicate(true), "next_id": _next_id, "hired": hired.duplicate()}


func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	_steps.assign(saved["steps"])
	_fall_left.assign(saved["fall"])
	_coming.assign(saved["coming"].duplicate(true))
	_next_id = saved["next_id"]
	hired.assign(saved["hired"])


## The places in town that hired men hold, for the check of a save:
## reservation id -> {"player_id", "amount"}. Null when the entry is damaged.
static func saved_reservations(saved: Variant, players: Dictionary) -> Variant:
	var places: Dictionary = {}
	if saved == null:
		return places  # A save from before Hire.
	if not saved is Dictionary or not saved.get("next_id") is int:
		return null
	for key: String in ["steps", "fall", "coming", "hired"]:
		if not saved.get(key) is Array or saved[key].size() != 2:
			return null
	for player_id: int in 2:
		var steps: Variant = saved["steps"][player_id]
		var fall: Variant = saved["fall"][player_id]
		if not steps is int or steps < 0 or not fall is float or not is_finite(fall) or not saved["hired"][player_id] is int or not saved["coming"][player_id] is Array:
			return null
		for man: Variant in saved["coming"][player_id]:
			if not man is Dictionary or not man.get("id") is int or not man.get("paid") is int or man["paid"] < 0 \
					or not man.get("left") is float or not is_finite(man["left"]) or not man.get("reservation") is int or places.has(man["reservation"]):
				return null
			places[man["reservation"]] = {"player_id": player_id, "amount": int(UnitData.UNITS[KINDS[int(players[player_id]["civilization"])]]["pop_cost"])}
	return places
