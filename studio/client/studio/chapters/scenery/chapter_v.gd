extends RefCounted

# Панорамы V созданы для Guild Legacy в OpenAI ImageGen по описаниям и рисункам
# этой главы, начиная с rift.png. Сохранены исходные PNG без обработки.
# Путь идёт от ворот к маяку, по льду к двум глыбам и по склону к арке.
# Знаки и отряд рисует клиент. Проверка по scenery/README.md, ключи 17–19.

const SECTION_20 := {
	"path":"res://studio/chapters/scenery/frost.png",
	"pixels":Vector2(1672,941),
	"knots":[
		Vector2(1542,440),Vector2(1515,462),Vector2(1488,496),Vector2(1447,532),Vector2(1390,559),
		Vector2(1260,610),Vector2(1160,637),Vector2(1080,660),Vector2(980,684),Vector2(900,696),
		Vector2(806,710),Vector2(720,717),Vector2(600,720),Vector2(542,719),Vector2(458,715),
		Vector2(362,706),Vector2(280,688),Vector2(202,664),Vector2(191,639),Vector2(204,618),
		Vector2(183,605)
	],
	"stops":[0,3,5,7,9,11,13,15,17,20],
	"edges":[
		[[8,7],[7,6],[6,5],[5,4],[4,3],[3,2],[2,1]],
		[[0,1],[9,8],[9,7]]
	]
}

const SECTION_30 := {
	"path":"res://studio/chapters/scenery/mirror.png",
	"pixels":Vector2(1672,941),
	"knots":[
		Vector2(147,440),Vector2(163,450),Vector2(151,465),Vector2(123,491),Vector2(124,515),
		Vector2(146,535),Vector2(214,563),Vector2(278,577),Vector2(332,582),Vector2(432,582),
		Vector2(499,573),Vector2(587,555),Vector2(679,534),Vector2(735,502),Vector2(814,485),
		Vector2(898,460),Vector2(1029,425),Vector2(1074,412),Vector2(1162,388),Vector2(1248,364),
		Vector2(1393,322),Vector2(1423,313),Vector2(1432,305),Vector2(1413,297)
	],
	"stops":[0,5,8,10,12,13,15,17,19,23],
	"edges":[
		[[1,2],[2,3],[3,4],[3,5],[4,6],[5,6],[6,7],[7,8],[8,9]],
		[[0,1],[5,4]]
	]
}

const SECTION_40 := {
	"path":"res://studio/chapters/scenery/crown.png",
	"pixels":Vector2(1672,941),
	"knots":[
		Vector2(1429,707),Vector2(1468,722),Vector2(1472,736),Vector2(1451,747),Vector2(1400,754),
		Vector2(1184,767),Vector2(1060,774),Vector2(905,784),Vector2(761,792),Vector2(638,795),
		Vector2(485,788),Vector2(368,773),Vector2(304,758),Vector2(210,728),Vector2(159,696),
		Vector2(139,652),Vector2(165,622),Vector2(230,595),Vector2(324,574),Vector2(405,561),
		Vector2(668,518),Vector2(803,492),Vector2(858,478),Vector2(877,465),Vector2(852,451),
		Vector2(773,435),Vector2(639,415),Vector2(451,398),Vector2(317,381),Vector2(266,369),
		Vector2(265,358)
	],
	"stops":[0,5,7,9,11,15,19,23,26,30],
	"edges":[
		[],
		[]
	]
}
