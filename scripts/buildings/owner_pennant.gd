class_name OwnerPennant
extends Node2D
## The small flag in front of every building: whose it is. It wears the colour of
## its owner's men. Only when both sides play the same kingdom, so that the men
## look alike, yours is the kingdom's own or blue and the rival's red, and the
## painted cloth and roofs are dyed to match. The rival's bears a dark cross, for
## those who cannot tell the colours.

const COLORS: Dictionary[String, Color] = {"blue": Color("4f86cf"), "red": Color("dc4a44"), "green": Color("5fa77d")}
const DYE_SHADER: Shader = preload("res://assets/shaders/team_cloth.gdshader")
const INK := Color("293235")
const POLE := 25.0
const CROSS: PackedVector2Array = [Vector2(3.5, -21.8), Vector2(9.5, -16.4), Vector2(9.5, -21.8), Vector2(3.5, -16.4)]
## Kingdom -> what its men wear.
const WORN: Array[String] = ["blue", "red", "green"]

static var _dyes: Dictionary[int, ShaderMaterial] = {}

var player_owner: int = 0:
	set(value):
		if value != player_owner:
			player_owner = value
			queue_redraw()
		_refresh()
var _cloth: String = ""


static func cloth_of(player: int) -> String:
	var own: int = clampi(CivilizationData.for_player(player), 0, WORN.size() - 1)
	if own != clampi(CivilizationData.for_player(1 - clampi(player, 0, 1)), 0, WORN.size() - 1):
		return WORN[own]
	if player != 0:
		return "red"
	return "green" if WORN[own] == "green" else "blue"


## What the painted sheet of his kingdom needs to show that colour: `dye` of team_cloth.
static func dye_of(player: int) -> int:
	var worn: String = WORN[clampi(CivilizationData.for_player(player), 0, WORN.size() - 1)]
	var cloth: String = cloth_of(player)
	if worn == "blue" and cloth == "red":
		return 1
	return 2 if worn == "red" and cloth == "blue" else 0


## For a picture of a building of his that has no other material; null when it
## is right as it was painted.
static func material_of(player: int) -> ShaderMaterial:
	var dye: int = dye_of(player)
	if dye == 0:
		return null
	if not _dyes.has(dye):
		_dyes[dye] = ShaderMaterial.new()
		_dyes[dye].shader = DYE_SHADER
		_dyes[dye].set_shader_parameter("dye", dye)
	return _dyes[dye]


## Where it stands, from the middle of the footprint.
static func foot(tiles: Vector2i) -> Vector2:
	return Vector2(tiles.x * MapData.TILE_WIDTH * 0.29, tiles.y * MapData.TILE_HEIGHT * 0.20)


func _init() -> void:
	name = "OwnershipPennant"
	z_index = 1


func _ready() -> void:
	_refresh()


func _refresh() -> void:
	if _cloth != cloth_of(player_owner):
		_cloth = cloth_of(player_owner)
		queue_redraw()


func show_for(building_shown: bool) -> void:
	visible = building_shown
	_refresh()


func _draw() -> void:
	var top := Vector2(0, -POLE)
	draw_line(Vector2.ZERO, top, INK, 2.4)
	var flag := PackedVector2Array([top, top + Vector2(17, 2.5), top + Vector2(12.5, 7), top + Vector2(16, 12), top + Vector2(0, 10)])
	draw_colored_polygon(flag, COLORS[_cloth])
	flag.append(top)
	draw_polyline(flag, INK, 1.2, true)
	if player_owner != 0:
		draw_multiline(CROSS, INK, 1.8)
