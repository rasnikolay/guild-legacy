# Звуковая библиотека Guild Legacy Studio

Набор `R01-audio` содержит 14 готовых файлов в `client/assets/audio/`. [Окружение](../../features/ambience/clips.gd) использует два фона, три шага и звук экипировки. [Бой](../../features/sound/effects.gd) использует восемь эффектов. Все файлы записаны в WAV, один канал, PCM 16 бит.

## Оригиналы и титры

Все исходные записи распространяются на условиях [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Записи адаптированы для этой игры. Указание авторства добровольное. В столбце «Титры» приведён текст для игры.

| ID | Источник | Титры |
| --- | --- | --- |
| RPG | [OpenGameArt](https://opengameart.org/content/rpg-sound-pack) | RPG Sound Pack — artisticdude |
| HIT | [OpenGameArt](https://opengameart.org/content/37-hitspunches) | 37 hits/punches — Independent.nu via qubodup |
| K | [Kenney](https://kenney.nl/assets/rpg-audio) | RPG Audio — Kenney |
| F | [Freesound 132534](https://freesound.org/people/inchadney/sounds/132534/) | fireplace.ogg — inchadney |
| W | [Freesound 139337](https://freesound.org/people/felix.blume/sounds/139337/) | wind.ogg — felix.blume |

Для записей Kenney использован [open-game-sfx-index](https://github.com/Mcamento8/open-game-sfx-index) со сверкой SHA-256 по каталогу. Для записей F и W авторы и номера Freesound установлены по метаданным [ambientsounds](https://github.com/Muges/ambientsounds).

## Фон

Обе петли подготовлены при 24 кГц. После фильтрации и выравнивания пиков исходных фрагментов конец и начало сведены с перекрытием 2 с. Пик готовой петли составляет 77 % полной шкалы. В файлах `.wav.import` включён повтор по всей длине (`edit/loop_mode=2`).

| Файл | Длина | Монтаж |
| --- | ---: | --- |
| [hearth.wav](hearth.wav) | 18 с | F `fireplace.ogg` с 8-й секунды (130–7000 Гц) и W `wind.ogg` с 13-й секунды (110–2300 Гц) с коэффициентом 0,23 для ветра |
| [draft.wav](draft.wav) | 21 с | W `wind.ogg` с 49-й секунды (90–2900 Гц) |

## Короткие эффекты

Каждый слой обрезан, отфильтрован и приведён к единичному пику. При сведении изменены скорость и высота звука, громкость и момент вступления слоёв. Добавлены короткие отражения с задержками 26–160 мс. Коэффициент отражений равен 0,065, для `heavy.wav` он увеличен до 0,13, для `buckle.wav` уменьшен до 0,028. Нарастание занимает 2 мс, затухание 64 мс. Пик готового эффекта составляет 84 % полной шкалы. Частота 32 кГц, повтор выключен (`edit/loop_mode=0`).

У каждого слоя указаны ID источника, идентификатор записи и множитель скорости относительно оригинала. Для RPG приведены номера исходных фрагментов в отсортированной выборке записей, считая с нуля.

| Файл | Длина, мс | Слои |
| --- | ---: | --- |
| [step_a.wav](step_a.wav) | 274 | RPG `#34` ×0,92 + RPG `#27` ×1,08 |
| [step_b.wav](step_b.wav) | 255 | RPG `#35` ×0,94 + RPG `#32` ×1,05 |
| [step_c.wav](step_c.wav) | 282 | RPG `#36` ×0,93 + RPG `#26` ×1,09 |
| [cut_a.wav](cut_a.wav) | 229 | RPG `#24` ×0,73 + RPG `#27` ×1,17 + RPG `#33` ×1,14 |
| [cut_b.wav](cut_b.wav) | 232 | RPG `#25` ×0,78 + RPG `#32` ×1,14 + RPG `#33` ×1,11 |
| [scuff.wav](scuff.wav) | 217 | RPG `#21` ×0,93 + RPG `#32` ×1,20 |
| [strike_a.wav](strike_a.wav) | 355 | HIT `hit17` ×0,88 + K `metal-small2` ×0,80 + RPG `#26` ×1,12 |
| [strike_b.wav](strike_b.wav) | 360 | HIT `hit10` ×0,90 + RPG `#28` ×0,82 + RPG `#27` ×1,08 |
| [heavy.wav](heavy.wav) | 460 | HIT `hit07` ×0,91 + HIT `hit03` ×0,81 + K `chainmail2` ×0,82 |
| [armour_a.wav](armour_a.wav) | 346 | K `armor-light` ×0,94 + HIT `hit28` ×0,86 + RPG `#28` ×0,78 |
| [armour_b.wav](armour_b.wav) | 340 | K `chainmail2` ×0,97 + HIT `hit30` ×0,90 + K `metal-small2` ×0,81 |
| [buckle.wav](buckle.wav) | 510 | RPG `#27` ×0,90 + K `sword-unsheathe2` ×0,81 + K `metal-small3` ×0,87 |

## Дополнительные записи R02

В студии к 14 дорожкам добавлены две записи с пометкой CC0 на страницах авторов.

- [PNW rain perfect loop 114.wav, deadrobotmusic](https://freesound.org/people/deadrobotmusic/sounds/549909/). Из исходной записи дождя взят участок с 25-й секунды. Для `shower.wav` выделены 24 с с перекрытием 2 с, частота 24 кГц, моно. Полоса 115–7700 Гц. Повтор включён при импорте. Контрольная сумма SHA-256 исходного MP3 `5ed2766fdba8e92ce4090d90b901b3617e79d430745f82b4c5a22e55df1aef12`.
- [Hammering on Anvil, SamsterBirdies](https://freesound.org/people/SamsterBirdies/sounds/363169/). Одиночный удар с 4,486 с замедлен до ×0,81 и смешан с записью застёжки. В `hammer.wav` 680 мс, 32 кГц, моно. Контрольная сумма SHA-256 исходного MP3 `627c31bd0eccbc799aec7106b009e333ff4062adf497543aecf5371590075b13`.

Уровень дождя задаёт та же шкала, которая меняет освещение и осадки во дворе. При открытии помещения вода затихает, при возвращении погода продолжается. Удар звучит один раз, когда мастерская получила ответ с подтверждённым ключом заточки. На отмену и отказ он не назначен. [Проверка](../../verification/mix.gd) контролирует зацикливание, ослабление на паузе, переход в помещение и возврат звука без повторного удара.
