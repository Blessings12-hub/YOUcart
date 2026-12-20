// Compares a secret sent by a caller with the secrets we accept, without stopping at the first wrong character
// (so the time taken does not hint how much of a guess was right). Each function folder is deployed on its own,
// so this small file is copied into retention-worker as well; keep the two identical.
export function secretMatches(given: string | null | undefined, allowed: readonly string[]): boolean {
  if (!given) return false;
  const enc = new TextEncoder();
  const a = enc.encode(given);
  let ok = false;
  for (const s of allowed) {
    if (!s) continue;
    const b = enc.encode(s);
    let diff = a.length ^ b.length;
    const n = Math.max(a.length, b.length);
    for (let i = 0; i < n; i++) diff |= (a[i] ?? 0) ^ (b[i] ?? 0);
    if (diff === 0) ok = true; // keep looping over every accepted secret
  }
  return ok;
}
