# Antigravity Pilot for macOS

<p align="center">
  <img src="icon.png" width="160" alt="Antigravity Pilot icon">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-007AFF?style=flat-square" alt="macOS 13.0+">
  <img src="https://img.shields.io/badge/Arch-Universal%20(arm64%20%2B%20x86__64)-34C759?style=flat-square" alt="Universal arm64 + x86_64">
  <img src="https://img.shields.io/badge/Design-Zero--Intrusion-5856D6?style=flat-square" alt="Zero-Intrusion">
  <img src="https://img.shields.io/badge/License-MIT-gray?style=flat-square" alt="MIT License">
  <img src="https://img.shields.io/badge/Desktop%20App-Active%20(AG%20%2B%20Gemini)-brightgreen?style=flat-square" alt="Desktop App Active (Antigravity + Gemini)">
  <img src="https://img.shields.io/badge/Dashboard%20Plugin-Available-brightgreen?style=flat-square" alt="Dashboard Plugin Available">
</p>

<p align="center">
  <a href="README.md">简体中文</a> | <a href="README.zh-Hant.md">繁體中文</a> | <a href="README.en.md">English</a> | <strong>Русский</strong>
</p>

Нативный компаньон для **Antigravity и Gemini** на macOS с **нулевым вмешательством**. Направляет трафик Antigravity и Google Gemini Desktop через локальный прокси без режима Clash TUN, без root-демонов и без изменения `/Applications/Antigravity.app` и `/Applications/Gemini.app`, предоставляя нативное управление мультиаккаунтами и авторотацию, живой монитор, пулы квот, учёт токенов и официальную встроенную панель.

> [!NOTE]
> **Проект разархивирован и снова активно обновляется**: Хотя **Antigravity `≥ 2.39.0`** теперь нативно поддерживает системный прокси без TUN, **Google Gemini macOS Desktop (`/Applications/Gemini.app`)** по-прежнему требует TUN-режима. Поэтому мы возобновили разработку и добавили **поддержку прокси для Gemini без TUN и без root**:
>
> - **Прокси для Gemini без TUN и без root**: переключение между `Antigravity` и `Gemini` в верхней панели **Прокси**. Используется та же изолированная копия, а трафик перенаправляется через процессный SOCKS5 прокси macOS 14+ `Network.framework` (`NW_DEFAULT_PRIVACY_CONTEXT`) + `HTTPS_PROXY` + POSIX hook — без правки `/Applications/Gemini.app` и без сброса TCC / Keychain.
> - **Antigravity `≥ 2.39.0` и функции компаньона**: приложение автоматически определяет Antigravity `≥ 2.39.0` и показывает подсказку о нативной поддержке системного прокси, сохраняя уникальные возможности десктоп-компаньона (**переключение аккаунтов для 4 хостов и защита квот**, **индикаторы в строке меню и автозапуск**, **защиту от сна во время задач** и **нативные уведомления macOS**).
> - **Только панель мониторинга и учёта**: вы также можете установить автономный плагин из ветки **[`plugin`](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin)** без установки десктоп-приложения.

---

## Скриншоты

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/proxy-overview.png" width="100%" alt="Antigravity Pilot - Прокси">
      <br><sub>Прокси (3-этапная проверка и хот-апдейт)</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/live-monitor.png" width="100%" alt="Antigravity Pilot - Монитор">
      <br><sub>Монитор (Контекст и пулы квот)</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/usage-billing.png" width="100%" alt="Antigravity Pilot - Расход и счёт">
      <br><sub>Расход и счёт (Карта за 20 недель и оценка)</sub>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/in-app-monitor.png" width="100%" alt="Встроенный MCP Монитор в Antigravity">
      <br><sub>Встроенная панель MCP · Монитор (Прокси, контекст и квоты)</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/in-app-plugin.png" width="100%" alt="Встроенная панель MCP Расход и счёт в Antigravity">
      <br><sub>Встроенная панель MCP · Расход и счёт (Карта за 1 год и модели)</sub>
    </td>
  </tr>
</table>

---

## Нулевое вмешательство

| Аспект | Antigravity Pilot for macOS |
| :--- | :--- |
| **Оригинальное приложение** | `/Applications/Antigravity.app` и `/Applications/Gemini.app` **по умолчанию только для чтения и без инъекций** (без сброса TCC и Keychain); Antigravity заменяется атомарно на официальный пакет Google (SHA-512 + подпись) только по вашему нажатию **Обновить и пересобрать** |
| **Маршрутизация прокси** | **Точечный прокси без TUN и root**: проксируется только целевое приложение и его помощники; локальные CIDR идут напрямую; Gemini использует `Network.framework` SOCKS5 + `HTTPS_PROXY` + POSIX hook без системного root-демона |
| **Телеметрия** | **Без JS-инъекций и без CDP**: нативный SwiftUI читает локальный RPC и архивы логов |
| **Встроенная панель** | **Официальный MCP Apps (SEP-1865)**: плагин в папке пользователя, работает везде |
| **Удаление** | Все файлы изолированы в `~/Library/Application Support/Antigravity Pilot/` и `~/.gemini/config/plugins/antigravity-pilot/` |

---

## Основные возможности

- **Управление аккаунтами для 4 хостов и авторотация (новое в v0.4.0)**: единая вкладка **Аккаунты** для **Desktop / IDE / CLI / ACP** с полосами квот `5h` / `7d` для Gemini и Claude, изоляцией отпечатков устройства и синхронизацией на все хосты в один клик. Поддерживаются OAuth в браузере (с копированием ссылки для режима инкогнито), импорт Refresh Token, сканирование локальных клиентов и гибкий импорт/экспорт JSON. Проверка без чтения секрета, кэш шаблона (`0600`) и запись с открытым ACL устраняют повторные запросы пароля Keychain. Включает опциональную авторотацию при исчерпании квоты (выкл. по умолчанию), тихий фоновый опрос квот (вкл. по умолчанию, 15 мин; 5/15/30/60 мин) и скрытие приватных данных.
- **Прокси для Antigravity + Gemini без TUN и хот-апдейт за 0.1 с**: переключатель `Antigravity` / `Gemini` в верхней панели и автоопределение нативной поддержки системного прокси в Antigravity `≥ 2.39.0`; по умолчанию включён режим **Системный прокси macOS** (`SCDynamicStore`), поддерживаются профили, 7 пресетов, авторизация SOCKS5 по RFC 1929 (пароль в Keychain), проверка конфликтов в Shell, копирование команды для `agy` CLI и обход `NO_PROXY` без пересборки.
- **3-этапная диагностика и защита от конфликтов**: проверка TCP-порта, SOCKS5-рукопожатия (включая RFC 1929) и выхода в сеть (`generate_204`); сначала проверяет прокси, затем аккуратно завершает запущенные копии.
- **Нативный живой монитор и приватность**: состав контекста раскрыт по умолчанию; отслеживаются отметка `>200K`, число сжатий, история моделей, фильтры шагов (сбои/низкий кэш/`>200K`), TTFT, скорость и пулы квот `5h` / `7d`, а также глобальное скрытие приватных данных в один клик.
- **Тепловая карта, глубокая телеметрия и стоимость**: 20-недельная карта, тренд за 14 дней и почасовой ритм 24ч, матрица инструментов (`tool_calls`), детализация по проектам и фильтр по источникам Desktop + `agy` CLI + Gemini CLI с экономией кэша и доплатами `>200K` (синхронизация с панелью MCP и 4 палитрами Моранди).
- **Защита от сна и умные уведомления**: 6 независимых переключателей в **Настройках**: блокировка сна через IOKit, завершение/ошибка задачи (с 3-уровневой фильтрацией Subagent/Swarm), ожидание подтверждения, восстановление квот и низкая квота (`≤20%`) вкл. по умолчанию, а предупреждение о высоком контексте (`≥80%` / `>200K`) выкл. по умолчанию; работают `hooks.json` и фолбэк-опрос.
- **Два режима меню и плагин MCP**: строка меню с независимыми переключателями метрик, перетаскиванием порядка элементов и выбором позиции иконки слева/справа; поповер с переключением кликом **«Монитор / Сегодня»** (быстрая смена профиля, кэш за сегодня, мини-ритм 24ч), нативные уведомления об обновлении оригинала и встроенная панель (0 токенов).
- **Безопасное обслуживание и 4 языка**: опциональная постоянная локальная подпись (сохраняет права macOS к папкам при пересборках), очистка кэша по белому списку в Корзину с восстановлением, резервные копии конфигурации и экспорт обезличенной диагностики, SHA-256 обновления, по 3 стиля иконки для копий Antigravity и Gemini (включая радужного котика со звездой для Gemini) и 4 языка интерфейса.

---

## Содержание

- [Скриншоты](#скриншоты)
- [Нулевое вмешательство](#нулевое-вмешательство)
- [Основные возможности](#основные-возможности)
- [Быстрый старт](#быстрый-старт)
  - [Установка только встроенного плагина](#установка-только-встроенного-плагина)
  - [Десктоп-приложение (Antigravity + Gemini)](#десктоп-приложение-antigravity--gemini)
- [Повседневное использование и обслуживание](#повседневное-использование-и-обслуживание)
- [Принцип работы](#принцип-работы)
- [Сборка и тестирование](#сборка-и-тестирование)
- [Устранение неполадок](#устранение-неполадок)
- [Ограничения](#ограничения)
- [Благодарности и лицензия](#благодарности-и-лицензия)
- [Контакты](#контакты)

---

## Быстрый старт

### Установка только встроенного плагина

Установка `Antigravity Pilot.app` не требуется — установите или обновите официальный плагин MCP Apps из ветки [`plugin`](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin) одной командой (macOS 13.0+ `arm64` и `x86_64` Universal, 0 токенов на обновление, без перезапуска Antigravity):

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install-plugin.sh | bash
```

Или клонируйте напрямую через `git`:

```bash
git clone --depth 1 -b plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

- **Удаление плагина**: `agy plugin uninstall antigravity-pilot` или `rm -rf ~/.gemini/config/plugins/antigravity-pilot`.
- **Примечание**: без десктоп-приложения проверка прокси по умолчанию обращается к `127.0.0.1:7890`; живой монитор контекста, пулы квот и статистика за 52 недели работают полностью автономно.

---

### Десктоп-приложение (Antigravity + Gemini)

#### Системные требования

- **macOS 13.0 (Ventura) и выше** (Universal: Apple Silicon `arm64` и Intel `x86_64`; процессный SOCKS5 `Network.framework` для Gemini требует **macOS 14.0+**)
- **Xcode Command Line Tools** (для локальной подписи `codesign` при сборке копии; при необходимости выполните `xcode-select --install`)
- Установленный оригинальный **`/Applications/Antigravity.app`** и/или **`/Applications/Gemini.app`** (в релизах они не содержатся)

#### Шаг 1: Скачайте и установите Antigravity Pilot.app

**Вариант A: Установка одной командой (рекомендуется — проверяет SHA-256 и избавляет от блокировки Gatekeeper)**

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install.sh | bash
```

**Вариант B: Homebrew Cask**

```bash
brew tap TakeshiKaneshivo/antigravity-pilot-macos https://github.com/TakeshiKaneshivo/antigravity-pilot-macos
brew install --cask antigravity-pilot
```

**Вариант C: Ручная загрузка DMG**

Скачайте `Antigravity-Pilot-v0.4.0-macOS13-universal.dmg` на странице [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) (или соберите по разделу [Сборка и тестирование](#сборка-и-тестирование)) и перетащите `Antigravity Pilot.app` в `Applications`.

> **Примечание**: приложение имеет локальную ad-hoc подпись. Если после загрузки через браузер macOS сообщает о повреждении файла или неизвестном разработчике, используйте Вариант A / B или снимите карантин:
>
> ```bash
> xattr -cr "/Applications/Antigravity Pilot.app"
> ```

#### Шаг 2: Настройте прокси и запустите

Откройте `/Applications/Antigravity Pilot.app` — слева доступны шесть вкладок: **Прокси**, **Монитор**, **Расход и счёт**, **Аккаунты**, **Плагин в IDE**, **Настройки**.

1. В левой верхней части вкладки **Прокси** выберите цель: **Antigravity** или **Gemini** (для Antigravity `≥ 2.39.0` появится подсказка о нативной поддержке системного прокси и кнопка быстрого перехода к Gemini).
2. По умолчанию включён **Системный прокси** macOS; при необходимости переключитесь на **Вручную**, выберите профиль или пресет (`Clash 7890`, `Verge 7897`, `Clash 7891`, `Surge 6153`, `v2ray 10808`, `Sing-box 12334`, `SOCKS 1080`) и при желании задайте логин/пароль SOCKS5 (хранятся в Keychain).
3. Дождитесь зелёного статуса 3-этапной проверки и нажмите **Собрать и запуск** (или **Сохранить и запуск** при наличии готовой копии) в **правом верхнем углу** карточки. Чтобы использовать тот же прокси в `agy` CLI, нажмите **Копировать CLI** в нижней строке адреса.

#### Шаг 3: Закрепление в Dock и работа из строки меню

1. После запуска прокси-копии нажмите ПКМ по её иконке в Dock → **Параметры → Оставить в Dock** (оригинал можно убрать из Dock во избежание случайного запуска).
2. Закрытие окна `Antigravity Pilot` сворачивает его в строку меню (одна иконка Antigravity в Dock), показывая метрики вроде `② 148K  5h 39%` (переключение, порядок перетаскиванием и позиция значка слева/справа в **Настройках**) и быструю сводку.
3. Настройки сохраняются в `~/Library/Application Support/Antigravity Pilot/config.json`.

---

## Повседневное использование и обслуживание

### Управление аккаунтами и переключение 4 хостов

Откройте вкладку **Аккаунты** в боковой панели, чтобы управлять учётными записями **Desktop**, **IDE**, **CLI** и **ACP** из единого хранилища:

- **Добавление и импорт**: используйте **+ OAuth** (автоматическое открытие браузера или **Копировать ссылку** для режима инкогнито/другого браузера), прямой ввод **Refresh Token**, либо меню **Импорт ▾** для сканирования локальных клиентов и вставки/импорта/экспорта JSON.
- **Переключение и синхронизация**: выберите целевой хост (`Desktop` / `IDE` / `CLI` / `ACP` / `Все`) в верхней панели и нажмите **`···`** у нужного аккаунта, чтобы **Переключить для хоста**, **Синхронизировать на все хосты**, **Обновить квоту**, **Принудительно перезапустить** или **Сбросить отпечаток устройства**. Кнопка **Приватность** справа скрывает email.
- **Авторотация и тихий опрос**: во вкладке **Авторотация** **Тихий опрос квот** включён по умолчанию (`15 min`; доступно `5 / 15 / 30 / 60 min` и опрос только активных аккаунтов), а **Авторотация при исчерпании** и **Синхронизация CLI** выключены по умолчанию и настраиваются по порогу, стратегии и пулу моделей.
- **Keychain без повторных запросов пароля**: в Antigravity `≥ 2.40.0` при первом переключении может появиться запрос macOS Keychain — нажмите «Всегда разрешать» один раз, после чего Pilot кэширует очищенный шаблон и создаёт записи с открытым ACL без повторных запросов.

### Переключение и замена иконки

- **Встроенные стили**: в карточке **Иконка приложения** можно отдельно для каждой цели переключаться между **Со значком (Рек.)**, **Оригинал** и **Pilot** (для Gemini Pilot используется радужный котик со звездой; меняется только копия, сам `/Applications/Antigravity Pilot.app` сохраняет значок `PILOT`).
- **Своя PNG-иконка**: замените `icon.png`, `gemini-pilot-icon.png` (рекомендуется `1024×1024` с прозрачным фоном, объект `824×824` по центру) или `menubar-icon.png` (монохромный значок меню) в корне репозитория и запустите `./build.sh`.

### Обновление Pilot и оригинального Antigravity

- **Обновление Antigravity Pilot**: нажмите на версию внизу боковой панели, чтобы проверить GitHub Releases, скачать DMG (напрямую или через прокси), сверить SHA-256 и обновиться на месте.
- **Обновление оригинального `/Applications/Antigravity.app`**: в копии отключён нерабочий Squirrel; Pilot проверяет официальный фид через прокси. Кнопка **Обновить и пересобрать** сверяет SHA-512 и подпись Google и атомарно обновляет копию и оригинал, а при любых обновлениях оригинала приходят уведомления macOS.

### Очистка кэша, резервные копии и диагностика

- В **Настройки → Сводка и обслуживание** доступны **Очистить кэш** (перемещение разрешённых кэшей в Корзину с восстановлением), **Резервная копия** (`config.json` + `custom_pricing.json` без паролей Keychain) и **Экспорт диагностики** (с обезличиванием путей и приватных данных).

### Остановка фоновых процессов

Обычно достаточно `Cmd + Q` или выхода из строки меню. Для принудительной остановки всех процессов (включая Helper):

```bash
./stop-antigravity-proxy.sh
```

### Удаление

- **Удалить только одну прокси-копию**: нажмите **`⋯` → Удалить копию…** рядом с главной кнопкой во вкладке **Прокси**, чтобы переместить в Корзину только `Antigravity-Pilot.app` или `Gemini-Pilot.app` без затрагивания оригиналов и мониторинга Pilot.
- **Полное удаление**:
1. Если установлен встроенный плагин, нажмите **Удалить** во вкладке **Плагин в IDE**.
2. Закройте Antigravity и значок Pilot в строке меню, открепите иконку из Dock и удалите `/Applications/Antigravity Pilot.app`.
3. Удалите изолированные каталоги (оригинальные `/Applications/Antigravity.app` и `/Applications/Gemini.app` остаются нетронутыми):

```bash
rm -rf "$HOME/Library/Application Support/Antigravity Pilot"
rm -rf "$HOME/Library/Application Support/Antigravity Proxy"
rm -rf "$HOME/.gemini/config/plugins/antigravity-pilot"
```

---

## Принцип работы

1. **Изолированная копия без вмешательства**: `/Applications/Antigravity.app` и `/Applications/Gemini.app` защищены Hardened Runtime и блокируют инъекцию библиотек, поэтому Pilot не трогает оригиналы, а создаёт изолированные копии `Antigravity-Pilot.app` / `Gemini-Pilot.app` в папке пользователя и подписывает их локально (для Gemini автоматически удаляются ограниченные Apple Entitlements и `embedded.provisionprofile`, а `Helpers/`, `XPCServices/` и `PlugIns/` переподписываются изнутри наружу).
2. **Многоканальный прокси без TUN и root**:
   - **Antigravity**: `libantigravity_proxy.dylib` (`__DATA,__interpose` + FakeIP `198.18.0.0/15` через SOCKS5 с поддержкой RFC 1929 и обезличенных логов), переменные окружения Go/Node и флаги главного процесса Chromium совместно маршрутизируют трафик.
   - **Gemini**: `libantigravity_proxy.dylib` в конструкторе регистрирует процессный SOCKS5-прокси через macOS 14+ `Network.framework` (`nw_privacy_context_add_proxy(NW_DEFAULT_PRIVACY_CONTEXT, ...)`) — покрывая Swift `NWConnection` / `NSURLSession` с передачей реальных доменов, без root-прав и без порта 443 — совместно с `HTTPS_PROXY` (для встроенного C++ gRPC) и POSIX hook `connect()`, пропуская локальные CIDR по `NO_PROXY`.
3. **Хот-апдейт за 0.1 с и одна иконка в Dock**: `AntigravityProxyLauncher` читает `proxy.env` (при наличии пароля права ограничиваются до `0600`) и заменяет себя через `execv()`, поэтому смена портов или профиля не требует переподписи, а хэши SHA-256 бинарников защищают от ложной пересборки после `codesign`.
4. **Нативный мониторинг**: находит `~/.gemini/antigravity/daemon/hub_*.json` и запрашивает локальный Connect-RPC без прокси для отображения контекста, скорости, истории моделей и квот.
5. **Инкрементальный учёт и стоимость**: инкрементально читает логи Desktop + `agy` CLI + Gemini CLI по `size + mtime` в `usage_cache.json` (v5, с ритмом 24ч и `tool_calls`), рассчитывает стоимость API, экономию кэша и доплаты `>200K` по `pricing-catalog.json` (или `custom_pricing.json`).
6. **Официальный MCP Apps, Hooks и целостность ASAR**: панель работает без JS-инъекций и с 0 токенов на обновление (SEP-1865) вместе с `hooks.json` для мгновенных уведомлений (с фильтрацией завершений дочерних Subagent/Swarm задач), а при смене иконки Pilot синхронизирует `app.asar` и `ElectronAsarIntegrity`.
7. **Переключение аккаунтов для 4 хостов и Keychain без повторных запросов пароля**: атомарно обновляет базы SQLite Protobuf, `jetski-standalone-oauth-token`, учётные данные CLI и конфигурацию ACP. Для единого Keychain в Antigravity `≥ 2.40.0` Pilot проверяет наличие записи без чтения секрета, кэширует очищенный шаблон (`0600`) и пересоздаёт запись с открытым ACL; все запросы OAuth и квот идут через локальный прокси Pilot.

---

## Сборка и тестирование

### Сборка и упаковка

Требуются Xcode Command Line Tools (`xcode-select --install`):

```bash
# Сборка Universal (arm64 + x86_64) для macOS 13.0+ (с инкрементальным кэшем build/.cache)
./build.sh

# Быстрая локальная инкрементальная сборка только под архитектуру текущего Mac
./build.sh --native

# Проверка типов TypeScript, пересборка веб-панели и упаковка .dmg + latest.json (с SHA256)
npm --prefix src/McpAppWeb run typecheck && ./build.sh --build-web --dmg

# Сборка автономного плагина и проверка `agy plugin validate --strict` (опционально `--sync-branch plugin`)
./scripts/build_plugin_bundle.sh --build-web
```

- **Флаги сборки**: `--native` (под текущий Mac), `--clean` (очистка `build/.cache`), `--notes-file <path>` (примечания к релизу).
- **Переменные**: `APP_VERSION` (`0.4.0`), `MIN_MACOS` (`13.0`), `ARCHS` (`"arm64 x86_64"`) и `GITHUB_REPO`.

Выходные файлы: `build/Antigravity Pilot.app`, `build/Antigravity-Pilot-v0.4.0-macOS13-universal.dmg`, `build/latest.json`, `build/antigravity-pilot-mcp`, `build/libantigravity_proxy.dylib`, `build/AntigravityProxyLauncher`, `build/test_client`.

### Автотесты и локальная проверка SOCKS5

```bash
# Дымовые тесты и E2E-тесты MCP-сервера
"build/Antigravity Pilot.app/Contents/MacOS/AntigravityProxyBuilder" --smoke-test
python3 tests/test_mcp_server.py

# Проверка FakeIP и проксирования через SOCKS5 ATYP=0x03 (в двух терминалах; поддерживается --auth user:pass для RFC 1929)
./tests/socks5_capture.py 18081
AG_PROXY=socks5://127.0.0.1:18081 AG_PROXY_LOG=1 \
  DYLD_INSERT_LIBRARIES="$PWD/build/libantigravity_proxy.dylib" \
  ./build/test_client login.example.test 443
```

При успехе сервер выведет `captured login.example.test:443`.

---

## Устранение неполадок

- **macOS сообщает «Файл повреждён» или «Не удаётся проверить разработчика»**: выполните `xattr -cr "/Applications/Antigravity Pilot.app"`.
- **Запрос на установку Xcode Command Line Tools**: выполните `xcode-select --install`.
- **«Не SOCKS5 порт» или «Нет сети»**: первый статус означает HTTP-порт вместо SOCKS5 (используйте mixed port Clash `7890`/`7897` или отдельный порт SOCKS5); второй — сбой `www.google.com/generate_204` через прокси-узел.
- **Иконка в Dock не обновилась после переключения**: закройте Antigravity и выполните `killall Dock`.
- **Пустое окно Electron (`To run a local app...`)**: закройте IDE и нажмите **Полная пересборка** во вкладке **Настройки** для повторной синхронизации `ElectronAsarIntegrity`.
- **Оригинал и Pilot не запускаются одновременно**: они делят общий каталог данных и блокировку экземпляра; нажмите главную кнопку (**Перезапуск** / **Пересобрать**) во вкладке **Прокси** для аккуратного переключения.

---

## Ограничения

- Dylib-перехват обрабатывает только TCP `connect()` (без UDP/QUIC); SOCKS5 поддерживает работу без авторизации и по RFC 1929 (логин/пароль), прочие методы (например, GSSAPI) не поддерживаются.
- В качестве хоста прокси рекомендуется использовать числовой IP (`127.0.0.1` или `[::1]`) или `localhost`.
- Суммы расходов оцениваются по публичным тарифам API (настраиваются в `~/Library/Application Support/Antigravity Pilot/custom_pricing.json`) и не отражают списания по подписке.
- `Antigravity Pilot.app` подписан локально (ad-hoc); для массового распространения рекомендуется Developer ID и нотаризация.

---

## Благодарности и лицензия

- [OkamiFeng/mac-antigravity-proxy-dylib](https://github.com/OkamiFeng/mac-antigravity-proxy-dylib): проект изначально вырос из ранней версии этого репозитория — спасибо автору за базовую реализацию dylib-инъекции и переподписи на macOS.
- [yuaotian/antigravity-proxy](https://github.com/yuaotian/antigravity-proxy): за идею перехвата сетевых вызовов (DLL-инъекция в Windows и `DYLD_INSERT_LIBRARIES` в macOS).
- [OpsinTech/AntigravityProxyLauncher](https://github.com/OpsinTech/AntigravityProxyLauncher): использован в качестве ориентира при исследовании проксирования и переподписи `Gemini.app` на macOS.
- [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager): использован в качестве ориентира при исследовании форматов учётных данных, переключения между 4 хостами и обработки ACL единого Keychain в macOS.

MIT License. Подробности в [LICENSE](LICENSE).

---

## Контакты

По вопросам сотрудничества и коммерческих предложений: [takeshikaneshivo@gmail.com](mailto:takeshikaneshivo@gmail.com)
