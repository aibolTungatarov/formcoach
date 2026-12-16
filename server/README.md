# Сервер ИИ-тренера

Cloudflare Worker между приложением FormCoach и Anthropic API. Нужен, чтобы ключ API никогда не попадал в приложение: из установленного приложения его можно достать.

Промпты хранятся здесь, а приложение присылает только факты (упражнение, повторения, оценка, ошибки, сводка истории, вопрос). Поэтому даже с чужим токеном сервер отвечает только как тренер.

## API

Все запросы — `POST` с JSON и заголовком `X-App-Token`. Точные схемы — в [`src/schemas.ts`](src/schemas.ts).

| Путь | Запрос | Ответ |
|---|---|---|
| `/v1/review` | `exercise`, `reps`, `score`, `issues[{title,count}]` | `summary`, `tips[]`, `encouragement` |
| `/v1/plan` | `profile`, `history`, `limits` | `days[{focus, exercises[{exercise,sets,reps}]}]` |
| `/v1/chat` | `profile`, `history`, `messages[]` | поток SSE: `delta {"text"}` …, затем `done {}` или `error {"code"}` |

Все три запроса принимают необязательное поле `language` (`ru` по умолчанию или `en`): на этом языке ответит модель.

Ошибка — это `{"error":{"code":"…"}}`; коды перечислены в [`src/errors.ts`](src/errors.ts).

Разбор и план используют структурированный вывод (JSON Schema), и сервер ещё раз проверяет ответ. Если модель отклонила запрос, API может сам повторить его на запасной модели (`fallbacks: "default"`).

## Защита

- `X-App-Token` сравнивается с секретом `APP_TOKEN`. Пока секреты не заданы, сервер закрыт.
- Не больше 20 запросов в минуту с одного IP-адреса. Счётчик у каждого дата-центра Cloudflare свой, так что это тормоз, а не точная квота.
- Тело запроса до 64 КБ, длина каждого поля ограничена, длина ответа модели тоже.
- В журнал попадают только коды ошибок, без текста вопросов и ответов.

**Чего это не даёт.** `APP_TOKEN` лежит внутри приложения, и его можно извлечь. Расходы по-настоящему ограничивает только лимит в Anthropic Console — поставьте его до запуска. Для публичного релиза стоит добавить App Attest.

## Локально, без ключа и расходов

```bash
npm install
npm test
```

В двух терминалах: заглушка Anthropic API с готовыми ответами и сам Worker.

```bash
npm run mock
```

```bash
npm run dev:mock
```

В `Config/Coach.xcconfig` приложения: `COACH_BASE_URL = http:/$()/localhost:8787`, `COACH_APP_TOKEN = local-dev`. Адрес `localhost` работает в симуляторе, но не на iPhone.

Чтобы локальный Worker ходил в настоящий API, скопируйте `.dev.vars.example` в `.dev.vars`, впишите ключ и запустите `npm run dev`. Эти запросы платные.

## Публикация

Понадобятся аккаунт Cloudflare и ключ из [Anthropic Console](https://platform.claude.com/).

1. Войти в Cloudflare:

   ```bash
   npx wrangler login
   ```

2. Опубликовать. В конце команда напечатает адрес `https://formcoach-coach.….workers.dev`. Без секретов сервер на всё отвечает ошибкой `misconfigured`.

   ```bash
   npm run deploy
   ```

3. Задать ключ Anthropic (команда спросит значение):

   ```bash
   npx wrangler secret put ANTHROPIC_API_KEY
   ```

4. Придумать токен приложения, например так, и задать его:

   ```bash
   openssl rand -hex 32
   ```

   ```bash
   npx wrangler secret put APP_TOKEN
   ```

5. Вписать адрес и тот же токен в `Config/Coach.xcconfig` (образец — `Config/Coach.example.xcconfig`) и пересобрать приложение.

Модель задаёт переменная `MODEL` в `wrangler.jsonc`, после изменения нужна повторная публикация.
