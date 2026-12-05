// When someone moves from the AI helper to a person, the conversation so far is offered as the start of their message.
// It is kept in memory only (never saved) and used once.
let pending: string | null = null;

export function setHandoff(text: string): void { pending = text; }
export function takeHandoff(): string | null {
  const t = pending;
  pending = null;
  return t;
}
