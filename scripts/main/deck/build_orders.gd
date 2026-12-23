class_name BuildOrders
extends DeckHandler
## Buys buildings: `build:*`.


func handle(_id: StringName, args: Dictionary) -> void:
	if args["kind"] != &"drag_move":
		deck.say("Building comes next")
