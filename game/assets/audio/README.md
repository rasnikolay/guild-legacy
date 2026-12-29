# R01 · Звуковая библиотека

Набор `R01-audio` содержит 14 готовых файлов в `game/assets/audio/`. [Окружение](../../features/ambience/clips.gd) использует два фона, три шага и звук экипировки. [Бой](../../features/sound/effects.gd) использует восемь эффектов. Все файлы записаны в WAV, один канал, PCM 16 бит. Для WAV в [правилах репозитория](../../../.gitattributes) задан Git LFS.

## Оригиналы и титры

Все исходные записи распространяются на условиях [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Их можно изменять и распространять в составе игры, в том числе коммерческой. Указание авторства добровольное. В столбце «Титры» приведён текст для игры.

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

У каждого слоя указаны ID источника, имя файла без префикса набора и множитель скорости относительно оригинала.

| Файл | Длина, мс | Слои |
| --- | ---: | --- |
| [step_a.wav](step_a.wav) | 274 | K `footstep01.ogg` ×0,92 + RPG `cloth-heavy.wav` ×1,08 |
| [step_b.wav](step_b.wav) | 255 | K `footstep02.ogg` ×0,94 + K `cloth2.ogg` ×1,05 |
| [step_c.wav](step_c.wav) | 282 | K `footstep03.ogg` ×0,93 + RPG `chainmail1.wav` ×1,09 |
| [cut_a.wav](cut_a.wav) | 229 | RPG `swing2.wav` ×0,73 + RPG `cloth-heavy.wav` ×1,17 + K `drawKnife1.ogg` ×1,14 |
| [cut_b.wav](cut_b.wav) | 232 | RPG `swing3.wav` ×0,78 + K `cloth2.ogg` ×1,14 + K `drawKnife1.ogg` ×1,11 |
| [scuff.wav](scuff.wav) | 217 | RPG `bite-small2.wav` ×0,93 + K `cloth2.ogg` ×1,20 |
| [strike_a.wav](strike_a.wav) | 355 | HIT `hit17.mp3.flac` ×0,88 + RPG `metal-small2.wav` ×0,80 + RPG `chainmail1.wav` ×1,12 |
| [strike_b.wav](strike_b.wav) | 360 | HIT `hit10.mp3.flac` ×0,90 + RPG `metal-small1.wav` ×0,82 + RPG `cloth-heavy.wav` ×1,08 |
| [heavy.wav](heavy.wav) | 460 | HIT `hit07.mp3.flac` ×0,91 + HIT `hit03.mp3.flac` ×0,81 + RPG `chainmail2.wav` ×0,82 |
| [armour_a.wav](armour_a.wav) | 346 | RPG `armor-light.wav` ×0,94 + HIT `hit28.mp3.flac` ×0,86 + RPG `metal-small1.wav` ×0,78 |
| [armour_b.wav](armour_b.wav) | 340 | RPG `chainmail2.wav` ×0,97 + HIT `hit30.mp3.flac` ×0,90 + RPG `metal-small2.wav` ×0,81 |
| [buckle.wav](buckle.wav) | 510 | RPG `cloth-heavy.wav` ×0,90 + RPG `sword-unsheathe2.wav` ×0,81 + RPG `metal-small3.wav` ×0,87 |
