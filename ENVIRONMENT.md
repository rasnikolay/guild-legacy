# Guild Legacy — окружение разработки

Проверено на macOS 15.7.4, Apple Silicon. При входе в каталог проекта rustup выбирает версию из `rust-toolchain.toml`. Остальные версии ниже служат ориентиром для воспроизведения окружения. Автоматического установщика в проекте пока нет.

| Инструмент | Проверенная версия | Назначение |
| --- | --- | --- |
| [Godot Standard](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable) | `4.8.stable.official.6b1d9928d` | Редактор macOS arm64 |
| Godot Export Templates | `4.8.stable` | Проверен экспорт macOS arm64 |
| Rust и Cargo | `1.100.0` | Профиль minimal, rustfmt, Clippy |
| PostgreSQL | `18.7` | Локальный сервер для разработки и тестов |
| SQLx CLI | `0.9.1` | Миграции PostgreSQL, native-tls |
| Git LFS | `3.8.1` | Форматы перечислены в `.gitattributes` |

## Локальные базы

Для игры выделен PostgreSQL 18 на `127.0.0.1:5433`. Порт `5432` занят PostgreSQL 17 других проектов. Указывай порт явно. Работа с базами игры идёт от имени `guild_legacy` без прав суперпользователя.

| Среда | URL для SQLx |
| --- | --- |
| Разработка | `postgresql://guild_legacy@127.0.0.1:5433/guild_legacy_dev` |
| Тесты | `postgresql://guild_legacy@127.0.0.1:5433/guild_legacy_test` |

На настроенном Mac пароль хранится в `~/.pgpass` с правами `0600`. Для новой машины создай собственный пароль и отдельные записи для каждой базы. В репозитории секретов быть не должно.

После перезагрузки Mac запусти уже настроенный экземпляр PostgreSQL 18 на время сеанса и проверь подключение. Если экземпляр уже работает, достаточно последней команды.

```sh
brew services run postgresql@18
"$(brew --prefix postgresql@18)/bin/psql" -X -w -h 127.0.0.1 -p 5433 -U guild_legacy -d guild_legacy_dev -c 'SELECT current_database(), current_user, inet_server_port()'
```

## Команды в корне репозитория

```sh
rustup show active-toolchain
cargo --version
"${GODOT:-godot}" --headless --version
sqlx --version
git lfs version
```

В новом клоне выполни `git lfs install --local` и `git lfs pull`. Для повторной установки CLI используй `cargo install sqlx-cli --version '=0.9.1' --locked --no-default-features --features native-tls,postgres`.

## Работа с фундаментом

Установленный Python 3.13.9 используется для служебных скриптов без дополнительных пакетов. На Windows можно заменить `python3` на `py -3`. Если движок не найден в PATH, переменная `GODOT` задаёт путь к исполняемому файлу.

Выбирай строку по области изменения. Эти команды не являются обязательным общим прогоном.

| Область | Команда из корня |
| --- | --- |
| Зависимости пакетов | `python3 tools/check.py deps` |
| Ссылки и явные якоря Markdown | `python3 tools/check.py docs` |
| Внутренний SDK | `cargo test --locked -p guild-sdk --doc` |
| Темп, пауза и независимость встреч | `cargo test --locked -p guild-core --test encounter` |
| Цели, команды и попадания | `cargo test --locked -p guild-core --test battle` |
| Оружие, обмен и опыт | `cargo test --locked -p guild-core --test progression` |
| Состав и исход встреч | `cargo test --locked -p guild-core --test route` |
| Переходы вылазки и состояние кампании | `cargo test --locked -p guild-core --test expedition --test campaign_expedition` |
| Правила кампании | `cargo test --locked -p guild-core --lib` |
| Формат и совместимость | `cargo test --locked -p guild-profiles --lib --test compatibility --test expedition_format` |
| Файлы и поиск прохождений | `cargo test --locked -p guild-local --test slot --test catalog` |
| Адаптер PostgreSQL | `cargo test --locked -p guild-postgres --test slot -- --ignored` |
| Сохранение маршрута и награды | `cargo test --locked -p guild-local --test expedition_resume` |
| Потеря подтверждения до и после записи | `cargo test --locked -p guild-local --test unconfirmed` |
| Экспорт, защита резервов и импорт | `cargo test --locked -p guild-local --test transfer` |
| События боя после подготовки расширения и импорта | `python3 tools/check_exchange.py` |
| Перенос между двумя тестовыми профилями и перезапуск | `python3 tools/check_profiles.py` |
| Копии старых профилей, раздельные пределы ревизии и номера предмета, победа и повторная загрузка | `python3 -B tools/check_legacy.py` |
| Отмена и восстановление из единственного резерва, перезапуск, отсутствие и повреждение резерва | `python3 -B tools/check_recovery.py` |
| Выход в гильдию и продолжение похода после перезапуска Godot | `python3 -B tools/check_outing.py` |
| Переход камеры с героем между залами, пауза и первый шаг боя | `godot --headless --path game --script res://verification/crossing.gd` |
| Границы пяти экранов при 1280 × 720 | `godot --headless --path game --script res://verification/layout.gd` |
| Пауза, возобновление и выбор скорости | `godot --headless --path game --script res://verification/tempo.gd` |
| Выбор и обмен оружия, отказ и повторное открытие | `godot --headless --path game --script res://verification/equipment_input.gd` |
| Размеры страниц меню в упакованном проекте | `python3 -B tools/check_packed_ui.py "/absolute/path/Guild Legacy.app/Contents/Resources/Guild Legacy.pck"` |
| Три зала, награда, смена оружия и перезапуск с библиотекой macOS из поставки | `python3 -B tools/check_packed_cycle.py "/absolute/path/Guild Legacy.app"` |
| Подготовка к открытию редактора | `python3 tools/engine.py prepare` |
| Сборка расширения и сверка шагов с Rust без окна | `python3 tools/engine.py check` |

[Проверка результата после повторного входа](game/verification/encounter_ownership.gd) требует подготовленного расширения и отдельной временной папки. Из корня на macOS ожидаем `GL_OWNERSHIP_OK` и код выхода 0.

```sh
dir=$(mktemp -d "${TMPDIR:-/tmp}/gl-ownership-XXXXXXXX") &&
  dir=$(cd "$dir" && pwd -P) &&
  touch "$dir/.gl-test" &&
  godot --headless --path game --script res://verification/encounter_ownership.gd -- "$dir"
```

Тест PostgreSQL использует только выделенный экземпляр 18 и базу `guild_legacy_test` на порту 5433. [Тест](crates/postgres/tests/slot.rs) применяет [миграцию](crates/postgres/migrations/0001_campaign_slots.sql) во временной схеме и откатывает транзакцию. Для автономного приложения PostgreSQL не нужен.

В самом проекте на Mac проверены техническая сцена и отладочный экспорт macOS arm64 с расширением. Для воспроизведения после `prepare` укажи свободный путь к приложению вне репозитория в переменной `APP` с расширением `.app`.

```sh
"${GODOT:-godot}" --headless --path "$PWD/game" --export-debug "macOS" "${APP:?Choose an output path}"
codesign --verify --deep --strict "$APP"
```

Локальная подпись отладочного приложения не подтверждает поставку на другой компьютер. Windows x64, чистые системы, графическая приёмка и игровые сохранения R01 требуют отдельных проверок.

## Предварительная проверка инструментов вне проекта

В отдельном тестовом проекте использованы Rust 2024, `godot = 0.5.6` с `api-4-7`, `sqlx = 0.9.1` с `runtime-tokio`, `postgres`, `tls-native-tls` и `tokio = 1.55.0`. У godot и sqlx отключены стандартные компоненты. Проверена загрузка расширения GDExtension с API 4.7 в Godot 4.8. Специфичные для 4.8 новые методы в этой проверке не использовались.

При первом импорте с расширением на этом Mac `godot --headless --import` дважды завершился с сигналом 11. Для чистого проекта помогло заранее перечислить расширения в `.godot/extension_list.cfg`, по одному пути `res://…gdextension` на строку. Файл должен ссылаться на существующие описания расширений с уже собранными библиотеками. Существующий список сохраняй. Для экспорта arm64 в настройках рендеринга включи `textures/vram_compression/import_etc2_astc`.

Тестовая сцена и экспортированная сборка macOS прочитали и записали кириллицу через SQLx в обеих базах с откатом транзакции. SQLx CLI отдельно применил миграцию в схеме `pg_temp` тестовой базы. Постоянных таблиц проверка не оставила. Сборка и запуск под Windows пока не проверялись.
