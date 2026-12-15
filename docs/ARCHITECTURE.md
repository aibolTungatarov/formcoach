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
- `PoseProvider` — протокол: `frames: AsyncStream<PoseFrame>`, `imageAspectRatio`, `start()`, `stop()`. Кадр, на котором никого нет, приходит без суставов — так анализаторы узнают, что человек вышел из кадра.
- `CameraPoseProvider` — `AVCaptureSession` + `DetectHumanBodyPoseRequest` на собственной последовательной очереди: переключение камер, поворот устройства, прерывания (`states`), снижение частоты распознавания при нагреве.
- `VideoFilePoseProvider` — прогон записанных видео (`AVAssetReader`) для настройки и регрессионных тестов правил: в реальном времени или с максимальной скоростью.
- `PoseCoordinates` — перевод координат Vision (начало внизу слева) в координаты FormEngine (вверху слева), зеркалирование для фронтальной камеры. Не зависит от Vision, покрыт тестами.
- `VisionJointMapping` — соответствие `HumanBodyPoseObservation.JointName` ↔ `FormEngine.Joint`.

### CoachAI
Разбор подхода после его окончания.
- `CoachService.review(set: SetSummaryInput) async throws -> SetReview`.
- `FoundationModelsCoachService` — on-device LLM (`LanguageModelSession`, guided generation через `@Generable`), если модель доступна и поддерживает русский.
- `TemplateCoachService` — детерминированный русский текст без LLM; также фолбэк при ошибке генерации.
- `CoachServiceFactory.make()` выбирает реализацию.

### Persistence
SwiftData: `WorkoutSession` → `ExerciseSet` → `RepRecord` (каскадное удаление). Ошибки техники хранятся как raw-значения строками, чтобы хранилище не зависело от набора правил. `PersistenceController.makeContainer(inMemory:)` создаёт `ModelContainer` (in-memory — для превью и тестов).

### FeatureUI
Экраны SwiftUI и view-модели: выбор упражнения, тренировка с камерой и скелетом, итог подхода, история. Единственный модуль, который знает обо всех остальных.
- `LiveWorkoutSession` — один подход: поза из любого `PoseProvider` → `PoseSmoother` → анализатор упражнения → счётчик, время, подсказка. События анализатора доступны через `onEvents`, готовые повторения — через `completedReps`.
- `CameraPreview` и `SkeletonOverlay` занимают одну область; `OverlayMapping` переводит точки позы в координаты экрана так же, как превью (aspect fill). Зеркалирование для фронтальной камеры выполняется один раз — в PoseKit.
- `DemoPoseProvider` — синтетический спортсмен для симулятора; проходит через те же анализаторы.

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
2. **PoseKit.** Vision возвращает наблюдения; берётся самый уверенный человек, точки переводятся в систему FormEngine, точки с нулевой уверенностью отбрасываются. Кадр поворачивается заранее, так что координаты совпадают с превью. В поток уходит только самый свежий кадр (`bufferingNewest(1)`).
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
- **Graceful degradation**: нет Apple Intelligence — шаблонный тренер; нет камеры (симулятор) — демо-режим; доступ к камере запрещён — объяснение и кнопка «Открыть Настройки».
