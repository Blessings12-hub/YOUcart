// Moving through a form one part at a time. Pure, so it can be tested.
export function clampStep(step: number, count: number): number {
  if (count <= 1) return 0;
  return Math.min(count - 1, Math.max(0, Math.floor(Number.isFinite(step) ? step : 0)));
}
