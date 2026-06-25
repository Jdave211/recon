# Recon Trainer Agent

This is the backend-style training intelligence layer for Recon. It uses the OpenAI Agents SDK plus deterministic tools for macro calculation and local exercise-catalog search.

Run a CLI smoke test:

```bash
cd trainer_agent
uv run python main.py --profile data/sample_profile.json
```

Run as a local HTTP service:

```bash
cd trainer_agent
PORT=8765 uv run python main.py
curl -fsS http://127.0.0.1:8765/health
curl -fsS -X POST http://127.0.0.1:8765/plan \
  -H 'content-type: application/json' \
  --data @data/sample_profile.json
```

The iOS app should call this through Supabase Edge Functions or another backend later. Do not ship `OPENAI_API_KEY` in the iOS app.
