import { z } from "zod";

const exercise = z.enum(["squat", "pushUp", "lunge"]);

/** The language of the app. Builds that don't send it are Russian. */
const language = z.enum(["ru", "en"]).default("ru");
export type Language = z.infer<typeof language>;

const profile = z.object({
  goal: z.enum(["technique", "strength", "fitness"]),
  level: z.enum(["beginner", "intermediate", "advanced"]),
});

/** Facts computed by the app, as text. Sent instead of raw workout records. */
const history = z.string().max(6_000);

const range = z
  .object({ min: z.int().min(1).max(100), max: z.int().min(1).max(100) })
  .refine((r) => r.min <= r.max);

// MARK: Requests

export const ReviewRequest = z.object({
  language,
  exercise,
  reps: z.int().min(1).max(1_000),
  score: z.int().min(0).max(100),
  issues: z
    .array(z.object({ title: z.string().min(1).max(200), count: z.int().min(1).max(10_000) }))
    .max(20),
});
export type ReviewRequest = z.infer<typeof ReviewRequest>;

export const PlanRequest = z.object({
  language,
  profile,
  history,
  limits: z.object({ days: range, sets: range, reps: range }),
});
export type PlanRequest = z.infer<typeof PlanRequest>;

export const ChatRequest = z.object({
  language,
  profile,
  history,
  messages: z
    .array(z.object({ role: z.enum(["user", "assistant"]), content: z.string().min(1).max(4_000) }))
    .min(1)
    .max(13)
    // Starts and ends with the user, with strictly alternating roles.
    .refine((list) => list.length % 2 === 1 && list.every((m, i) => m.role === (i % 2 ? "assistant" : "user"))),
});
export type ChatRequest = z.infer<typeof ChatRequest>;

// MARK: Model output

// Counts and ranges are stated in words: the app enforces them anyway, and one extra tip
// is not a reason to reject the whole answer.

export const Review = z.object({
  summary: z.string().describe("Одно-два предложения: как прошёл подход, с учётом повторений и оценки техники."),
  tips: z
    .array(z.string())
    .describe("От одного до трёх коротких конкретных советов на следующий подход, самый важный первым."),
  encouragement: z.string().describe("Короткая ободряющая фраза, не длиннее десяти слов."),
});

export const Plan = z.object({
  days: z
    .array(
      z.object({
        focus: z.string().describe("На что обратить внимание в этот день: одна короткая фраза."),
        exercises: z
          .array(
            z.object({
              exercise: exercise.describe("squat — приседания, pushUp — отжимания, lunge — выпады."),
              sets: z.int().describe("Число подходов."),
              reps: z.int().describe("Число повторений в подходе."),
            }),
          )
          .describe("От одного до трёх упражнений без повторов."),
      }),
    )
    .describe("Тренировочные дни недели по порядку, без дней отдыха."),
});
