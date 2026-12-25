class_name MovedOn
extends RefCounted
## Tells once when a kind of source is used up and its villagers have gone on to
## other work by themselves: "Gold is used up here", "3 cut wood". Only watches
## what they do, so it is the same online, where the server sends them.

## From the first who goes until it is told: the others follow him.
const GATHER_SECONDS := 2.5
const WORKS: Dictionary[String, Array] = {"food": ["gathers food", "gather food"], "wood": ["cuts wood", "cut wood"], "gold": ["mines gold", "mine gold"]}

var _main: Node2D
var _orders: DeckOrders
## Villager -> [what he last gathered, number of his order then].
var _last: Dictionary[int, Array] = {}
## Used up -> {"at": match time, "to": {kind: how many}}.
var _gone: Dictionary[String, Dictionary] = {}
## Told, until there is more of it.
var _told: Dictionary[String, bool] = {}


func setup(main: Node2D, orders: DeckOrders) -> void:
	_main = main
	_orders = orders


func tick() -> void:
	var finder: WorkFinder = TouchEconomy.of(_main).finder
	var seen: Dictionary[int, Array] = {}
	for entry: Variant in _main._player_units[0]:
		if not is_instance_valid(entry) or not entry is Villager:
			continue
		var id: int = entry.get_instance_id()
		var kind: String = entry.get_economy_task()
		var order: int = TouchEconomy._order_number(entry)
		var before: Array = _last.get(id, [])
		if kind not in WorkFinder.JOBS:
			if not before.is_empty() and before[1] == order:
				seen[id] = before
			continue
		seen[id] = [kind, order]
		if not before.is_empty() and before[1] == order and before[0] != kind and not finder.has_next(0, before[0]):
			var to: Dictionary = _gone.get_or_add(before[0], {"at": GameManager.game_time, "to": {}})["to"]
			to[kind] = to.get(kind, 0) + 1
			if to.size() == 1 and to[kind] == 1:
				(_orders.handlers[&"build"] as BuildOrders).note_used_up(before[0])
	_last = seen
	for kind: String in _told.keys():
		if finder.has_next(0, kind):
			_told.erase(kind)
	for kind: String in _gone.keys():
		if GameManager.game_time - _gone[kind]["at"] >= GATHER_SECONDS:
			if not _told.has(kind):
				_told[kind] = true
				_tell(kind, _gone[kind]["to"])
			_gone.erase(kind)


## News that waits for the end of a fight.
func _tell(kind: String, to: Dictionary) -> void:
	var parts: PackedStringArray = []
	for other: String in to:
		parts.append("%d %s" % [to[other], WORKS[other][0 if to[other] == 1 else 1]])
	(_orders.handlers[&"field"] as FieldOrders).notices.offer("%s is used up here" % kind.capitalize(), kind, NoticeRules.PLAN, ", ".join(parts),
		(_orders.handlers[&"build"] as BuildOrders).offer_camp.bind(kind))
