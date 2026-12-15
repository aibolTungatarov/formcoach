import Anthropic from "@anthropic-ai/sdk";
import { type Env, handle } from "./handler";

// The runtime treats every export of this file as a handler, so anything else lives in other files.
export default {
  fetch: (request: Request, env: Env) => handle(request, env, makeClient),
};

function makeClient(env: Env): Anthropic {
  return new Anthropic({
    apiKey: env.ANTHROPIC_API_KEY,
    baseURL: env.ANTHROPIC_BASE_URL || undefined,
    timeout: 45_000,
    maxRetries: 1,
  });
}
