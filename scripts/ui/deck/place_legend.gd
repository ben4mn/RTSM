class_name PlaceLegend
extends GridContainer
## Where one builds and what one builds first, as pictures, below the buttons in
## the Guide.

const COLUMNS := 2
const PICTURE := 34.0
const B := BuildingData.BuildingType


## [picture, picture, words]
static func rows() -> Array[Array]:
	var gift: Texture2D = CardPictures.line("gift")
	return [
		[BuildBar.icon_of(B.HOUSE), BuildBar.icon_of(B.BARRACKS), "Neighbours: %s. Range, Stable too" % NeighbourData.gain(B.BARRACKS)],
		[gift, BuildBar.icon_of(B.ARCHERY_RANGE), "Built first: cheaper Archers"],
		[BuildBar.icon_of(B.RESOURCE_CAMP), BuildBar.icon_of(B.FARM), "Neighbours: %s" % NeighbourData.gain(B.FARM)],
		[gift, BuildBar.icon_of(B.STABLE), "Built first: cheaper Riders"],
		[BuildBar.icon_of(B.BLACKSMITH), BuildBar.icon_of(B.WATCH_TOWER), "Neighbours: the Tower %s" % NeighbourData.gain(B.WATCH_TOWER)],
		[gift, BuildBar.icon_of(B.BLACKSMITH), "Built first: +%d damage" % int(Firsts.gift_of(B.BLACKSMITH)["effects"]["attack"])],
	]


func _init() -> void:
	name = "PlaceLegend"
	columns = COLUMNS
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("h_separation", 10)
	add_theme_constant_override("v_separation", 6)
	for row: Array in rows():
		var cell := HBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_theme_constant_override("separation", 4)
		for index: int in 2:
			var picture := TextureRect.new()
			picture.texture = row[index]
			picture.custom_minimum_size = Vector2.ONE * PICTURE
			picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.add_child(picture)
		var words := Label.new()
		words.text = row[2]
		words.add_theme_font_size_override("font_size", 14)
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_child(words)
		add_child(cell)
