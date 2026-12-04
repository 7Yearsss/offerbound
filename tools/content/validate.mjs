// Checks the question bank against the format in content/README.md. Exits 1 on any error.
//   node validate.mjs            all tracks
//   node validate.mjs --strict   also fail on warnings (used before publishing)
import { loadContent } from './load.mjs';
import { covered, OFF_TOPIC } from './scoring.mjs';

const strict = process.argv.includes('--strict');
const errors = [];
const warnings = [];
const err = (where, msg) => errors.push(`${where}: ${msg}`);
const warn = (where, msg) => warnings.push(`${where}: ${msg}`);

const STATUS = ['todo', 'draft', 'reviewed', 'published'];
const LEVELS = ['junior', 'mid', 'senior'];
const KINDS = ['technical', 'behavioral'];
const isStr = (v) => typeof v === 'string' && v.trim().length > 0;
const intIn = (v, lo, hi) => Number.isInteger(v) && v >= lo && v <= hi;

const { tracks, points, strays } = loadContent();
for (const s of strays) err(s, 'file is not listed in its _track.yaml');

const allIds = new Set();
for (const t of tracks) {
  const at = `${t._dir}/_track.yaml`;
  if (t.id !== t._dir) err(at, `id "${t.id}" must match the folder name "${t._dir}"`);
  if (!isStr(t.title)) err(at, 'missing title');
  if (t.kind !== undefined && !KINDS.includes(t.kind)) err(at, `kind must be one of ${KINDS.join(', ')}`);
  if (!Array.isArray(t.levels) || !t.levels.every((l) => LEVELS.includes(l))) err(at, 'levels must list junior / mid / senior');
  if (!Array.isArray(t.domains) || t.domains.length === 0) { err(at, 'needs at least one domain'); continue; }
  const domainIds = new Set();
  for (const d of t.domains) {
    if (!isStr(d.id) || !isStr(d.title)) err(at, 'every domain needs id and title');
    if (domainIds.has(d.id)) err(at, `duplicate domain ${d.id}`);
    domainIds.add(d.id);
    for (const p of d.points ?? []) {
      if (!isStr(p.id)) { err(at, `domain ${d.id} has a point without id`); continue; }
      if (allIds.has(p.id)) err(at, `knowledge point id ${p.id} is used twice (ids are global)`);
      allIds.add(p.id);
      if (!['p0', 'p1', 'p2'].includes(p.priority)) err(at, `${p.id}: priority must be p0, p1 or p2`);
      if (!STATUS.includes(p.status)) err(at, `${p.id}: status must be one of ${STATUS.join(', ')}`);
      const entry = points.get(`${t._dir}/${p.id}`);
      if (p.status === 'todo') {
        if (entry) err(at, `${p.id}: has a file but is marked todo`);
        continue;
      }
      if (!entry) { err(at, `${p.id}: marked ${p.status} but ${t._dir}/${p.id}.yaml is missing`); continue; }
      if (entry.data.status !== p.status) err(entry.file, `status "${entry.data.status}" differs from _track.yaml ("${p.status}")`);
      if (entry.data.domain !== d.id) err(entry.file, `domain "${entry.data.domain}" but listed under "${d.id}"`);
    }
  }
}

for (const { file, data: k, track } of points.values()) {
  const kind = tracks.find((t) => t._dir === track)?.kind ?? 'technical';
  if (k.id !== file.split(/[\\/]/).pop().replace(/\.yaml$/, '')) err(file, 'id must match the file name');
  if (!isStr(k.title)) err(file, 'missing title');
  if (!Array.isArray(k.level) || k.level.length === 0 || !k.level.every((l) => LEVELS.includes(l))) err(file, 'level must list junior / mid / senior');
  if (!intIn(k.importance, 1, 3)) err(file, 'importance must be 1–3');
  for (const pre of k.prerequisites ?? []) if (!allIds.has(pre)) err(file, `prerequisite ${pre} is not in any track`);

  const card = k.card ?? {};
  if (!isStr(card.summary)) err(file, 'card.summary is required');
  if (!Array.isArray(card.key_points) || card.key_points.length < 3) err(file, 'card.key_points needs at least 3 items');
  if (kind === 'technical' && !isStr(card.example)) warn(file, 'card.example is empty');

  const rubric = Array.isArray(k.rubric) ? k.rubric : [];
  if (rubric.length < 3) err(file, 'rubric needs at least 3 items');
  const rIds = new Set();
  for (const r of rubric) {
    if (!isStr(r.id) || !isStr(r.text)) { err(file, 'every rubric item needs id and text'); continue; }
    if (rIds.has(r.id)) err(file, `duplicate rubric id ${r.id}`);
    rIds.add(r.id);
    if (!intIn(r.weight, 1, 3)) err(file, `rubric ${r.id}: weight must be 1–3`);
    if (r.keywords === undefined) warn(file, `rubric ${r.id}: no keywords (used for on-device feedback and speech hot words)`);
    else if (!Array.isArray(r.keywords) || r.keywords.length < 2 || !r.keywords.every(isStr)) err(file, `rubric ${r.id}: keywords must list at least 2 phrases`);
    if (Array.isArray(r.anchors)) {
      for (const a of r.anchors) if (!intIn(a.score, 0, 5) || !isStr(a.example)) err(file, `rubric ${r.id}: anchors need score 0–5 and example`);
    }
  }
  if (!rubric.some((r) => r.core)) err(file, 'at least one rubric item must be core: true');

  if (!Array.isArray(k.common_mistakes) || k.common_mistakes.length < 2) warn(file, 'fewer than 2 common_mistakes');
  if (!Array.isArray(k.follow_ups) || k.follow_ups.length < 2) warn(file, 'fewer than 2 follow_ups');

  const qs = Array.isArray(k.questions) ? k.questions : [];
  if (qs.length < 2) err(file, 'needs at least 2 questions');
  const qIds = new Set();
  for (const q of qs) {
    const at = `${file} ${q.id ?? '?'}`;
    if (!isStr(q.id)) err(file, 'every question needs an id');
    if (qIds.has(q.id)) err(file, `duplicate question id ${q.id}`);
    qIds.add(q.id);
    if (!isStr(q.prompt)) err(at, 'prompt is required');
    if (!intIn(q.difficulty, 1, 3)) err(at, 'difficulty must be 1–3');
    if (!intIn(q.time_sec, 30, 600)) err(at, 'time_sec must be 30–600');
    if (!Array.isArray(q.rubric) || q.rubric.length === 0) err(at, 'rubric must list at least one rubric id');
    for (const r of q.rubric ?? []) if (!rIds.has(r)) err(at, `rubric id ${r} is not defined`);
    if (!isStr(q.reference_answer)) err(at, 'reference_answer is required');
    else {
      const words = q.reference_answer.trim().split(/\s+/).length;
      if (words < 40) warn(at, `reference_answer is short (${words} words)`);
      if (words > 330) warn(at, `reference_answer is long (${words} words); keep it speakable in about 2 minutes`);
      // The on-device scorer must give the reference full marks and an unrelated answer nothing.
      const asked = rubric.filter((r) => (q.rubric ?? []).includes(r.id) && Array.isArray(r.keywords));
      const got = covered(q.reference_answer, asked);
      const missed = asked.filter((r) => !got.includes(r.id)).map((r) => r.id);
      if (missed.length) err(at, `reference_answer doesn't hit the keywords of ${missed.join(', ')}`);
      for (const off of OFF_TOPIC) {
        const leaked = covered(off, asked);
        if (leaked.length) err(at, `an off-topic answer earns ${leaked.join(', ')}: keywords too generic ("${off.slice(0, 40)}…")`);
      }
    }
  }
  if (!Array.isArray(k.sources) || k.sources.length < 2) err(file, 'needs at least 2 sources');
  if (!STATUS.includes(k.status) || k.status === 'todo') err(file, 'status must be draft, reviewed or published');
}

const total = [...points.values()].length;
const listed = tracks.reduce((n, t) => n + t.domains.reduce((m, d) => m + (d.points?.length ?? 0), 0), 0);
for (const w of warnings) console.log(`warn  ${w}`);
for (const e of errors) console.log(`error ${e}`);
console.log(`\n${tracks.length} tracks, ${listed} knowledge points listed, ${total} written · ${errors.length} errors, ${warnings.length} warnings`);
process.exit(errors.length || (strict && warnings.length) ? 1 : 0);
