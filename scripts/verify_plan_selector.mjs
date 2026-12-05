// Run with Node 24+. Exercises the deployed selector's pure rules without HTTP.
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import assert from 'node:assert/strict';

let requestHandler;
globalThis.Deno = { serve(handler) { requestHandler = handler; }, env: { get() { return undefined; } } };
const source = readFileSync(new URL('../supabase/functions/plan-build/index.ts', import.meta.url), 'utf8')
  .replace('import { json, requireUser } from "../_shared/http.ts";', 'const json = (status, body) => new Response(JSON.stringify(body), { status }); const requireUser = async () => ({ id: "fixture-user" });')
  + '\nexport { candidatesFor, buildCandidatePool, validateSelection, startingLoadLimit, outputSchema, cachedSelectionIsUsable, buildDecisionContract, assembleSelection, assignUnique, completeSentences };';
const { candidatesFor, buildCandidatePool, validateSelection, startingLoadLimit, outputSchema, cachedSelectionIsUsable, buildDecisionContract, assembleSelection, assignUnique, completeSentences } = await import(
  `data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(source)).toString('base64')}`
);
const raw = JSON.parse(readFileSync(new URL('../Recon/Resources/exercises.normalized.json', import.meta.url)));
const catalog = raw.filter(x => x.planEligible && x.reviewStatus === 'reviewed').map(x => ({
  id: x.id, name: x.name, equipment: x.equipment, difficulty: x.difficulty,
  movement_pattern: x.movementPattern, primary_muscles: x.primaryMuscles,
  quality_score: x.qualityScore, review_status: x.reviewStatus, plan_eligible: x.planEligible, required_equipment: x.requiredEquipment ?? [],
}));
assert.ok(catalog.length > 100);
const slot = (id, pattern, muscles) => ({ id, legacySlotID: id, acceptedPatterns: [pattern], targetMuscles: muscles, role: 'support' });
const triceps = slot('triceps', 'armAccessory', ['triceps']);
const biceps = slot('biceps', 'armAccessory', ['biceps']);
const blueprint = { equipment: ['fullGym'], experience: 'beginner', allowsExerciseReuseAcrossSessions: true, excludedExerciseIDs: raw.filter(x => x.force === 'static').map(x => x.id),
  splitOptions: [{ id: 'push-pull', sessions: [{ id: 'push', slots: [triceps] }, { id: 'pull', slots: [biceps] }] }] };
for (const target of [triceps, biceps]) {
  const choices = candidatesFor(target, blueprint, catalog);
  assert.ok(choices.length);
  assert.ok(choices.every(x => x.primary_muscles.includes(target.id)));
}
const core = candidatesFor(slot('core', 'core', ['abdominals']), blueprint, catalog);
assert.ok(core.every(x => !blueprint.excludedExerciseIDs.includes(x.id)));
const tricepsID = candidatesFor(triceps, blueprint, catalog)[0].id;
const bicepsID = candidatesFor(biceps, blueprint, catalog)[0].id;
const selection = { selectedSplitID: 'push-pull', rationale: 'Verification fixture', sourceIDs: ['acsm_resistance_2026'], sessions: [
  { sessionID: 'push', exercises: [{ slotID: 'triceps', catalogExerciseID: tricepsID, substitutionIDs: [] }] },
  { sessionID: 'pull', exercises: [{ slotID: 'biceps', catalogExerciseID: bicepsID, substitutionIDs: [] }] },
] };
assert.doesNotThrow(() => validateSelection(selection, blueprint, catalog));
const invalid = structuredClone(selection);
invalid.sessions[0].exercises[0].catalogExerciseID = bicepsID;
assert.throws(() => validateSelection(invalid, blueprint, catalog));
const repeated = structuredClone(blueprint);
repeated.splitOptions[0].sessions[1].slots = [triceps];
const repeatSelection = structuredClone(selection);
repeatSelection.sessions[1].exercises[0] = { slotID: 'triceps', catalogExerciseID: tricepsID, substitutionIDs: [] };
assert.doesNotThrow(() => validateSelection(repeatSelection, repeated, catalog));
const legacy = structuredClone(repeated);
delete legacy.allowsExerciseReuseAcrossSessions;
assert.throws(() => validateSelection(repeatSelection, legacy, catalog));
repeated.splitOptions[0].sessions[0].slots.push(triceps);
repeatSelection.sessions[0].exercises.push(repeatSelection.sessions[0].exercises[0]);
assert.throws(() => validateSelection(repeatSelection, repeated, catalog));
const one = { ...blueprint, splitOptions: [{ id: 'one', sessions: [{ id: 'push', slots: [triceps] }] }] };
assert.doesNotThrow(() => buildDecisionContract(one, catalog.filter(x => x.id === tricepsID)));
console.error('PASS: server arm direction, static exclusions, empty substitutions, cross-day repeats, same-session duplicate rejection, one-candidate availability');

const loaded = { ...blueprint, loadContext: { bodyWeightPounds: 150, age: 30, experience: 'beginner', returningToTraining: false } };
const loads = { ...selection, loadEstimates: [tricepsID, bicepsID].map(id => ({ catalogExerciseID: id,
  loadPounds: startingLoadLimit(catalog.find(x => x.id === id), loaded) })) };
assert.doesNotThrow(() => validateSelection(loads, loaded, catalog));
assert.equal(cachedSelectionIsUsable(selection, loaded, catalog), false);
assert.equal(cachedSelectionIsUsable(loads, loaded, catalog), true);
assert.equal(cachedSelectionIsUsable(selection, blueprint, catalog), true);
assert.ok(outputSchema(loaded, buildDecisionContract(loaded, catalog)).required.includes('loads'));
assert.ok(!outputSchema(blueprint, buildDecisionContract(blueprint, catalog)).required.includes('loads'));
for (const bad of [undefined, [], [...loads.loadEstimates, loads.loadEstimates[0]],
  loads.loadEstimates.map(x => ({ ...x, loadPounds: 9999 })),
  loads.loadEstimates.map(x => ({ ...x, loadPounds: -1 })),
  loads.loadEstimates.map(x => ({ ...x, loadPounds: NaN }))]) {
  assert.throws(() => validateSelection({ ...loads, loadEstimates: bad }, loaded, catalog));
}
const forecastBlueprint = { ...loaded, loadContext: { ...loaded.loadContext, forecastVersion: 1, heightInches: 70, recentLifts: [] } };
const forecastContract = buildDecisionContract(forecastBlueprint, catalog);
const forecastDecisions = decisionsFor(forecastBlueprint, forecastContract, 10);
assert.ok(outputSchema(forecastBlueprint, forecastContract).required.includes('forecasts'));
assert.doesNotThrow(() => assembleSelection(forecastDecisions, forecastBlueprint, catalog, forecastContract));
assert.equal(cachedSelectionIsUsable(loads, forecastBlueprint, catalog), false);
for (const edit of [d => { delete d.forecasts; }, d => { delete d.forecasts[forecastContract.exercises[0].key]; },
  d => { d.forecasts[forecastContract.exercises[0].key].gainPercentPerExposure = 99; },
  d => { d.forecasts[forecastContract.exercises[0].key].maximumGainPercent = NaN; },
  d => { d.forecasts[forecastContract.exercises[0].key].adaptationExposures = 0; }]) {
  const bad = structuredClone(forecastDecisions); edit(bad);
  assert.throws(() => assembleSelection(bad, forecastBlueprint, catalog, forecastContract));
}
console.error('PASS: required AI forecasts, envelope bounds and legacy cached-plan invalidation');
assert.equal(completeSentences('A complete sentence. An unfinished ending', 'Fallback.'), 'A complete sentence.');
assert.equal(completeSentences('An unfinished ending', 'Fallback.'), 'Fallback.');
assert.equal(completeSentences('Use 2.5 lb increments. Keep form controlled.', 'Fallback.'), 'Use 2.5 lb increments. Keep form controlled.');
const revised = { ...loaded, loadContext: { ...loaded.loadContext, experience: 'intermediate', bodyWeightPounds: 185, startingLoadPolicyVersion: 2 } };
const knownBench = catalog.find(x => x.id === 'Barbell_Bench_Press_-_Medium_Grip');
assert.ok(startingLoadLimit(knownBench, revised) >= 135);
assert.equal(startingLoadLimit(knownBench, revised), startingLoadLimit(knownBench, { ...revised, loadContext: { ...revised.loadContext, age: 67 } }));
console.error('PASS: complete explanation sentences, revised experience limits and no age-only novice reset');
const db = catalog.find(x => x.equipment === 'dumbbells' && x.movement_pattern === 'horizontalPush');
assert.equal(startingLoadLimit(db, loaded), 20);
assert.equal(startingLoadLimit(db, { ...loaded, loadContext: { ...loaded.loadContext, experience: 'advanced' } }), 30);
const lowerLift = catalog.find(x => x.equipment === 'fullGym' && x.movement_pattern === 'squat');
assert.equal(startingLoadLimit(lowerLift, loaded), 65);
const bodyweight = catalog.find(x => x.equipment === 'bodyweight');
assert.equal(startingLoadLimit(bodyweight, loaded), 0);
console.error('PASS: load schema compatibility, required estimates, duplicates, finite values, bounds, unit-step fixtures and stale cached output rejection');


// Construct adversarial but schema-valid AI decisions. These are NOT live AI.
function decisionsFor(bp, contract, seed = 1) {
  let state = seed;
  const random = () => { state = (Math.imul(state, 1664525) + 1013904223) >>> 0; return state; };
  return {
    selectedSplitID: bp.splitOptions[0].id,
    slots: Object.fromEntries(contract.slots.map(slot => [slot.key, {
      scores: Object.fromEntries(slot.candidates.map(c => [c.key, random() % 101])),
      reason: 'Prefer stable movements matching this slot and the whole training week.',
    }])),
    ...(bp.loadContext ? { loads: Object.fromEntries(contract.exercises.map(({ key, exercise }) => {
      const step = exercise.equipment === 'dumbbells' ? 2.5 : 5;
      return [key, exercise.equipment === 'bodyweight' ? 0 : step * (1 + random() % (startingLoadLimit(exercise, bp) / step))];
    })) } : {}),
    ...(bp.loadContext?.forecastVersion ? { forecasts: Object.fromEntries(contract.exercises.map(({ key }) => [key, { gainPercentPerExposure: 2, maximumGainPercent: 30, adaptationExposures: 2 }])) } : {}),
    rationale: 'Regression fixture for complete whole-week construction.',
    sourceIDs: ['acsm_resistance_2026'],
  };
}

// Independent checker for the JSON Schema subset used by the real request.
// Checks that our fixtures actually obey the provider contract, including every
// required key, constrained number, enum, array bound and string pattern.
function checkSchema(schema, value) {
  if (schema.type === 'object') {
    assert.ok(value && typeof value === 'object' && !Array.isArray(value));
    assert.deepEqual(Object.keys(value).sort(), schema.required.toSorted());
    assert.equal(schema.additionalProperties, false);
    for (const [key, property] of Object.entries(schema.properties)) checkSchema(property, value[key]);
  } else if (schema.type === 'array') {
    assert.ok(Array.isArray(value));
    assert.ok(value.length >= schema.minItems && value.length <= schema.maxItems);
    value.forEach(item => checkSchema(schema.items, item));
  } else if (schema.type === 'string') {
    assert.equal(typeof value, 'string');
    if (schema.pattern) assert.match(value, new RegExp(schema.pattern));
    if (schema.maxLength) assert.ok(value.length <= schema.maxLength);
  } else {
    assert.ok(Number.isFinite(value));
    if (schema.type === 'integer') assert.ok(Number.isInteger(value));
    if (schema.minimum !== undefined) assert.ok(value >= schema.minimum);
    if (schema.maximum !== undefined) assert.ok(value <= schema.maximum);
    if (schema.multipleOf) assert.equal(value % schema.multipleOf, 0);
  }
  if (schema.enum) assert.ok(schema.enum.includes(value));
}

const exactBlueprint = JSON.parse(readFileSync(new URL('./fixtures/consistency-generation-blueprint.json', import.meta.url)));
let caseCount = 0;
const wireCases = [];
for (const base of [blueprint, loaded, exactBlueprint]) {
  for (const reuse of [false, true]) {
    const bp = { ...base, allowsExerciseReuseAcrossSessions: reuse };
    const contract = buildDecisionContract(bp, catalog);
    const schema = outputSchema(bp, contract);
    for (let seed = 0; seed < 100; seed++) {
      const decisions = decisionsFor(bp, contract, seed);
      // Repeated highest choices and all ties must still produce valid programs.
      if (seed === 0) for (const slot of Object.values(decisions.slots)) {
        for (const key of Object.keys(slot.scores)) slot.scores[key] = 100;
      }
      checkSchema(schema, decisions);
      const selection = assembleSelection(decisions, bp, catalog, contract);
      validateSelection(selection, bp, catalog);
      if (base === exactBlueprint && reuse) wireCases.push({ blueprint: bp, selection });
      assert.equal(selection.sessions.length, bp.splitOptions[0].sessions.length);
      caseCount++;
    }
  }
}

// Verify optimal assignment against exhaustive search on small random graphs,
// including narrow domains and the greedy trap: first slot A/B, second only A.
let assignmentChecks = 0;
for (let seed = 0; seed < 100; seed++) {
  const rows = Array.from({ length: 4 }, (_, i) => ({
    key: 's' + i, candidates: Array.from({ length: 5 }, (_, j) => ({ key: 'e' + j }))
      .filter((_, j) => j === i || (i * 31 + j * 7 + seed) % 3 !== 0),
  }));
  const score = (slot, key) => (Number(slot.key.slice(1)) * 17 + Number(key.slice(1)) * 13 + seed * 7) % 101;
  function best(i, used = new Set()) {
    if (i === rows.length) return 0;
    return Math.max(...rows[i].candidates.filter(c => !used.has(c.key)).map(c =>
      score(rows[i], c.key) + best(i + 1, new Set([...used, c.key]))));
  }
  const assignment = assignUnique(rows, score);
  assert.equal(rows.reduce((sum, slot) => sum + score(slot, assignment.get(slot.key)), 0), best(0));
  assignmentChecks++;
}
const trapped = [{ key: 'flexible', candidates: [{ key: 'A' }, { key: 'B' }] }, { key: 'onlyA', candidates: [{ key: 'A' }] }];
assert.deepEqual([...assignUnique(trapped, () => 100)].sort(), [['flexible', 'B'], ['onlyA', 'A']]);
assert.throws(() => assignUnique([{ key: 's1', candidates: [{ key: 'A' }] }, { key: 's2', candidates: [{ key: 'A' }] }], () => 100), /catalog_unavailable/);
// A fixed forbidden-edge penalty can be outweighed by a long chain of preferred
// choices. Hard constraints must dominate the total objective, not just one slot.
const chain = Array.from({ length: 36 }, (_, i) => ({ key: 's' + i,
  candidates: [{ key: 'e' + i }, ...(i < 35 ? [{ key: 'e' + (i + 1) }] : [])] }));
const chainAssignment = assignUnique(chain, (slot, key) => key === 'e' + slot.key.slice(1) ? 0 : 100);
chain.forEach(slot => assert.equal(chainAssignment.get(slot.key), 'e' + slot.key.slice(1)));

const contract = buildDecisionContract(loaded, catalog);
const decisions = decisionsFor(loaded, contract);
const goodSchema = outputSchema(loaded, contract);
assert.equal(goodSchema.properties.sessions, undefined); // The model cannot lose/reorder sessions.
assert.equal(goodSchema.properties.loadEstimates, undefined); // No free-form ID/load joins.
for (const mutate of [
  d => { delete d.loads[contract.exercises[0].key]; },
  d => { d.loads[contract.exercises[0].key] = 9999; },
  d => { delete d.slots[contract.slots[0].key]; },
  d => { d.slots[contract.slots[0].key].scores.unknown = 100; },
  d => { d.slots[contract.slots[0].key].scores[contract.slots[0].candidates[0].key] = -1; },
]) {
  const broken = structuredClone(decisions); mutate(broken);
  assert.throws(() => checkSchema(goodSchema, broken));
  assert.throws(() => assembleSelection(broken, loaded, catalog, contract));
}
// Changing the AI preference really changes the selected exercise.
const firstSlot = contract.slots[0];
const preferenceA = structuredClone(decisions), preferenceB = structuredClone(decisions);
for (const d of [preferenceA, preferenceB]) for (const key of Object.keys(d.slots[firstSlot.key].scores)) d.slots[firstSlot.key].scores[key] = 0;
preferenceA.slots[firstSlot.key].scores[firstSlot.candidates[0].key] = 100;
preferenceB.slots[firstSlot.key].scores[firstSlot.candidates[1].key] = 100;
assert.notEqual(assembleSelection(preferenceA, loaded, catalog, contract).sessions[0].exercises[0].catalogExerciseID,
  assembleSelection(preferenceB, loaded, catalog, contract).sessions[0].exercises[0].catalogExerciseID);
console.error('PASS: ' + caseCount + ' schema-valid decision variants; ' + assignmentChecks + ' optimal-assignment comparisons; exact failed blueprint, preferences, narrow pools, fixed coverage, loads and legacy compatibility');

// Full HTTP handler: one provider call, deterministic assembly, validated cache,
// precise failure diagnostics. No credentials or external requests are used.
const originalFetch = globalThis.fetch;
globalThis.Deno.env.get = key => ({ SUPABASE_URL: 'https://fixture.invalid', SUPABASE_SERVICE_ROLE_KEY: 'fixture', OPENAI_API_KEY: 'fixture' })[key];
async function runHandler(output, bp = loaded, existing = [], providerStatus = 200, records = catalog) {
  let providerCalls = 0;
  const updates = [];
  globalThis.fetch = async (url, options = {}) => {
    if (String(url).startsWith('https://api.openai.com/')) {
      providerCalls++;
      const body = JSON.parse(options.body);
      assert.equal(body.text.format.name, 'recon_plan_decisions_v3');
      assert.equal(body.text.format.strict, true);
      return new Response(JSON.stringify({ output: [{ content: [{ type: 'output_text', text: JSON.stringify(output) }] }] }), { status: providerStatus });
    }
    if (String(url).includes('/exercise_catalog?')) return new Response(JSON.stringify(records));
    if (options.method === 'PATCH') { updates.push(JSON.parse(options.body)); return new Response(null, { status: 204 }); }
    if (options.method === 'POST') return new Response(null, { status: 201 });
    return new Response(JSON.stringify(existing));
  };
  const response = await requestHandler(new Request('https://fixture.invalid/plan-build', { method: 'POST', body: JSON.stringify({
    requestID: 'fixture-job', profileID: 'fixture-profile', requestHash: 'a'.repeat(64),
    blueprint: { ...bp, policyVersion: bp.policyVersion ?? 1, catalogVersion: bp.catalogVersion ?? 'fixture' }, useFallbackModel: false,
  }) }));
  return { response, body: await response.json(), providerCalls, updates };
}
try {
  const forecastResponse = await runHandler(forecastDecisions, forecastBlueprint);
  assert.equal(forecastResponse.response.status, 200);
  validateSelection(forecastResponse.body.selection, forecastBlueprint, catalog);
  const missingForecast = structuredClone(forecastDecisions); delete missingForecast.forecasts;
  const rejectedForecast = await runHandler(missingForecast, forecastBlueprint);
  assert.equal(rejectedForecast.response.status, 502);
  assert.equal(rejectedForecast.updates.at(-1).sanitized_error_category, 'invalid_output:decision_shape');
  const complete = await runHandler(decisions);
  assert.equal(complete.response.status, 200);
  assert.equal(complete.providerCalls, 1);
  validateSelection(complete.body.selection, loaded, catalog);
  const missingLoad = structuredClone(decisions); delete missingLoad.loads[contract.exercises[0].key];
  const invalid = await runHandler(missingLoad);
  assert.equal(invalid.response.status, 502);
  assert.equal(invalid.providerCalls, 1); // No second slow request trying to repair bookkeeping.
  assert.equal(invalid.updates.at(-1).sanitized_error_category, 'invalid_output:decision_load_coverage');
  assert.deepEqual(invalid.updates.at(-1).result, missingLoad);
  const exactContract = buildDecisionContract(exactBlueprint, catalog);
  const exact = await runHandler(decisionsFor(exactBlueprint, exactContract), exactBlueprint);
  assert.equal(exact.response.status, 200);
  assert.deepEqual(exact.body.selection.sessions.map(s => s.title), ['Upper', 'Lower', 'Full Body']);
  assert.equal(exact.body.selection.sessions.reduce((n, s) => n + s.exercises.length, 0), 15);
  validateSelection(exact.body.selection, exactBlueprint, catalog);
  const cached = await runHandler(null, loaded, [{ id: 'existing', status: 'completed', result: complete.body.selection }]);
  assert.equal(cached.providerCalls, 0);
  assert.equal(cached.body.resumed, true);
  const stale = await runHandler(decisions, loaded, [{ id: 'existing', status: 'completed', result: selection }]);
  assert.equal(stale.providerCalls, 1);
  assert.equal(stale.response.status, 200);
  const noCatalog = await runHandler(decisions, loaded, [], 200, catalog.filter(x => x.id === tricepsID));
  assert.equal(noCatalog.response.status, 503);
  assert.equal(noCatalog.providerCalls, 0);
  const busy = await runHandler(null, loaded, [], 429);
  assert.equal(busy.response.status, 429);
  assert.equal(busy.providerCalls, 1);
  console.error('PASS: actual handler, exact failed request, cache hit/rebuild, preflight failure, rate limit and retained diagnostic');
  if (process.argv.includes('--wire-fixture')) process.stdout.write(JSON.stringify(wireCases));
  if (process.argv.includes('--blueprint-matrix')) {
    const blueprints = JSON.parse(readFileSync(0, 'utf8'));
    const selections = blueprints.map((bp, index) => {
      const contract = buildDecisionContract(bp, catalog);
      const decisions = decisionsFor(bp, contract, index);
      checkSchema(outputSchema(bp, contract), decisions);
      return { blueprint: bp, selection: assembleSelection(decisions, bp, catalog, contract) };
    });
    console.error('PASS: ' + selections.length + ' production Swift blueprints assembled by production server');
    process.stdout.write(JSON.stringify(selections));
  }
} finally { globalThis.fetch = originalFetch; }
