extends RefCounted

# Public identifiers are supplied by the presenter. Never turn arbitrary
# strings from the snapshot into resource paths.
const ART := {
	"basic": preload("res://r02/insignia/basic.svg"),
	"power_strike": preload("res://r02/insignia/power_strike.svg"),
	"sweep": preload("res://r02/insignia/sweep.svg"),
	"brace_hit": preload("res://r02/insignia/brace_hit.svg"),
	"momentum": preload("res://r02/insignia/momentum.svg"),
	"vigor": preload("res://r02/insignia/vigor.svg"),
	"training": preload("res://r02/insignia/training.svg"),
	"guild_drill": preload("res://r02/insignia/guild_drill.svg"),
	"assault": preload("res://r02/insignia/assault.svg"),
	"defense": preload("res://r02/insignia/defense.svg"),
}


static func texture(key: String) -> Texture2D:
	return ART.get(key)


static func show_in(slot: TextureRect, key: String, available := true) -> void:
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	slot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	slot.texture = texture(key)
	slot.self_modulate = Color.WHITE if available else Color(0.65, 0.69, 0.73, 0.76)
