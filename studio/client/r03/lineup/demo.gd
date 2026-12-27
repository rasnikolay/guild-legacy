extends RefCounted


static func view() -> Dictionary:
	return {
		"available": [
			{"key": "17", "role": "Защита"},
			{"key": "24", "role": "Поддержка"},
		],
		"slots": ["17", null, null, null, "24"],
		"limit": 2,
		"locked": false,
	}
