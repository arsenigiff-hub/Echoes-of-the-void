# Звуки приборов и ремонта — ECHOES OF THE VOID

Подбор и монтаж: 03.12.2026. Все **новые исходные записи** в этой подборке
опубликованы авторами под [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
Существующие звуки корабля сохраняют свои прежние лицензии —
см. `../shuttle/CREDITS.md`. В частности, прежний гул dklon — CC-BY 3.0.

| Подготовленные файлы | Автор и оригинальный набор |
| --- | --- |
| `key_01/02/03.ogg` | **unicaegames**, [Keyboard Soundpack #1](https://opengameart.org/content/keyboard-soundpack-1-typing-and-single-keystrokes), записи одиночных клавиш Cherry KC 1000, Shure SM7B |
| `detent_01/02.ogg`, `purge_press.ogg` | **Kenney**, [51 UI sound effects (buttons, switches and clicks)](https://opengameart.org/content/51-ui-sound-effects-buttons-switches-and-clicks) |
| `radio_button.ogg`, `valve_turn.ogg`, `filter_door.ogg`, `filter_latch.ogg`, `terminal_error.ogg`, `terminal_confirm.ogg` | **qubodup**, [7 mechanical clicks and buzzes](https://opengameart.org/content/7-mechanical-clicks-and-buzzes) |
| `paper_raise.ogg`, `paper_lower.ogg` | **Luckius**, [Various Paper Sound Effects](https://opengameart.org/content/various-paper-sound-effects) |
| `airlock_vent.ogg`, `pressure_release.ogg` | **bart**, [Steam release sounds](https://opengameart.org/content/steam-release-sounds) |
| `purge_loop.ogg`, `filter_run_loop.ogg` | **bart**, [Steam boiler sound loop](https://opengameart.org/content/steam-boiler-sound-loop) |
| `filter_restart.ogg` | **bart** (Steam boiler sound loop) и **qubodup** (7 mechanical clicks and buzzes) |
| `capsule_close.ogg`, `capsule_open.ogg` | **bart** (оба набора выше) и **qubodup** (7 mechanical clicks and buzzes) |
| `airlock_slide.ogg` | **bart** (Steam boiler sound loop) и **qubodup** (7 mechanical clicks and buzzes) |
| `oxygen_alarm_loop.ogg` | **yd**, [Short alarm](https://opengameart.org/content/short-alarm) |
| `radio_static_loop.ogg` | **xhunterko**, [Static](https://opengameart.org/content/static) |

Изменения: обрезка тишины, подготовка стерео с тихими ранними отражениями
для пространственных источников,
фильтрация частот, понижение отдельных механизмов, короткие фейды, монтаж
многослойной пневматики и стыков петель, нормализация с запасом громкости,
экспорт Ogg Vorbis / 44.1 kHz. Морзе по-прежнему синтезируется из правильной
последовательности цифр и не заменён чужой готовой передачей.

Неизменённые выбранные оригиналы: `audio_sources/shuttle_foley/`.
Ссылки, исходные имена и SHA-256: `audio_sources/shuttle_foley/sources.json`.
Повторная сборка: `python tools/audio/build_shuttle_foley.py`
(Python, NumPy, SciPy, SoundFile, FFmpeg). `build_manifest.json` содержит
состав каждого из 24 файлов, длительность, уровни и контрольную сумму.

Загруженные, но не выбранные варианты и архивы остаются только в локальной
папке QA; в игровой подборке их нет.
