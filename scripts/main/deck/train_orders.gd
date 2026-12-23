class_name TrainOrders
extends DeckHandler
## Buys units: `train:*`.


func handle(_id: StringName, _args: Dictionary) -> void:
	deck.say("Training comes next")
