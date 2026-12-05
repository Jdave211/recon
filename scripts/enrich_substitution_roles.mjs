#!/usr/bin/env node
// Mechanical enrichment only: never changes planning eligibility or review status.
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const path = fileURLToPath(new URL('../Recon/Resources/exercises.normalized.json', import.meta.url));
const catalog = JSON.parse(fs.readFileSync(path, 'utf8'));

function role(exercise) {
  const pattern = exercise.movementPattern;
  if (!pattern) return null;
  const name = exercise.name.toLowerCase().replace(/[^a-z0-9]+/g, ' ');
  if (pattern === 'horizontalPush') {
    return /fly|crossover|pec deck/.test(name) ? 'chestIsolation' : 'chestPress';
  }
  if (pattern === 'hinge') {
    return /hip thrust|glute bridge/.test(name) ? 'hipExtension' : 'loadedHinge';
  }
  if (pattern === 'core') {
    if (exercise.force === 'static' || /plank|pallof/.test(name)) return 'coreStability';
    if (/twist|rotation/.test(name)) return 'coreRotation';
    if (/side bend|side crunch|heel touch/.test(name)) return 'coreLateralFlexion';
    return 'coreFlexion';
  }
  if (pattern === 'armAccessory') return `arm:${[...exercise.primaryMuscles].sort().join('+')}`;
  return pattern;
}

let changed = 0;
for (const exercise of catalog) {
  const value = role(exercise);
  if (exercise.substitutionRole !== value) changed++;
  exercise.substitutionRole = value;
}
if (process.argv.includes('--write')) fs.writeFileSync(path, `${JSON.stringify(catalog, null, 2)}\n`);
console.log(JSON.stringify({ total: catalog.length, withRole: catalog.filter(e => e.substitutionRole).length,
  reviewedWithRole: catalog.filter(e => e.planEligible && e.reviewStatus === 'reviewed' && e.substitutionRole).length,
  changed, written: process.argv.includes('--write') }));
if (process.argv.includes('--check') && changed > 0) process.exitCode = 1;
