// A stand-in for the Anthropic API with canned answers: lets the Worker and the app run
// end to end without a key or any cost. Start with `npm run mock`, then `npm run dev:mock`.
import { createServer } from "node:http";

const review = {
  summary: "[Мок] Подход засчитан, темп ровный. Главное сейчас — техника в нижней точке.",
  tips: ["Разводи колени в сторону носков.", "Опускайся, пока бёдра не станут параллельны полу."],
  encouragement: "Следующий подход будет лучше!",
};
const day = (focus, ...items) => ({
  focus,
  exercises: items.map(([exercise, sets, reps]) => ({ exercise, sets, reps })),
});
const plan = {
  days: [
    day("[Мок] Глубина приседа", ["squat", 3, 10], ["pushUp", 2, 8]),
    day("[Мок] Ровный корпус", ["pushUp", 3, 8], ["lunge", 2, 8]),
    day("[Мок] Устойчивые колени", ["lunge", 3, 8], ["squat", 2, 12]),
  ],
};
const chat =
  "[Мок] Колени уходят внутрь, когда стопы стоят слишком узко или не хватает контроля. " +
  "Поставь стопы чуть шире плеч и на подъёме мягко разводи колени в сторону носков.";

const message = (model, content, stop_reason) => ({
  id: "msg_mock", type: "message", role: "assistant", model, content, stop_reason, stop_sequence: null,
  usage: { input_tokens: 1, output_tokens: 1 },
});

createServer(async (request, response) => {
  let body = "";
  for await (const chunk of request) body += chunk;
  const { model, stream, output_config } = JSON.parse(body || "{}");
  if (!stream) {
    const answer = JSON.stringify(output_config?.format?.schema?.properties?.days ? plan : review);
    await new Promise((resolve) => setTimeout(resolve, 600));
    response.writeHead(200, { "Content-Type": "application/json" });
    response.end(JSON.stringify(message(model, [{ type: "text", text: answer }], "end_turn")));
    return;
  }
  response.writeHead(200, { "Content-Type": "text/event-stream" });
  const send = (type, data) => response.write(`event: ${type}\ndata: ${JSON.stringify({ type, ...data })}\n\n`);
  send("message_start", { message: message(model, [], null) });
  send("content_block_start", { index: 0, content_block: { type: "text", text: "" } });
  for (const word of chat.split(/(?<= )/)) {
    if (response.destroyed) return;
    send("content_block_delta", { index: 0, delta: { type: "text_delta", text: word } });
    await new Promise((resolve) => setTimeout(resolve, 80));
  }
  send("content_block_stop", { index: 0 });
  send("message_delta", { delta: { stop_reason: "end_turn", stop_sequence: null }, usage: { output_tokens: 1 } });
  send("message_stop", {});
  response.end();
}).listen(8788, "127.0.0.1", () => console.log("Mock Anthropic API on http://localhost:8788"));
