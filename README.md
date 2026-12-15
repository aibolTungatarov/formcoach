# FormCoach

*AI coach that checks your exercise technique through the camera — on device, in real time.*

FormCoach — iOS-приложение, которое через камеру iPhone видит вашу позу, считает повторения и в реальном времени подсказывает, что не так с техникой (приседания, отжимания, выпады). После подхода ИИ-тренер на устройстве даёт короткий разбор и советы. Видео не покидает телефон.

## Стек

- **iOS 26**, Swift 6 (strict concurrency), SwiftUI
- **AVFoundation** — захват видео с камеры
- **Vision** (`DetectHumanBodyPoseRequest`) — 19 точек скелета в каждом кадре
- **FormEngine** — собственный движок на чистом Swift: геометрия, фильтрация, подсчёт повторений, правила техники
- **Foundation Models** — on-device LLM (Apple Intelligence) для разбора подхода; без него — шаблонный тренер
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
    CoachAI -. FoundationModels .- LLM[(On-device LLM)]
    Persistence -. SwiftData .- Store[(SQLite)]
```

| Модуль | Ответственность |
|---|---|
| `FormEngine` | Типы позы (`PoseFrame`, `Joint`), упражнения, подсчёт повторений, правила техники. Без Apple-фреймворков. |
| `PoseKit` | Камера/видео → Vision → `PoseFrame` (перевод координат, маппинг суставов). |
| `CoachAI` | Разбор подхода: Foundation Models или шаблоны на русском. |
| `Persistence` | SwiftData-модели `WorkoutSession`, `ExerciseSet`, `RepRecord`. |
| `FeatureUI` | Экраны SwiftUI: выбор упражнения, тренировка, итоги, история. |

Подробнее — в [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Как запустить

Нужны macOS с Xcode 26 и Homebrew.

```bash
brew install xcodegen && xcodegen generate && open FormCoach.xcodeproj
```

Камера и Vision работают только на реальном устройстве (iPhone с iOS 26); в симуляторе запускаются UI и тесты. ИИ-тренер на Foundation Models требует устройства с Apple Intelligence — иначе используется шаблонный тренер.

Тесты пакета:

```bash
cd Packages/FormCoachKit
xcodebuild test -scheme FormCoachKit-Package -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Дорожная карта

- [ ] **0. Фундамент** — структура проекта, модули, CI, базовые типы *(в работе)*
- [ ] **1. Камера и скелет** — захват видео, Vision, отрисовка скелета поверх превью
- [ ] **2. Движок техники** — сглаживание, углы суставов, подсчёт повторений, правила для приседа, отжиманий, выпадов
- [ ] **3. Обратная связь** — подсказки на экране, голос и тактильный отклик во время подхода
- [ ] **4. Данные и прогресс (MVP)** — история тренировок в SwiftData, графики прогресса
- [ ] **5. ИИ-тренер** — разбор подхода на Foundation Models, советы и план
- [ ] **6. ML-классификатор** — Core ML-модель для распознавания упражнения и ошибок
- [ ] **7. Экосистема Apple** — HealthKit, Apple Watch, виджеты, Shortcuts
- [ ] **8. Полировка** — дизайн, доступность, локализация, производительность
- [ ] **9. Релиз** — TestFlight, App Store
