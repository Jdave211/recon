import { json, requireUser } from "../_shared/http.ts";

type MovementSlot = {
  id: string;
  legacySlotID: string;
  acceptedPatterns: string[];
  targetMuscles: string[];
};

type SplitOption = {
  id: string;
  title: string;
  sessions: Array<{ id: string; title: string; slots: MovementSlot[] }>;
};

type Blueprint = {
  policyVersion: number;
  catalogVersion: string;
  trainingArchetype: string;
  experience: string;
  equipment: string[];
  splitOptions: SplitOption[];
  maximumExercisesPerSession: number;
};

type PlanBuildRequest = {
  requestID: string;
  profileID: string;
  requestHash: string;
  blueprint: Blueprint;
  useFallbackModel: boolean;
};

type CatalogExercise = {
  id: string;
  name: string;
  equipment: string;
  difficulty: string | null;
  movement_pattern: string;
  primary_muscles: string[];
  quality_score: number;
  review_status: string;
  plan_eligible: boolean;
};

type ExerciseSelection = {
  slotID: string;
  catalogExerciseID: string;
  substitutionIDs: string[];
  selectionReason: string;
};

type PlanSelection = {
  selectedSplitID: string;
  sessions: Array<{
    sessionID: string;
    title: string;
    exercises: ExerciseSelection[];
  }>;
  rationale: string;
  sourceIDs: string[];
  model: string;
  providerRequestID?: string | null;
};

const SOURCE_IDS = [
  "acsm_resistance_2026",
  "acsm_resistance_progression",
  "rt_weight_loss_meta_2025",
  "energy_deficiency_rt_meta",
  "issn_protein_exercise",
];

const serviceHeaders = () => {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  return {
    apikey: key,
    authorization: `Bearer ${key}`,
    "content-type": "application/json",
  };
};

const restURL = (path: string) => `${Deno.env.get("SUPABASE_URL")}/rest/v1/${path}`;

const getExistingJob = async (userID: string, requestHash: string) => {
  const query = new URLSearchParams({
    user_id: `eq.${userID}`,
    request_hash: `eq.${requestHash}`,
    select: "id,status,result,attempt_count",
    limit: "1",
  });
  const response = await fetch(`${restURL("plan_generation_jobs")}?${query}`, {
    headers: serviceHeaders(),
  });
  if (!response.ok) throw new Error("job_store_unavailable");
  return (await response.json())[0] ?? null;
};

const updateJob = async (id: string, values: Record<string, unknown>) => {
  const response = await fetch(`${restURL("plan_generation_jobs")}?id=eq.${id}`, {
    method: "PATCH",
    headers: { ...serviceHeaders(), prefer: "return=minimal" },
    body: JSON.stringify(values),
  });
  if (!response.ok) throw new Error("job_store_unavailable");
};

const createJob = async (
  input: PlanBuildRequest,
  userID: string,
  model: string,
) => {
  const response = await fetch(restURL("plan_generation_jobs"), {
    method: "POST",
    headers: { ...serviceHeaders(), prefer: "return=minimal" },
    body: JSON.stringify({
      id: input.requestID,
      user_id: userID,
      profile_id: input.profileID,
      goal_cycle_id: null,
      request_hash: input.requestHash,
      blueprint: input.blueprint,
      status: "running",
      attempt_count: 1,
      model,
      used_fallback: input.useFallbackModel,
    }),
  });
  if (!response.ok) throw new Error("job_store_unavailable");
};

const loadCatalog = async (blueprint: Blueprint): Promise<CatalogExercise[]> => {
  const query = new URLSearchParams({
    catalog_version: `eq.${blueprint.catalogVersion}`,
    plan_eligible: "eq.true",
    review_status: "eq.reviewed",
    select: "id,name,equipment,difficulty,movement_pattern,primary_muscles,quality_score,review_status,plan_eligible",
    order: "quality_score.desc",
    limit: "1000",
  });
  const response = await fetch(`${restURL("exercise_catalog")}?${query}`, {
    headers: serviceHeaders(),
  });
  if (!response.ok) throw new Error("catalog_unavailable");
  const records = (await response.json()) as CatalogExercise[];
  if (records.length === 0) throw new Error("catalog_unavailable");
  return records;
};

const equipmentCompatible = (exercise: CatalogExercise, blueprint: Blueprint) => {
  if (blueprint.equipment.includes("fullGym")) return true;
  if (exercise.equipment === "bodyweight") return true;
  return exercise.equipment === "dumbbells" && blueprint.equipment.includes("dumbbells");
};

const experienceCompatible = (exercise: CatalogExercise, blueprint: Blueprint) =>
  blueprint.experience !== "beginner" || exercise.difficulty?.toLowerCase() !== "expert";

const SLOT_NAME_PREFERENCES: Record<string, string[]> = {
  bench: ["barbell bench press medium grip", "bench press powerlifting", "dumbbell bench press"],
  "incline-db": ["incline dumbbell press", "hammer grip incline db bench press", "barbell incline bench press medium grip"],
  row: ["incline bench pull", "t bar row with handle", "seated cable rows", "bent over barbell row"],
  "cable-row": ["seated cable rows", "t bar row with handle", "dumbbell incline row"],
  ohp: ["standing military press", "seated barbell military press", "machine shoulder military press"],
  pulldown: ["wide grip lat pulldown", "close grip front lat pulldown", "full range of motion lat pulldown", "chin up"],
  squat: ["barbell full squat", "barbell squat", "front barbell squat"],
  "leg-press": ["leg press", "narrow stance leg press", "smith machine leg press"],
  rdl: ["romanian deadlift", "dumbbell stiff leg deadlift", "barbell deadlift"],
  hinge: ["trap bar deadlift", "romanian deadlift", "barbell deadlift", "barbell hip thrust"],
  bulgarian: ["split squat with dumbbells", "smith single leg split squat", "split squats", "barbell lunge"],
  "hamstring-curl": ["seated band hamstring curl", "ball leg curl", "glute ham raise"],
  calf: ["standing calf raises", "standing barbell calf raise", "smith machine calf raise", "calf press"],
  core: ["plank", "cable crunch", "cable seated crunch", "ab roller"],
  arms: ["barbell curl", "dumbbell bicep curl", "triceps pushdown", "close grip barbell bench press"],
};

const normalized = (value: string) => value.toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();

const planFitScore = (exercise: CatalogExercise, slot: MovementSlot) => {
  const name = normalized(exercise.name);
  const preferences = SLOT_NAME_PREFERENCES[slot.legacySlotID] ?? [];
  const exactIndex = preferences.findIndex((preference) => normalized(preference) === name);
  if (exactIndex >= 0) return 1000 - exactIndex;
  return preferences
    .flatMap((preference) => normalized(preference).split(" ").filter((token) => token.length > 2))
    .reduce((score, token) => score + (name.includes(token) ? 4 : 0), 0);
};

const candidatesFor = (
  slot: MovementSlot,
  blueprint: Blueprint,
  catalog: CatalogExercise[],
) => catalog
  .filter((exercise) =>
    slot.acceptedPatterns.includes(exercise.movement_pattern) &&
    equipmentCompatible(exercise, blueprint) &&
    experienceCompatible(exercise, blueprint)
  )
  .sort((lhs, rhs) => {
    const lhsFit = planFitScore(lhs, slot);
    const rhsFit = planFitScore(rhs, slot);
    const lhsOverlap = lhs.primary_muscles.filter((muscle) => slot.targetMuscles.includes(muscle)).length;
    const rhsOverlap = rhs.primary_muscles.filter((muscle) => slot.targetMuscles.includes(muscle)).length;
    return rhsFit - lhsFit || rhsOverlap - lhsOverlap || rhs.quality_score - lhs.quality_score;
  })
  .slice(0, 12);

const buildCandidatePool = (blueprint: Blueprint, catalog: CatalogExercise[]) =>
  blueprint.splitOptions.map((split) => ({
    splitID: split.id,
    sessions: split.sessions.map((session) => ({
      sessionID: session.id,
      title: session.title,
      slots: session.slots.map((slot) => {
        const candidates = candidatesFor(slot, blueprint, catalog);
        if (candidates.length < 2) throw new Error("catalog_unavailable");
        return {
          slotID: slot.id,
          acceptedPatterns: slot.acceptedPatterns,
          targetMuscles: slot.targetMuscles,
          candidates: candidates.map(({ id, name, equipment, difficulty, movement_pattern, primary_muscles, quality_score }) => ({
            id,
            name,
            equipment,
            difficulty,
            movementPattern: movement_pattern,
            primaryMuscles: primary_muscles,
            qualityScore: quality_score,
          })),
        };
      }),
    })),
  }));

const outputSchema = (blueprint: Blueprint) => ({
  type: "object",
  additionalProperties: false,
  properties: {
    selectedSplitID: { type: "string", enum: blueprint.splitOptions.map((split) => split.id) },
    sessions: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        properties: {
          sessionID: { type: "string" },
          title: { type: "string" },
          exercises: {
            type: "array",
            items: {
              type: "object",
              additionalProperties: false,
              properties: {
                slotID: { type: "string" },
                catalogExerciseID: { type: "string" },
                substitutionIDs: {
                  type: "array",
                  minItems: 1,
                  maxItems: 3,
                  items: { type: "string" },
                },
                selectionReason: { type: "string", maxLength: 180 },
              },
              required: ["slotID", "catalogExerciseID", "substitutionIDs", "selectionReason"],
            },
          },
        },
        required: ["sessionID", "title", "exercises"],
      },
    },
    rationale: { type: "string", maxLength: 500 },
    sourceIDs: {
      type: "array",
      minItems: 1,
      maxItems: 3,
      items: { type: "string", enum: SOURCE_IDS },
    },
  },
  required: ["selectedSplitID", "sessions", "rationale", "sourceIDs"],
});

const responseText = (result: Record<string, unknown>) => {
  const output = Array.isArray(result.output) ? result.output : [];
  for (const item of output as Array<Record<string, unknown>>) {
    const content = Array.isArray(item.content) ? item.content : [];
    for (const block of content as Array<Record<string, unknown>>) {
      if (block.type === "output_text" && typeof block.text === "string") return block.text;
    }
  }
  return null;
};

const validateSelection = (
  selection: PlanSelection,
  blueprint: Blueprint,
  catalog: CatalogExercise[],
) => {
  const split = blueprint.splitOptions.find((option) => option.id === selection.selectedSplitID);
  if (!split || selection.sessions.length !== split.sessions.length) throw new Error("invalid_output");
  const catalogByID = new Map(catalog.map((exercise) => [exercise.id, exercise]));
  const selectedIDs = new Set<string>();

  selection.sessions.forEach((session, sessionIndex) => {
    const expectedSession = split.sessions[sessionIndex];
    if (session.sessionID !== expectedSession.id || session.exercises.length !== expectedSession.slots.length) {
      throw new Error("invalid_output");
    }
    session.exercises.forEach((selected, exerciseIndex) => {
      const slot = expectedSession.slots[exerciseIndex];
      if (selected.slotID !== slot.id) throw new Error("invalid_output");
      const exercise = catalogByID.get(selected.catalogExerciseID);
      if (!exercise || !slot.acceptedPatterns.includes(exercise.movement_pattern)) throw new Error("invalid_output");
      if (!equipmentCompatible(exercise, blueprint) || !experienceCompatible(exercise, blueprint)) throw new Error("invalid_output");
      if (selectedIDs.has(exercise.id)) throw new Error("invalid_output");
      selectedIDs.add(exercise.id);
      selected.substitutionIDs.forEach((id) => {
        const substitute = catalogByID.get(id);
        if (!substitute || id === exercise.id || !slot.acceptedPatterns.includes(substitute.movement_pattern)) {
          throw new Error("invalid_output");
        }
      });
    });
  });
};

Deno.serve(async (request) => {
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const startedAt = Date.now();
  let jobID: string | null = null;

  try {
    const user = await requireUser(request);
    const input = (await request.json()) as PlanBuildRequest;
    if (!input.requestID || !input.profileID || !/^[a-f0-9]{64}$/i.test(input.requestHash)) {
      return json(400, { error: "invalid_request" });
    }
    if (!input.blueprint?.splitOptions?.length || input.blueprint.policyVersion < 1) {
      return json(400, { error: "invalid_blueprint" });
    }

    const primaryModel = Deno.env.get("OPENAI_PLAN_MODEL") ?? "gpt-5.6-sol";
    const fallbackModel = Deno.env.get("OPENAI_PLAN_FALLBACK_MODEL");
    if (input.useFallbackModel && !fallbackModel) return json(503, { error: "fallback_not_configured" });
    const model = input.useFallbackModel ? fallbackModel! : primaryModel;

    const existing = await getExistingJob(user.id, input.requestHash);
    if (existing?.status === "completed" && existing.result) {
      return json(200, { selection: existing.result, resumed: true });
    }
    if (existing) {
      jobID = existing.id;
      await updateJob(existing.id, {
        status: "running",
        attempt_count: (existing.attempt_count ?? 0) + 1,
        model,
        used_fallback: input.useFallbackModel,
        sanitized_error_category: null,
      });
    } else {
      jobID = input.requestID;
      await createJob(input, user.id, model);
    }

    const apiKey = Deno.env.get("OPENAI_API_KEY");
    if (!apiKey) throw new Error("provider_not_configured");
    const catalog = await loadCatalog(input.blueprint);
    const candidatePool = buildCandidatePool(input.blueprint, catalog);
    const providerResponse = await fetch("https://api.openai.com/v1/responses", {
      method: "POST",
      headers: {
        authorization: `Bearer ${apiKey}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({
        model,
        store: false,
        input: [{
          role: "user",
          content: [{
            type: "input_text",
            text: [
              "You select exercises for Recon. Recon's blueprint is immutable and owns safety, workload, frequency, sets, reps, progression, cardio, and nutrition.",
              "Choose exactly one allowed split. Return every session and slot in the supplied order. Use only candidate IDs listed for that exact slot.",
              "Do not add, remove, or duplicate exercises. Choose one primary plus 1-3 valid substitutions per slot.",
              "Prefer simple, stable movements with strong target-muscle overlap. Use focus regions only as a tie-breaker; preserve balanced training.",
              `Allowed evidence source IDs: ${SOURCE_IDS.join(", ")}.`,
              `Blueprint: ${JSON.stringify(input.blueprint)}`,
              `Server-filtered candidates: ${JSON.stringify(candidatePool)}`,
            ].join(" "),
          }],
        }],
        text: {
          format: {
            type: "json_schema",
            name: "recon_workout_plan_selection",
            strict: true,
            schema: outputSchema(input.blueprint),
          },
        },
      }),
    });

    const providerRequestID = providerResponse.headers.get("x-request-id");
    if (!providerResponse.ok) {
      const category = providerResponse.status === 429
        ? "rate_limited"
        : providerResponse.status >= 500 ? "provider_unavailable" : "provider_rejected";
      if (jobID) await updateJob(jobID, {
        status: "failed",
        latency_ms: Date.now() - startedAt,
        provider_request_id: providerRequestID,
        sanitized_error_category: category,
      });
      return json(providerResponse.status === 429 ? 429 : 502, { error: category });
    }

    const result = await providerResponse.json() as Record<string, unknown>;
    const text = responseText(result);
    if (!text) throw new Error("invalid_output");
    const selection = JSON.parse(text) as PlanSelection;
    validateSelection(selection, input.blueprint, catalog);
    selection.model = model;
    selection.providerRequestID = providerRequestID;

    if (jobID) await updateJob(jobID, {
      status: "completed",
      model,
      used_fallback: input.useFallbackModel,
      latency_ms: Date.now() - startedAt,
      provider_request_id: providerRequestID,
      sanitized_error_category: null,
      result: selection,
      completed_at: new Date().toISOString(),
    });
    return json(200, { selection, resumed: false });
  } catch (error) {
    const message = String(error);
    const category = message.includes("unauthorized")
      ? "unauthorized"
      : message.includes("catalog") ? "catalog_unavailable"
      : message.includes("invalid_output") ? "invalid_output"
      : message.includes("provider_not_configured") ? "provider_not_configured"
      : message.includes("job_store") ? "job_store_unavailable"
      : "internal_error";
    if (jobID) {
      try {
        await updateJob(jobID, {
          status: "failed",
          latency_ms: Date.now() - startedAt,
          sanitized_error_category: category,
        });
      } catch { /* Monitoring failure must not expose request data. */ }
    }
    const status = category === "unauthorized" ? 401 : category === "catalog_unavailable" ? 503 : 502;
    return json(status, { error: category });
  }
});
