extends RefCounted

const SIGNS := {
	"gold":preload("res://studio/design/resources/gold.svg"),
	"metal":preload("res://studio/design/resources/metal.svg"),
	"wood":preload("res://studio/design/resources/wood.svg")
}
const ATLAS := preload("emblems.svg")
const REGIONS := ["stone","wheat","marble","silver_ore","gold_ore","alloy","herbs","food","ink","people"]

static func icon(key: String, extent := 0) -> TextureRect:
	var node := TextureRect.new()
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if SIGNS.has(key):
		node.texture = SIGNS[key]
	else:
		var image := AtlasTexture.new()
		image.atlas = ATLAS
		image.region = Rect2(REGIONS.find(key) * 96, 0, 96, 96)
		node.texture = image
	node.custom_minimum_size = Vector2.ONE * extent
	return node
