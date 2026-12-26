class_name ButtonLegend
extends GridContainer
## Every button of the deck with its name, at the top of the Guide: on the screen
## they are pictures only.

const COLUMNS := 3
const PICTURE := 28.0
const U := UnitData.UnitType


static func rows() -> Array[Array]:
	return [
		[CommandIcons.get_icon("view"), "See town"], [CommandIcons.get_icon("army"), "Army"], [CommandIcons.get_icon("close"), "Let go"],
		[CommandIcons.get_icon("population"), "Train"], [CommandIcons.get_icon("build"), "Build"], [TownStrip.UP, "Age up, upgrades"],
		[CardPictures.man(U.INFANTRY), "Warriors"], [CardPictures.man(U.ARCHER), "Archers"], [CardPictures.man(U.CAVALRY), "Riders"],
		[CardPictures.man(U.SIEGE), "Siege"], [CommandIcons.get_icon("hurt"), "Save hurt"], [CommandIcons.get_icon("undo"), "Undo"],
		[BuildBar.icon_of(BuildingData.BuildingType.HOUSE), "Homes"], [CommandIcons.get_icon("rally"), "Meet"], [CommandIcons.get_icon("bell"), "Hide villagers"],
		[CommandIcons.get_icon("food"), "Food"], [CommandIcons.get_icon("wood"), "Wood"], [CommandIcons.get_icon("gold"), "Gold"],
	]


func _init() -> void:
	name = "ButtonLegend"
	columns = COLUMNS
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("h_separation", 10)
	add_theme_constant_override("v_separation", 6)
	for row: Array in rows():
		var cell := HBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_theme_constant_override("separation", 8)
		var picture := TextureRect.new()
		picture.texture = row[0]
		picture.custom_minimum_size = Vector2.ONE * PICTURE
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(picture)
		var words := Label.new()
		words.text = row[1]
		words.add_theme_font_size_override("font_size", 14)
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_child(words)
		add_child(cell)
