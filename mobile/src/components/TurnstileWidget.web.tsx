import { createElement, useEffect, useRef } from 'react';

import { SCRIPT_URL, siteKey, type CaptchaAction } from '../domain/turnstile';

// Website version: loads Cloudflare's script once and draws the check in place.
type Props = { action: CaptchaAction; onToken: (token: string | null) => void; onError?: (code: string) => void };

type TurnstileApi = {
  render: (el: HTMLElement, opts: Record<string, unknown>) => string;
  remove: (id: string) => void;
};

function loadScript(): Promise<TurnstileApi> {
  const w = window as unknown as { turnstile?: TurnstileApi; __turnstileLoading?: Promise<TurnstileApi> };
  if (w.turnstile) return Promise.resolve(w.turnstile);
  if (!w.__turnstileLoading) {
    w.__turnstileLoading = new Promise<TurnstileApi>((resolve, reject) => {
      const s = document.createElement('script');
      s.src = `${SCRIPT_URL}?render=explicit`;
      s.async = true;
      s.onload = () => (w.turnstile ? resolve(w.turnstile) : reject(new Error('Turnstile did not start')));
      s.onerror = () => { w.__turnstileLoading = undefined; reject(new Error('Turnstile could not be loaded')); };
      document.head.appendChild(s);
    });
  }
  return w.__turnstileLoading;
}

export function TurnstileWidget({ action, onToken, onError }: Props) {
  const ref = useRef<HTMLElement | null>(null);
  const key = siteKey();

  useEffect(() => {
    if (!key || !ref.current) return undefined;
    let widgetId: string | null = null;
    let api: TurnstileApi | null = null;
    let cancelled = false;
    loadScript()
      .then((t) => {
        if (cancelled || !ref.current) return;
        api = t;
        widgetId = t.render(ref.current, {
          sitekey: key,
          action,
          callback: (token: string) => onToken(token),
          'expired-callback': () => onToken(null),
          'error-callback': (code?: unknown) => { onToken(null); onError?.(String(code ?? '')); return true; },
          retry: 'auto',
          'retry-interval': 4000,
          'refresh-expired': 'auto',
        });
      })
      .catch(() => { onToken(null); onError?.('200500'); });
    return () => {
      cancelled = true;
      if (api && widgetId) api.remove(widgetId);
    };
  }, [key, action, onToken, onError]);

  if (!key) return null;
  return createElement('div', { ref, style: { display: 'flex', justifyContent: 'center', minHeight: 65 }, 'aria-label': 'Security check' });
}
