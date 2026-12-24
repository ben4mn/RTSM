class_name RaidLoot
extends RefCounted
## What a raid pays.
##
## Burning down a finished House, Farm or Camp pays half of what it cost its
## owner, a slain villager a little gold and what he carried. Raiders (Plans)
## get double. The last blow must be a soldier's; what soldiers left burning
## pays when it falls. What pays falls fast to Raiders: a raid is over before
## the army is home. Online the server keeps the last payments and the one who
## earned them sees them. One instance per match, `main.raid_loot`.

const BURNT_SHARE := 0.5
const VILLAGER_GOLD := 20
## Raiders burn what pays this many times as fast.
const RAIDERS_BURN := 3.0
const PAYING_BUILDINGS: Array[int] = [BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.FARM, BuildingData.BuildingType.RESOURCE_CAMP]
const LOOT_KEY := "raid_loot"  # Registry: 1.0 doubles the pay.
const SECTION := "loot"
const KINDS: Array[String] = ["food", "wood", "gold"]
## A payment stays in the snapshots this long, so that a skipped one loses nothing.
const TELL_SECONDS := 3.0
const NUMBER_SIZE := 20
const NUMBER_STAYS := 0.8
## Payments this close together, in match seconds and world units, are one number.
const ONE_NUMBER_SECONDS := 1.0
const ONE_NUMBER_NEAR := 200.0

static var _live: WeakRef

## Per player: what raids brought in, and from how many of each.
var earned: Array[Dictionary] = []

var _main: Node
## Server only, per player: {"id", "time", "place", "pay"}.
var _news: Array[Array] = [[], []]
var _next_id: int = 1
## Client: the newest payment already shown, -1 before the first snapshot.
var _shown: int = -1
## The newest number on the map: {"at", "place", "pay", "label"}.
var _number: Dictionary = {}


static func install(main: Node) -> void:
	var loot := RaidLoot.new()
	loot._main = main
	for player_id: int in 2:
		loot.earned.append({"food": 0, "wood": 0, "gold": 0, "buildings": 0, "villagers": 0})
	main.raid_loot = loot
	_live = weakref(loot)
	main.ext.register_snapshot(SECTION, loot._snapshot_for, loot._apply_snapshot)
	main.ext.register_save(SECTION, loot._capture, loot._restore)


## The enemy's soldiers, or the fire they left, brought down a finished building.
static func building_burned(building: BuildingBase) -> void:
	var loot: RaidLoot = _live.get_ref() as RaidLoot if _live != null else null
	if loot == null or building.building_type not in PAYING_BUILDINGS:
		return
	var pay: Dictionary = {}
	var cost: Dictionary = BuildingData.get_building_cost(building.building_type, building.player_owner)
	for kind: String in KINDS:
		pay[kind] = floori(float(cost.get(kind, 0)) * BURNT_SHARE)
	loot._pay(1 - building.player_owner, pay, Garrison.footprint_center(building), "buildings")


## What a blow at this building counts for, as a factor.
static func blow(attacker: UnitBase, building: BuildingBase) -> float:
	var raids: bool = building.building_type in PAYING_BUILDINGS and is_raider(attacker, building.player_owner)
	return RAIDERS_BURN if raids and GameManager.get_modifier(attacker.player_owner, LOOT_KEY) > 0.0 else 1.0


## A blow of a unit killed another one.
func unit_slain(attacker: UnitBase, victim: UnitBase) -> void:
	if victim is Villager and is_raider(attacker, victim.player_owner):
		var pay: Dictionary = (victim as Villager).get_carried_resources()
		pay["gold"] = int(pay.get("gold", 0)) + VILLAGER_GOLD
		_pay(attacker.player_owner, pay, victim.global_position, "villagers")


static func is_raider(attacker: UnitBase, owner: int) -> bool:
	return is_instance_valid(attacker) and attacker.unit_type in RallyMode.SOLDIERS and attacker.player_owner != owner


func _pay(player_id: int, amounts: Dictionary, place: Vector2, from: String) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING or player_id not in [0, 1]:
		return
	earned[player_id][from] += 1
	var share: float = GameManager.get_modifier_multiplier(player_id, LOOT_KEY)
	var pay: Dictionary = {}
	for kind: String in KINDS:
		var amount: int = floori(float(amounts.get(kind, 0)) * share)
		if amount > 0:
			pay[kind] = amount
			earned[player_id][kind] += amount
	if pay.is_empty():
		return
	for kind: String in pay:
		ResourceManager.add_resource(player_id, kind, pay[kind])
	if NetworkSession.server_mode:
		_news[player_id].append({"id": _next_id, "time": GameManager.game_time, "place": place, "pay": pay})
		_next_id += 1
	elif player_id == 0:
		_show(pay, place)


## The number is only drawn; off the screen nobody sees it, the coins are heard.
func _show(pay: Dictionary, place: Vector2) -> void:
	AudioManager.play_ui("coins")
	if _main.get_tree().current_scene != null:
		if not _number.is_empty() and GameManager.game_time - _number["at"] <= ONE_NUMBER_SECONDS and place.distance_to(_number["place"]) <= ONE_NUMBER_NEAR:
			pay = pay.duplicate()
			for kind: String in _number["pay"]:
				pay[kind] = int(pay.get(kind, 0)) + int(_number["pay"][kind])
			if is_instance_valid(_number["label"]):
				_number["label"].hide()
		_number = {"at": GameManager.game_time, "place": place, "pay": pay}
		var raiders: bool = Plans.of(0).get("plan", "") == "raiders"
		_number["label"] = VFX.resource_float(_main.get_tree(), place + Vector2(0.0, -30.0), text_of(pay), KingdomTheme.GOLD if raiders else KingdomTheme.PARCHMENT, NUMBER_SIZE, "x2" if raiders else "", NUMBER_STAYS)


## "+40 wood" or "+6 food +4 wood"
static func text_of(pay: Dictionary) -> String:
	var parts := PackedStringArray()
	for kind: String in KINDS:
		if int(pay.get(kind, 0)) > 0:
			parts.append("+%d %s" % [int(pay[kind]), kind])
	return " ".join(parts)


## "5 buildings, 8 villagers, +310" of a row of `earned`, "" without a raid.
static func summary(raids: Dictionary) -> String:
	var parts := PackedStringArray()
	for from: Array in [["buildings", "building"], ["villagers", "villager"]]:
		var count: int = int(raids.get(from[0], 0))
		if count > 0:
			parts.append("%d %s" % [count, from[1] if count == 1 else from[0]])
	if parts.is_empty():
		return ""
	parts.append("+%d" % KINDS.reduce(func(sum: int, kind: String) -> int: return sum + int(raids.get(kind, 0)), 0))
	return ", ".join(parts)


# --- Network: for the one who earned it ---

func _snapshot_for(slot: int) -> Dictionary:
	_news[slot] = _news[slot].filter(func(news: Dictionary) -> bool: return GameManager.game_time - news["time"] < TELL_SECONDS)
	return {"earned": earned[slot], "news": _news[slot].map(func(news: Dictionary) -> Array:
		return [news["id"], roundi(news["place"].x), roundi(news["place"].y)] + KINDS.map(func(kind: String) -> int: return news["pay"].get(kind, 0)))}


## The first snapshot of a match, or of a page that rejoined one, is old news.
func _apply_snapshot(data: Variant) -> void:
	if not data is Dictionary:
		return
	for key: String in earned[0]:
		earned[0][key] = int(data["earned"].get(key, 0))
	var newest: int = maxi(_shown, 0)
	for row: Array in data["news"]:
		var id: int = int(row[0])
		if _shown >= 0 and id > _shown:
			_show({"food": int(row[3]), "wood": int(row[4]), "gold": int(row[5])}, Vector2(float(row[1]), float(row[2])))
		newest = maxi(newest, id)
	_shown = newest


func _capture(_codec: RefCounted) -> Dictionary:
	return {"earned": earned.duplicate(true)}


func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	for player_id: int in 2:
		earned[player_id].merge(saved["earned"][player_id], true)
