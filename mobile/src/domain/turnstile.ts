// Cloudflare Turnstile (a "are you a person?" check). The check runs on the phone or website and produces a one-time token.
// The token is sent with sign-in, sign-up, password-reset and code requests. Supabase Auth then verifies it with Cloudflare
// ("siteverify") using the SECRET key that you paste into Supabase, so this app never holds the secret.
// If no site key is set, the check is simply not shown and nothing changes.

export type CaptchaAction = 'sign_in' | 'sign_up' | 'password_reset' | 'phone_code' | 'resend_confirmation';

export const SCRIPT_URL = 'https://challenges.cloudflare.com/turnstile/v0/api.js';

// Site keys look like 0x4AAAAAAA... (letters, digits, _ and -). Anything else is ignored rather than put into a page.
export function cleanSiteKey(raw: string | undefined | null): string | null {
  const key = (raw ?? '').trim();
  return /^[0-9A-Za-z_-]{8,64}$/.test(key) ? key : null;
}

export function siteKey(): string | null {
  return cleanSiteKey(process.env.EXPO_PUBLIC_TURNSTILE_SITE_KEY);
}

// Plain words for a failed check, by Cloudflare's error code. Codes: developers.cloudflare.com/turnstile (client-side errors).
// The first group means the site's check is set up wrongly (nothing the visitor can fix); the rest are about the phone or network.
export function captchaHelp(code: string | null | undefined): string {
  const c = (code ?? '').trim();
  if (/^(110100|110110|110200|400020|400021|400070)$/.test(c)) {
    return 'The security check is not set up for this address yet. This is our mistake, not yours. Please tell us in Help.';
  }
  if (/^(110600|200100)$/.test(c)) {
    return 'The date or time on your phone looks wrong. Set it to automatic in your phone settings, then try again.';
  }
  if (c === '200500') {
    return 'Something on your phone or network is blocking the security check. Turn off any VPN, ad blocker, data saver or private DNS, then try again.';
  }
  return 'Your browser did not pass the security check. Update Chrome, turn off any VPN, ad blocker or data saver, or switch between Wi-Fi and mobile data, then try again.';
}

// What the person should see if they press the button before the check has finished.
export function captchaProblem(needed: boolean, token: string | null): string | null {
  if (!needed) return null;
  return token ? null : 'Please wait a moment for the security check to finish, then try again.';
}

// Supabase accepts the token in `options.captchaToken`. Undefined when the check is not in use.
export function captchaOptions(token: string | null): { captchaToken: string } | undefined {
  return token ? { captchaToken: token } : undefined;
}

export type WidgetMessage = { type: 'token'; token: string } | { type: 'expired' } | { type: 'error'; code?: string };

export function parseWidgetMessage(data: unknown): WidgetMessage | null {
  if (typeof data !== 'string' || data.length > 4096) return null;
  try {
    const o = JSON.parse(data) as { type?: unknown; token?: unknown };
    if (o.type === 'token' && typeof o.token === 'string' && o.token.length > 0 && o.token.length <= 2048) return { type: 'token', token: o.token };
    if (o.type === 'expired') return { type: 'expired' };
    if (o.type === 'error') {
      const code = (o as { code?: unknown }).code;
      return typeof code === 'string' && /^[0-9A-Za-z_-]{1,20}$/.test(code) ? { type: 'error', code } : { type: 'error' };
    }
  } catch {
    // not ours
  }
  return null;
}

// The page shown inside the phone app's WebView. The key and action are checked before they are placed in the page.
export function widgetHtml(key: string, action: CaptchaAction): string {
  const safeKey = cleanSiteKey(key);
  if (!safeKey || !/^[a-z_]{1,32}$/.test(action)) return '';
  return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{margin:0;padding:0;background:transparent;display:flex;justify-content:center;align-items:center;height:100%}</style>
<script src="${SCRIPT_URL}?render=explicit" async defer></script></head><body><div id="w"></div><script>
function post(o){window.ReactNativeWebView.postMessage(JSON.stringify(o))}
var tries=0;var t=setInterval(function(){tries++;
if(window.turnstile){clearInterval(t);window.turnstile.render('#w',{sitekey:'${safeKey}',action:'${action}',
callback:function(tok){post({type:'token',token:tok})},'expired-callback':function(){post({type:'expired'})},'error-callback':function(c){post({type:'error',code:String(c||'').slice(0,20)});return true}})}
else if(tries>200){clearInterval(t);post({type:'error'})}},100);
</script></body></html>`;
}
