#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
from dataclasses import dataclass, asdict
from pathlib import Path
from typing import Any


REPO_ROOT = Path(__file__).resolve().parents[1]
SOURCE_REGISTRY = REPO_ROOT / "data" / "knowledge" / "sources.json"
OUTPUT_PATH = REPO_ROOT / "data" / "knowledge" / "recon_knowledge.jsonl"


@dataclass(frozen=True)
class KnowledgeRecord:
    id: str
    claim: str
    goal: str
    experienceLevel: str
    equipment: str
    routinePattern: str
    evidenceType: str
    sourceUrl: str
    sourceId: str
    license: str
    confidence: float
    reviewStatus: str


SEED_CLAIMS: list[dict[str, str]] = [
    {
        "id": "cdc_weight_loss_rate",
        "sourceId": "cdc_weight_loss_steps",
        "claim": "A gradual cutting pace is preferred; Recon should default to roughly 1-2 lb per week or a similar percentage-based rate and avoid promising faster fat loss.",
        "goal": "cut",
        "experienceLevel": "any",
        "equipment": "any",
        "routinePattern": "timeline_safety",
    },
    {
        "id": "acsm_activity_floor",
        "sourceId": "acsm_activity_guidelines",
        "claim": "Healthy adults should include regular aerobic activity and at least two weekly muscle-strengthening sessions; Recon can infer cardio and steps as support work instead of adding calories back automatically.",
        "goal": "cut",
        "experienceLevel": "any",
        "equipment": "any",
        "routinePattern": "activity_baseline",
    },
    {
        "id": "issn_deficit_surplus_principle",
        "sourceId": "issn_body_composition",
        "claim": "Fat loss is driven by a sustained calorie deficit, while lean-mass gain requires a calorie surplus that supports resistance training demands.",
        "goal": "any",
        "experienceLevel": "any",
        "equipment": "any",
        "routinePattern": "nutrition_foundation",
    },
    {
        "id": "issn_protein_cutting",
        "sourceId": "issn_body_composition",
        "claim": "Higher protein targets are useful during hypocaloric cutting, especially for leaner or resistance-trained users trying to retain lean mass.",
        "goal": "cut",
        "experienceLevel": "intermediate_advanced",
        "equipment": "any",
        "routinePattern": "macro_priority",
    },
    {
        "id": "acsm_training_frequency",
        "sourceId": "acsm_resistance_progression",
        "claim": "Training frequency should scale with experience: novices commonly need fewer weekly lifting days than intermediate or advanced lifters.",
        "goal": "any",
        "experienceLevel": "any",
        "equipment": "any",
        "routinePattern": "training_frequency",
    },
    {
        "id": "reddit_terms_guardrail",
        "sourceId": "reddit_data_api_terms",
        "claim": "Reddit user content must not be used to train or fine-tune AI models without permission from the applicable rights holders; use only allowed API/licensed/wiki-style sources with attribution.",
        "goal": "any",
        "experienceLevel": "any",
        "equipment": "any",
        "routinePattern": "source_compliance",
    },
]


def claim(
    record_id: str,
    source_id: str,
    text: str,
    pattern: str,
    goal: str = "any",
    experience: str = "any",
    equipment: str = "any",
) -> dict[str, str]:
    return {
        "id": record_id,
        "sourceId": source_id,
        "claim": text,
        "goal": goal,
        "experienceLevel": experience,
        "equipment": equipment,
        "routinePattern": pattern,
    }


SEED_CLAIMS.extend([
    claim("acsm_consistency_first", "acsm_resistance_2026", "Consistent resistance training produces more value than unnecessary program complexity for healthy adults.", "program_adherence"),
    claim("acsm_all_major_groups", "acsm_resistance_2026", "A balanced program should train all major muscle groups rather than specializing at the expense of basic movement coverage.", "balanced_volume"),
    claim("acsm_twice_weekly_exposure", "acsm_resistance_2026", "Training major muscle groups at least twice weekly is a practical default when schedule and recovery allow.", "training_frequency"),
    claim("acsm_progressive_effort", "acsm_resistance_2026", "Strength and muscle adaptations require progressively challenging resistance work, but every set does not need to reach failure.", "progression"),
    claim("acsm_strength_heavier_loads", "acsm_resistance_2026", "Heavier loading is particularly useful when the training priority is maximal strength.", "strength_progression"),
    claim("acsm_hypertrophy_volume", "acsm_resistance_2026", "Weekly training volume is an important input for hypertrophy and should rise only when recovery and execution support it.", "volume_progression", goal="bulk"),
    claim("acsm_equipment_flexible", "acsm_resistance_2026", "Resistance training can be effective with machines, free weights, bands, or bodyweight when movements are progressively challenging.", "equipment_selection"),
    claim("acsm_beginner_simple", "acsm_resistance_2026", "Beginners benefit from simple repeatable programs that establish technique and consistency before added complexity.", "beginner_programming", experience="beginner"),
    claim("acsm_advanced_individualize", "acsm_resistance_2026", "More experienced lifters may need greater individualization of volume, load, and exercise selection.", "advanced_programming", experience="advanced"),
    claim("acsm_no_failure_requirement", "acsm_resistance_2026", "Training to momentary muscle failure is not required on every set for meaningful strength or hypertrophy progress.", "effort_management"),
    claim("rt_cut_preserves_ffm", "rt_weight_loss_meta_2025", "Adding resistance exercise during dietary weight loss helps attenuate loss of fat-free mass.", "cut_strength_retention", goal="cut"),
    claim("rt_cut_strength_benefit", "rt_weight_loss_meta_2025", "Resistance exercise during dietary weight loss improves strength outcomes compared with diet-only interventions.", "cut_performance", goal="cut"),
    claim("rt_cut_scale_context", "rt_weight_loss_meta_2025", "Resistance exercise can improve body-composition outcomes during a cut even when scale-weight change is similar.", "weight_stall_context", goal="cut"),
    claim("rt_cut_keep_lifting", "rt_weight_loss_meta_2025", "A cut should retain resistance training instead of replacing lifting with cardio alone.", "cut_program_structure", goal="cut"),
    claim("rt_cut_recovery", "rt_weight_loss_meta_2025", "Cutting plans should preserve useful resistance work while managing recoverable volume under lower energy intake.", "cut_recovery", goal="cut"),
    claim("protein_exercising_range", "issn_protein_exercise", "Most healthy exercising adults can support training with total daily protein around 1.4-2.0 grams per kilogram of body weight.", "protein_target"),
    claim("protein_cut_higher", "issn_protein_exercise", "Resistance-trained people in a calorie deficit may benefit from protein above general exercising ranges to retain lean mass.", "cut_protein", goal="cut", experience="intermediate_advanced"),
    claim("protein_daily_priority", "issn_protein_exercise", "Meeting an appropriate total daily protein target matters more than pursuing a narrow post-workout timing window.", "protein_adherence"),
    claim("protein_training_synergy", "issn_protein_exercise", "Resistance exercise and adequate protein work together to support muscle protein synthesis.", "training_nutrition_connection"),
    claim("protein_distribution", "issn_nutrient_timing", "Distributing protein across several eating occasions can support muscle protein synthesis, but Recon should not prescribe specific meals.", "protein_distribution"),
    claim("carbs_training_demand", "issn_nutrient_timing", "Carbohydrate availability can support demanding training, so training-day carbohydrates may be higher while weekly calories remain controlled.", "macro_cycling"),
    claim("energy_balance_fat_loss", "issn_body_composition", "A sustained energy deficit is the primary nutrition condition for weight loss.", "cut_energy_balance", goal="cut"),
    claim("energy_balance_gain", "issn_body_composition", "A modest energy surplus can support mass gain, while an unnecessarily large surplus increases unwanted weight gain risk.", "bulk_energy_balance", goal="bulk"),
    claim("diet_pattern_flexible", "issn_body_composition", "Multiple dietary patterns can change body composition when calorie and protein targets are met; adherence should guide the choice.", "diet_flexibility"),
    claim("slower_loss_leaner_users", "issn_body_composition", "Slower rates of loss are generally more appropriate as a person becomes leaner or more resistance trained.", "timeline_safety", goal="cut", experience="intermediate_advanced"),
    claim("hhs_aerobic_range", "hhs_physical_activity_guidelines", "Adults should build toward 150-300 weekly minutes of moderate aerobic activity, or an equivalent vigorous amount, for broad health benefits.", "activity_baseline"),
    claim("hhs_strength_floor", "hhs_physical_activity_guidelines", "Adults should perform muscle-strengthening activity on at least two days each week.", "strength_frequency"),
    claim("hhs_move_more", "hhs_physical_activity_guidelines", "Some physical activity is better than none, and inactive users should build volume gradually.", "activity_ramp"),
    claim("hhs_spread_activity", "hhs_physical_activity_guidelines", "Weekly aerobic activity can be distributed across the week rather than forced into fixed weekend sessions.", "activity_distribution"),
    claim("monitor_food_helpful", "digital_self_monitoring_review", "Consistent digital self-monitoring of food intake is associated with better weight-loss outcomes than sparse monitoring.", "nutrition_logging", goal="cut"),
    claim("monitor_weight_helpful", "digital_self_monitoring_review", "Regular weight self-monitoring provides useful feedback when interpreted as a trend rather than a single reading.", "weight_logging"),
    claim("monitoring_burden", "digital_self_monitoring_review", "Self-monitoring must remain quick enough to sustain; incomplete logging should prompt simpler actions before target changes.", "adherence_coaching"),
    claim("weighing_trend_not_judgment", "self_weighing_meta", "Regular self-weighing can support weight management when presented as neutral feedback rather than judgment.", "weight_feedback"),
    claim("weighing_frequency_consistent", "self_weighing_meta", "Consistent weigh-ins improve trend confidence; multiple same-day readings should not receive extra credit.", "weight_confidence"),
    claim("deficit_strength_vs_mass", "energy_deficiency_rt_meta", "Energy deficiency can impair lean-mass gains even when strength is maintained, so a bulk should not use a deficit.", "bulk_energy_safety", goal="bulk"),
    claim("deficit_size_recovery", "energy_deficiency_rt_meta", "Large prolonged energy deficits can compromise lean-mass outcomes, supporting conservative deficit caps during resistance training.", "cut_deficit_cap", goal="cut"),
])


def load_sources(path: Path) -> dict[str, dict[str, Any]]:
    sources = json.loads(path.read_text())
    return {source["id"]: source for source in sources}


def build_records(sources: dict[str, dict[str, Any]]) -> list[KnowledgeRecord]:
    records: list[KnowledgeRecord] = []
    for seed in SEED_CLAIMS:
        source = sources[seed["sourceId"]]
        records.append(
            KnowledgeRecord(
                id=seed["id"],
                claim=seed["claim"],
                goal=seed["goal"],
                experienceLevel=seed["experienceLevel"],
                equipment=seed["equipment"],
                routinePattern=seed["routinePattern"],
                evidenceType=source["sourceType"],
                sourceUrl=source["url"],
                sourceId=source["id"],
                license=source["license"],
                confidence=float(source["confidence"]),
                reviewStatus=source["reviewStatus"],
            )
        )
    return records


def validate_records(records: list[KnowledgeRecord]) -> None:
    seen: set[str] = set()
    for record in records:
        if record.id in seen:
            raise ValueError(f"duplicate knowledge id: {record.id}")
        seen.add(record.id)
        if record.reviewStatus not in {"reviewed", "needs_review", "excluded"}:
            raise ValueError(f"{record.id} has invalid reviewStatus")
        if record.sourceId == "reddit_data_api_terms" and record.routinePattern != "source_compliance":
            raise ValueError("Reddit terms source can only be used as a compliance guardrail without licensed content.")


def write_jsonl(records: list[KnowledgeRecord], output_path: Path) -> None:
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with output_path.open("w") as handle:
        for record in records:
            handle.write(json.dumps(asdict(record), sort_keys=True) + "\n")


def main() -> None:
    parser = argparse.ArgumentParser(description="Build Recon's grounded coaching knowledge corpus.")
    parser.add_argument("--sources", type=Path, default=SOURCE_REGISTRY)
    parser.add_argument("--output", type=Path, default=OUTPUT_PATH)
    args = parser.parse_args()

    sources = load_sources(args.sources)
    records = build_records(sources)
    validate_records(records)
    write_jsonl(records, args.output)
    print(f"wrote {len(records)} knowledge records to {args.output}")


if __name__ == "__main__":
    main()
