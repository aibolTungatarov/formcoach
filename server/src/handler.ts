import type Anthropic from "@anthropic-ai/sdk";
import { z } from "zod";
import { Coach } from "./coach";
import { CoachError, toCoachError } from "./errors";
import { ChatRequest, PlanRequest, ReviewRequest } from "./schemas";

export interface Env {
  ANTHROPIC_API_KEY: string;
  APP_TOKEN: string;
  MODEL?: string;
  /** Only for local development against `dev/mock-anthropic.mjs`. */
  ANTHROPIC_BASE_URL?: string;
  RATE_LIMITER?: { limit(options: { key: string }): Promise<{ success: boolean }> };
}

const defaultModel = "claude-sonnet-5-5";
export const maxBodyBytes = 64 * 1024;

export async function handle(
  request: Request,
  env: Env,
  clientFor: (env: Env) => Anthropic,
): Promise<Response> {
  try {
    const { pathname } = new URL(request.url);
    if (!["/v1/review", "/v1/plan", "/v1/chat"].includes(pathname)) throw new CoachError("not_found");
    if (request.method !== "POST") throw new CoachError("method_not_allowed");
    // First, so that guessing the token is limited too.
    await limitRate(request, env);
    await authorize(request, env);

    const body = await readJSON(request);
    const coach = new Coach(clientFor(env), env.MODEL || defaultModel);
    switch (pathname) {
      case "/v1/review":
        return Response.json(await coach.review(validate(ReviewRequest, body)));
      case "/v1/plan":
        return Response.json(await coach.plan(validate(PlanRequest, body)));
      default:
        return chatResponse(coach, validate(ChatRequest, body));
    }
  } catch (error) {
    const failure = toCoachError(error);
    log(failure);
    return Response.json({ error: { code: failure.code } }, { status: failure.status });
  }
}

// MARK: - Protection

async function authorize(request: Request, env: Env): Promise<void> {
  // An empty secret must never mean "open to everyone".
  if (!env.APP_TOKEN || !env.ANTHROPIC_API_KEY) throw new CoachError("misconfigured", "secrets are not set");
  const token = request.headers.get("X-App-Token") ?? "";
  if (!(await isEqual(token, env.APP_TOKEN))) throw new CoachError("unauthorized");
}

/** Compares digests, so the time taken says nothing about the expected token. */
async function isEqual(a: string, b: string): Promise<boolean> {
  const digest = async (text: string) =>
    new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  const [x, y] = await Promise.all([digest(a), digest(b)]);
  return x.reduce((difference, byte, i) => difference | (byte ^ (y[i] ?? 0)), 0) === 0;
}

async function limitRate(request: Request, env: Env): Promise<void> {
  if (!env.RATE_LIMITER) return;
  const { success } = await env.RATE_LIMITER.limit({ key: request.headers.get("CF-Connecting-IP") ?? "unknown" });
  if (!success) throw new CoachError("rate_limited");
}

// MARK: - Body

async function readJSON(request: Request): Promise<unknown> {
  if (Number(request.headers.get("Content-Length") ?? 0) > maxBodyBytes) throw new CoachError("payload_too_large");
  // Content-Length may be missing, so count as well.
  const decoder = new TextDecoder();
  let text = "";
  let size = 0;
  for await (const chunk of (request.body ?? []) as AsyncIterable<Uint8Array>) {
    size += chunk.byteLength;
    if (size > maxBodyBytes) throw new CoachError("payload_too_large");
    text += decoder.decode(chunk, { stream: true });
  }
  try {
    return JSON.parse(text + decoder.decode());
  } catch {
    throw new CoachError("invalid_request", "body is not JSON");
  }
}

function validate<T extends z.ZodType>(schema: T, body: unknown): z.infer<T> {
  const result = schema.safeParse(body);
  if (result.success) return result.data;
  // Paths only: values are the user's data.
  throw new CoachError("invalid_request", `bad fields: ${result.error.issues.map((i) => i.path.join(".")).join(", ")}`);
}

// MARK: - Chat stream

/**
 * Server-sent events: `delta` {"text"} for each piece, then exactly one `done` {} or `error` {"code"}.
 * A stream without either was cut off.
 */
function chatResponse(coach: Coach, request: ChatRequest): Response {
  const abort = new AbortController();
  const encoder = new TextEncoder();
  const pieces = coach.chat(request, abort.signal);
  const event = (name: string, data: unknown) => encoder.encode(`event: ${name}\ndata: ${JSON.stringify(data)}\n\n`);

  const body = new ReadableStream<Uint8Array>({
    async pull(controller) {
      try {
        const next = await pieces.next();
        if (!next.done) {
          controller.enqueue(event("delta", { text: next.value }));
          return;
        }
        controller.enqueue(event("done", {}));
      } catch (error) {
        if (abort.signal.aborted) return;
        const failure = toCoachError(error);
        log(failure);
        controller.enqueue(event("error", { code: failure.code }));
      }
      controller.close();
    },
    // The app went away or the user stopped the answer.
    cancel: () => abort.abort(),
  });
  return new Response(body, {
    headers: { "Content-Type": "text/event-stream; charset=utf-8", "Cache-Control": "no-store" },
  });
}

/** Never logs request or answer text. */
function log(error: CoachError): void {
  const write = error.status >= 500 ? console.error : console.warn;
  write(JSON.stringify({ code: error.code, detail: error.message }));
}
