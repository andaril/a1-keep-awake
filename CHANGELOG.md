# Changelog

[English](#unreleased) · [Русский](#ru) · [README](README.md)

## Unreleased

## v16

### Added

- Click **Check for Updates** in **Status** or **About** to check GitHub for a newer stable release and open its release page. Checks run only on request.
- Compare temperature sensors, select or clear all sensors with one checkbox, and inspect values at the pointer. History remembers your selection and exports all selected sensors to CSV.
- The battery chart shows current power separately and highlights time on external power in green. New samples distinguish charging from external power without charging. Older readings use saved power events when available. Charts load in the background.

## v14

### Added

- Both modes now accept custom timers from 1 minute to 7 days in Status, Settings and the cup menu. Enter minutes or hours and minutes, such as `75` or `1:15`.

## v13

### Fixed

- The window fits the available screen space. You can scroll to the automatic cleanup settings on the Recording page even on smaller displays.
- The main window no longer opens over another app’s full-screen window and can be moved between desktops in Mission Control.

## v10

### Fixed

- If macOS misses a power notification, the app now rechecks the power source and battery level. AC-only modes stop after unplugging, and battery cutoffs still apply. The fallback runs every 3 seconds in closed-lid mode and normally once a minute in display-only mode.

## v9

### Added

- **Keep external displays on** prevents idle display sleep during a closed-lid session with an external monitor connected.

## v8

### Fixed

- The cup menu and its duration submenu now follow the selected appearance even when the main window is hidden.

## v7

### Added

- Recovery shows the original sleep lock and lets you restore sleep after an interrupted session.
- Independent display and closed-lid sessions with timers, battery cutoffs and AC-only options.
- English and Russian interfaces, menu bar controls, a power settings reference and a comparison of sleep settings.
- System thermal protection, optional sensor thresholds, local event history, charts and CSV export.
- Choose when to approve closed-lid mode and revoke access at any time. If the app disconnects, the helper tries to restore sleep.

### Changed

- The sidebar and About now show the same whole-number version.
- Renamed Awake to **a1 Keep Awake**. The first launch copies supported settings and history from the old profile.
- The Dock icon follows window visibility. When the window is hidden, the menu bar cup remains available.
- You can turn off recording and sensor checks independently.

### Fixed

- Unknown or duplicate sleep flags no longer count as confirmation that normal sleep is enabled.
- Changing the system clock cannot extend the helper’s timed authorization.
- Recording settings handle invalid intervals, and CSV export treats formula-like event and sensor names as text.

<a id="ru"></a>

## Ещё не выпущено

## v16 (RU)

### Добавлено

- В разделах «Статус» и «О программе» появилась кнопка «Проверить обновления». Проверка запускается только по нажатию. Если на GitHub доступна новая стабильная версия, появится ссылка на её страницу.
- В журнале можно сравнить несколько датчиков температуры, выбрать все или снять выделение одним флажком. Наведите указатель на график, чтобы увидеть показания. Выбор сохраняется и учитывается при экспорте CSV.
- На графике заряда текущее питание показано отдельно, а периоды работы от сети подсвечены зелёным. Новые замеры различают зарядку и питание от сети без зарядки. Для старых замеров используются сохранившиеся события питания. Графики загружаются в фоне.

## v14 (RU)

### Добавлено

- Для обоих режимов можно задать таймер от 1 минуты до 7 суток в разделе «Статус», в настройках и в меню чашки. Введите длительность в минутах или в часах и минутах, например `75` или `1:15`.

## v13 (RU)

### Исправлено

- Окно помещается в рабочую область экрана. Даже на небольшом дисплее страницу «Запись данных» можно прокрутить до настроек автоочистки.
- Главное окно больше не открывается поверх другого приложения в полноэкранном режиме. Его можно перемещать между рабочими столами в Mission Control.

## v10 (RU)

### Исправлено

- Если macOS пропустит уведомление, приложение повторно проверит источник питания и заряд батареи. При отключении зарядки режимы с настройкой «Только от сети» завершатся, а ограничения по уровню заряда продолжат действовать. В режиме закрытой крышки резервная проверка выполняется каждые 3 секунды, при включённом только режиме дисплея — обычно раз в минуту.

## v9 (RU)

### Добавлено

- Настройка «Не гасить внешние мониторы» позволяет оставить экраны включёнными при простое во время работы с закрытой крышкой.

## v8 (RU)

### Исправлено

- Меню чашки и подменю длительности теперь используют выбранную тему даже при скрытом окне.

## v7 (RU)

### Добавлено

- Раздел «Восстановление» показывает исходный запрет сна и позволяет вернуть сон после сбоя.
- Два независимых режима для дисплея и закрытой крышки с таймерами, порогами заряда и ограничением работы от сети.
- Интерфейс на русском и английском языках, управление из строки меню, справочник параметров питания и сравнение настроек сна.
- Защита по системной оценке нагрева, дополнительные пороги датчиков, локальный журнал, графики и экспорт CSV.
- Можно выбрать, когда подтверждать работу с закрытой крышкой, и в любой момент отозвать доступ. При потере связи с приложением помощник пытается восстановить сон.

### Изменено

- В боковой панели и разделе «О программе» отображается единый целый номер версии.
- Awake переименовано в **a1 Keep Awake**. При первом запуске приложение копирует поддерживаемые настройки и историю из старого профиля.
- Значок Dock следует за видимостью окна. При скрытом окне чашка остаётся в строке меню.
- Запись измерений и проверку датчиков можно отключать независимо.

### Исправлено

- Неизвестное или повторяющееся значение параметра сна больше не считается подтверждением возврата сна.
- Перевод системных часов не продлевает временный доступ помощника.
- Настройки записи обрабатывают некорректный интервал. При экспорте CSV приложение помечает похожие на формулы сообщения и названия датчиков как текст.
