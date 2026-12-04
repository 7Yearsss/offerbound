// Mirrors OfflineFeedbackEngine in OfferboundCore (words, stem, mentions), so the validator can
// check that reference answers earn their rubric and that unrelated answers earn nothing.
export const words = (t) => t.toLowerCase().split(/[^\p{L}\p{N}-]+/u).filter(Boolean);
export const stem = (w) => {
  for (const s of ['ing', 'ies', 'es', 'ed', 's']) if (w.length > s.length + 3 && w.endsWith(s)) return w.slice(0, -s.length);
  return w;
};
export const mentions = (keyword, flat, terms) => {
  const parts = words(keyword);
  if (!parts.length) return false;
  if (flat.includes(' ' + parts.join(' '))) return true;
  return parts.every((p) => terms.has(stem(p)));
};
/** Which rubric items an answer covers. */
export function covered(answer, rubric) {
  const spoken = words(answer);
  const terms = new Set(spoken.map(stem));
  const flat = ' ' + spoken.join(' ') + ' ';
  return rubric.filter((r) => (r.keywords ?? []).some((k) => mentions(k, flat, terms))).map((r) => r.id);
}

/** Answers that say nothing about any topic; none of them may earn a rubric item. */
export const OFF_TOPIC = [
  'I would add more servers and use a queue and maybe some caching to make it faster overall.',
  "Honestly I'm not sure. I think it depends on a lot of things and I would need to look into it more before deciding anything.",
  'Um, so, yeah, basically you just kind of do it step by step and then you test it and see if it works, and if not you try again.',
  'That is a great question. I have worked on many projects with many different teams and technologies over the years.',
];
