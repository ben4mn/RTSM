class_name ClockButton
extends DeckPanel
## Pause, with the match clock on it. One button.


func build() -> void:
	margin_below = MARGIN_BELOW_TOP
	add_card(&"field:pause", {"layout": DeckCard.Layout.WIDE, "icon": CommandIcons.get_icon("pause"), "caption": "0:00",
		"tooltip_text": "Pause"})


func layout(geo: Dictionary) -> void:
	place(geo["pause"])
	cards[&"field:pause"].place(geo["pause"])


func refresh(snapshot: Dictionary) -> void:
	var field: Dictionary = snapshot.get("field", {})
	var card: DeckCard = cards[&"field:pause"]
	card.caption = field.get("clock", "0:00")
	card.accessibility_name = "Pause, " + card.caption
