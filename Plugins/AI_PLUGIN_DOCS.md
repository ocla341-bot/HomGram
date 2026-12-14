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

Регистрирует название, версию, автора и описание.

### `homgram.onCommand(name, callback)`

Регистрирует слэш-команду. Когда пользователь отправляет `/name аргументы`, сообщение не уходит в чат, а вызывается:

```js
homgram.onCommand("ping", function (args, ctx) {
    homgram.toast("Pong");
    homgram.sendMessage("Pong!", { delayMs: 0 });
});
```

`ctx` содержит `{ command, arguments, chatId, myUserId, replyToMessageId }`.

### `homgram.onOutgoingMessage(callback)`

Вызывается для каждого исходящего текста. Верните строку, чтобы изменить сообщение:

```js
homgram.onOutgoingMessage(function (text) {
    return text.replace(/плохое слово/gi, "***");
});
```

### `homgram.onIncomingMessage(callback)`

Хук на входящие сообщения в открытом чате. Получает объект:

```js
homgram.onIncomingMessage(function (message) {
    // message = { id, text, senderId, senderName, chatId, isOutgoing }
    if (message.text.toLowerCase().indexOf("привет") === 0) {
        homgram.sendMessage("Привет! Автоответчик на связи.", { delayMs: 500 });
    }
});
```

### `homgram.sendMessage(text, options)`

Отправляет текст в текущий открытый чат.

`options` может быть числом задержки в мс или объектом:

```js
homgram.sendMessage("Привет", 0);

homgram.sendMessage("Ответ на сообщение", {
    chatId: 0,                 // 0 или не указывать — текущий чат
    replyToMessageId: 12345,   // опционально
    parseMode: "Markdown",     // Markdown / HTML (обрабатывается плагином)
    delayMs: 600
});
```

Ограничения:
- минимум **400 мс** между сообщениями;
- максимум **15 сообщений** за один запуск команды;
- сообщения отправляются только в текущий открытый чат (или чат, указанный в `chatId`, если он доступен клиенту).

### `homgram.getChatInfo()`

Возвращает информацию о текущем чате:

```js
var info = homgram.getChatInfo();
// { chatId, title, isGroup, isChannel, myUserId }
```

### `homgram.fetch(url, options, callback)`

HTTP GET/POST через `URLSession`:

```js
homgram.fetch("https://api.example.com/weather?city=Moscow", {
    method: "GET",
    headers: { "Accept": "application/json" }
}, function (response) {
    if (response.error) {
        homgram.toast("Ошибка: " + response.error);
        return;
    }
    homgram.toast("HTTP " + response.status);
    homgram.sendMessage(response.body, { delayMs: 0 });
});
```

Разрешены только `http` и `https`.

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
2. Не отправляйте больше 15 сообщений за команду.
3. Уважайте `FloodWait`: задержка между сообщениями должна быть не меньше 400 мс.
4. Не пытайтесь читать чужие данные, токены и файлы — API этого не даёт.
5. Для одной команды используйте одно имя в нижнем регистре.

## Пример: погода по команде

```js
homgram.register({
    name: "Weather",
    version: "1.0",
    author: "you",
    description: "Погода по команде"
});

homgram.onCommand("weather", function (args) {
    if (!args) {
        homgram.sendMessage("Использование: /weather <город>", { delayMs: 0 });
        return;
    }
    homgram.fetch("https://wttr.in/" + encodeURIComponent(args) + "?format=3", {}, function (response) {
        if (response.error) {
            homgram.toast(response.error);
            return;
        }
        homgram.sendMessage(response.body, { delayMs: 0 });
    });
});
```

## Установка

1. Сохраните файл с расширением `.hgplugin` или `.js`.
2. Откройте **Настройки → Плагины**.
3. Зажмите файл в приложении «Файлы» и перетащите его в открытый экран «Плагины» (можно несколько файлов сразу).
4. Включите тумблер плагина.

## Ограничения

- Плагины не имеют доступа к файлам и другим приложениям.
- Плагины не могут читать историю чата — только новые входящие сообщения открытого чата.
- `sendMessage` работает только если открыт чат.
- `fetch` работает только с `http`/`https`.
- На iOS 26+ доступен Liquid Glass, но он не влияет на API плагинов.
