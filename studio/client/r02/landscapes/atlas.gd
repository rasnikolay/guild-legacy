extends RefCounted

# A card is a crop of the same original painting, not a second import.
const FLOOR_PATHS := {
	0: "res://features/dungeon/stone.png",
	1: "res://r02/landscapes/high.png",
	2: "res://r02/landscapes/grove.png",
	3: "res://r02/landscapes/quay.svg",
	4: "res://r02/landscapes/loft.svg",
	5: "res://r02/landscapes/scar.svg",
	6: "res://r02/landscapes/court.svg",
	7: "res://r02/landscapes/ford.svg",
	8: "res://r02/landscapes/race.svg",
	9: "res://r02/landscapes/kiln.svg",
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


# Both desktop exports ship all resources. Only the requested paintings
# belong to the live scene; never build a path from snapshot text.
static func painting(scene_id: int) -> Texture2D:
	if not FLOOR_PATHS.has(scene_id):
		return null
	return load(FLOOR_PATHS[scene_id]) as Texture2D


static func preview(scene_id: int) -> Texture2D:
	if not CROPS.has(scene_id):
		return painting(scene_id)
	var card := AtlasTexture.new()
	card.atlas = painting(scene_id)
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
			bridge.atlas = painting(8)
			bridge.region = Rect2(266, 0, 756, 328)
			bridge.filter_clip = true
			return bridge
	return null
