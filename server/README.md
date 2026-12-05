# Offerbound server

Python 3.12 · FastAPI · SQLAlchemy 2 (async, psycopg 3) · Alembic · PostgreSQL. Managed with [uv](https://docs.astral.sh/uv/).

```
docker compose -f server/docker-compose.yml up -d
cd server && uv sync && uv run uvicorn app.main:app --reload
```

Startup migrates the schema and imports the question bank (the same `content.json` the app ships), skipping the import
when its checksum is unchanged.

- `GET /api/v1/catalog/tracks`: every track, with written and planned point counts
- `GET /api/v1/catalog/tracks/{id}`: domains and points of one track
- `GET /api/v1/catalog/points/{id}`: one point with its full content (404 while it is only planned)
- `POST /api/v1/devices/challenge`, `POST /api/v1/devices`, `POST /api/v1/devices/session`: App Attest device
  registration and tokens (`APP_ATTEST_REQUIRED=false` allows unattested devices for the simulator)
- `GET /api/v1/me`: the device and today's AI quota
- `GET/DELETE /api/v1/profile`, `POST /api/v1/profile/documents`, `DELETE /api/v1/profile/documents/{id}`: the
  candidate's documents (text extracted on the phone) and the profile drawn from them
- `POST /api/v1/voice/session`: a LiveKit room token for a real-time voice interview, with the interviewer
  dispatched into it (needs `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`)
- `POST /api/v1/profile/questions`: deep-dive and behavioral questions about the candidate's own work, each with
  a rubric; graded through feedback and mock with `pointId: "personal"`
- `POST /api/v1/mock/follow-up`: the AI interviewer's follow-up after an answer, or null to move on
- `POST /api/v1/feedback` (bearer token + `X-App-Assertion` over the body): grades one answer, streamed as server-sent events (`item`… `overall`, `done`, or `error`)
- `GET /health`

Catalog responses carry ETags. AI is off until `AI_GATEWAY_URL`, `AI_GATEWAY_KEY` and `AI_MODELS_FAST` /
`AI_MODELS_STRONG` (comma-separated, in failover order) are set; see `app/settings.py`.

Layout: `app/catalog` (question bank), `app/ai` (gateway client, structured output, prompts in `app/prompts`, call log),
`app/account` (devices, App Attest, tokens, quota), `app/feedback` (Judge, Coach). Module boundaries are checked by `lint-imports`.

Checks: `uv run ruff check . && uv run pyright && uv run lint-imports && uv run pytest`. Postgres tests use
`TEST_DATABASE_URL` when set, else start a testcontainer (needs Docker).

Image, built from the repository root: `docker build -f server/Dockerfile .`

## Voice interviewer

The real-time interviewer is a separate process (`app/voice/worker.py`, the `voice` extra), built with
`docker build -f server/Dockerfile.voice .` and run next to the API with the same database and AI settings plus the
LiveKit keys and `ELEVEN_API_KEY`. Locally: `uv sync --extra voice` then `uv run python -m app.voice.worker dev`
against a `livekit-server --dev` instance.
