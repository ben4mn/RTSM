class_name PadOrders
extends DeckHandler
## X, and the eye that shows the town or the army.

## The button turns round after a tap; a double tap must not go there and back.
const LOOK_GUARD_MSEC := 400

var look := LookRules.new()


func ready() -> void:
	look.setup(main)
	main.home_attacked.connect(look.note_attack)


func handle(id: StringName, args: Dictionary) -> void:
	if args["kind"] != &"tap":
		return
	match id:
		&"pad:back":
			orders.back()
		&"pad:look":
			deck.card(&"pad:look").ignore_presses(LOOK_GUARD_MSEC)
			look.go()


func add_to_snapshot(snapshot: Dictionary) -> void:
	snapshot["look"] = look.goal()["kind"]
