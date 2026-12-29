# Архитектура a1 Keep Awake

[English](architecture.md) · [README](../README.ru.md) · [Правила проекта](../AGENTS.md)

## Принятые решения

- **Окно и меню в одном процессе.** При скрытом запуске окно создаётся только по запросу. При закрытии оно остаётся в памяти. В сравнительном тесте уничтожение окна после 15 циклов сэкономило около 3,4 МиБ. Вынос интерфейса в отдельный процесс потребовал бы синхронизировать состояние сеансов и обрабатывать разрывы связи. Выигрыш такого разделения не измерялся.
- **Системные события и резервная проверка.** При изменении настроек, уведомлении о питании и пробуждении приложение перечитывает питание и проверяет оба режима. На случай пропущенного события один таймер повторяет проверку каждые 3 секунды в режиме крышки, иначе раз в минуту при активном дисплее или ожидании запуска крышки. Если нужная подписка недоступна, минутный интервал сокращается до 5 секунд. После остановки обоих режимов таймер выключается. У датчиков и графиков отдельные таймеры.
- **Временный помощник.** Права администратора нужны для изменения системного запрета сна. Ограниченный срок работы помощника позволяет повторно включать режим без хранения пароля и установки постоянной службы.
- **Локальный журнал.** SQLite хранит события и измерения на Mac. Для просмотра и экспорта используется та же база. Экспорт запускает пользователь.

## Авторизация и восстановление сна

- [Вызов sudo и системного диалога](../Sources/Core/PrivilegedAccess/HelperLaunch.swift#L27-L59). В пакет приложения входит Swift-помощник. Touch ID зависит от настройки `sudo`. Запасной вариант — «Войти через системное окно…». Приложение не хранит пароль, не меняет `sudoers` и не устанавливает постоянную службу.
- [Локальное соединение](../Sources/Core/PrivilegedAccess/GuardChannel.swift). Приложение проверяет, что помощник работает от имени root. Помощник сверяет PID приложения и принимает [три команды сеанса](../Sources/Core/PrivilegedAccess/GuardProtocol.swift) — подтвердить готовность, запретить сон и восстановить сон.
- [Восстановление](../Sources/Core/Power/SleepRecovery.swift). До запроса запуска атомарно сохраняется отметка о сеансе. После подтверждения возврата сна отметка удаляется. Для ручного восстановления отдельный одноразовый помощник принимает только команду `recover`, сам проверяет состояние и может лишь разрешить сон. Привилегированный процесс не читает пользовательский снимок.
- [Проверка копии](../Sources/Core/PrivilegedAccess/HelperLaunch.swift#L12-L25). Перед запуском `/bin/sh` копирует помощник в закрытый временный каталог root и сверяет SHA-256 копии со значением, встроенным в приложение. При обычном завершении копия удаляется. Проверка выявляет подмену отдельного помощника. Она не защищает от замены всего приложения.
- [Swift-помощник](../Sources/Helper/main.swift). Перед запуском помощник проверяет, что сон разрешён. Команда `pmset -a disablesleep 1` запрещает сон **для всего Mac** при любом источнике питания. Таймер экрана и режим энергопотребления сохраняются.
- [Восстановление сна](../Sources/Core/ClosedLid/ClosedLidModeController.swift). При выключении режима или разрыве соединения помощник снимает свой запрет командой `pmset -a disablesleep 0` и проверяет результат. Приложение дополнительно проверяет состояние при завершении сеанса.

## Карта исходников

Начните с `Sources/App/main.swift`. Он запускает AppKit и передаёт управление `AppDelegate`. Окно и меню работают с одним экземпляром `SleepModeController`.

| Где искать | Что там происходит |
|---|---|
| [`Sources/App/AppDelegate.swift`](../Sources/App/AppDelegate.swift) | Создание окна, подписка на уведомления macOS и выход |
| [`Sources/App/BackgroundScheduler.swift`](../Sources/App/BackgroundScheduler.swift) | События питания и крышки, сроки сеансов и таймеры измерений |
| [`Sources/Core/Preferences.swift`](../Sources/Core/Preferences.swift) | Язык, меню и страницы настроек |
| [`Sources/Core/BackgroundSchedule.swift`](../Sources/Core/BackgroundSchedule.swift) | Интервалы измерений и записи истории |
| [`Sources/Core/Temperature/TemperatureThresholds.swift`](../Sources/Core/Temperature/TemperatureThresholds.swift) | Порог датчика, задержка и выбор режима для остановки |
| [`Sources/Core/Power/PowerRestrictions.swift`](../Sources/Core/Power/PowerRestrictions.swift) | Показания батареи и общие и индивидуальные ограничения режимов |
| [`Sources/Core/Display/DisplaySleepPreventer.swift`](../Sources/Core/Display/DisplaySleepPreventer.swift) | Установка и снятие временного запрета на отключение экрана |
| [`Sources/Core/Temperature/Temperature.swift`](../Sources/Core/Temperature/Temperature.swift) | Экспериментальное чтение датчиков |
| [`Sources/App/StatusMenu.swift`](../Sources/App/StatusMenu.swift) | Клики по чашке, пункты меню и их состояние |
| [`Sources/Views/MainView.swift`](../Sources/Views/MainView.swift) | Боковая панель и выбор раздела |
| [`Sources/Views/StatusView.swift`](../Sources/Views/StatusView.swift) | Управление режимами и видимые счётчики |
| [`Sources/Views/SystemComparison.swift`](../Sources/Views/SystemComparison.swift) | Настройки питания до включения и во время сеанса |
| [`Sources/Core/Power/PowerReport.swift`](../Sources/Core/Power/PowerReport.swift) | Чтение параметров питания и исходных значений |
| [`Sources/Core/AppIdentity.swift`](../Sources/Core/AppIdentity.swift) | Название приложения и однократный перенос прежних настроек |
| [`Sources/Core/SleepModeController.swift`](../Sources/Core/SleepModeController.swift) | Порядок событий и ограничения двух режимов |
| [`Sources/Core/Display/DisplayModeController.swift`](../Sources/Core/Display/DisplayModeController.swift) | Запуск дисплея, пауза и таймер |
| [`Sources/Core/ClosedLid/ClosedLidModeController.swift`](../Sources/Core/ClosedLid/ClosedLidModeController.swift) | Авторизация, работа с крышкой и восстановление сна |
| [`Sources/Core/ClosedLid/LidEnvironment.swift`](../Sources/Core/ClosedLid/LidEnvironment.swift) | Системные операции, заменяемые в тестах |
| [`Sources/Core/Temperature/TemperatureProtection.swift`](../Sources/Core/Temperature/TemperatureProtection.swift) | Нагрев macOS, оценка показаний и предупреждения |
| [`Sources/Core/ModeDuration.swift`](../Sources/Core/ModeDuration.swift) | Готовые варианты, проверка ввода и отдельные настройки в минутах. Каждый режим читает длительность при запуске, чтобы последующие изменения не сдвигали срок завершения |
| [`Sources/Views/ModeDurationPicker.swift`](../Sources/Views/ModeDurationPicker.swift) | Выбор длительности для обоих режимов и общий с меню чашки диалог ввода |
| [`Sources/Core/Display/DisplaySession.swift`](../Sources/Core/Display/DisplaySession.swift) | Срок действия режима дисплея и порог заряда |
| [`Sources/Core/ClosedLid/LidMonitor.swift`](../Sources/Core/ClosedLid/LidMonitor.swift) | Датчик крышки и проверка подключённых экранов |
| [`Sources/Core/PrivilegedAccess/PrivilegedHelperClient.swift`](../Sources/Core/PrivilegedAccess/PrivilegedHelperClient.swift) | Жизненный цикл помощника и ответы на команды |
| [`Sources/Core/PrivilegedAccess/HelperLaunch.swift`](../Sources/Core/PrivilegedAccess/HelperLaunch.swift) | Проверка копии помощника и системная авторизация |
| [`Sources/Core/Journal/JournalCSV.swift`](../Sources/Core/Journal/JournalCSV.swift) | Форматирование полей для экспорта CSV |
| [`Sources/Helper/PrivilegedHelperService.swift`](../Sources/Helper/PrivilegedHelperService.swift) | Проверка PID, команды, срок доступа и возврат сна |
| [`Sources/Core/Journal/Journal.swift`](../Sources/Core/Journal/Journal.swift) | Хранение событий и очистка истории |
| [`Sources/Core/Journal/HistorySeries.swift`](../Sources/Core/Journal/HistorySeries.swift) | Статистика и подготовка точек графика с сохранением пиков |
| [`Tests/Benchmarks/main.swift`](../Tests/Benchmarks/main.swift) | Изолированные замеры и чтение счётчиков процесса |
| [`Resources/Awake.icns`](../Resources/Awake.icns) | Готовая иконка для локальной сборки и CI |
| [`Tools/generate-icon.sh`](../Tools/generate-icon.sh) | Создание иконки из [`Tools/Icon.swift`](../Tools/Icon.swift) по запросу |
| [`Tests/Tests.swift`](../Tests/Tests.swift) | Проверки по сценариям без запуска приложения |
| [`Tests/SleepModeBehavior.swift`](../Tests/SleepModeBehavior.swift) | Проверки независимости режимов и реакции на питание, крышку и датчики |

### Как проследить выполнение

Окно и меню передают команды одному `SleepModeController`. Он передаёт изменения дочерних контроллеров в SwiftUI через Combine. Каждый режим владеет своим экземпляром `DisplaySleepPreventer`, поэтому остановка одного режима сохраняет запрет другого.

1. **Дисплей.** `toggleDisplay()` проверяет питание и нагрев. `DisplayModeController.start()` задаёт срок и вызывает `syncDisplay()`. При закрытии крышки запрет снимается, отсчёт продолжается.
2. **Крышка.** `startLid()` проверяет ограничения. `ClosedLidModeController.start()` сохраняет снимок восстановления и обращается к `PrivilegedHelperClient`. После ответа помощника и проверки системного запрета фаза меняется с `waiting` на `running`. Команда `stop()` начинает восстановление. Метод `finishLid()` проверяет результат и возвращает фазу `idle`.
3. **Смена экранов.** В `tick()` сначала обновляется режим дисплея, затем режим крышки. Если отключён последний внешний экран, контроллер крышки снимает свой запрет до вызова `displaysleepnow`. В тестах `LidEnvironment` подменяет показания и команду отключения.
4. **Температура.** `BackgroundScheduler` передаёт измерения в `applyReadings()`. `TemperatureProtection` проверяет пороги и задержку. Координатор применяет выбранное действие и возвращает текст уведомления при первом превышении.

## Обновление иконки

После изменения рисунка в `Tools/Icon.swift` запустите `zsh Tools/generate-icon.sh` из корня проекта. Скрипт создаёт десять PNG во временной папке и заменяет `Resources/Awake.icns` только после успешного выполнения `iconutil`. Версия приложения остаётся прежней. Сохраняйте обновлённый ICNS в репозитории вместе с кодом рисунка, чтобы при обычной сборке было достаточно скопировать файл.

## Проверки

Тест кратковременно запрещает автоматическое отключение дисплея. Для проверки режима крышки вместо записи параметров питания используется временный файл.

```sh
zsh test.sh
swift format lint --strict --recursive Sources Tests Tools
```

## Повторение замеров

[Тестовый процесс](../Tests/Benchmarks/main.swift) собран с оптимизацией `-O`. В тесте используются временные настройки, отдельная база SQLite, 120 записей и 15 циклов открытия и закрытия. Окно отрисовывается за пределами рабочего стола, при скрытом окне доступна чашка в строке меню. Тест ненадолго запрещает гасить экран.

Память — `ri_phys_footprint` в конце интервала. CPU — средняя доля одного ядра за 5–12 секунд. Значения зависят от модели и нагрузки. Режим закрытой крышки, привилегированный помощник, другие процессы, WindowServer и расход энергии не измерялись.

Первая команда запускает сценарии, вторая около 30 секунд читает счётчики запущенного приложения, третья проверяет тестовый процесс на утечки.

Для проверки фоновой нагрузки запустите `zsh benchmark.sh --power`. Тест измеряет CPU, память, пробуждения от прерываний и запись на диск без окна, датчиков и журнала. Он имитирует закрытие крышки без запуска помощника, затем на 65 секунд запрещает гасить дисплей и проверяет нагрузку после остановки. Счётчик проверок включает системные события. Расход батареи напрямую не измеряется.

```sh
zsh benchmark.sh
zsh benchmark.sh "$(pgrep -x A1KeepAwake)"
leaks --noContent --atExit -- .build/ResourceCheck
```
