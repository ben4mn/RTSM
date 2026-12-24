class_name RaidLoot
extends RefCounted
## What a raid pays, and how a villager who was hit limps.
##
## Burning down a finished House, Farm or Camp pays half of what it cost its
## owner, a slain villager what he carried. Raiders (Plans) get double. Only the
## last blow of a soldier counts. Online the server keeps the last payments and
## the one who earned them sees them. One instance per match, `main.raid_loot`.

const BURNT_SHARE := 0.5
const PAYING_BUILDINGS: Array[int] = [BuildingData.BuildingType.HOUSE, BuildingData.BuildingType.FARM, BuildingData.BuildingType.RESOURCE_CAMP]
const LOOT_KEY := "raid_loot"  # Registry: 1.0 doubles the pay.
const LIMP_SPEED := 0.7
const LIMP_SECONDS := 3.0
const SECTION := "loot"
const KINDS: Array[String] = ["food", "wood", "gold"]
## A payment stays in the snapshots this long, so that a skipped one loses nothing.
const TELL_SECONDS := 3.0
const NUMBER_SIZE := 20

static var _live: WeakRef

## Per player: what raids brought in, and from how many of each.
var earned: Array[Dictionary] = []

var _main: Node
## Server only, per player: {"id", "time", "place", "pay"}.
var _news: Array[Array] = [[], []]
var _next_id: int = 1
## Client: the newest payment already shown, -1 before the first snapshot.
var _shown: int = -1


static func install(main: Node) -> void:
	var loot := RaidLoot.new()
	loot._main = main
	for player_id: int in 2:
		loot.earned.append({"food": 0, "wood": 0, "gold": 0, "buildings": 0, "villagers": 0})
	main.raid_loot = loot
	_live = weakref(loot)
	main.ext.register_snapshot(SECTION, loot._snapshot_for, loot._apply_snapshot)
	main.ext.register_save(SECTION, loot._capture, loot._restore)


## A soldier's blow brought down a building that was standing and finished.
static func building_burned(attacker: UnitBase, building: BuildingBase) -> void:
	var loot: RaidLoot = _live.get_ref() as RaidLoot if _live != null else null
	if loot == null or building.building_type not in PAYING_BUILDINGS or not is_raider(attacker, building.player_owner):
		return
	var pay: Dictionary = {}
	var cost: Dictionary = BuildingData.get_building_cost(building.building_type, building.player_owner)
	for kind: String in KINDS:
		pay[kind] = floori(float(cost.get(kind, 0)) * BURNT_SHARE)
	loot._pay(attacker.player_owner, pay, Garrison.footprint_center(building), "buildings")


## Every blow of a unit that landed on another one.
func unit_hit(attacker: UnitBase, victim: UnitBase) -> void:
	if not victim is Villager or not is_raider(attacker, victim.player_owner):
		return
	if victim.hp > 0.0:
		(victim as Villager).limps_until = GameManager.game_time + LIMP_SECONDS
	else:
		_pay(attacker.player_owner, (victim as Villager).get_carried_resources(), victim.global_position, "villagers")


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
		VFX.resource_float(_main.get_tree(), place + Vector2(0.0, -30.0), text_of(pay), Color(1.0, 0.86, 0.36), NUMBER_SIZE)


## "+40 wood" or "+6 food +4 wood"
static func text_of(pay: Dictionary) -> String:
	var parts := PackedStringArray()
	for kind: String in KINDS:
		if int(pay.get(kind, 0)) > 0:
			parts.append("+%d %s" % [int(pay[kind]), kind])
	return " ".join(parts)


# --- Network: for the one who earned it ---

func _snapshot_for(slot: int) -> Array:
	_news[slot] = _news[slot].filter(func(news: Dictionary) -> bool: return GameManager.game_time - news["time"] < TELL_SECONDS)
	return _news[slot].map(func(news: Dictionary) -> Array:
		return [news["id"], roundi(news["place"].x), roundi(news["place"].y)] + KINDS.map(func(kind: String) -> int: return news["pay"].get(kind, 0)))


## The first snapshot of a match, or of a page that rejoined one, is old news.
func _apply_snapshot(data: Variant) -> void:
	if not data is Array:
		return
	var newest: int = maxi(_shown, 0)
	for row: Array in data:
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
