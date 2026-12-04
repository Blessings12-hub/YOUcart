// Anything the app remembers about "the person using it" must be forgotten, or switched, when a different person signs in.
// Each store registers a function here; the auth provider calls them all when the signed-in person changes
// (signing out, signing in, or one account replacing another).

type Listener = (userId: string | null) => void;
const listeners = new Set<Listener>();
let current: string | null | undefined;

export function onUserChange(listener: Listener): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

// Returns true when the person really changed.
export function setActiveUser(userId: string | null): boolean {
  if (current === userId) return false;
  current = userId;
  listeners.forEach((l) => {
    try { l(userId); } catch (e) { console.warn('[userScope] reset failed', e); }
  });
  return true;
}

export function activeUser(): string | null {
  return current ?? null;
}
