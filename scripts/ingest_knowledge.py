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
