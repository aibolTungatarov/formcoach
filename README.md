# FormCoach

*AI coach that checks your exercise technique through the camera in real time.*

FormCoach — iOS-приложение, которое через камеру iPhone видит вашу позу, считает повторения и в реальном времени подсказывает, что не так с техникой (приседания, отжимания, выпады). После подхода ИИ-тренер даёт короткий разбор и советы, отвечает на вопросы и составляет план на неделю. Видео не покидает телефон: техника проверяется на устройстве, а ИИ-тренер получает только итоги подходов.

## Стек

- **iOS 26**, Swift 6 (strict concurrency), SwiftUI
- **AVFoundation** — захват видео с камеры
- **Vision** (`DetectHumanBodyPoseRequest`) — 19 точек скелета в каждом кадре
- **FormEngine** — собственный движок на чистом Swift: геометрия, фильтрация, подсчёт повторений, правила техники
- **ИИ-тренер** — сервер на Cloudflare Workers (TypeScript) перед Anthropic API: структурированный вывод для разбора и плана, потоковый чат (SSE); без сети — встроенные подсказки
- **SwiftData** — история тренировок, подходов и повторений
- **XcodeGen** — проект генерируется из `project.yml`; **GitHub Actions** — CI на `macos-26`
- Тесты — **Swift Testing**

## Модули

Код приложения живёт в локальном Swift-пакете `Packages/FormCoachKit`; таргет `App/` — только точка входа.

```mermaid
graph TD
    App[FormCoach app] --> FeatureUI
    FeatureUI --> PoseKit
    FeatureUI --> FormEngine
    FeatureUI --> CoachAI
    FeatureUI --> Persistence
    PoseKit --> FormEngine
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
| `CoachAI` | Разбор подхода, чат и план: клиент сервера ИИ-тренера и встроенные ответы на русском. |
| `Persistence` | SwiftData-модели `WorkoutSession`, `ExerciseSet`, `RepRecord`. |
| `FeatureUI` | Экраны SwiftUI: выбор упражнения, тренировка, итоги, история. |

Подробнее — в [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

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

Тесты сервера:

```bash
cd server && npm install && npm test
```

## Дорожная карта

- [ ] **0. Фундамент** — структура проекта, модули, CI, базовые типы *(в работе)*
- [ ] **1. Камера и скелет** — захват видео, Vision, отрисовка скелета поверх превью
- [ ] **2. Движок техники** — сглаживание, углы суставов, подсчёт повторений, правила для приседа, отжиманий, выпадов
- [x] **3. Обратная связь** — автостарт с отсчётом, голосовые подсказки, вибрация и таймер отдыха
- [ ] **4. Данные и прогресс (MVP)** — история тренировок в SwiftData, графики прогресса
- [ ] **5. ИИ-тренер** — облачный LLM через свой сервер: разбор подхода, чат и план
- [ ] **6. ML-классификатор** — Core ML-модель для распознавания упражнения и ошибок
- [ ] **7. Экосистема Apple** — HealthKit, Apple Watch, виджеты, Shortcuts
- [ ] **8. Полировка** — дизайн, доступность, локализация, производительность
- [ ] **9. Релиз** — TestFlight, App Store
