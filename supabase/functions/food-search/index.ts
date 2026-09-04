import { json, requireUser } from "../_shared/http.ts";

type SearchRequest = { query?: string; pageSize?: number };

Deno.serve(async (request) => {
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });

  try {
    await requireUser(request);
    const input = (await request.json()) as SearchRequest;
    const query = input.query?.trim();
    if (!query) return json(400, { error: "query_required" });

    const apiKey = Deno.env.get("USDA_FDC_API_KEY");
    if (!apiKey) return json(503, { error: "food_search_not_configured" });

    const response = await fetch(`https://api.nal.usda.gov/fdc/v1/foods/search?api_key=${encodeURIComponent(apiKey)}`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        query,
        pageSize: Math.min(Math.max(input.pageSize ?? 20, 1), 30),
        dataType: ["Foundation", "Survey (FNDDS)", "Branded"],
      }),
    });
    if (!response.ok) return json(response.status, { error: "food_provider_failed" });

    const data = await response.json();
    const foods = (data.foods ?? []).map((food: Record<string, unknown>) => {
      const nutrients = (food.foodNutrients as Array<Record<string, unknown>> | undefined) ?? [];
      const nutrient = (names: string[]) => {
        const match = nutrients.find((item) => names.includes(String(item.nutrientName ?? "")));
        return Number(match?.value ?? 0);
      };
      return {
        id: String(food.fdcId),
        name: String(food.description ?? "Food"),
        brand: food.brandOwner ? String(food.brandOwner) : null,
        servingDescription: food.servingSize
          ? `${food.servingSize} ${food.servingSizeUnit ?? "g"}`
          : "100 g",
        calories: Math.round(nutrient(["Energy"])),
        proteinGrams: nutrient(["Protein"]),
        carbsGrams: nutrient(["Carbohydrate, by difference"]),
        fatGrams: nutrient(["Total lipid (fat)"]),
        source: "USDA FoodData Central",
      };
    });
    return json(200, { foods });
  } catch (error) {
    return json(String(error).includes("unauthorized") ? 401 : 500, { error: String(error) });
  }
});
