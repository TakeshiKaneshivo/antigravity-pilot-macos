# Antigravity Pilot for macOS

<p align="center">
  <img src="icon.png" width="160" alt="Antigravity Pilot icon">
</p>

<p align="center">
  <a href="https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases"><img src="https://img.shields.io/github/v/release/TakeshiKaneshivo/antigravity-pilot-macos?style=flat-square&label=Release&color=007AFF" alt="Latest Release"></a>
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

<p align="center">
  <a href="#скриншоты">Скриншоты</a> ·
  <a href="#нулевое-вмешательство">Без вмешательства</a> ·
  <a href="#сравнение-режимов">Режимы</a> ·
  <a href="#основные-возможности">Возможности</a> ·
  <a href="#быстрый-старт">Быстрый старт</a> ·
  <a href="#повседневное-использование-и-обслуживание">Обслуживание</a> ·
  <a href="#принцип-работы">Принцип работы</a> ·
  <a href="#сборка-и-тестирование">Сборка и тесты</a> ·
  <a href="#устранение-неполадок">Неполадки</a> ·
  <a href="#благодарности-и-лицензия">Лицензия</a>
  <br><sub>
    <a href="#установка-только-встроенного-плагина">Только плагин</a> ·
    <a href="#прокси-и-официальные-обновления">Прокси и обновления</a> ·
    <a href="#управление-аккаунтами-и-защита-квот-v040">Аккаунты</a> ·
    <a href="#живой-монитор-и-учёт-расходов">Монитор и учёт</a> ·
    <a href="#защита-от-сна-уведомления-и-строка-меню">Защита и меню</a> ·
    <a href="#локальные-данные-и-пути">Пути данных</a>
  </sub>
</p>

Нативный компаньон для **Antigravity и Gemini** на macOS: прокси без TUN и root без правки оригиналов, аккаунты для 4 хостов, официальные обновления, живой монитор, учёт расходов и панель MCP.

> [!NOTE]
> **Antigravity `≥ 2.39.0`** нативно использует системный прокси; **Gemini Desktop** всё ещё требует TUN — проект активно обновляется с прокси без root и обновлениями Omaha v3.1 (macOS 14.0+). Нужна только панель? Ставьте ветку [`plugin`](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin).

---

## Скриншоты

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/proxy-overview.jpg" width="100%" alt="Прокси (Gemini)"><br><sub>Прокси · Gemini</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/accounts.jpg" width="100%" alt="Аккаунты"><br><sub>Аккаунты · 4 хоста и квоты 5h/7d</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/live-monitor.jpg" width="100%" alt="Монитор"><br><sub>Монитор · контекст и пулы квот</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/usage-billing.jpg" width="100%" alt="Расход и счёт"><br><sub>Расход и счёт · карта за 20 нед.</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/in-app-monitor.png" width="100%" alt="Встроенный монитор MCP"><br><sub>Панель MCP · Монитор</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/in-app-plugin.jpg" width="100%" alt="Встроенный учёт MCP"><br><sub>Панель MCP · Расход и счёт</sub></td>
  </tr>
</table>

---

## Нулевое вмешательство

| Аспект | Подход |
| :--- | :--- |
| **Оригиналы** | Только чтение, без инъекций и сброса TCC/Keychain; атомарная замена только при обновлении после **SHA-512 (AG) / SHA-256 (Gemini)** и подписи Google |
| **Прокси** | Без TUN и root только для целевых процессов; локальные CIDR напрямую |
| **Мониторинг** | Без JS-инъекций и CDP — нативный RPC/логи + официальный **MCP Apps (SEP-1865)** |
| **Удаление** | Всё изолировано в `~/Library/Application Support/Antigravity Pilot/` и `~/.gemini/config/plugins/antigravity-pilot/` |

---

## Сравнение режимов

| Возможность | Только плагин (`plugin`) | Antigravity (`≥ 2.39.0`) | Gemini (`macOS 14.0+`) |
| :--- | :---: | :---: | :---: |
| **Прокси без TUN** | — | Нативно (копия по желанию) | **Нужна копия Pilot** |
| **Официальные обновления** | — | SHA-512 + подпись Google | Omaha v3.1 + SHA-256 |
| **4 хоста / авторотация** | — | ✅ | — |
| **Монитор / квоты / счёт** | ✅ (52 нед.) | ✅ (20 нед. + плагин 52 нед.) | — |
| **Меню / сон / уведомления** | `hooks.json` с приложением | ✅ | Только обновления |

---

## Основные возможности

### Прокси и официальные обновления
- **Прокси для Antigravity + Gemini без TUN**: переключатель `Antigravity` / `Gemini` (определяет AG `≥ 2.39.0`); по умолчанию системный прокси, вручную — профили, 7 пресетов, IPv4/IPv6, RFC 1929, поиск конфликтов в Shell, копирование команды `agy` CLI и `NO_PROXY`, хот-апдейт 0.1 с.
- **Проверка и обновления**: зонд `TCP → SOCKS5 → generate_204` + ENV; отключает Squirrel в копии, обновляет **AG (SHA-512)** и **Gemini (Omaha v3.1 + зеркала SHA-256 + cohort)** с автопересборкой.

### Управление аккаунтами и защита квот (v0.4.0)
- **Единое хранилище для 4 хостов**: **Desktop / IDE / CLI / ACP**, квоты `5h`/`7d`, фильтры, сортировка, изоляция отпечатков и синхронизация на все хосты.
- **Импорт и бэкапы**: OAuth (**стандарт / Enterprise GCP**, копирование ссылки), Refresh Token, локальное сканирование и гибкий JSON (совместим с `Antigravity-Manager`, очищает Markdown-блоки).
- **Без повторов Keychain**: AG `≥ 2.40.0` кэш шаблона (`0600`) + открытый ACL (`-A`); тихий опрос вкл. по умолчанию (`15 мин`, `5/15/30/60`, только активные); авторотация и синхр. CLI выкл.; глобальная кнопка приватности.

### Живой монитор и учёт расходов
- **Живой монитор**: состав контекста раскрыт, линия `>200K`, сжатия, история моделей, фильтры шагов, TTFT, tok/s и пулы `5h`/`7d`.
- **Расход и счёт**: карта 20/52 нед., тренд 14 дней, ритм 24ч, `tool_calls`, проекты и источники Desktop + `agy` CLI + Gemini CLI; **4 измерения (модели / проекты / сессии / инструменты)** по цене/токенам, экономия кэша, доплата `>200K` и **3 палитры Моранди + 1 классическая яркая**.

### Защита от сна, уведомления и строка меню
- **Защита и уведомления**: **6 основных переключателей** (блокировка сна IOKit, завершение/ошибка с фильтром Subagent/Swarm, ожидание ответа, восстановление `≤20%→≥80%`, низкая квота `≤20%` вкл.; высокий контекст `≥80%`/`>200K` выкл.) + **1 условный** «только в фоне» + переход к правам + `hooks.json`.
- **Строка меню и автозапуск**: переключатели метрик, перетаскивание порядка, позиция иконки, `SMAppService`; клик переключает **«Монитор / Сегодня»** (смена профиля, кэш за сегодня, мини-ритм 24ч).

### Плагин MCP и безопасное обслуживание
- **Панель MCP**: SEP-1865 в один клик, 0 токенов, обновление раз в 5 с без перезапуска.
- **Обслуживание и языки**: опциональная постоянная подпись, очистка кэша в Корзину с возвратом, бэкапы, обезличенная диагностика, SHA-256 обновления, 3 стиля иконки (Gemini Pilot — радужный котик со звездой) и 4 языка.

---

## Быстрый старт

### Установка только встроенного плагина

Без десктоп-приложения (macOS 13.0+ Universal, повторный запуск обновляет, без перезапуска):

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install-plugin.sh | bash
# Или через git:
git clone --depth 1 -b plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

Удаление: `agy plugin uninstall antigravity-pilot` или `rm -rf ~/.gemini/config/plugins/antigravity-pilot`. Без десктоп-приложения проверяет `127.0.0.1:7890`.

---

### Десктоп-приложение (Antigravity + Gemini)

**Требования**: macOS 13.0+ (**14.0+** для Gemini) · Xcode CLI Tools (`xcode-select --install`) · `/Applications/Antigravity.app` и/или `/Applications/Gemini.app`.

#### Шаг 1: Установка Antigravity Pilot.app

```bash
# Вариант A: одной командой (SHA-256, без карантина; env: APP_VERSION / INSTALL_DIR / GITHUB_REPO)
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install.sh | bash

# Вариант B: Homebrew Cask
brew tap TakeshiKaneshivo/antigravity-pilot-macos https://github.com/TakeshiKaneshivo/antigravity-pilot-macos
brew install --cask antigravity-pilot
```

Вариант C: скачайте `Antigravity-Pilot-v0.4.0-macOS13-universal.dmg` из [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) и перетащите в `Applications`. При ошибке «повреждён / не проверен»:

```bash
xattr -cr "/Applications/Antigravity Pilot.app"
```

#### Шаг 2: Настройка и запуск

Откройте Pilot (6 вкладок: **Прокси / Монитор / Расход и счёт / Аккаунты / Плагин в IDE / Настройки**):
1. Слева сверху выберите **Antigravity** или **Gemini**.
2. По умолчанию **Системный прокси**; вручную доступны `Clash 7890` / `Verge 7897` / `Clash 7891` / `Surge 6153` / `v2ray 10808` / `Sing-box 12334` / `SOCKS 1080` и логин/пароль SOCKS5 (Keychain).
3. После 3 зелёных этапов нажмите **Собрать** (или **Запустить** для готовой копии); для `agy` CLI нажмите **Копировать CLI**.

#### Шаг 3: Dock и строка меню

ПКМ по копии → **Параметры → Оставить в Dock** (оригинал можно убрать). Закрытие окна сворачивает Pilot в строку меню; конфиг лежит в `~/Library/Application Support/Antigravity Pilot/config.json`.

---

## Повседневное использование и обслуживание

- **Аккаунты**: во вкладке **Аккаунты** добавляйте через **+ OAuth** (стандарт / Enterprise GCP, копирование ссылки), **Refresh Token** или **Импорт ▾** (скан 4 хостов / вставка и импорт-экспорт JSON). В меню **`···`**: **Выбрать для `<хоста>`**, **Синхр. со всеми**, **Обновить квоту**, **Переключить с перезапуском**, **Сбросить ID устройства**. На AG `≥ 2.40.0` нажмите «Всегда разрешать» один раз; авторотация на `Desktop ≥ 2.40.0` перезапускает окно (выберите только `IDE / CLI` или выключите).
- **Иконки**: в **Иконка приложения** выберите **Со значком** / **Оригинал** / **Pilot** (`Gemini Pilot` — радужный котик со звездой), либо замените `icon.png` / `gemini-pilot-icon.png` (1024×1024, отступ 100 px) / `menubar-icon.png` и запустите `./build.sh`.
- **Обновления**: версия внизу сайдбара обновляет **Pilot** (SHA-256). **Antigravity** и **Gemini** (капсула Omaha v3.1 + точка) обновляются атомарно с автопересборкой и уведомлениями.
- **Обслуживание и остановка**: в **Настройки → Сводка и обслуживание** — **Очистить кэш** (Корзина с возвратом), **Резервная копия**, **Экспорт диагностики**. Остановка процессов (`Antigravity-Pilot.app` и `Gemini-Pilot.app`, включая Helpers/XPC/PlugIns):

```bash
./stop-antigravity-proxy.sh
```

- **Удаление**: одна копия — **`⋯` → Удалить копию…**. Полное:
  1. Нажмите **Удалить** в **Плагин в IDE** (если установлен).
  2. Закройте Antigravity / Gemini и Pilot, удалите `/Applications/Antigravity Pilot.app`.
  3. Удалите каталоги пользователя (оригиналы не трогаются):

```bash
rm -rf "$HOME/Library/Application Support/Antigravity Pilot" \
       "$HOME/Library/Application Support/Antigravity Proxy" \
       "$HOME/.gemini/config/plugins/antigravity-pilot"
```

> По желанию: при использовании постоянной подписи или пароля SOCKS5 удалите остатки в Связке ключей и проверьте `security list-keychains -d user`.

### Локальные данные и пути

| Путь | Назначение |
| :--- | :--- |
| `~/Library/Application Support/Antigravity Pilot/config.json` | Конфиг (прокси/меню/уведомления/язык/палитра) |
| `~/Library/Application Support/Antigravity Pilot/proxy.env` | Переменные для Launcher (всегда `0600`) |
| `~/Library/Application Support/Antigravity Pilot/usage_cache.json` | Кэш учёта (v5, 24ч и `tool_calls`) |
| `~/Library/Application Support/Antigravity Pilot/custom_pricing.json` | Свои тарифы API (необязательно) |
| `~/Library/Application Support/Antigravity Pilot/Accounts/` | Аккаунты (`0700`): `index.json` / `automation.json` / `unified_template.json` (`0600`) |
| `~/Library/Application Support/Antigravity Pilot/Runtime/` | Изолированные копии (`Antigravity-Pilot.app` / `Gemini-Pilot.app`) |
| `~/Library/Application Support/Antigravity Pilot/Signing/` | Постоянная связка подписи (необязательно) |
| `~/.gemini/config/plugins/antigravity-pilot/` | Плагин MCP Apps и `hooks.json` |

---

## Принцип работы

1. **Изолированная копия**: Hardened Runtime блокирует инъекции, поэтому Pilot оставляет оригиналы нетронутыми и переподписывает копии (для Gemini удаляются ограниченные entitlements + `embedded.provisionprofile`, переподпись `PlugIns/`, `XPCServices/`, `Helpers/` изнутри наружу).
2. **Многоканальный прокси**: Antigravity — `libantigravity_proxy.dylib` (`__DATA,__interpose` + FakeIP `198.18.0.0/15` → SOCKS5), env Go/Node и `--proxy-server` Chromium; Gemini — macOS 14+ `Network.framework` (`nw_privacy_context_add_proxy`) + `HTTPS_PROXY` + POSIX hook (`nw_proxy_config_add_excluded_domain` для `localhost`/`local`/доменов, CIDR через POSIX hook).
3. **Хот-апдейт 0.1 с**: `AntigravityProxyLauncher` читает `proxy.env` (атомарно `0600`) и вызывает `execv()`, смена порта без переподписи, SHA-256 защищает от лишней пересборки.
4. **Мониторинг**: читает `~/.gemini/antigravity/daemon/hub_*.json` через локальный Connect-RPC без прокси.
5. **Учёт и стоимость**: инкрементально сканирует Desktop + `agy` CLI + Gemini CLI по `size + mtime` в `usage_cache.json` v5, расчёт по `pricing-catalog.json` / `custom_pricing.json`.
6. **Плагин и иконки**: MCP Apps (SEP-1865) без JS-инъекций (0 токенов); `hooks.json` фильтрует Subagent/Swarm; иконка Pilot синхронизирует `app.asar` + `ElectronAsarIntegrity`.
7. **Переключение 4 хостов**: атомарно обновляет SQLite Protobuf, `jetski-standalone-oauth-token`, CLI и ACP; AG `≥ 2.40.0` — проверка без чтения секрета + шаблон `0600` + пересоздание с `-A` (на `Desktop ≥ 2.40.0` нужен перезапуск окна); OAuth и квоты идут через прокси Pilot.

---

## Сборка и тестирование

Требуются Xcode Command Line Tools:

```bash
./build.sh                                                                 # Universal инкрементально (build/.cache)
./build.sh --native                                                        # Только текущая архитектура
npm --prefix src/McpAppWeb run typecheck && ./build.sh --build-web --dmg   # Web + DMG + latest.json
./scripts/build_plugin_bundle.sh --build-web                               # Плагин (--sync-branch plugin)
```

- **Флаги**: `--dmg` / `--build-web` / `--native` / `--clean` / `--notes-file <path>` / `--sign-identity <id>` (без `--dmg` берёт `localSelfSigned`).
- **Переменные**: `APP_VERSION` (`0.4.0`), `MIN_MACOS` (`13.0`), `ARCHS` (`"arm64 x86_64"`), `SDKROOT`, `GITHUB_REPO`, `PILOT_CODESIGN_IDENTITY`, `PILOT_CODESIGN_KEYCHAIN`.
- **Выход**: `build/Antigravity Pilot.app`, `*.dmg`, `latest.json`, `AntigravityProxyBuilder`, `antigravity-pilot-mcp`, `libantigravity_proxy.dylib`, `AntigravityProxyLauncher`, `test_client`.
- **Примечание**: `prepare-app-copy.sh` и `launch-antigravity-proxy.sh` — CLI-скрипты только для Antigravity.

```bash
# Дымовые тесты и E2E MCP
"build/Antigravity Pilot.app/Contents/MacOS/AntigravityProxyBuilder" --smoke-test
python3 tests/test_mcp_server.py

# Проверка SOCKS5 ATYP=0x03 (два терминала; есть --auth user:pass; выводит captured login.example.test:443)
./tests/socks5_capture.py 18081
AG_PROXY=socks5://127.0.0.1:18081 AG_PROXY_LOG=1 \
  DYLD_INSERT_LIBRARIES="$PWD/build/libantigravity_proxy.dylib" ./build/test_client login.example.test 443
```

---

## Устранение неполадок

| Симптом | Решение |
| :--- | :--- |
| «Файл повреждён / не проверен» | `xattr -cr "/Applications/Antigravity Pilot.app"` |
| Нет Xcode CLI Tools | `xcode-select --install` |
| «Не SOCKS5» / «Нет сети» | Нужен mixed/SOCKS5 порт (`7890`/`7897`); проверьте доступ к `www.google.com/generate_204` |
| Прокси Gemini не работает | `Network.framework` SOCKS5 требует **macOS 14.0+** |
| Запрос Keychain в AG `≥ 2.40.0` | Нажмите «Всегда разрешать» один раз; далее без запросов |
| Авторотация перезапускает Desktop | `Desktop ≥ 2.40.0` требует перезапуска окна; выберите `IDE / CLI` или выключите |
| Иконка в Dock не сменилась | Закройте Antigravity и выполните `killall Dock` |
| Пустое окно Electron | Нажмите **Полная пересборка** в **Настройках** |
| Оригинал и Pilot не идут вместе | Нажмите **Перезапуск** / **Пересобрать** для переключения |

---

## Ограничения

- Dylib перехватывает только TCP `connect()` (без UDP/QUIC); SOCKS5 поддерживает без авторизации и RFC 1929 (без GSSAPI).
- Процессный SOCKS5 `Network.framework` для Gemini требует macOS 14.0+.
- Хост прокси лучше указывать IP-адресом (`127.0.0.1` / `[::1]`) или `localhost`.
- Суммы расходов — оценка по публичным тарифам API (`custom_pricing.json`), не списания подписки.
- Подпись ad-hoc; для публичного распространения нужны Developer ID и нотаризация.

---

## Благодарности и лицензия

- [OkamiFeng/mac-antigravity-proxy-dylib](https://github.com/OkamiFeng/mac-antigravity-proxy-dylib) — база dylib-инъекции и переподписи.
- [yuaotian/antigravity-proxy](https://github.com/yuaotian/antigravity-proxy) — идея перехвата (DLL на Windows).
- [OpsinTech/AntigravityProxyLauncher](https://github.com/OpsinTech/AntigravityProxyLauncher) — ориентир по прокси и переподписи `Gemini.app`.
- [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager) — форматы аккаунтов, 4 хоста и ACL Keychain.
- [yuhuan-dev/antigravity-usage-monitor](https://github.com/yuhuan-dev/antigravity-usage-monitor) — источник `pricing-catalog.json`.

MIT License. См. [LICENSE](LICENSE).

---

## Контакты

Сотрудничество: [takeshikaneshivo@gmail.com](mailto:takeshikaneshivo@gmail.com)
