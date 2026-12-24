class_name PadOrders
extends DeckHandler
## X, and See town.

## The view changes under the thumb; a double tap must not go on to the next town.
const LOOK_GUARD_MSEC := 400

var look := LookRules.new()


func ready() -> void:
	look.setup(main, deck)
	main.home_attacked.connect(look.note_attack)


func handle(id: StringName, args: Dictionary) -> void:
	if args["kind"] != &"tap":
		return
	match id:
		&"pad:back":
			orders.back()
		&"pad:look":
			deck.card(&"pad:look").ignore_presses(LOOK_GUARD_MSEC)
			var town: BuildingBase = look.town_to_show()
			if town == null:
				deck.say("No town left.")
			else:
				look.show(town.global_position)
