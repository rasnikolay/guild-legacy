# Портреты отряда

`preload("res://actors/portraits/portraits.gd").get_portrait(int(id))` возвращает общую `Texture2D` размером 256 × 256. ID совпадает с `res://actors/company.gd`. При неизвестном ID возвращается `null`. Размер на экране задаёт потребитель. Для 40 и 80 px используйте `CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS`. Портреты сохраняют базовую одежду и не показывают выбранное оружие.

Набор `company-portraits-01` создан для Guild Legacy с помощью Codex и встроенного ImageGen. Образы и цвета взяты из собственных моделей `actors/a`, `actors/b` и `actors/company`. Ориентиры живописи и света — `docs/design/screens/growth.png` и `studio/tavern/inn.png`. Сторонних персонажей и материалов нет. Возможны использование и изменение в проекте, обязательных титров нет.

Три погрудные иллюстрации с прозрачностью уменьшены с 1254 × 1254 до 256 × 256. Экспортированы как `1.png`, `2.png`, `3.png` в этом каталоге. При импорте в Godot включено построение уменьшенных копий (mipmaps).

В изолированном импортированном клиенте запустить `godot --headless --audio-driver Dummy -s res://verification/company_portraits.gd`. Ожидается `GL_COMPANY_PORTRAITS_OK`.
