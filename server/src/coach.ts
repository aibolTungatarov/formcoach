import Anthropic from "@anthropic-ai/sdk";
import { betaZodOutputFormat } from "@anthropic-ai/sdk/helpers/beta/zod";
import { z } from "zod";
import { CoachError, toCoachError } from "./errors";
import { chatContext, chatSystem, planPrompt, planSystem, reviewPrompt, reviewSystem } from "./prompts";
import { type ChatRequest, Plan, type PlanRequest, Review, type ReviewRequest } from "./schemas";

type Params = Anthropic.Beta.MessageCreateParamsNonStreaming;

/** When a safety classifier declines, the API may retry on a fallback model within the same call. */
const refusalFallback = {
  betas: ["server-side-fallback-2026-07-01"],
  fallbacks: "default",
} satisfies Partial<Params>;

export class Coach {
  constructor(
    private readonly client: Anthropic,
    private readonly model: string,
  ) {}

  review(set: ReviewRequest): Promise<z.infer<typeof Review>> {
    return this.structured(Review, {
      system: reviewSystem(set.language),
      prompt: reviewPrompt(set),
      effort: "low",
      maxTokens: 4_000,
    });
  }

  plan(request: PlanRequest): Promise<z.infer<typeof Plan>> {
    return this.structured(Plan, {
      system: planSystem(request.language),
      prompt: planPrompt(request),
      effort: "medium",
      maxTokens: 8_000,
    });
  }

  /** Yields pieces of the answer. Aborting `signal` stops the generation, and with it the billing. */
  async *chat(request: ChatRequest, signal: AbortSignal): AsyncGenerator<string> {
    try {
      const stream = this.client.beta.messages.stream(
        {
          model: this.model,
          max_tokens: 4_000,
          system: [
            { type: "text", text: chatSystem(request.language) },
            { type: "text", text: chatContext(request) },
          ],
          messages: request.messages,
          output_config: { effort: "low" },
          ...refusalFallback,
        },
        { signal },
      );
      let isEmpty = true;
      for await (const event of stream) {
        if (event.type === "content_block_delta" && event.delta.type === "text_delta" && event.delta.text) {
          isEmpty = false;
          yield event.delta.text;
        }
      }
      const message = await stream.finalMessage();
      checkStopReason(message.stop_reason);
      if (isEmpty) throw new CoachError("bad_model_output", "empty answer");
    } catch (error) {
      throw toCoachError(error);
    }
  }

  private async structured<T extends z.ZodType>(
    schema: T,
    options: { system: string; prompt: string; effort: "low" | "medium"; maxTokens: number },
  ): Promise<z.infer<T>> {
    let message: Anthropic.Beta.BetaMessage;
    try {
      message = await this.client.beta.messages.create({
        model: this.model,
        max_tokens: options.maxTokens,
        system: options.system,
        messages: [{ role: "user", content: options.prompt }],
        output_config: { effort: options.effort, format: betaZodOutputFormat(schema) },
        ...refusalFallback,
      });
    } catch (error) {
      throw toCoachError(error);
    }
    // Before reading the content: a refused or truncated answer need not match the schema.
    checkStopReason(message.stop_reason);
    const text = message.content.map((block) => (block.type === "text" ? block.text : "")).join("");
    try {
      return schema.parse(JSON.parse(text));
    } catch {
      throw new CoachError("bad_model_output", "answer does not match the schema");
    }
  }
}

function checkStopReason(reason: Anthropic.Beta.BetaMessage["stop_reason"]): void {
  if (reason === "refusal") throw new CoachError("refused", "declined by the model");
  if (reason === "max_tokens") throw new CoachError("bad_model_output", "answer was cut off");
}
