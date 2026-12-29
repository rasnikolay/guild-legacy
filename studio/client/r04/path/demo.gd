extends RefCounted


static func view() -> Dictionary:
	return {
		"kind": "paths",
		"previous": "Пройден первый отрезок. Выбран ровный участок.",
		"options": [
			{
				"token": "sample-1-a",
				"title": "Короткий путь",
				"summary": "Меньше времени в пути",
				"consequence": "До конца участка останется один переход без остановок.",
			},
			{
				"token": "sample-1-b",
				"title": "Обходной путь",
				"summary": "Возможность передохнуть",
				"consequence": "До конца участка останется два перехода с остановкой между ними.",
			},
		],
	}


static func effects() -> Dictionary:
	return {
		"kind": "effects",
		"previous": "Выбран обходной путь. До конца участка один переход.",
		"options": [
			{
				"token": "sample-2-a",
				"title": "Темп",
				"summary": "Скорость +10 %",
				"duration": "До конца вылазки",
				"consequence": "Отряд будет проходить каждый участок на 10 % быстрее.",
			},
			{
				"token": "sample-2-b",
				"title": "Выносливость",
				"summary": "Расход сил −15 %",
				"duration": "До конца вылазки",
				"consequence": "На каждом переходе отряд потратит на 15 % меньше сил.",
			},
			{
				"token": "sample-2-c",
				"title": "Отдых",
				"summary": "Восстановление +5",
				"duration": "До конца вылазки",
				"consequence": "На каждой остановке отряд восстановит на 5 единиц сил больше.",
			},
		],
	}
