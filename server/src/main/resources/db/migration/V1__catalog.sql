-- Catalog: the question bank imported from /content (docs/04-data-model.md).
-- Points keep their nested parts (card, rubric, questions) as JSONB: they are always read whole.

create table catalog_import (
    id          bigserial primary key,
    checksum    text        not null unique,
    bundle_version int      not null,
    point_count int         not null,
    imported_at timestamptz not null default now()
);

create table track (
    id      text primary key,
    title   text not null,
    kind    text not null check (kind in ('technical', 'behavioral')),
    levels  text[] not null,
    position int  not null
);

create table domain (
    id       text primary key,
    track_id text not null references track (id) on delete cascade,
    title    text not null,
    position int  not null
);

create table knowledge_point (
    id               text primary key,
    track_id         text  not null references track (id) on delete cascade,
    domain_id        text  not null references domain (id) on delete cascade,
    title            text  not null,
    levels           text[] not null,
    importance       int   not null check (importance between 1 and 3),
    priority         text,
    available        boolean not null default false,
    position         int   not null,
    prerequisites    text[] not null default '{}',
    card             jsonb,
    rubric           jsonb,
    common_mistakes  jsonb,
    follow_ups       jsonb,
    questions        jsonb,
    updated_at       timestamptz not null default now()
);

create index knowledge_point_domain on knowledge_point (domain_id, position);
