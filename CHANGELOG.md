# Changelog

[English](#unreleased) · [Русский](#ru) · [README](README.md)

## Unreleased

These changes are on `develop`. No release tag has been published yet.

### Added

- Independent display and closed-lid sessions with timers, battery cutoffs and AC-only options.
- English and Russian interfaces, menu bar controls, a power settings reference and a comparison of sleep settings.
- System thermal protection, optional sensor thresholds, local event history, charts and CSV export.
- A bundled Swift helper with five authorization policies, access revocation and sleep restoration on disconnect.

### Changed

- Renamed Awake to **a1 Keep Awake**. The first launch copies supported settings and history from the old profile.
- The Dock icon follows window visibility. When the window is hidden, the menu bar cup remains available.
- The app uses system events for power and thermal changes. Optional recording and sensor checks can be disabled independently.

### Fixed

- Unknown or duplicate sleep flags no longer count as confirmation that normal sleep is enabled.
- Changing the system clock cannot extend the helper’s timed authorization.
- Recording settings handle invalid intervals, and CSV export treats formula-like event and sensor names as text.

<a id="ru"></a>

## Ещё не выпущено

Изменения находятся в ветке `develop`. Релизных тегов пока нет.

### Добавлено

- Два независимых режима для дисплея и закрытой крышки с таймерами, порогами заряда и ограничением работы от сети.
- Интерфейс на русском и английском языках, управление из строки меню, справочник параметров питания и сравнение настроек сна.
- Защита по системной оценке нагрева, дополнительные пороги датчиков, локальный журнал, графики и экспорт CSV.
- Встроенный Swift-помощник с пятью вариантами авторизации, отзывом доступа и возвратом сна при разрыве связи.

### Изменено

- Awake переименовано в **a1 Keep Awake**. При первом запуске приложение копирует поддерживаемые настройки и историю из старого профиля.
- Значок Dock следует за видимостью окна. При скрытом окне чашка остаётся в строке меню.
- Приложение получает системные события об изменениях питания и нагрева. Запись измерений и опрос датчиков можно отключать независимо.

### Исправлено

- Неизвестное или повторяющееся значение параметра сна больше не считается подтверждением возврата сна.
- Перевод системных часов не продлевает временный доступ помощника.
- Настройки записи обрабатывают некорректный интервал. При экспорте CSV приложение помечает похожие на формулы сообщения и названия датчиков как текст.
