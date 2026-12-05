import { json, requireUser } from "../_shared/http.ts";

type MovementSlot = {
  id: string;
  legacySlotID: string;
  acceptedPatterns: string[];
  targetMuscles: string[];
  role: "anchor" | "support" | "signature";
};

type SplitOption = {
  id: string;
  title: string;
  sessions: Array<{ id: string; title: string; slots: MovementSlot[] }>;
};

type LoadForecast = { gainPercentPerExposure: number; maximumGainPercent: number; adaptationExposures: number };
const validForecast = (f: LoadForecast | undefined) => !!f && Number.isFinite(f.gainPercentPerExposure) && f.gainPercentPerExposure >= 0 && f.gainPercentPerExposure <= 3 && Number.isFinite(f.maximumGainPercent) && f.maximumGainPercent >= 0 && f.maximumGainPercent <= 40 && Number.isInteger(f.adaptationExposures) && f.adaptationExposures >= 1 && f.adaptationExposures <= 4;

type Blueprint = {
  policyVersion: number;
  catalogVersion: string;
  programID: string;
  durationWeeks: number;
  trainingArchetype: string;
  experience: string;
  equipment: string[];
  splitOptions: SplitOption[];
  maximumExercisesPerSession: number;
  excludedExerciseIDs?: string[];
  allowsExerciseReuseAcrossSessions?: boolean;
  loadContext?: { bodyWeightPounds: number; age: number; experience: string; returningToTraining: boolean; heightInches?: number; liftingRecency?: string; recentLifts?: Array<{catalogExerciseID: string; loadPounds: number; reps: number; daysAgo: number}>; forecastVersion?: number; startingLoadPolicyVersion?: number; calorieBalanceFraction?: number };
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
  required_equipment?: string[];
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
  loadEstimates?: Array<{ catalogExerciseID: string; loadPounds: number; progression?: LoadForecast }>;
};

// Conservative caps on UNMEASURED estimates, not predicted strength standards.
// Mirrors StartingLoadPolicy.swift. Actual logged performance takes precedence.
const startingLoadLimit = (exercise: CatalogExercise, blueprint: Blueprint) => {
  if (exercise.equipment === "bodyweight") return 0;
  const context = blueprint.loadContext;
  if (!context) return 0;
  const revised = context.startingLoadPolicyVersion === 2;
  const novice = context.experience === "beginner" || context.returningToTraining || (!revised && context.age >= 65);
  const level = novice ? 0 : context.experience === "intermediate" ? 1 : 2;
  const lower = ["squat", "hinge", "singleLeg"].includes(exercise.movement_pattern);
  const accessory = ["armAccessory", "core", "kneeFlexion", "calfRaise", "shoulderAbduction", "rearDelt"].includes(exercise.movement_pattern);
  const shoulder = ["shoulderAbduction", "rearDelt"].includes(exercise.movement_pattern);
  const perHand = exercise.equipment === "dumbbells";
  const caps = revised
    ? (shoulder ? [10, 30, 45] : perHand ? [20, 80, 110] : lower ? [65, 275, 405] : accessory ? [25, 70, 100] : [45, 185, 315])
    : (perHand ? [20, 40, 60] : lower ? [65, 135, 185] : accessory ? [25, 50, 70] : [45, 95, 135]);
  const fraction = revised && !novice
    ? (shoulder ? 0.25 : perHand ? [0.2, 0.45, 0.6][level] : lower ? [0.8, 1.5, 2][level] : accessory ? 0.5 : [0.6, 0.95, 1.5][level])
    : (perHand ? 0.2 : lower ? 0.8 : 0.6);
  const bodyCap = Math.max(context.bodyWeightPounds, 50) * fraction;
  const step = perHand ? 2.5 : 5;
  const recent = Math.max(0, ...(context.recentLifts ?? []).filter(x => x.catalogExerciseID === exercise.id && x.daysAgo >= 0 && x.daysAgo <= 90 && Number.isFinite(x.loadPounds) && x.loadPounds > 0 && x.loadPounds <= 1500).map(x => x.loadPounds));
  return Math.max(step, Math.floor(Math.max(Math.min(caps[level], bodyCap), recent) / step) * step);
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
    select: "id,name,equipment,difficulty,movement_pattern,primary_muscles,quality_score,review_status,plan_eligible,required_equipment",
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
  const available = new Set<string>();
  if (blueprint.equipment.includes("dumbbells")) ["dumbbells", "bench"].forEach(x => available.add(x));
  if (blueprint.equipment.includes("bodyweight")) ["bar", "bands", "bench"].forEach(x => available.add(x));
  const compatible = exercise.equipment === "bodyweight" || (exercise.equipment === "dumbbells" && blueprint.equipment.includes("dumbbells"));
  return compatible && (exercise.required_equipment ?? []).every(x => available.has(x));
};

const experienceCompatible = (exercise: CatalogExercise, blueprint: Blueprint) => {
  if (blueprint.experience === "beginner" && exercise.difficulty?.toLowerCase() === "expert") return false;
  const unprovenNovice = blueprint.experience === "beginner" && blueprint.loadContext?.liftingRecency !== "currentlyLifting";
  if (unprovenNovice && ["Chin-Up", "Pullups", "Push-Ups_With_Feet_Elevated", "Decline_Push-Up", "Single-Arm_Push-Up"].includes(exercise.id)) {
    return blueprint.loadContext?.recentLifts?.some(x => x.catalogExerciseID === exercise.id) ?? false;
  }
  return true;
};

const SLOT_NAME_PREFERENCES: Record<string, string[]> = {
  bench: ["barbell bench press medium grip", "bench press powerlifting", "dumbbell bench press"],
  "incline-db": ["incline dumbbell press", "hammer grip incline db bench press", "barbell incline bench press medium grip"],
  row: ["incline bench pull", "t bar row with handle", "seated cable rows", "bent over barbell row"],
  "cable-row": ["seated cable rows", "t bar row with handle", "dumbbell incline row"],
  "lateral-raise": ["side lateral raise", "seated side lateral raise"],
  "rear-delt": ["seated bent over rear delt raise", "reverse flyes", "cable rear delt fly", "face pull"],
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
    !(blueprint.excludedExerciseIDs ?? []).includes(exercise.id) &&
    muscleIntentMatches(exercise, slot) &&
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

const muscleIntentMatches = (exercise: CatalogExercise, slot: MovementSlot) => {
  if (slot.legacySlotID === "hamstring-curl" && slot.acceptedPatterns.length === 1 && slot.acceptedPatterns[0] === "hinge") return exercise.id === "Single_Leg_Glute_Bridge";
  if (slot.legacySlotID === "biceps" && slot.acceptedPatterns.includes("verticalPull")) return true;
  return !["biceps", "triceps"].includes(slot.legacySlotID) || exercise.primary_muscles.includes(slot.legacySlotID);
};

class SelectionValidationError extends Error {
  readonly code: string;
  constructor(code: string) { super(`invalid_output:${code}`); this.code = code; }
}
const invalidSelection = (code: string): never => { throw new SelectionValidationError(code); };

type DecisionSlot = {
  key: string;
  splitID: string;
  sessionID: string;
  slot: MovementSlot;
  candidates: Array<{ key: string; exercise: CatalogExercise }>;
};
type DecisionContract = {
  slots: DecisionSlot[];
  exercises: Array<{ key: string; exercise: CatalogExercise }>;
};
type PlanDecisions = {
  selectedSplitID: string;
  slots: Record<string, { scores: Record<string, number>; reason: string }>;
  loads?: Record<string, number>;
  forecasts?: Record<string, LoadForecast>;
  rationale: string;
  sourceIDs: string[];
};

// Fixed keys are owned by the server, not copied/joined by the model. Every
// candidate has exactly one required load field and only valid slot score fields.
const buildDecisionContract = (blueprint: Blueprint, catalog: CatalogExercise[]): DecisionContract => {
  const exercises: DecisionContract["exercises"] = [];
  const byID = new Map<string, DecisionContract["exercises"][number]>();
  const slots: DecisionSlot[] = [];
  for (const split of blueprint.splitOptions) for (const session of split.sessions) for (const slot of session.slots) {
    const candidates = candidatesFor(slot, blueprint, catalog).map(exercise => {
      let candidate = byID.get(exercise.id);
      if (!candidate) {
        candidate = { key: `e${exercises.length}`, exercise };
        byID.set(exercise.id, candidate);
        exercises.push(candidate);
      }
      return candidate;
    });
    if (!candidates.length) throw new Error("catalog_unavailable:empty_slot");
    slots.push({ key: `s${slots.length}`, splitID: split.id, sessionID: session.id, slot, candidates });
  }
  const contract = { slots, exercises };
  // Detect impossible catalog coverage BEFORE spending an AI request.
  for (const split of blueprint.splitOptions) assignSplit(split.id, blueprint, contract, () => 0);
  return contract;
};

const fixedObject = (properties: Record<string, unknown>) => ({
  type: "object", additionalProperties: false, properties, required: Object.keys(properties),
});

const outputSchema = (blueprint: Blueprint, contract: DecisionContract) => fixedObject({
  selectedSplitID: { type: "string", enum: blueprint.splitOptions.map(split => split.id) },
  slots: fixedObject(Object.fromEntries(contract.slots.map(slot => [slot.key, fixedObject({
    scores: fixedObject(Object.fromEntries(slot.candidates.map(candidate => [
      candidate.key, { type: "integer", minimum: 0, maximum: 100 },
    ]))),
    reason: { type: "string", maxLength: 180 },
  })]))),
  ...(blueprint.loadContext ? { loads: fixedObject(Object.fromEntries(contract.exercises.map(({ key, exercise }) => [
    key, exercise.equipment === "bodyweight"
      ? { type: "number", enum: [0] }
      : { type: "number", minimum: exercise.equipment === "dumbbells" ? 2.5 : 5,
        maximum: startingLoadLimit(exercise, blueprint), multipleOf: exercise.equipment === "dumbbells" ? 2.5 : 5 },
  ]))) } : {}),
  ...(blueprint.loadContext?.forecastVersion ? { forecasts: fixedObject(Object.fromEntries(contract.exercises.map(({ key }) => [key, fixedObject({
    gainPercentPerExposure: { type: "number", minimum: 0, maximum: 3 },
    maximumGainPercent: { type: "number", minimum: 0, maximum: 40 },
    adaptationExposures: { type: "integer", minimum: 1, maximum: 4 },
  })]))) } : {}),
  rationale: { type: "string", pattern: "\\S", maxLength: 900 },
  sourceIDs: { type: "array", minItems: 1, maxItems: 3, items: { type: "string", enum: SOURCE_IDS } },
});

const buildCandidatePool = (blueprint: Blueprint, contract: DecisionContract) => ({
  slots: contract.slots.map(({ key, splitID, sessionID, slot, candidates }) => ({
    key, splitID, sessionID, ...slot, candidateKeys: candidates.map(candidate => candidate.key),
  })),
  exercises: contract.exercises.map(({ key, exercise }) => ({
    key, name: exercise.name, equipment: exercise.equipment, difficulty: exercise.difficulty,
    movementPattern: exercise.movement_pattern, primaryMuscles: exercise.primary_muscles,
    ...(blueprint.loadContext ? {
      maximumStartingLoadPounds: startingLoadLimit(exercise, blueprint),
      loadBasis: exercise.equipment === "bodyweight" ? "bodyweight (zero external load)"
        : exercise.equipment === "dumbbells" && !exercise.name.toLowerCase().includes("goblet") ? "per hand" : "total external load",
    } : {}),
  })),
});

// Rectangular Hungarian assignment: maximize total AI fit under hard uniqueness
// constraints. Unlike greedy selection, a flexible slot cannot strand a slot
// with only one candidate. Forbidden edges remain forbidden even for tied scores.
const assignUnique = (
  slots: DecisionSlot[],
  score: (slot: DecisionSlot, exerciseKey: string) => number,
): Map<string, string> => {
  if (!slots.length) return new Map();
  const keys = [...new Set(slots.flatMap(slot => slot.candidates.map(candidate => candidate.key)))];
  if (keys.length < slots.length) throw new Error("catalog_unavailable:unique_assignment");
  // A score point must outweigh ALL candidate-order tie breakers. Likewise a
  // forbidden edge must outweigh ALL possible fit gains, even in a long chain.
  const tieBreakScale = 1 + slots.reduce((sum, slot) => sum + Math.max(0, slot.candidates.length - 1), 0);
  const forbidden = (slots.length + 1) * 101 * tieBreakScale;
  const costs = slots.map(slot => {
    const allowed = new Map(slot.candidates.map((candidate, index) => [candidate.key, index]));
    return keys.map(key => allowed.has(key) ? -score(slot, key) * tieBreakScale + allowed.get(key)! : forbidden);
  });
  const u = Array(slots.length + 1).fill(0), v = Array(keys.length + 1).fill(0);
  const owner = Array(keys.length + 1).fill(0), way = Array(keys.length + 1).fill(0);
  for (let row = 1; row <= slots.length; row++) {
    owner[0] = row;
    let column = 0;
    const minimum = Array(keys.length + 1).fill(Infinity), used = Array(keys.length + 1).fill(false);
    do {
      used[column] = true;
      const activeRow = owner[column];
      let delta = Infinity, next = 0;
      for (let j = 1; j <= keys.length; j++) if (!used[j]) {
        const cost = costs[activeRow - 1][j - 1] - u[activeRow] - v[j];
        if (cost < minimum[j]) { minimum[j] = cost; way[j] = column; }
        if (minimum[j] < delta) { delta = minimum[j]; next = j; }
      }
      for (let j = 0; j <= keys.length; j++) {
        if (used[j]) { u[owner[j]] += delta; v[j] -= delta; }
        else minimum[j] -= delta;
      }
      column = next;
    } while (owner[column] !== 0);
    do {
      const previous = way[column];
      owner[column] = owner[previous];
      column = previous;
    } while (column !== 0);
  }
  const result = new Map<string, string>();
  for (let j = 1; j <= keys.length; j++) if (owner[j]) {
    if (costs[owner[j] - 1][j - 1] === forbidden) throw new Error("catalog_unavailable:unique_assignment");
    result.set(slots[owner[j] - 1].key, keys[j - 1]);
  }
  return result;
};

const assignSplit = (splitID: string, blueprint: Blueprint, contract: DecisionContract,
  score: (slot: DecisionSlot, key: string) => number) => {
  const slots = contract.slots.filter(slot => slot.splitID === splitID);
  const groups = blueprint.allowsExerciseReuseAcrossSessions
    ? [...new Set(slots.map(slot => slot.sessionID))].map(id => slots.filter(slot => slot.sessionID === id))
    : [slots];
  return new Map(groups.flatMap(group => [...assignUnique(group, score)]));
};

const requireExactKeys = (value: unknown, keys: string[], code: string) => {
  if (!value || typeof value !== "object" || Array.isArray(value) ||
      Object.keys(value).length !== keys.length || keys.some(key => !Object.hasOwn(value, key))) invalidSelection(code);
};

// Keep complete sentences if a provider hits its character budget. Never surface
// half a sentence; deterministic fallback describes only enforced constraints.
const completeSentences = (value: string, fallback: string) => {
  const cleaned = value.trim();
  if (/[.!?]["”’']?$/.test(cleaned)) return cleaned;
  const endings = [...cleaned.matchAll(/[.!?](?:["”’'])?(?=\s|$)/g)];
  const last = endings.at(-1);
  return last ? cleaned.slice(0, last.index! + last[0].length).trim() : fallback;
};

const assembleSelection = (decisions: PlanDecisions, blueprint: Blueprint, catalog: CatalogExercise[],
  contract: DecisionContract): PlanSelection => {
  requireExactKeys(decisions, ["selectedSplitID", "slots", "rationale", "sourceIDs", ...(blueprint.loadContext ? ["loads"] : []), ...(blueprint.loadContext?.forecastVersion ? ["forecasts"] : [])], "decision_shape");
  const split = blueprint.splitOptions.find(split => split.id === decisions.selectedSplitID);
  if (!split) return invalidSelection("decision_split");
  requireExactKeys(decisions.slots, contract.slots.map(slot => slot.key), "decision_slots");
  for (const slot of contract.slots) {
    const decision = decisions.slots[slot.key];
    requireExactKeys(decision, ["scores", "reason"], "decision_slot_shape");
    requireExactKeys(decision.scores, slot.candidates.map(candidate => candidate.key), "decision_candidates");
    if (typeof decision.reason !== "string" || decision.reason.length > 180) return invalidSelection("decision_reason");
    if (Object.values(decision.scores).some(score => !Number.isInteger(score) || score < 0 || score > 100)) return invalidSelection("decision_scores");
  }
  if (blueprint.loadContext) {
    requireExactKeys(decisions.loads, contract.exercises.map(candidate => candidate.key), "decision_load_coverage");
    for (const { key, exercise } of contract.exercises) {
      const load = decisions.loads![key], step = exercise.equipment === "dumbbells" ? 2.5 : 5;
      if (!Number.isFinite(load) || (exercise.equipment === "bodyweight" ? load !== 0 :
        load < step || load > startingLoadLimit(exercise, blueprint) || load % step !== 0)) return invalidSelection("decision_load_bounds");
    }
  }
  if (blueprint.loadContext?.forecastVersion) {
    requireExactKeys(decisions.forecasts, contract.exercises.map(candidate => candidate.key), "forecast_coverage");
    for (const f of Object.values(decisions.forecasts!)) {
      requireExactKeys(f, ["gainPercentPerExposure", "maximumGainPercent", "adaptationExposures"], "forecast_shape");
      if (!validForecast(f)) return invalidSelection("forecast_bounds");
    }
  }
  const score = (slot: DecisionSlot, key: string) => decisions.slots[slot.key].scores[key];
  const assigned = assignSplit(split.id, blueprint, contract, score);
  const primaryKeys = new Set(assigned.values());
  const byKey = new Map(contract.exercises.map(candidate => [candidate.key, candidate.exercise]));
  const requiredKeys = new Set<string>();
  const selection: PlanSelection = {
    selectedSplitID: split.id, rationale: completeSentences(decisions.rationale,
      `${split.title} fits your training schedule and equipment. The plan balances major muscle groups and changes workload across its training phases.`), sourceIDs: decisions.sourceIDs, model: "",
    sessions: split.sessions.map(session => ({
      sessionID: session.id, title: session.title,
      exercises: contract.slots.filter(slot => slot.splitID === split.id && slot.sessionID === session.id).map(slot => {
        const key = assigned.get(slot.key)!;
        const alternatives = slot.candidates.filter(candidate => !primaryKeys.has(candidate.key))
          .sort((a, b) => score(slot, b.key) - score(slot, a.key)).slice(0, 3);
        [key, ...alternatives.map(candidate => candidate.key)].forEach(key => requiredKeys.add(key));
        return { slotID: slot.slot.id, catalogExerciseID: byKey.get(key)!.id,
          substitutionIDs: alternatives.map(candidate => candidate.exercise.id),
          selectionReason: completeSentences(decisions.slots[slot.key].reason, "Matches the required movement, muscle target and available equipment.") };
      }),
    })),
    ...(blueprint.loadContext ? { loadEstimates: [] } : {}),
  };
  if (blueprint.loadContext) selection.loadEstimates = [...requiredKeys].map(key => ({
    catalogExerciseID: byKey.get(key)!.id, loadPounds: decisions.loads![key],
    ...(blueprint.loadContext?.forecastVersion ? { progression: decisions.forecasts![key] } : {}),
  }));
  // Retain the independent mobile wire-contract validator as defense in depth.
  validateSelection(selection, blueprint, catalog);
  return selection;
};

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
  if (!selection.rationale?.trim()) return invalidSelection("missing_rationale");
  if (blueprint.policyVersion >= 10 && !/[.!?]["”’']?$/.test(selection.rationale.trim())) return invalidSelection("incomplete_rationale");
  if (!Array.isArray(selection.sourceIDs) || !selection.sourceIDs.length || selection.sourceIDs.some(id => !SOURCE_IDS.includes(id))) return invalidSelection("evidence_references");
  const split = blueprint.splitOptions.find((option) => option.id === selection.selectedSplitID);
  if (!split || selection.sessions.length !== split.sessions.length) return invalidSelection("session_coverage");
  const catalogByID = new Map(catalog.map((exercise) => [exercise.id, exercise]));
  const selectedIDs = new Set<string>();
  const substitutionIDs: string[] = [];

  selection.sessions.forEach((session, sessionIndex) => {
    const sessionExerciseIDs = new Set<string>();
    const expectedSession = split.sessions[sessionIndex];
    if (session.sessionID !== expectedSession.id || session.exercises.length !== expectedSession.slots.length) {
      return invalidSelection("session_order_or_slots");
    }
    session.exercises.forEach((selected, exerciseIndex) => {
      const slot = expectedSession.slots[exerciseIndex];
      if (selected.slotID !== slot.id) return invalidSelection("slot_order");
      const exercise = catalogByID.get(selected.catalogExerciseID);
      if (!exercise || !slot.acceptedPatterns.includes(exercise.movement_pattern) || !muscleIntentMatches(exercise, slot)) return invalidSelection("primary_movement");
      if (!equipmentCompatible(exercise, blueprint) || !experienceCompatible(exercise, blueprint) || (blueprint.excludedExerciseIDs ?? []).includes(exercise.id)) return invalidSelection("primary_compatibility");
      if (sessionExerciseIDs.has(exercise.id)) return invalidSelection("duplicate_primary_in_session");
      if (!blueprint.allowsExerciseReuseAcrossSessions && selectedIDs.has(exercise.id)) return invalidSelection("duplicate_primary_in_week");
      sessionExerciseIDs.add(exercise.id);
      selectedIDs.add(exercise.id);
      selected.substitutionIDs.forEach((id) => {
        const substitute = catalogByID.get(id);
        if (!substitute || id === exercise.id || !slot.acceptedPatterns.includes(substitute.movement_pattern) || !muscleIntentMatches(substitute, slot) ||
          !equipmentCompatible(substitute, blueprint) || !experienceCompatible(substitute, blueprint) || (blueprint.excludedExerciseIDs ?? []).includes(id)) {
          return invalidSelection("substitution_compatibility");
        }
        substitutionIDs.push(id);
      });
      if (new Set(selected.substitutionIDs).size !== selected.substitutionIDs.length) return invalidSelection("duplicate_substitution");
    });
  });
  if (substitutionIDs.some((id) => selectedIDs.has(id))) return invalidSelection("substitution_is_primary");
  if (blueprint.loadContext) {
    const required = new Set([...selectedIDs, ...substitutionIDs]);
    const seen = new Set<string>();
    for (const estimate of selection.loadEstimates ?? []) {
      const exercise = catalogByID.get(estimate.catalogExerciseID);
      if (!exercise || !required.has(exercise.id) || seen.has(exercise.id) || !Number.isFinite(estimate.loadPounds)) return invalidSelection("load_identity");
      const step = exercise.equipment === "dumbbells" ? 2.5 : 5;
      const load = estimate.loadPounds;
      if (exercise.equipment === "bodyweight" ? load !== 0 : load < step || load > startingLoadLimit(exercise, blueprint) || Math.abs(load / step - Math.round(load / step)) > 0.001) return invalidSelection("load_bounds_or_increment");
      if (blueprint.loadContext.forecastVersion && !validForecast(estimate.progression)) return invalidSelection("forecast_bounds");
      seen.add(exercise.id);
    }
    if (seen.size !== required.size) return invalidSelection("load_coverage");
  }
};

const cachedSelectionIsUsable = (selection: PlanSelection, blueprint: Blueprint, catalog: CatalogExercise[]) => {
  try {
    validateSelection(selection, blueprint, catalog);
    return true;
  } catch {
    // A rolling deployment can cache an older output contract for a newer
    // blueprint. Rebuild it; never replay a result the current client rejects.
    return false;
  }
};

Deno.serve(async (request) => {
  if (request.method !== "POST") return json(405, { error: "method_not_allowed" });
  const startedAt = Date.now();
  let jobID: string | null = null;
  let failedSelection: unknown = null;
  let lastProviderRequestID: string | null = null;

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

    const [existing, catalog] = await Promise.all([
      getExistingJob(user.id, input.requestHash), loadCatalog(input.blueprint),
    ]);
    if (existing?.status === "completed" && existing.result && cachedSelectionIsUsable(existing.result, input.blueprint, catalog)) {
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
    const contract = buildDecisionContract(input.blueprint, catalog);
    const candidatePool = buildCandidatePool(input.blueprint, contract);
    const providerResponse = await fetch("https://api.openai.com/v1/responses", {
      method: "POST",
      signal: AbortSignal.timeout(120_000),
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
              "You select exercises, estimate initial working weights and infer bounded load-progression envelopes for Recon. The immutable blueprint owns workload, frequency, sets, reps, recovery, cardio and nutrition; the compiler applies your envelope within fixed progression limits.",
              "Choose a supplied split. For every fixed slot key, score EACH candidate key 0–100 for this user's goal, training history, equipment, target muscles, exact reps and the whole weekly programme. Higher means better fit. Use meaningful differences, not identical scores. Include a short reason describing what matters for that slot, without naming a winning exercise (the server resolves competing choices jointly).",
              "Do not assemble sessions, copy catalog IDs, choose substitutions or enforce uniqueness yourself. The server maximizes your total scores subject to workout uniqueness and movement constraints, then selects the highest-scored unused alternatives. Every candidate is prefiltered for hard compatibility. Score fitness for this particular slot, not exercise popularity.",
              input.blueprint.allowsExerciseReuseAcrossSessions
                ? "Repeating a main lift on different days is allowed and useful for practice."
                : "This client requires unique primary exercises across the entire week. Do not repeat any primary exercise in another session.",
              "Write the rationale in two short complete sentences, under 350 characters, explaining this user's split and progression. Use one complete sentence under 140 characters per slot reason. Finish sentences with punctuation. Slot reasons must describe exercise fit without quoting sets, reps or weights, because those change between blocks. Do not repeat generic caveats or invent calorie numbers.",
              "Anchor slots stay stable for the whole programme. Signature and some support slots may rotate only at block boundaries, so give them useful same-pattern variants instead of near-identical novelty.",
              "Prefer simple, stable movements with strong target-muscle overlap. Respect the named program's purpose and equipment constraints. Use focus regions only as a tie-breaker; preserve balanced training.",
              input.blueprint.loadContext
                ? "Fill each fixed loads key with that candidate's conservative first working weight. Use recentLifts when supplied, prioritizing recent same-exercise working sets and their rep count. If history is absent, infer from reported experience and liftingRecency. For a novice without demonstrated bodyweight strength, favor incline push-ups, adjustable-angle rows and band-assisted pull-ups; do not assume they can perform repeated unassisted pull-ups or elevated-feet push-ups. An intermediate who is currently lifting is not a beginner merely because the app has no logged sets. Choose a credible working target at the opening rep/RIR prescription, rather than resetting all unlogged lifters to novice loads. Caps are outer plausibility limits, not suggested weights. Use supplied calorieBalanceFraction for the nutrition context; do not invent a deficit. These are working-weight estimates, never measured 1RM. Use loadContext, exact rep targets, opening-block effort, movement complexity and equipment. If a candidate appears in multiple slots, estimate for the more demanding rep prescription. Do not use a sex multiplier or assume bodyweight predicts strength. Choose comfortable initial working weights, not the maximum cap. Use 0 external pounds for bodyweight; multiples of 2.5 pounds for dumbbells; multiples of 5 pounds for other equipment. Obey each candidate's loadBasis: usually PER HAND for dumbbells, but a goblet squat is one dumbbell TOTAL. Never exceed the candidate's maximumStartingLoadPounds. Barbell totals include the bar; for beginners score stable dumbbell/machine variants higher if an ordinary bar would be too heavy. Machine numbers are nominal stack settings, not comparable strength between machines. Do not claim these weights are proven safe or scientifically personalized. When forecasts are requested, infer a DISTINCT progression envelope for each candidate: gainPercentPerExposure (0 to 3 percent), maximumGainPercent (0 to 40 total), adaptationExposures (1 to 4 practices before growth). Count practice exposures, not calendar weeks; the compiler handles frequency, rep changes, recovery weeks and equipment rounding. Use goal/energy deficit, experience, return-to-training recency, age, body mass, height, recent same-lift history, movement complexity and opening dose together. Height/weight/age alone do not establish ability or a predictable growth rate; never apply sex or age stereotypes. Novices may have more early adaptation potential; experienced lifters and cutting programs generally warrant slower rates. Returning trainees need an opening adaptation period. For bodyweight, the same envelope advances reps, never invented external pounds. Zero growth is valid for maintenance/recovery, but do not freeze all exercises solely because there are no logged sets. Choose modest realistic envelopes, not all maximums. Explain the main progression assumptions in rationale."
                : "This older client does not accept starting weights.",
              `Allowed evidence source IDs: ${SOURCE_IDS.join(", ")}.`,
              `Blueprint: ${JSON.stringify(input.blueprint)}`,
              `Server-filtered candidates: ${JSON.stringify(candidatePool)}`,
            ].join(" "),
          }],
        }],
        text: {
          format: {
            type: "json_schema",
            name: "recon_plan_decisions_v3",
            strict: true,
            schema: outputSchema(input.blueprint, contract),
          },
        },
      }),
    });

    const providerRequestID = providerResponse.headers.get("x-request-id");
    lastProviderRequestID = providerRequestID;
    if (!providerResponse.ok) {
      const category = providerResponse.status === 429
        ? "rate_limited"
        : providerResponse.status >= 500 ? "provider_unavailable" : "provider_rejected";
      // Retain codes, never provider prose/headers that could contain request data.
      const rejection = await providerResponse.json().catch(() => null);
      const providerCode = rejection?.error?.code;
      const diagnostic = typeof providerCode === "string" && /^[a-zA-Z0-9_.-]{1,80}$/.test(providerCode)
        ? `${category}:${providerCode}` : category;
      if (jobID) await updateJob(jobID, {
        status: "failed",
        latency_ms: Date.now() - startedAt,
        provider_request_id: providerRequestID,
        sanitized_error_category: diagnostic,
      });
      return json(providerResponse.status === 429 ? 429 : 502, { error: category });
    }

    const result = await providerResponse.json() as Record<string, unknown>;
    if (result.status === "incomplete") return invalidSelection("provider_incomplete");
    const text = responseText(result);
    if (!text) return invalidSelection("missing_response_text");
    try { failedSelection = JSON.parse(text); }
    catch { return invalidSelection("invalid_json"); }
    const assembled = assembleSelection(failedSelection as PlanDecisions, input.blueprint, catalog, contract);
    const selection = { ...assembled, model, providerRequestID };

    if (jobID) await updateJob(jobID, {
      status: "completed",
      model,
      used_fallback: input.useFallbackModel,
      latency_ms: Date.now() - startedAt,
      provider_request_id: lastProviderRequestID,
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
      : error instanceof DOMException && ["TimeoutError", "AbortError"].includes(error.name) ? "provider_timeout"
      : message.includes("job_store") ? "job_store_unavailable"
      : "internal_error";
    if (jobID) {
      try {
        await updateJob(jobID, {
          status: "failed",
          latency_ms: Date.now() - startedAt,
          sanitized_error_category: error instanceof SelectionValidationError ? `invalid_output:${error.code}` : category,
          ...(failedSelection ? { result: failedSelection } : {}),
          ...(lastProviderRequestID ? { provider_request_id: lastProviderRequestID } : {}),
        });
      } catch { /* Monitoring failure must not expose request data. */ }
    }
    const status = category === "unauthorized" ? 401 : category === "catalog_unavailable" ? 503 : 502;
    return json(status, { error: category });
  }
});
