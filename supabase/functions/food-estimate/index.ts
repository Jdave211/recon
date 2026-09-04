import { json, requireUser } from "../_shared/http.ts";

type EstimateRequest = {
  mode?: "text" | "photo";
  text?: string;
  imageBase64?: string;
  mediaType?: string;
};

Deno.serve(async (request) => {
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });

  try {
    await requireUser(request);
    const input = (await request.json()) as EstimateRequest;
    const apiKey = Deno.env.get("OPENAI_API_KEY");
    if (!apiKey) return json(503, { error: "food_estimation_not_configured" });

    const content: Array<Record<string, unknown>> = [{
      type: "input_text",
      text: "Estimate only the visible or described food. Return one editable total for the stated portion. Never suggest a meal. If uncertain, explain what the user should verify.",
    }];
    if (input.mode === "photo" && input.imageBase64) {
      content.push({
        type: "input_image",
        image_url: `data:${input.mediaType ?? "image/jpeg"};base64,${input.imageBase64}`,
      });
    } else if (input.text?.trim()) {
      content.push({ type: "input_text", text: input.text.trim() });
    } else {
      return json(400, { error: "food_input_required" });
    }

    const response = await fetch("https://api.openai.com/v1/responses", {
      method: "POST",
      headers: {
        authorization: `Bearer ${apiKey}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({
        model: Deno.env.get("OPENAI_MODEL") ?? "gpt-4.1-mini",
        input: [{ role: "user", content }],
        text: {
          format: {
            type: "json_schema",
            name: "food_estimate",
            strict: true,
            schema: {
              type: "object",
              additionalProperties: false,
              properties: {
                name: { type: "string" },
                servingDescription: { type: "string" },
                calories: { type: "integer", minimum: 0 },
                proteinGrams: { type: "number", minimum: 0 },
                carbsGrams: { type: "number", minimum: 0 },
                fatGrams: { type: "number", minimum: 0 },
                confidenceNote: { type: "string" },
              },
              required: ["name", "servingDescription", "calories", "proteinGrams", "carbsGrams", "fatGrams", "confidenceNote"],
            },
          },
        },
      }),
    });
    if (!response.ok) return json(response.status, { error: "estimation_provider_failed" });

    const result = await response.json();
    const outputText = result.output?.flatMap((item: Record<string, unknown>) => item.content ?? [])
      .find((item: Record<string, unknown>) => item.type === "output_text")?.text;
    if (!outputText) return json(502, { error: "invalid_estimation_response" });
    return json(200, JSON.parse(outputText));
  } catch (error) {
    return json(String(error).includes("unauthorized") ? 401 : 500, { error: String(error) });
  }
});
