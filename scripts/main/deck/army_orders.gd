class_name ArmyOrders
extends DeckHandler
## Who fights: `army:*`.


func handle(id: StringName, args: Dictionary) -> void:
	if id == &"army:all" and args["kind"] in [&"tap", &"hold"]:
		main._select_all_military()
