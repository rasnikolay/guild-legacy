extends RefCounted
## Кисть в начале координат. Острие совпадает с точкой контакта модели.
const TIP := 37.0
const PROFILE := [
	Vector2(5,-3), Vector2(13,0.5), Vector2(20,2.8), Vector2(26,3.5),
	Vector2(32,2.5), Vector2(TIP,0), Vector2(33,5.3), Vector2(27,8.4),
	Vector2(20,9), Vector2(13,7.4), Vector2(5,3),
]
const RIDGE := [
	Vector2(7,0), Vector2(14,3.3), Vector2(21,5.4),
	Vector2(27,5.6), Vector2(32,4), Vector2(35,1.9),
]
const BOW := [
	Vector2(6,-6), Vector2(6,4), Vector2(4,9), Vector2(0,12),
	Vector2(-5,11), Vector2(-8,6),
]
const INLAY := Color("65d9ce")


static func bevel() -> PackedVector2Array:
	return PackedVector2Array(PROFILE).slice(5) + PackedVector2Array(RIDGE)
