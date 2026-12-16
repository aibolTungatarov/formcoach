# FormCoach

*AI coach that checks your exercise technique through the camera in real time.*

FormCoach — iOS-приложение, которое через камеру iPhone видит вашу позу, считает повторения и в реальном времени подсказывает, что не так с техникой (приседания, отжимания, выпады). После подхода ИИ-тренер даёт короткий разбор и советы, отвечает на вопросы и составляет план на неделю. Видео не покидает телефон: техника проверяется на устройстве, а ИИ-тренер получает только итоги подходов.

<p><img src="docs/images/workout.png" width="19%" alt="Выбор упражнения"> <img src="docs/images/set.png" width="19%" alt="Подход: скелет и счётчик повторений"> <img src="docs/images/report.png" width="19%" alt="Итоги подхода"> <img src="docs/images/progress.png" width="19%" alt="Прогресс"> <img src="docs/images/coach.png" width="19%" alt="Тренер"></p>

Снимки сделаны в симуляторе: камеры там нет, поэтому подход выполняет демо-спортсмен.

## Стек

- **iOS 26**, Swift 6 (strict concurrency), SwiftUI
- **AVFoundation** — захват видео с камеры
- **Vision** (`DetectHumanBodyPoseRequest`) — 19 точек скелета в каждом кадре
- **FormEngine** — собственный движок на чистом Swift: геометрия, фильтрация, подсчёт повторений, правила техники
- **Core ML, Create ML** — определение упражнения по трём секундам движения; обучение воспроизводится одной командой
- **ИИ-тренер** — сервер на Cloudflare Workers (TypeScript) перед Anthropic API: структурированный вывод для разбора и плана, потоковый чат (SSE); без сети — встроенные подсказки
- **SwiftData** — история тренировок, подходов и повторений
- **HealthKit, ActivityKit, WidgetKit, App Intents, WatchConnectivity** — «Здоровье», Live Activity и Dynamic Island, виджеты, Siri и «Быстрые команды», приложение для Apple Watch
- **XcodeGen** — проект генерируется из `project.yml`; **GitHub Actions** — CI на `macos-26`
- Тесты — **Swift Testing**
- Интерфейс, голос и ИИ-тренер — на русском и английском

## Модули

Код приложения живёт в локальном Swift-пакете `Packages/FormCoachKit`; таргет `App/` — только точка входа и App Intents. `Widgets/` — виджеты и Live Activity, `Watch/` — приложение для часов.

```mermaid
graph TD
    App[FormCoach app] --> FeatureUI
    FeatureUI --> PoseKit
    FeatureUI --> FormEngine
    FeatureUI --> ExerciseML
    FeatureUI --> CoachAI
    FeatureUI --> Persistence
    FeatureUI --> Ecosystem
    Ecosystem --> Persistence
    Ecosystem --> WorkoutLink
    Widgets[Widgets extension] --> Persistence
    Widgets --> WorkoutLink
    Watch[Watch app] --> WorkoutLink
    WorkoutLink --> FormEngine
    PoseKit --> FormEngine
    ExerciseML --> FormEngine
    Trainer[Tools/ExerciseTrainer] -. Create ML .-> ExerciseML
    CoachAI --> FormEngine
    Persistence --> FormEngine
    PoseKit -. AVFoundation + Vision .- Camera[(Камера)]
    CoachAI -- HTTPS / SSE --> Proxy[server: Cloudflare Worker]
    Proxy --> LLM[(Anthropic API)]
    Persistence -. SwiftData .- Store[(SQLite)]
```

| Модуль | Ответственность |
|---|---|
| `FormEngine` | Типы позы (`PoseFrame`, `Joint`), упражнения, подсчёт повторений, правила техники. Без Apple-фреймворков. |
| `PoseKit` | Камера/видео → Vision → `PoseFrame` (перевод координат, маппинг суставов). |
| `ExerciseML` | Определяет упражнение по движению: признаки окна поз, модель Core ML, автовыбор с порогом уверенности. |
| `CoachAI` | Разбор подхода, чат и план: клиент сервера ИИ-тренера и встроенные ответы. |
| `Persistence` | SwiftData-модели `WorkoutSession`, `ExerciseSet`, `RepRecord`. |
| `WorkoutLink` | Состояние текущего подхода — общее для приложения, Live Activity и часов. |
| `Ecosystem` | «Здоровье», Live Activity, связь с часами, ответ для Siri. |
| `FeatureUI` | Экраны SwiftUI: выбор упражнения, тренировка, итоги, история. |

Подробнее — в [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Распознавание упражнения

Экран «Определить упражнение» узнаёт приседания, отжимания и выпады по движению и сам открывает тренировку; выбрать вручную можно в любой момент. Модель обучена **только на синтетических позах**. На отложенных синтетических спортсменах точность по окнам — 99,8%, с плохими углами камеры и шумным детектором — 95,7%, на движениях, которых не было в обучении, — 92,3%. **Точность на реальных людях пока неизвестна.** Данные, матрица ошибок, ограничения и переобучение — в [docs/ML.md](docs/ML.md).

## Как запустить

Нужны macOS с Xcode 26 и Homebrew.

```bash
brew install xcodegen && xcodegen generate && open FormCoach.xcodeproj
```

Камера и Vision работают только на реальном устройстве (iPhone с iOS 26); в симуляторе запускаются UI и тесты.

Без настройки ИИ-тренер выключен, и приложение показывает встроенные подсказки. Чтобы включить его, нужен запущенный сервер — локальный с заглушкой или опубликованный, см. [server/README.md](server/README.md). Затем:

```bash
cp Config/Coach.example.xcconfig Config/Coach.xcconfig
```

Впишите туда адрес и токен сервера. Файл в `.gitignore`; ключ Anthropic в нём не нужен и быть не должен.

Тесты пакета:

```bash
cd Packages/FormCoachKit
xcodebuild test -scheme FormCoachKit-Package -destination 'platform=iOS Simulator,name=iPhone 17'
```

### Виджеты, «Здоровье» и Apple Watch

Сборка без подписи работает, но без App Group виджеты не видят историю, а «Здоровье» недоступно. Для iPhone выберите команду в Xcode (Signing & Capabilities) для таргетов `FormCoach`, `FormCoachWidgets` и `FormCoachWatch`. Нужны возможности:

| Таргет | App Groups (`group.dev.aibol.formcoach`) | HealthKit |
|---|---|---|
| `FormCoach` | ✓ | ✓ |
| `FormCoachWidgets` | ✓ | |
| `FormCoachWatch` | | ✓ |

В симуляторе достаточно локальной подписи без аккаунта: добавьте к `xcodebuild` параметры `CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=`.

Приложение для часов по умолчанию не встроено в приложение iPhone: без установленной платформы watchOS Xcode отказывается собирать такую схему. Установите watchOS в Xcode → Settings → Components и создайте проект так:

```bash
xcodegen generate --spec project-watch.yml
```

Проверить код часов без платформы:

```bash
scripts/check-watch.sh
```

Главный сценарий на русском и английском (UI-тесты):

```bash
xcodebuild test -project FormCoach.xcodeproj -scheme FormCoach -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGN_IDENTITY=-
```

Тесты сервера:

```bash
cd server && npm install && npm test
```

### Языки и иконка

Исходный язык — русский, переводы лежат в `Localization/*.xcstrings`. После сборки можно проверить, что переведена каждая строка:

```bash
scripts/check-localization.py DerivedData
```

Иконку рисует скрипт `swift scripts/make-icon.swift`.

## Дорожная карта

- [x] **0. Фундамент** — структура проекта, модули, CI, базовые типы
- [x] **1. Камера и скелет** — захват видео, Vision, отрисовка скелета поверх превью
- [x] **2. Движок техники** — сглаживание, углы суставов, подсчёт повторений, правила для приседа, отжиманий, выпадов
- [x] **3. Обратная связь** — автостарт с отсчётом, голосовые подсказки, вибрация и таймер отдыха
- [x] **4. Данные и прогресс (MVP)** — история тренировок в SwiftData, графики прогресса
- [x] **5. ИИ-тренер** — облачный LLM через свой сервер: разбор подхода, чат и план
- [x] **6. ML-классификатор** — Core ML-модель определяет упражнение по движению *(обучена на синтетике, нужна проверка на реальных видео)*
- [x] **7. Экосистема Apple** — HealthKit, Live Activity, виджеты, Shortcuts; приложение для Apple Watch написано, но на часах ещё не запускалось
- [x] **8. Полировка** — английский язык, крупный шрифт и VoiceOver, иконка, замер скорости анализа
- [ ] **9. Релиз** — TestFlight, App Store
