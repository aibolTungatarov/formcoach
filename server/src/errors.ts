import Anthropic from "@anthropic-ai/sdk";

/** Stable codes, part of the contract with the app (`CoachModelError` there). */
const statuses = {
  invalid_request: 400,
  unauthorized: 401,
  not_found: 404,
  method_not_allowed: 405,
  payload_too_large: 413,
  refused: 422,
  rate_limited: 429,
  misconfigured: 500,
  bad_model_output: 502,
  upstream_error: 502,
  upstream_busy: 503,
} as const;

export type ErrorCode = keyof typeof statuses;

export class CoachError extends Error {
  /** `detail` is for the Worker's log only; clients get the code. */
  constructor(
    readonly code: ErrorCode,
    detail: string = code,
  ) {
    super(detail);
  }

  get status(): number {
    return statuses[this.code];
  }
}

export function toCoachError(error: unknown): CoachError {
  if (error instanceof CoachError) return error;
  if (error instanceof Anthropic.AuthenticationError || error instanceof Anthropic.PermissionDeniedError) {
    return new CoachError("misconfigured", `Anthropic API rejected the key (${error.status})`);
  }
  if (error instanceof Anthropic.RateLimitError) return new CoachError("upstream_busy", "Anthropic API rate limit");
  if (error instanceof Anthropic.APIConnectionError) return new CoachError("upstream_error", "no connection to the Anthropic API");
  if (error instanceof Anthropic.APIError) {
    // Type and request id only: error messages can quote the prompt.
    const detail = `Anthropic API error ${error.status ?? "in stream"} ${error.type ?? ""} ${error.requestID ?? ""}`;
    const isBusy = error.status === 529 || error.type === "overloaded_error";
    return new CoachError(isBusy ? "upstream_busy" : "upstream_error", detail);
  }
  return new CoachError("upstream_error", error instanceof Error ? error.name : "unknown error");
}
