import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { json, requireUser } from "../_shared/http.ts";

const EXPORT_TABLES = [
  "profiles",
  "goal_cycles",
  "profile_training_days",
  "profile_equipment",
  "profile_activity_preferences",
  "goal_muscle_priorities",
  "plan_revisions",
  "workout_programs",
  "workout_program_sessions",
  "workout_program_exercises",
  "workout_program_substitutions",
  "schedule_items",
  "workout_sessions",
  "workout_exercise_logs",
  "workout_set_logs",
  "workout_item_completions",
  "exercise_substitution_preferences",
  "manual_activity_logs",
  "nutrition_days",
  "food_entries",
  "weight_logs",
  "body_checkins",
  "body_measurements",
  "daily_checkins",
  "progress_scores",
  "weekly_reviews",
  "plan_adjustments",
  "achievements",
  "app_devices",
  "plan_generation_jobs",
  "diagnostic_events",
  "legacy_migration_errors",
  "recon_records",
] as const;

Deno.serve(async (request) => {
  if (request.method !== "GET" && request.method !== "POST") {
    return json(405, { error: "method_not_allowed" });
  }

  try {
    const user = await requireUser(request);
    const client = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    );
    const records: Record<string, unknown[]> = {};
    for (const table of EXPORT_TABLES) {
      const { data, error } = await client.from(table).select("*").eq("user_id", user.id);
      if (error) return json(500, { error: "account_export_failed", table });
      records[table] = data ?? [];
    }
    return json(200, {
      exported_at: new Date().toISOString(),
      schema_version: 2,
      user_id: user.id,
      records,
      exclusions: ["progress_photos", "anatomy_geometry", "apple_health_samples", "health_source_identifiers", "health_connection_state"],
    });
  } catch (error) {
    return json(String(error).includes("unauthorized") ? 401 : 500, { error: "account_export_failed" });
  }
});
