class_name DeckBar
extends DeckPanel
## A row or rows of cards along the bottom. Override `build()`: add the cards,
## then name their order in `rows`. A hidden card leaves its place empty, so
## the others never move.

## Card ids, top row first.
var rows: Array[Array] = []
## Where the sentence goes while this bar is open, in viewport units.
var line_rect: Rect2


func layout(geo: Dictionary) -> void:
	var counts: Array[int] = []
	var ids: Array[StringName] = []
	for row: Array in rows:
		counts.append(row.size())
		for id: StringName in row:
			ids.append(id)
	var places: Dictionary = DeckGeometry.bar(geo, counts)
	place(places["area"])
	line_rect = places["line"]
	for index: int in ids.size():
		cards[ids[index]].place(places["slots"][index])
