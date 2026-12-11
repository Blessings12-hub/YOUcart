// "3 of 8 done" for a long form. The total is what an empty form would still need, so the bar only moves forward as answers are filled in.
export type Progress = { done: number; total: number; percent: number };

export function formProgress(totalAtStart: number, stillMissing: number): Progress {
  const total = Math.max(1, Math.floor(totalAtStart));
  const left = Math.min(total, Math.max(0, Math.floor(stillMissing)));
  const done = total - left;
  return { done, total, percent: Math.round((done / total) * 100) };
}
