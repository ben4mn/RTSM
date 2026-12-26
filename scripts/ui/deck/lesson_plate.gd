class_name LessonPlate
extends DeckPanel
## The sentence of a lesson and the button that ends it, just above the bar.
## While it is there, everything the deck says stands here instead of in the
## line. Only the button takes touches. `snapshot["start"]`: text, target (the card it speaks of: its
## picture, and that of the button that opens its bar, stand before the words), button, quiet (no other gold).

const BUTTON := &"start:done"
const SKIP_ICON: Texture2D = preload("res://assets/ui/icons/play.svg")
const OK_ICON: Texture2D = preload("res://assets/ui/icons/check.svg")
const HEIGHT := 48.0
const BUTTON_WIDTH := 56.0
const PADDING := 12.0
const TEXT_SIZE := 18
const MIN_WIDTH := 200.0
const PICTURE := 30.0
const PICTURE_GAP := 6.0

var _plate := Panel.new()
var _words := Label.new()
var _lesson: String = ""
var _pictures: Array[TextureRect] = []
var _target: StringName = &""


func build() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = KingdomTheme.INK_PANEL
	style.border_color = KingdomTheme.GOLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(9)
	_plate.add_theme_stylebox_override("panel", style)
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_plate)
	_words.add_theme_font_override("font", DeckCard.FACE)
	_words.add_theme_font_size_override("font_size", TEXT_SIZE)
	_words.add_theme_color_override("font_color", KingdomTheme.PARCHMENT)
	_words.add_theme_constant_override("line_spacing", -3)
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Else it keeps the height it needed at its first, narrow width.
	_words.clip_text = true
	add_child(_words)
	for index: int in 2:
		var picture := TextureRect.new()
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.size = Vector2.ONE * PICTURE
		add_child(picture)
		_pictures.append(picture)
	add_card(BUTTON, {"layout": DeckCard.Layout.PAD, "caption": "Skip", "icon": SKIP_ICON, "named": true})
	hide()


func refresh(snapshot: Dictionary) -> void:
	var start: Dictionary = snapshot.get("start", {})
	_lesson = start.get("text", "")
	_target = start.get("target", &"")
	cards[BUTTON].caption = start.get("button", "Skip")
	cards[BUTTON].icon = SKIP_ICON if cards[BUTTON].caption == "Skip" else OK_ICON
	cards[BUTTON].accessibility_name = "Skip all lessons" if cards[BUTTON].caption == "Skip" else "Close this lesson"
	visible = not _lesson.is_empty()


func line_text() -> String:
	return _lesson


## `line` is where the sentence of the deck would stand, `room` the width of the bar's region.
func tell(text: String, line: Rect2, room: Rect2) -> void:
	var wide: float = DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE).x
	var shown: Array[Texture2D] = _pictures_of(_target) if text == _lesson else ([] as Array[Texture2D])
	var left: float = PADDING + (PICTURE + PICTURE_GAP) * shown.size()
	var width: float = clampf(ceilf(wide) + left + PADDING + BUTTON_WIDTH + 2.0, MIN_WIDTH, room.size.x)
	var area := Rect2(room.end.x - width, line.end.y - HEIGHT, width, HEIGHT)
	for index: int in _pictures.size():
		_pictures[index].texture = shown[index] if index < shown.size() else null
		_pictures[index].position = Vector2(PADDING - 2.0 + index * (PICTURE + PICTURE_GAP), (HEIGHT - PICTURE) * 0.5)
	if _words.text == text and _words.position.x == left and get_global_rect().is_equal_approx(area):
		return
	place(area)
	_plate.size = area.size
	_words.text = text
	_words.position = Vector2(left, 0)
	_words.size = Vector2(width - left - PADDING - BUTTON_WIDTH, HEIGHT)
	cards[BUTTON].place(Rect2(area.end.x - BUTTON_WIDTH, area.position.y, BUTTON_WIDTH, HEIGHT))


## The way to a card in a closed bar goes over the button that opens it.
func _pictures_of(id: StringName) -> Array[Texture2D]:
	var shown: Array[Texture2D] = []
	for each: StringName in [deck.opener_for(id), id]:
		var card: DeckCard = deck.card(each)
		if card != null and card.icon != null:
			shown.append(card.icon)
	return shown
