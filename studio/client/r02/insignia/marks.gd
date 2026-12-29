extends RefCounted

# Public identifiers are supplied by the presenter. Never turn arbitrary
# strings from the snapshot into resource paths.
const ART := {
	"reserve_sweep": preload("res://r02/insignia/reserve_sweep.svg"),
	"reserve_brace_hit": preload("res://r02/insignia/reserve_brace_hit.svg"),
	"reaction_assault": preload("res://r02/insignia/reaction_assault.svg"),
	"reaction_defense": preload("res://r02/insignia/reaction_defense.svg"),
	"heavy_risk": preload("res://r02/insignia/heavy_risk.svg"),
	"pair_study": preload("res://r02/insignia/pair_study.svg"),
	"guard": preload("res://r02/insignia/pair_guard.svg"),
	"tempo": preload("res://r02/insignia/pair_tempo.svg"),
	"front_risk": preload("res://r02/insignia/front_risk.svg"),
	"back_risk": preload("res://r02/insignia/back_risk.svg"),
	"infirmary": preload("res://r02/insignia/infirmary.svg"),
	"mend": preload("res://r02/insignia/mend.svg"),
	"medic": preload("res://r02/insignia/medic.svg"),
	"rescue_study": preload("res://r02/insignia/rescue_study.svg"),
	"finish_study": preload("res://r02/insignia/finish_study.svg"),
	"joint_study": preload("res://r02/insignia/joint_study.svg"),
	"preset": preload("res://r02/insignia/preset.svg"),
	"rescue": preload("res://r02/insignia/rescue.svg"),
	"finish": preload("res://r02/insignia/finish.svg"),
	"rally": preload("res://r02/insignia/rally.svg"),
	"relay": preload("res://r02/insignia/relay.svg"),
	"watch": preload("res://r02/insignia/watch.svg"),
	"cover": preload("res://r02/insignia/cover.svg"),
	"formation_guard": preload("res://r02/insignia/formation_guard.svg"),
	"warden": preload("res://r02/insignia/warden.svg"),
	"breach": preload("res://r02/insignia/breach.svg"),
	"sunder": preload("res://r02/insignia/sunder.svg"),
	"focus": preload("res://r02/insignia/focus.svg"),
	"breaker": preload("res://r02/insignia/breaker.svg"),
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
