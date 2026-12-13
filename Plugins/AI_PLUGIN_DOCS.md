# HomGram Plugin API

Этот документ можно целиком скопировать в ChatGPT / DeepSeek / Claude и попросить написать плагин для HomGram.

## Формат

Плагин — обычный текстовый файл `.hgplugin` или `.js` с JavaScript. Метаданные задаются вызовом:

```js
homgram.register({
    name: "My Plugin",
    version: "1.0",
    author: "your name",
    description: "Что делает плагин"
});
```

## API

### `homgram.register(meta)`

Регистрирует название, версию, автора и описание. Плагин без `register` всё равно загрузится, но в списке будет имя файла.

### `homgram.onCommand(name, callback)`

Регистрирует слэш-команду. Когда пользователь отправляет `/name аргументы`, сообщение не уходит в чат, а вызывается:

```js
homgram.onCommand("ping", function (args, ctx) {
    homgram.toast("Pong");
    homgram.sendMessage("Pong!", 0);
});
```

`args` — строка после команды. `ctx.command` — имя команды, `ctx.arguments` — аргументы.

### `homgram.onOutgoingMessage(callback)`

Вызывается для каждого исходящего текста. Верните строку, чтобы изменить сообщение:

```js
homgram.onOutgoingMessage(function (text) {
    return text.replace(/плохое слово/gi, "***");
});
```

### `homgram.sendMessage(text, delayMs)`

Отправляет текст в текущий открытый чат. Не более 10 сообщений за одну команду. Минимальная задержка — 400 мс, поэтому не пытайтесь отправить 100 сообщений сразу.

### `homgram.toast(text)`

Показывает стандартное всплывающее уведомление Telegram.

### `homgram.storage.get(key)` / `homgram.storage.set(key, value)`

Постоянное хранилище плагина в `UserDefaults`. Значения — строки:

```js
var count = parseInt(homgram.storage.get("count") || "0", 10);
homgram.storage.set("count", String(count + 1));
```

## Правила

1. Не делайте бесконечных циклов и тяжёлых вычислений — JS выполняется в приложении.
2. Не отправляйте больше 10 сообщений за команду.
3. Уважайте `FloodWait`: задержка между сообщениями должна быть не меньше 400 мс.
4. Не пытайтесь читать чужие данные, токены и файлы — API этого не даёт.
5. Для одной команды используйте одно имя в нижнем регистре.

## Пример: погода по команде

```js
homgram.register({
    name: "Ping Tools",
    version: "1.0",
    author: "you",
    description: "Ping и эхо"
});

homgram.onCommand("ping", function (args) {
    homgram.toast("🏓 Pong!");
    homgram.sendMessage("🏓 Pong! " + args, 0);
});

homgram.onCommand("echo", function (args) {
    homgram.sendMessage(args, 0);
});
```

## Установка

1. Сохраните файл с расширением `.hgplugin` или `.js`.
2. В HomGram: Настройки → Плагины → «Импорт».
3. Выберите файл в приложении «Файлы».
4. Включите тумблер плагина.

## Ограничения

- Плагины не имеют доступа к сети, файлам и другим приложениям.
- Плагины не могут читать входящие сообщения.
- `sendMessage` работает только если открыт чат.
- На iOS 26+ доступен Liquid Glass, но он не влияет на API плагинов.
