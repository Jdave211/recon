#!/bin/bash
# Runs production planning logic on macOS, not an iOS simulator.
set -euo pipefail
repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_dir"
node scripts/enrich_substitution_roles.mjs --check
verification_dir="$(mktemp -d /tmp/recon-programming.XXXXXX)"
sources=(
  Recon/Domain/Models.swift
  Recon/Domain/AIPlanModels.swift
  Recon/Domain/SwiftDataModels.swift
  Recon/Domain/DateHelpers.swift
  Recon/Services/WorkoutPlanner.swift
  Recon/Services/WorkoutSubstitutionEngine.swift
  Recon/Services/PlanBlueprintBuilder.swift
  Recon/Services/ExerciseCatalogService.swift
  Recon/Services/NutritionCalculator.swift
  Recon/Services/ProgressEngine.swift
  Recon/Services/PlanAdvisor.swift
  Recon/Services/BodyProgressAnalyzer.swift
  Recon/Services/HealthDataService.swift
  Recon/Services/AnatomyMorphEngine.swift
  Recon/Services/BodyScanService.swift
  scripts/verify_program_recipes.swift
)
xcrun swiftc -O -parse-as-library -o "$verification_dir/verify-programs" "${sources[@]}"
cp Recon/Resources/exercises.normalized.json "$verification_dir/exercises.normalized.json"
"$verification_dir/verify-programs" "$@"
for argument in "$@"; do
  if [[ "$argument" == "--swap-audit" || "$argument" == "--performance" ]]; then exit 0; fi
done
node scripts/verify_plan_selector.mjs --wire-fixture | "$verification_dir/verify-programs" --selector-replay
"$verification_dir/verify-programs" --export-blueprints "$@" | node scripts/verify_plan_selector.mjs --blueprint-matrix | "$verification_dir/verify-programs" --selector-replay
