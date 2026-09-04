import { json, requireUser } from "../_shared/http.ts";

type BodyMapRequest = {
  frontImageBase64?: string;
  sideImageBase64?: string;
  backImageBase64?: string;
  mediaType?: string;
};

const MAX_IMAGE_BYTES = 6_000_000;

const imageContent = (label: string, base64: string, mediaType: string) => [
  { type: "input_text", text: `${label} photo:` },
  {
    type: "input_image",
    image_url: `data:${mediaType};base64,${base64}`,
    detail: "high",
  },
];

const estimatedBytes = (base64: string) => Math.floor(base64.length * 0.75);

Deno.serve(async (request) => {
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });

  try {
    await requireUser(request);
    const input = (await request.json()) as BodyMapRequest;
    const front = input.frontImageBase64?.trim();
    const side = input.sideImageBase64?.trim();
    const back = input.backImageBase64?.trim();
    if (!front || !side) return json(400, { error: "front_and_side_required" });

    const images = [front, side, back].filter((value): value is string => Boolean(value));
    if (images.some((value) => estimatedBytes(value) > MAX_IMAGE_BYTES)) {
      return json(413, { error: "image_too_large" });
    }

    const apiKey = Deno.env.get("OPENAI_API_KEY");
    if (!apiKey) return json(503, { error: "body_mapping_not_configured" });
    const mediaType = input.mediaType === "image/png" ? "image/png" : "image/jpeg";

    const content: Array<Record<string, unknown>> = [{
      type: "input_text",
      text: [
        "Create anonymous proportions for Recon's neutral 2D anatomy avatar from the supplied photos.",
        "Use only visible body outline and relative proportions. Correct conservatively for pose, clothing, perspective, and camera angle.",
        "The six output values are normalized visual width coefficients relative to standing height, not medical measurements.",
        "Use these neutral renderer anchors before making restrained visual adjustments: torso 0.52, waist 0.44, hips 0.52, arm 0.17, thigh 0.30, calf 0.20.",
        "Do not identify the person. Do not infer body-fat percentage, health, fitness, attractiveness, sex, ethnicity, injuries, or muscle-growth potential.",
        "Set usable=false when the same person is not shown, the body is too occluded, or front/side geometry cannot be estimated responsibly.",
      ].join(" "),
    }];
    content.push(...imageContent("Front", front, mediaType));
    content.push(...imageContent("Side", side, mediaType));
    if (back) content.push(...imageContent("Back (supporting only)", back, mediaType));

    const response = await fetch("https://api.openai.com/v1/responses", {
      method: "POST",
      headers: {
        authorization: `Bearer ${apiKey}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({
        model: Deno.env.get("OPENAI_VISION_MODEL") ?? "gpt-5.6",
        store: false,
        input: [{ role: "user", content }],
        text: {
          format: {
            type: "json_schema",
            name: "recon_body_map",
            strict: true,
            schema: {
              type: "object",
              additionalProperties: false,
              properties: {
                usable: { type: "boolean" },
                confidence: { type: "number", minimum: 0, maximum: 1 },
                qualityNote: { type: "string" },
                proportions: {
                  type: "object",
                  additionalProperties: false,
                  properties: {
                    torsoWidth: { type: "number", minimum: 0.38, maximum: 0.78 },
                    waistWidth: { type: "number", minimum: 0.30, maximum: 0.75 },
                    hipWidth: { type: "number", minimum: 0.38, maximum: 0.78 },
                    armWidth: { type: "number", minimum: 0.10, maximum: 0.30 },
                    thighWidth: { type: "number", minimum: 0.20, maximum: 0.45 },
                    calfWidth: { type: "number", minimum: 0.13, maximum: 0.30 },
                  },
                  required: ["torsoWidth", "waistWidth", "hipWidth", "armWidth", "thighWidth", "calfWidth"],
                },
              },
              required: ["usable", "confidence", "qualityNote", "proportions"],
            },
          },
        },
      }),
    });

    if (!response.ok) {
      const providerRequestID = response.headers.get("x-request-id");
      console.error("OpenAI body mapping failed", response.status, providerRequestID ?? "no-request-id");
      return json(502, { error: "body_mapping_provider_failed" });
    }

    const result = await response.json();
    const outputText = result.output?.flatMap((item: Record<string, unknown>) => item.content ?? [])
      .find((item: Record<string, unknown>) => item.type === "output_text")?.text;
    if (!outputText) return json(502, { error: "invalid_body_mapping_response" });

    const mapped = JSON.parse(outputText);
    if (!mapped.usable) return json(422, { error: "photos_not_usable", qualityNote: mapped.qualityNote });
    return json(200, mapped);
  } catch (error) {
    return json(String(error).includes("unauthorized") ? 401 : 500, { error: "body_mapping_failed" });
  }
});
