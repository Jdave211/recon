# Recon Coach Service

This service explains Recon's deterministic plan and finds licensed exercise substitutions. It cannot generate calorie, macro, timeline, activity, or workout targets.

```bash
cd trainer_agent
uv run python main.py --request data/sample_coach_request.json
```

Run the HTTP service:

```bash
PORT=8765 uv run python main.py --serve
curl -fsS http://127.0.0.1:8765/health
curl -fsS -X POST http://127.0.0.1:8765/coach \
  -H 'content-type: application/json' \
  --data @data/sample_coach_request.json
```

The request includes an immutable `PlanContext` created by the Swift planner. Every response must cite reviewed source IDs. `/plan` returns `410` by design.

Keep `OPENAI_API_KEY`, Bodygram credentials, and every provider secret on the server. The iOS app must call this service through an authenticated backend.
