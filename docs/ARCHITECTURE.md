# Архитектура FormCoach

Приложение разделено на модули локального Swift-пакета `Packages/FormCoachKit`. Таргет `App/` содержит только точку входа и ресурсы; вся логика — в пакете. Зависимости направлены к `FormEngine`, который не знает ни о камере, ни о UI.

## Модули

### FormEngine
Чистый Swift без Apple-фреймворков (собирается и тестируется где угодно).
- Типы позы: `Joint` (19 суставов, как в Vision), `Point2D` (нормализованные координаты, начало — **левый верхний угол**), `JointPoint`, `PoseFrame`.
- `Exercise` — поддерживаемые упражнения.
- Сглаживание точек, углы суставов, фазы движения и подсчёт повторений, правила техники и их оценка (этап 2).
- `TechniqueScoring` — оценка техники 0…100 (см. [Оценка техники](#оценка-техники)); `FormIssue.title` — описание ошибки для отчётов, `FormIssue.cue` — короткая голосовая команда.

### PoseKit
Источник поз: камера или видеофайл → Vision → `PoseFrame`.
- `PoseProvider` — протокол: `frames: AsyncStream<PoseFrame>`, `start()`, `stop()`.
- `CameraPoseProvider` — `AVCaptureSession` + `DetectHumanBodyPoseRequest` (этап 1).
- `VideoFilePoseProvider` — прогон записанных видео для настройки и регрессионных тестов правил.
- `PoseCoordinates` — перевод координат Vision (начало внизу слева) в координаты FormEngine (вверху слева), зеркалирование для фронтальной камеры. Не зависит от Vision, покрыт тестами.
- `VisionJointMapping` — соответствие `HumanBodyPoseObservation.JointName` ↔ `FormEngine.Joint`.

### CoachAI
Разбор подхода после его окончания.
- `CoachService.review(set: SetSummaryInput) async throws -> SetReview`.
- `FoundationModelsCoachService` — on-device LLM (`LanguageModelSession`, guided generation через `@Generable`), если модель доступна и поддерживает русский.
- `TemplateCoachService` — детерминированный русский текст без LLM; также фолбэк при ошибке генерации.
- `CoachServiceFactory.make()` выбирает реализацию.

### Persistence
SwiftData: `WorkoutSession` → `ExerciseSet` → `RepRecord` (каскадное удаление). Упражнение и ошибки техники хранятся raw-строками: значения из более новой версии приложения не ломают чтение.
- `PersistenceController` создаёт `ModelContainer` (in-memory — для превью и тестов). Схема версионирована (`SchemaV1`, `WorkoutMigrationPlan`).
- `WorkoutRecorder` — один экземпляр на подход: `record(_ events:)` собирает повторения, `finish(endedAt:duration:)` сохраняет подход. Повторный `finish` возвращает тот же результат; подход без повторений не сохраняется. `duration` — время без пауз; время повторений хранится относительно начала первого повторения.
- **Правило сессии**: подход попадает в сессию последнего сохранённого подхода, если тот закончился меньше чем за 60 минут до начала нового; иначе создаётся новая `WorkoutSession`.
- `WorkoutRepository` отдаёт `Sendable`-копии `WorkoutSetSnapshot` и сохраняет текст тренера (`saveCoachSummary(_:forSet:)`).

### FeatureUI
Экраны SwiftUI и view-модели: выбор упражнения, тренировка с камерой и скелетом, итог подхода, история. Единственный модуль, который знает обо всех остальных.
- `AppRootView` открывает хранилище и кладёт `ModelContainer` в окружение. Если хранилище не открылось, файл не удаляется: пользователь может повторить попытку или продолжить с временным хранилищем в памяти.
- `SetReport` строится из повторений FormEngine (сразу после подхода) или из `WorkoutSetSnapshot` (история). Оценка сохранённого подхода берётся из хранилища, а не пересчитывается.
- `ProgressScreen` читает подходы через `@Query`, поэтому обновляется после сохранения. `ProgressSummary` — чистая функция (подходы, дата, календарь) → 8 последних недель и частые ошибки. Подход относится к календарной неделе, в которую он начался; недельная оценка — среднее оценок подходов, взвешенное по числу повторений. Неделя без тренировок — 0 повторений и разрыв на графике оценки.

## Оценка техники

`TechniqueScoring` — чистая функция: одинаковый вход всегда даёт одинаковую оценку.

- **Повторение**: `100 − сумма штрафов` за каждую различную ошибку, в пределах 0…100.
- **Подход**: среднее оценок повторений, округлённое до целого (половина — вверх). Пустой подход — 0, он не сохраняется.

| `FormSeverity` | Штраф | Ошибки |
|---|---|---|
| `info` | 0 | `bodyNotVisible` — подсказка по установке камеры, не ошибка техники |
| `warning` | 20 | `insufficientDepth`, `torsoTooFarForward`, `hipsTooHigh` |
| `critical` | 35 | `kneesCaveIn`, `hipsSagging` |

Пример: повторения без ошибок и с `kneesCaveIn` + `insufficientDepth` → 100 и 45, подход — 73.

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
