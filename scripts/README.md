# Codemagic build

Временный CI для HomGram: GitHub Actions остаётся в `.github/workflows/build-ipa.yml` как резерв.

## 1. Подготовка Codemagic

1. Зайди в Codemagic и добавь репозиторий `HomGram` (нужен доступ к GitHub).
2. Открой приложение → **Environment variables** и добавь две secure-переменные с **точными** именами:
   - `TELEGRAM_API_ID`
   - `TELEGRAM_API_HASH`

   Обе переменные должны быть добавлены в **Codemagic UI → Environment variables** и помечены как **secure**; имена должны совпадать ровно (`TELEGRAM_API_ID`, `TELEGRAM_API_HASH`), иначе шаг `Inject Telegram API credentials` получит пустые значения.

   Значения бери из `build-system/telegram-analytics-configuration.json` (личные ключи API Telegram). В YAML они не записываются.

3. Убедись, что машина `mac_mini_m2` доступна и на образе есть **Xcode 16.4**. Workflow выбирает его через `xcode: 16.4`; ручной `xcode-select` не используется, шаг только показывает версию Xcode/SDK.

`max_build_duration` выставлен в **240 минут**. На бесплатном тарифе Codemagic может ограничить длительность сборки (обычно 120 минут); если лимит ниже — уменьши `max_build_duration`, но тогда первая сборка без прогретого Bazel-кэша может не успеть.

## 2. app_id и workflow_id

`app_id` — идентификатор приложения в Codemagic:

1. Открой **User settings → Integrations → Codemagic API**, создай токен.
2. Получи список приложений:

```bash
curl -H "x-auth-token: $CODEMAGIC_TOKEN" https://api.codemagic.io/apps
```

3. Скопируй `_id` нужного приложения в `scripts/codemagic_config.json`:

```json
{
  "app_id": "ВАШ_APP_ID",
  "workflow_id": "homgram-ipa",
  "branch": "main"
}
```

Файл `scripts/codemagic_config.json` в `.gitignore`; в репозиторий попадает только `codemagic_config.example.json`.

`workflow_id` — `homgram-ipa` (имя workflow в `codemagic.yaml`).

## 3. Переменные окружения в Windows

Токен:

```powershell
setx CODEMAGIC_TOKEN "ВАШ_ТОКЕН"
```

Опционально переопределить app_id/workflow/branch:

```powershell
setx CODEMAGIC_APP_ID "ВАШ_APP_ID"
setx CODEMAGIC_WORKFLOW_ID "homgram-ipa"
setx CODEMAGIC_BRANCH "main"
```

`setx` не меняет текущую PowerShell-сессию — закрой и открой терминал заново (или задай `$env:CODEMAGIC_TOKEN` только для текущей сессии).

## 4. Запуск

Из корня `Telegram-iOS`:

```powershell
python scripts/codemagic_build.py
```

Скрипт:

1. `POST https://api.codemagic.io/builds` с `app_id`, `workflow_id`, `branch`;
2. печатает `build_id`;
3. опрашивает `GET /builds/{buildId}` раз в 20 секунд;
4. при успехе скачивает артефакты в `scripts/artifacts/<buildId>/`.

Полезные опции:

```powershell
python scripts/codemagic_build.py --config scripts\codemagic_config.json
python scripts/codemagic_build.py --no-wait
python scripts/codemagic_build.py --timeout 7200
```

Остановить локальный скрипт можно `Ctrl+C`; сама сборка в Codemagic при этом продолжится.

## 5. Безопасность

- `CODEMAGIC_TOKEN`, `TELEGRAM_API_ID`, `TELEGRAM_API_HASH` не коммить.
- `scripts/codemagic_config.json` и `scripts/artifacts/` в `.gitignore`.
- Токен в комментарии `codemagic_build.py` — только напоминание о переменной, не рабочий секрет.
