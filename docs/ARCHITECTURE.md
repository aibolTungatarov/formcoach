# Архитектура FormCoach

Приложение разделено на модули локального Swift-пакета `Packages/FormCoachKit`. Таргет `App/` содержит только точку входа и ресурсы; вся логика — в пакете. Зависимости направлены к `FormEngine`, который не знает ни о камере, ни о UI.

## Модули

### FormEngine
Чистый Swift без Apple-фреймворков (собирается и тестируется где угодно).
- Типы позы: `Joint` (19 суставов, как в Vision), `Point2D` (нормализованные координаты, начало — **левый верхний угол**), `JointPoint`, `PoseFrame`.
- `Exercise` — поддерживаемые упражнения.
- Сглаживание точек, углы суставов, фазы движения и подсчёт повторений, правила техники и их оценка (этап 2).

### PoseKit
Источник поз: камера или видеофайл → Vision → `PoseFrame`.
- `PoseProvider` — протокол: `frames: AsyncStream<PoseFrame>`, `start()`, `stop()`.
- `CameraPoseProvider` — `AVCaptureSession` + `DetectHumanBodyPoseRequest` (этап 1).
- `VideoFilePoseProvider` — прогон записанных видео для настройки и регрессионных тестов правил.
- `PoseCoordinates` — перевод координат Vision (начало внизу слева) в координаты FormEngine (вверху слева), зеркалирование для фронтальной камеры. Не зависит от Vision, покрыт тестами.
- `VisionJointMapping` — соответствие `HumanBodyPoseObservation.JointName` ↔ `FormEngine.Joint`.

### CoachAI
Разбор подхода, чат с тренером и план на неделю. Не зависит от хранилища и UI.

- **Доступ к модели** — протокол `CoachLanguageModel` (`status`, разбор, план, сессия чата). `FoundationModelsCoachModel` работает с Apple Foundation Models (`@Generable`, `streamResponse`, `Tool`), в тестах подставляется сценарная модель. `status` проверяется перед каждым запросом: `ready`, `unavailable` или `unsupportedLanguage` (`SystemLanguageModel.supportsLocale` для русского). В симуляторе iOS 26.2 русского в списке языков модели нет, поэтому там работает встроенный вариант.
- **Разбор подхода** — `CoachService`: `review(set:)` и `reviewStream(set:)`, который отдаёт растущий `SetReview` и последним — итоговый (`isFinal`). `FoundationModelsCoachService` пишет моделью, `TemplateCoachService` — детерминированно по шаблону. `CoachServiceFactory.make()` выбирает реализацию.
- **История** — протокол `WorkoutHistoryProviding` и значения `WorkoutHistoryEntry`. Модель читает её через инструмент `getWorkoutHistory`, встроенные ответы и план — напрямую.
- **План** — `CoachPlanService` → `WeeklyPlan`. Черновик модели проходит `WeeklyPlanValidator`: только поддерживаемые упражнения, подходы, повторения и число дней в пределах уровня; дни недели и примечание о безопасности назначает приложение. Иначе план строит `TemplatePlanGenerator` по цели, уровню и истории.
- **Чат** — актор `CoachConversation`. Сессия изымается на время запроса и возвращается только после успеха, поэтому в одной сессии не бывает двух запросов сразу, а отменённая не используется повторно. Когда контекст почти заполнен, создаётся новая сессия с последними репликами; при переполнении запрос один раз повторяется в пустой сессии. Без модели отвечает `TemplateChatResponder`: темы определяет `CoachTopic` по основам слов, незнакомый вопрос честно признаётся незнакомым.

Правила для всех трёх частей:
- любая ошибка модели (недоступна, язык, guardrail, переполнение) заканчивается встроенным вариантом, отмена — `CancellationError` (поток при отмене потребителя завершается без итогового значения);
- `SetReview.Source` указывает происхождение текста, и UI его показывает: шаблон не выдаётся за ИИ;
- на вопрос о боли всегда отвечает приложение, а не модель: прекратить упражнение и обратиться к врачу.

### Persistence
SwiftData: `WorkoutSession` → `ExerciseSet` → `RepRecord` (каскадное удаление). Ошибки техники хранятся как raw-значения строками, чтобы хранилище не зависело от набора правил. `PersistenceController.makeContainer(inMemory:)` создаёт `ModelContainer` (in-memory — для превью и тестов).

### FeatureUI
Экраны SwiftUI и view-модели: выбор упражнения, тренировка с камерой и скелетом, итог подхода, история. Единственный модуль, который знает обо всех остальных.

Тренер: `CoachReviewCard` (разбор подхода; готовый текст отдаёт через `onReview`), `CoachChatView`, `WeeklyPlanView`. История передаётся через `@Environment(\.workoutHistory)`; по умолчанию она пустая, реальное хранилище подключается в корне приложения.

## Поток данных

### В каждом кадре (реальное время, ~30 fps)

```mermaid
sequenceDiagram
    participant Cam as Камера (AVFoundation)
    participant PK as PoseKit
    participant FE as FormEngine
    participant UI as FeatureUI
    Cam->>PK: CMSampleBuffer
    PK->>PK: DetectHumanBodyPoseRequest (Vision)
    PK->>PK: координаты → top-left, маппинг суставов
    PK->>FE: PoseFrame (AsyncStream)
    FE->>FE: сглаживание → углы → фаза → повторения → правила
    FE->>UI: состояние: счёт, фаза, текущие ошибки
    UI->>UI: скелет поверх превью, подсказка, звук/хаптик
```

1. **Камера → PoseKit.** `AVCaptureVideoDataOutput` отдаёт кадры; лишние кадры отбрасываются, пока Vision занят (в полёте не больше одного запроса).
2. **PoseKit.** Vision возвращает наблюдения; берётся самый уверенный человек, точки переводятся в систему FormEngine, точки с нулевой уверенностью отбрасываются. В поток уходит только самый свежий кадр (`bufferingNewest(1)`).
3. **FormEngine.** Чистая функция от последовательности кадров: фильтр, углы суставов, конечный автомат фаз, подсчёт повторений, проверка правил техники для текущего упражнения.
4. **Обратная связь.** FeatureUI показывает скелет, счётчик и самую важную ошибку; подсказки ограничены по частоте, чтобы не отвлекать.

### После подхода

```mermaid
flowchart LR
    FE[FormEngine: итог подхода] --> P[Persistence: ExerciseSet + RepRecord]
    FE --> I[SetSummaryInput]
    I --> C[CoachAI: review]
    C --> R[SetReview]
    R --> UI[FeatureUI: экран итогов]
    R --> P
```

1. FormEngine формирует итог: число повторений, оценка, ошибки по повторениям.
2. **Persistence** сохраняет `ExerciseSet` и `RepRecord` в текущую `WorkoutSession`.
3. **CoachAI** получает `SetSummaryInput` (упражнение, повторения, ошибки строками, оценка) и возвращает `SetReview`; текст разбора сохраняется в `ExerciseSet.coachSummary`.

## Принципы

- **Всё на устройстве**: видео и поза не покидают телефон, LLM — on-device.
- **Тестируемость**: логика техники — в `FormEngine` без зависимостей; Vision-специфичный код минимален и изолирован в `#if canImport(Vision)`.
- **Swift 6 strict concurrency**: провайдеры поз — акторы, данные между модулями — `Sendable`-значения.
- **Graceful degradation**: нет Apple Intelligence — шаблонный тренер; нет камеры (симулятор) — понятная ошибка `PoseProviderError`.
