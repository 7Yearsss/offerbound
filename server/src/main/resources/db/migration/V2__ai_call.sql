-- One row per model call (docs/12-ai-integration.md §4.5): cost, latency and failures per prompt version and model.
create table ai_call (
    id             bigint generated always as identity primary key,
    created_at     timestamptz not null default now(),
    prompt_id      text        not null,
    prompt_version text,
    tier           text        not null,
    model          text,
    input_tokens   int         not null default 0,
    output_tokens  int         not null default 0,
    latency_ms     bigint      not null default 0,
    ok             boolean     not null,
    error          text
);

create index ai_call_prompt_created on ai_call (prompt_id, created_at);
