class_name LessonPlate
extends DeckPanel
## The sentence of a lesson and the button that ends it, just above the bar.
## While it is there, everything the deck says stands here instead of in the
## line. Only the button takes touches. `snapshot["start"]`: text, button, quiet (no other gold).

const BUTTON := &"start:done"
const SKIP_ICON: Texture2D = preload("res://assets/ui/icons/close.svg")
const OK_ICON: Texture2D = preload("res://assets/ui/icons/check.svg")
const HEIGHT := 48.0
const BUTTON_WIDTH := 56.0
const PADDING := 12.0
const TEXT_SIZE := 18
const MIN_WIDTH := 200.0
## A lesson that just came does not take the tap that was meant for the map.
const ARRIVE_MSEC := 400

var _plate := Panel.new()
var _words := Label.new()
var _lesson: String = ""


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
	add_card(BUTTON, {"layout": DeckCard.Layout.PAD, "caption": "Skip", "icon": SKIP_ICON})
	hide()


func refresh(snapshot: Dictionary) -> void:
	var start: Dictionary = snapshot.get("start", {})
	_lesson = start.get("text", "")
	cards[BUTTON].caption = start.get("button", "Skip")
	cards[BUTTON].icon = SKIP_ICON if cards[BUTTON].caption == "Skip" else OK_ICON
	cards[BUTTON].accessibility_name = "Skip all lessons" if cards[BUTTON].caption == "Skip" else "Close this lesson"
	if visible == _lesson.is_empty():
		visible = not _lesson.is_empty()
		ignore_presses(ARRIVE_MSEC)


func line_text() -> String:
	return _lesson


## `line` is where the sentence of the deck would stand, `room` the width of the bar's region.
func tell(text: String, line: Rect2, room: Rect2) -> void:
	var wide: float = DeckCard.FACE.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE).x
	var width: float = clampf(ceilf(wide) + PADDING * 2.0 + BUTTON_WIDTH + 2.0, MIN_WIDTH, room.size.x)
	var area := Rect2(room.end.x - width, line.end.y - HEIGHT, width, HEIGHT)
	if _words.text == text and get_global_rect().is_equal_approx(area):
		return
	place(area)
	_plate.size = area.size
	_words.text = text
	_words.position = Vector2(PADDING, 0)
	_words.size = Vector2(width - PADDING * 2.0 - BUTTON_WIDTH, HEIGHT)
	cards[BUTTON].place(Rect2(area.end.x - BUTTON_WIDTH, area.position.y, BUTTON_WIDTH, HEIGHT))
