extends RefCounted

# GuardFlash shield profile at 2x, kept inline with the host's explanation.
# An open route for one charge does not identify a recipient or spend it.
const SHIELD := '<path d="M-7 -5 L0 -8 L7 -5 L5.5 3 L0 8 L-5.5 3 Z" fill="#244d69" stroke="#97e2f2" stroke-width="1.8"/><path d="M0 -4 V4" stroke="#e8ffff" stroke-width="1.6"/>'
const LINK := '<path d="M18 10 h3 m3 0 h3 m3 0 h2" stroke="#97e2f2" stroke-width="2"/>'
static var _icons: Dictionary[bool, Texture2D] = {}


static func append_to(panel: RichTextLabel, defense: Variant) -> bool:
	if not defense is Dictionary or not defense.get("can_share") is bool:
		return false
	var share: bool = defense.can_share
	if defense.get("reaction") not in ["none", "defense"] or (share and defense.reaction != "defense"):
		return false
	if not _icons.has(share):
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="104" height="40" viewBox="0 0 52 20">'
		svg += '<g transform="translate(9 10)">%s</g>' % SHIELD
		if share:
			svg += LINK
		svg += '<g transform="translate(%d 10)">%s</g></svg>' % [41 if share else 27, SHIELD]
		var image := Image.new()
		if image.load_svg_from_string(svg) != OK:
			return false
		_icons[share] = ImageTexture.create_from_image(image)
	panel.add_image(_icons[share], 52, 20)
	return true
