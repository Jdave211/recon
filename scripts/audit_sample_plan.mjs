// Real OpenAI call through the production handler; auth/job storage are isolated.
// Usage: node scripts/audit_sample_plan.mjs --live <sample-directory>
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { stripTypeScriptTypes } from 'node:module';
import { randomUUID, createHash } from 'node:crypto';
if (process.argv[2] !== '--live' || !process.argv[3] || !process.env.OPENAI_API_KEY) throw new Error('Explicit --live, sample directory and existing OPENAI_API_KEY required');
const directory = process.argv[3];
const blueprint = JSON.parse(readFileSync(join(directory, 'blueprint.json')));
const raw = JSON.parse(readFileSync(new URL('../Recon/Resources/exercises.normalized.json', import.meta.url)));
const catalog = raw.filter(x => x.planEligible && x.reviewStatus === 'reviewed').map(x => ({
  id: x.id, name: x.name, equipment: x.equipment, difficulty: x.difficulty,
  movement_pattern: x.movementPattern, primary_muscles: x.primaryMuscles,
  quality_score: x.qualityScore, review_status: x.reviewStatus, plan_eligible: x.planEligible, required_equipment: x.requiredEquipment ?? [],
}));
let handler;
const diagnostics = [];
const evidence = { mode: 'real OpenAI; production handler; local catalog and isolated auth/job storage', startedAt: new Date().toISOString(), providerCalls: 0 };
globalThis.Deno = { serve(fn) { handler = fn; }, env: { get(key) {
  return ({ SUPABASE_URL: 'https://sample.invalid', SUPABASE_SERVICE_ROLE_KEY: 'isolated-sample' })[key] ?? process.env[key];
} } };
const originalFetch = globalThis.fetch;
globalThis.fetch = async (url, options = {}) => {
  if (String(url) === 'https://api.openai.com/v1/responses') {
    evidence.providerCalls++;
    const body = JSON.parse(options.body);
    evidence.model = body.model;
    // Persist the prompt/schema but never request headers or credentials.
    writeFileSync(join(directory, 'provider-request.json'), JSON.stringify(body, null, 2));
    const response = await originalFetch(url, options);
    const data = await response.clone().json();
    evidence.providerStatus = response.status;
    evidence.usage = data.usage;
    if (response.ok) writeFileSync(join(directory, 'provider-response.json'), JSON.stringify(data, null, 2));
    else evidence.providerErrorCode = data.error?.code ?? 'unavailable';
    return response;
  }
  if (!String(url).startsWith('https://sample.invalid/')) throw new Error('Unexpected external request');
  if (String(url).includes('/exercise_catalog?')) return new Response(JSON.stringify(catalog));
  if (options.method === 'PATCH') {
    const data = JSON.parse(options.body);
    if (data.sanitized_error_category) diagnostics.push(data.sanitized_error_category);
    return new Response(null, { status: 204 });
  }
  if (options.method === 'POST') return new Response(null, { status: 201 });
  return new Response('[]');
};
const source = readFileSync(new URL('../supabase/functions/plan-build/index.ts', import.meta.url), 'utf8')
  .replace('import { json, requireUser } from "../_shared/http.ts";', 'const json = (status, body) => new Response(JSON.stringify(body), { status }); const requireUser = async () => ({ id: "fictional-sample" });');
await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(source)).toString('base64')}`);
try {
  const response = await handler(new Request('https://sample.invalid/plan-build', { method: 'POST', body: JSON.stringify({
    requestID: randomUUID(), profileID: randomUUID(), requestHash: createHash('sha256').update(JSON.stringify(blueprint)).digest('hex'), blueprint, useFallbackModel: false,
  }) }));
  const result = await response.json();
  evidence.handlerStatus = response.status;
  evidence.diagnostics = diagnostics;
  evidence.finishedAt = new Date().toISOString();
  writeFileSync(join(directory, 'run-evidence.json'), JSON.stringify(evidence, null, 2));
  if (!response.ok) throw new Error(`Sample generation failed: ${result.error}; ${diagnostics.join(', ')}`);
  writeFileSync(join(directory, 'selection.json'), JSON.stringify(result.selection, null, 2));
  console.log(JSON.stringify(evidence));
} finally { globalThis.fetch = originalFetch; }
