class_name UpgradesBar
extends DeckBar
## The next age and the upgrades. Orders go to `upgrades:*`.


func build() -> void:
	add_card(&"upgrades:age", {"caption": "Age Up", "icon": CommandIcons.get_icon("age_up"), "look": DeckCard.Look.GREY})
	rows = [[&"upgrades:age"]]
