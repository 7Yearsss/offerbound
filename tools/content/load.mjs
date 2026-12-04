// Reads every track in /content: its _track.yaml and the knowledge-point files it lists.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import yaml from 'js-yaml';

export const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../content');

const read = (file) => {
  try {
    return yaml.load(fs.readFileSync(file, 'utf8'));
  } catch (e) {
    throw new Error(`${path.relative(root, file)}: ${e.reason ?? e.message} (line ${(e.mark?.line ?? 0) + 1})`);
  }
};

/** @returns {{ tracks: object[], points: Map<string, {file: string, data: object, track: string}> , strays: string[] }} */
export function loadContent() {
  const tracks = [];
  const points = new Map();
  const strays = [];
  for (const dir of fs.readdirSync(root, { withFileTypes: true })) {
    if (!dir.isDirectory()) continue;
    const trackDir = path.join(root, dir.name);
    const trackFile = path.join(trackDir, '_track.yaml');
    if (!fs.existsSync(trackFile)) continue;
    const track = read(trackFile);
    track._dir = dir.name;
    tracks.push(track);
    const listed = new Set((track.domains ?? []).flatMap((d) => (d.points ?? []).map((p) => p.id)));
    for (const f of fs.readdirSync(trackDir)) {
      if (!f.endsWith('.yaml') || f === '_track.yaml') continue;
      const id = f.replace(/\.yaml$/, '');
      const file = path.join(trackDir, f);
      if (!listed.has(id)) strays.push(path.relative(root, file));
      points.set(`${dir.name}/${id}`, { file: path.relative(root, file), data: read(file), track: dir.name });
    }
  }
  return { tracks, points, strays };
}
