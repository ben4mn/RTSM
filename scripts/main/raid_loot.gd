class_name RaidLoot
extends RefCounted
## What a raid pays.
##
## A finished House, Farm or Camp pays at the moment soldiers set it on fire,
## and not again before it was repaired to full. A slain villager pays a little
## gold and what he carried. Raiders (Plans) get three times that. A town that falls
## (FallingTown) pays nothing. Soldiers' blows on what pays count double, so that
## a raid is over before the army is home. Online the server keeps the last
## payments and the one who earned them sees them. One instance per match,
## `main.raid_loot`.

const FIRE_GOLD := 40
const VILLAGER_GOLD := 20
## A soldier's blow at what pays, as a factor. Siege breaks it fast enough.
const BLOW := 2.0
const PAYING_BUILDINGS: Array[int] = [BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.FARM, BuildingData.BuildingType.RESOURCE_CAMP]
const LOOT_KEY := "raid_loot"  # Registry: 2.0 triples the pay.
const SECTION := "loot"
const KINDS: Array[String] = ["food", "wood", "gold"]
## A payment stays in the snapshots this long, so that a skipped one loses nothing.
const TELL_SECONDS := 3.0
const NUMBER_SIZE := 15
## So far above the ground: clear of the villager one wants to tap next.
const NUMBER_HEIGHT := 62.0
const NUMBER_STAYS := 0.35
## Payments this close together, in match seconds and world units, are one number.
const ONE_NUMBER_SECONDS := 1.0
const ONE_NUMBER_NEAR := 200.0

static var _live: WeakRef

## Per player: what raids brought in, and from how many of each. `buildings`
## are those set on fire.
var earned: Array[Dictionary] = []

var _main: Node
## Buildings that have paid: instance ids.
var _paid: Dictionary[int, bool] = {}
## Server only, per player: {"id", "time", "place", "pay"}.
var _news: Array[Array] = [[], []]
var _next_id: int = 1
## Client: the newest payment already shown, -1 before the first snapshot.
var _shown: int = -1
## The newest number on the map: {"at", "place", "pay", "label"}, and all that
## may still be seen.
var _number: Dictionary = {}
var _numbers: Array[Dictionary] = []


static func install(main: Node) -> void:
	var loot := RaidLoot.new()
	loot._main = main
	for player_id: int in 2:
		loot.earned.append({"food": 0, "wood": 0, "gold": 0, "buildings": 0, "villagers": 0})
	main.raid_loot = loot
	_live = weakref(loot)
	main.ext.register_snapshot(SECTION, loot._snapshot_for, loot._apply_snapshot)
	main.ext.register_save(SECTION, loot._capture, loot._restore)


## A unit has just hit a finished building. It burns now, or fell at once.
static func building_struck(attacker: UnitBase, building: BuildingBase) -> void:
	var loot: RaidLoot = _live.get_ref() as RaidLoot if _live != null else null
	if loot == null or building.building_type not in PAYING_BUILDINGS or loot._paid.has(building.get_instance_id()) or not is_raider(attacker, building.player_owner) or FallingTown.is_falling(building):
		return
	if building.state == BuildingBase.State.DESTROYED or BuildingFire.is_burning(building):
		loot._paid[building.get_instance_id()] = true
		loot._pay(attacker.player_owner, {"gold": FIRE_GOLD}, Garrison.footprint_center(building), "buildings")


## Whole again: whoever sets it on fire now is paid again.
static func building_mended(building: BuildingBase) -> void:
	var loot: RaidLoot = _live.get_ref() as RaidLoot if _live != null else null
	if loot != null:
		loot._paid.erase(building.get_instance_id())


## What a blow at this building counts for, as a factor.
static func blow(attacker: UnitBase, building: BuildingBase) -> float:
	return BLOW if building.building_type in PAYING_BUILDINGS and is_raider(attacker, building.player_owner) and attacker.unit_type != UnitData.UnitType.SIEGE else 1.0


## A blow of a unit killed another one.
func unit_slain(attacker: UnitBase, victim: UnitBase) -> void:
	if victim is Villager and is_raider(attacker, victim.player_owner) and not FallingTown.falls(victim.player_owner):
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
	if _main.get("_fight_report") != null:
		_main._fight_report.note_loot(pay, place)
	if _main.get_tree().current_scene != null:
		pay = pay.duplicate()
		_numbers = _numbers.filter(func(each: Dictionary) -> bool: return is_instance_valid(each["label"]))
		for old: Dictionary in _numbers.filter(func(each: Dictionary) -> bool: return place.distance_to(each["place"]) <= ONE_NUMBER_NEAR):
			if GameManager.game_time - old["at"] <= ONE_NUMBER_SECONDS:
				for kind: String in old["pay"]:
					pay[kind] = int(pay.get(kind, 0)) + int(old["pay"][kind])
			old["label"].hide()
			_numbers.erase(old)
		_number = {"at": GameManager.game_time, "place": place, "pay": pay}
		var raiders: bool = Plans.of(0).get("plan", "") == "raiders"
		_number["label"] = VFX.resource_float(_main.get_tree(), place + Vector2(0.0, -NUMBER_HEIGHT), text_of(pay), KingdomTheme.GOLD if raiders else KingdomTheme.PARCHMENT, NUMBER_SIZE, "x3" if raiders else "", NUMBER_STAYS)
		_numbers.append(_number)


## "+40 wood", or "+10 loot" for several kinds: the stocks show which.
static func text_of(pay: Dictionary) -> String:
	var kinds: Array = KINDS.filter(func(kind: String) -> bool: return int(pay.get(kind, 0)) > 0)
	var sum: int = kinds.reduce(func(total: int, kind: String) -> int: return total + int(pay[kind]), 0)
	return "" if kinds.is_empty() else "+%d %s" % [sum, kinds[0] if kinds.size() == 1 else "loot"]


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


func _capture(codec: RefCounted) -> Dictionary:
	var paid: Array = []
	for id: int in _paid:
		if is_instance_valid(instance_from_id(id)):
			paid.append(instance_from_id(id))
	return {"earned": earned.duplicate(true), "paid": codec.encode(paid)}


func _restore(saved: Dictionary, codec: RefCounted) -> void:
	_paid.clear()
	for building: Variant in codec.decode(saved.get("paid", [])):
		if building is BuildingBase:
			_paid[building.get_instance_id()] = true
	for player_id: int in 2:
		earned[player_id].merge(saved["earned"][player_id], true)
