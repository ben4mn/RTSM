extends Node
## Global resource manager. Autoloaded as ResourceManager.
##
## Tracks food, wood, and gold for each player. Emits signals on changes.

signal resources_changed(player_id: int, resource_type: String, new_amount: int)
signal resources_insufficient(player_id: int, missing: Dictionary)

enum ResourceType {
	FOOD,
	WOOD,
	GOLD
}

const RESOURCE_NAMES: Array[String] = ["food", "wood", "gold"]

const STARTING_RESOURCES: Dictionary = SkirmishData.STARTING_RESOURCES
const TIMBER_GOLD_COST := 100
const TIMBER_WOOD := 80

# player_id -> { "food": int, "wood": int, "gold": int }
var _player_resources: Dictionary = {}


func _ready() -> void:
	pass


func initialize_player(player_id: int, starting: Dictionary = {}) -> void:
	var resources: Dictionary = STARTING_RESOURCES.duplicate()
	if not starting.is_empty():
		for key in starting:
			if resources.has(key):
				resources[key] = starting[key]
	_player_resources[player_id] = resources


func get_resource(player_id: int, resource_type: String) -> int:
	if _player_resources.has(player_id) and _player_resources[player_id].has(resource_type):
		return _player_resources[player_id][resource_type]
	return 0


func get_all_resources(player_id: int) -> Dictionary:
	if _player_resources.has(player_id):
		return _player_resources[player_id].duplicate()
	return { "food": 0, "wood": 0, "gold": 0 }


func add_resource(player_id: int, resource_type: String, amount: int) -> void:
	if not _player_resources.has(player_id):
		return
	if not _player_resources[player_id].has(resource_type):
		return

	_player_resources[player_id][resource_type] += amount
	resources_changed.emit(player_id, resource_type, _player_resources[player_id][resource_type])


func can_afford(player_id: int, cost: Dictionary) -> bool:
	if not _player_resources.has(player_id):
		return false

	for resource_type in cost:
		if cost[resource_type] <= 0:
			continue
		if get_resource(player_id, resource_type) < cost[resource_type]:
			return false
	return true


func try_spend(player_id: int, cost: Dictionary) -> bool:
	## Attempts to spend resources. Returns true if successful, false if insufficient.
	if not can_afford(player_id, cost):
		var missing: Dictionary = get_missing_resources(player_id, cost)
		resources_insufficient.emit(player_id, missing)
		return false

	# Commit the complete bank change before publishing any notifications.
	# Signal listeners can synchronously buy another unit or technology; they
	# must see the remaining bank rather than one half of this purchase.
	var changed_resources: Array[String] = []
	for resource_type in cost:
		if cost[resource_type] <= 0:
			continue
		_player_resources[player_id][resource_type] -= cost[resource_type]
		changed_resources.append(resource_type)
	for resource_type: String in changed_resources:
		resources_changed.emit(player_id, resource_type, _player_resources[player_id][resource_type])

	return true


func timber_blocker(player_id: int) -> String:
	## Both online seats see their own bank as local player 0.
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return "Trade unavailable"
	if (NetworkSession.is_network_match() or NetworkSession.server_mode) and NetworkSession.state != "playing":
		return "Wait for the match to resume"
	if NetworkSession.is_client() and player_id != 0:
		return "Trade unavailable"
	if player_id not in [0, 1] or not _player_resources.has(player_id):
		return "Trade unavailable"
	if not GameManager.players.has(player_id) or GameManager.players[player_id].is_defeated:
		return "Trade unavailable"
	if GameManager.get_player_age(player_id) < 2:
		return "Need Feudal Age"
	var gold := get_resource(player_id, "gold")
	if gold < TIMBER_GOLD_COST:
		return "Need %d more gold" % (TIMBER_GOLD_COST - gold)
	if get_resource(player_id, "wood") > 0x7fff_ffff_ffff_ffff - TIMBER_WOOD:
		return "Wood storage full"
	return ""


func try_buy_timber(player_id: int) -> String:
	if NetworkSession.is_client():
		return "Send trade to server"
	var reason := timber_blocker(player_id)
	if not reason.is_empty():
		return reason

	# Publish only after both changes. A listener can immediately spend the wood.
	var bank: Dictionary = _player_resources[player_id]
	bank.gold -= TIMBER_GOLD_COST
	bank.wood += TIMBER_WOOD
	resources_changed.emit(player_id, "gold", bank.gold)
	resources_changed.emit(player_id, "wood", bank.wood)
	return ""


func refund(player_id: int, cost: Dictionary) -> void:
	## Refunds resources (e.g., when cancelling a building or unit).
	for resource_type in cost:
		if cost[resource_type] > 0:
			add_resource(player_id, resource_type, cost[resource_type])


func get_missing_resources(player_id: int, cost: Dictionary) -> Dictionary:
	var missing: Dictionary = {}
	for resource_type in cost:
		if cost[resource_type] <= 0:
			continue
		var current: int = get_resource(player_id, resource_type)
		if current < cost[resource_type]:
			missing[resource_type] = cost[resource_type] - current
	return missing


func reset() -> void:
	_player_resources.clear()
