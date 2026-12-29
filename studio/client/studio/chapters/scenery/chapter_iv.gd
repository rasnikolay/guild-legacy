extends RefCounted

# Панорамы IV, участки 13–15 в scenery/routes.gd. Оригиналы для Guild Legacy
# созданы в OpenAI ImageGen по описаниям и рисункам проекта, начиная с garden.png.
# PNG сохранены без постобработки. Путь размечен по центру дороги и лестниц,
# номера и отряд рисует клиент. Формат и проверки описаны в scenery/README.md.

const SECTION_20 := {
	"path":"res://studio/chapters/scenery/bowls.png",
	"pixels":Vector2(1672,941),
	"knots":[
		Vector2(1470,692),Vector2(1390,710),Vector2(1333,714),Vector2(1245,712),Vector2(1154,706),
		Vector2(1020,695),Vector2(972,691),Vector2(880,681),Vector2(791,668),Vector2(696,652),
		Vector2(631,639),Vector2(512,604),Vector2(432,572),Vector2(373,535),Vector2(333,499),
		Vector2(315,466),Vector2(307,426),Vector2(294,399),Vector2(262,367),Vector2(222,343),
		Vector2(190,322)
	],
	"stops":[0,2,4,6,8,10,13,15,17,20],
	"edges":[
		[[9,8],[7,6],[5,4],[4,3],[3,2],[2,1],[1,0]],
		[[8,7],[6,5]]
	]
}

const SECTION_30 := {
	"path":"res://studio/chapters/scenery/wings.png",
	"pixels":Vector2(1672,941),
	"knots":[
		Vector2(136,554),Vector2(202,566),Vector2(317,593),Vector2(410,605),Vector2(505,608),
		Vector2(612,595),Vector2(696,579),Vector2(826,546),Vector2(888,528),Vector2(1008,496),
		Vector2(1076,478),Vector2(1179,455),Vector2(1259,443),Vector2(1300,438),Vector2(1371,435),
		Vector2(1428,431),Vector2(1470,425),Vector2(1498,416),Vector2(1510,405),Vector2(1505,396),
		Vector2(1480,385),Vector2(1430,377),Vector2(1343,360),Vector2(1305,339),Vector2(1293,321),
		Vector2(1299,305),Vector2(1316,287)
	],
	"stops":[0,2,4,6,8,10,12,15,21,26],
	"edges":[
		[[0,1],[1,2],[2,3],[3,4],[4,5],[5,6],[6,7],[6,8],[9,8]],
		[[8,7]]
	]
}

const SECTION_40 := {
	"path":"res://studio/chapters/scenery/steps.png",
	"pixels":Vector2(1672,941),
	"knots":[
		Vector2(1494,615),Vector2(1475,645),Vector2(1452,673),Vector2(1390,691),Vector2(1312,703),
		Vector2(1248,703),Vector2(1188,692),Vector2(1126,667),Vector2(1075,647),Vector2(953,647),
		Vector2(865,632),Vector2(803,602),Vector2(766,591),Vector2(680,596),Vector2(578,588),
		Vector2(494,565),Vector2(457,530),Vector2(409,487),Vector2(375,480),Vector2(288,471),
		Vector2(207,447),Vector2(185,414),Vector2(200,390),Vector2(267,360),Vector2(300,334),
		Vector2(287,292),Vector2(251,268),Vector2(213,254)
	],
	"stops":[0,4,7,9,12,14,17,20,24,27],
	"edges":[
		[[7,6],[9,8],[6,5],[5,4],[4,3],[3,2],[2,1],[1,0]],
		[[8,7]]
	]
}
