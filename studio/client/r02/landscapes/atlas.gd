extends RefCounted

# A card is a crop of the same original painting, not a second import.
const FLOORS := {
	0: preload("res://features/dungeon/stone.png"),
	1: preload("res://r02/landscapes/high.png"),
	2: preload("res://r02/landscapes/grove.png"),
	3: preload("res://r02/landscapes/quay.svg"),
	4: preload("res://r02/landscapes/loft.svg"),
	5: preload("res://r02/landscapes/scar.svg"),
	6: preload("res://r02/landscapes/court.svg"),
	7: preload("res://r02/landscapes/ford.svg"),
	8: preload("res://r02/landscapes/race.svg"),
	9: preload("res://r02/landscapes/kiln.svg"),
}
const CROPS := {
	3: Rect2(0, 68, 756, 328),
	4: Rect2(0, 126, 756, 328),
	5: Rect2(0, 22, 756, 328),
	6: Rect2(0, 107, 756, 328),
	7: Rect2(0, 84, 756, 328),
	8: Rect2(0, 112, 756, 328),
	9: Rect2(0, 125, 756, 328),
}


static func preview(scene_id: int) -> Texture2D:
	if not CROPS.has(scene_id):
		return FLOORS.get(scene_id)
	var card := AtlasTexture.new()
	card.atlas = FLOORS[scene_id]
	card.region = CROPS[scene_id]
	card.filter_clip = true
	return card


static func location(location_id: int) -> Texture2D:
	match location_id:
		10: return preview(3)
		11: return preview(5)
		12: return preview(6)
		13: return preview(7)
		14:
			# Shared towers before the player selects a bank.
			var bridge := AtlasTexture.new()
			bridge.atlas = FLOORS[8]
			bridge.region = Rect2(266, 0, 756, 328)
			bridge.filter_clip = true
			return bridge
	return null
