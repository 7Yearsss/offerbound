// Bundles the question bank as one JSON file the app ships with, so practice works before the server exists.
//   node build.mjs                 drafts included (development)
//   node build.mjs --published     only reviewed / published points (release builds)
import fs from 'node:fs';
import path from 'node:path';
import { loadContent, root } from './load.mjs';

const publishedOnly = process.argv.includes('--published');
const out = path.resolve(root, '../ios/Packages/OfferboundKit/Sources/OfferboundCore/Resources/content.json');
const keep = (status) => (publishedOnly ? ['reviewed', 'published'].includes(status) : status !== 'todo');

const { tracks, points } = loadContent();
const bundle = {
  version: 1,
  tracks: tracks
    .sort((a, b) => (a.order ?? 99) - (b.order ?? 99) || a.id.localeCompare(b.id))
    .map((t) => ({
      id: t.id,
      title: t.title,
      kind: t.kind ?? 'technical',
      levels: t.levels,
      domains: t.domains.map((d) => ({
        id: d.id,
        title: d.title,
        points: (d.points ?? []).map((p) => ({ id: p.id, priority: p.priority, available: keep(p.status) })),
      })),
    })),
  points: [...points.values()]
    .filter(({ data }) => keep(data.status))
    .map(({ data: k, track }) => ({
      id: k.id,
      track,
      title: k.title,
      domain: k.domain,
      levels: k.level,
      importance: k.importance,
      prerequisites: k.prerequisites ?? [],
      card: { summary: k.card.summary, keyPoints: k.card.key_points, example: k.card.example ?? null },
      rubric: k.rubric.map((r) => ({ id: r.id, text: r.text, weight: r.weight, core: !!r.core, keywords: r.keywords ?? [] })),
      commonMistakes: k.common_mistakes ?? [],
      followUps: k.follow_ups ?? [],
      questions: k.questions.map((q) => ({
        id: q.id,
        prompt: q.prompt.trim(),
        difficulty: q.difficulty,
        timeSec: q.time_sec,
        rubric: q.rubric,
        referenceAnswer: q.reference_answer.trim().replace(/\s+/g, ' '),
      })),
    }))
    .sort((a, b) => a.id.localeCompare(b.id)),
};

fs.mkdirSync(path.dirname(out), { recursive: true });
fs.writeFileSync(out, JSON.stringify(bundle, null, 1) + '\n');
console.log(`wrote ${path.relative(process.cwd(), out)}: ${bundle.tracks.length} tracks, ${bundle.points.length} knowledge points`);
