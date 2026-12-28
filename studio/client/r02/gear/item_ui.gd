extends RefCounted

const GuildUI := preload("res://r02/insignia/interface.gd")


static func back(node: Button, caption: String) -> void:
	node.tooltip_text = caption
	node.accessibility_name = caption
	if node.get_meta("guild_role", "") != "back":
		GuildUI.button(node, "back")


static func number(item: Dictionary) -> String:
	var id: String = item.get("id", "")
	return "" if id.is_empty() else "№" + id


static func title(item: Dictionary) -> String:
	return (number(item) + "  " + item.get("name", "") + "  " + item.get("rank", "")).strip_edges()
