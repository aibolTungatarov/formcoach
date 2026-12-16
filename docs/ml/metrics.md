<!-- Written by Tools/ExerciseTrainer; do not edit. -->

Trained on synthetic poses only: 43200 windows; 14400 validation windows.

### Synthetic test: held-out subjects

200 subjects, 14400 windows, accuracy **99.8%**.

| actual \ predicted | squat | pushUp | lunge | other | recall |
|---|---:|---:|---:|---:|---:|
| **squat** | 2394 | 0 | 6 | 0 | 99.8% |
| **pushUp** | 0 | 2394 | 0 | 6 | 99.8% |
| **lunge** | 1 | 0 | 2388 | 11 | 99.5% |
| **other** | 1 | 4 | 1 | 7194 | 99.9% |
| precision | 99.9% | 99.8% | 99.7% | 99.8% | |

Automatic selection (confidence threshold and agreement as in the app), per recording:

| recording | selected correctly | selected wrongly | nothing selected |
|---|---:|---:|---:|
| **squat** | 398 | 0 | 2 |
| **pushUp** | 400 | 0 | 0 |
| **lunge** | 399 | 0 | 1 |
| **other** | – | 0 | 1200 |

### Synthetic hard test: held-out subjects, bad camera angles and a noisy detector

200 subjects, 14400 windows, accuracy **95.7%**.

| actual \ predicted | squat | pushUp | lunge | other | recall |
|---|---:|---:|---:|---:|---:|
| **squat** | 2232 | 0 | 84 | 84 | 93.0% |
| **pushUp** | 3 | 2329 | 1 | 67 | 97.0% |
| **lunge** | 83 | 0 | 2225 | 92 | 92.7% |
| **other** | 51 | 103 | 54 | 6992 | 97.1% |
| precision | 94.2% | 95.8% | 94.1% | 96.6% | |

Automatic selection (confidence threshold and agreement as in the app), per recording:

| recording | selected correctly | selected wrongly | nothing selected |
|---|---:|---:|---:|
| **squat** | 368 | 5 | 27 |
| **pushUp** | 387 | 0 | 13 |
| **lunge** | 352 | 4 | 44 |
| **other** | – | 14 | 1186 |

Most frequent wrong selections: plank → pushUp (5), squat → lunge (5), gettingDown → pushUp (3), steppingLunge → squat (3), sitting → squat (2), splitStance → lunge (2).

### Synthetic test of unseen movements: kinds that never occur in training

200 subjects, 4800 windows, accuracy **92.3%**.

| actual \ predicted | squat | pushUp | lunge | other | recall |
|---|---:|---:|---:|---:|---:|
| **squat** | 0 | 0 | 0 | 0 | – |
| **pushUp** | 0 | 0 | 0 | 0 | – |
| **lunge** | 0 | 0 | 0 | 0 | – |
| **other** | 225 | 0 | 143 | 4432 | 92.3% |
| precision | 0.0% | – | 0.0% | 100.0% | |

Automatic selection (confidence threshold and agreement as in the app), per recording:

| recording | selected correctly | selected wrongly | nothing selected |
|---|---:|---:|---:|
| **other** | – | 21 | 779 |

Most frequent wrong selections: sideLunge → squat (11), sideLunge → lunge (10).
