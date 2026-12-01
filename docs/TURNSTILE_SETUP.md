# Cloudflare Turnstile setup (bot check on sign-in)

**State of the code:** the check is built into sign-in, sign-up, "forgot password", phone code requests and the two email buttons in Settings, Security. It stays **hidden until `EXPO_PUBLIC_TURNSTILE_SITE_KEY` is set**. Nothing was created in your Cloudflare account, because I have no access to it.

**How it works (no custom server needed):** the app shows the check and gets a one-time token. It sends the token to Supabase with the request. Supabase Auth verifies the token with Cloudflare ("siteverify") using your **secret** key. So the secret lives only in Supabase and the app never holds it.

## Steps (you do these; keep the secret out of chat, GitHub and screenshots)
1. Cloudflare dashboard, then Turnstile, then **Add widget**. Mode: Managed. Hostnames: your website address (for example your Vercel domain, and your own domain if you have one). Add `localhost` only for testing and remove it before launch. For the phone apps, the app uses `EXPO_PUBLIC_WEB_URL` as its page address, so that address must be in the hostname list too.
2. Copy the **Site key** (public). Put it in `EXPO_PUBLIC_TURNSTILE_SITE_KEY` in: your local `.env`, Vercel (Environment Variables), and EAS (for phone builds).
3. **Ship the new web version and new phone builds first.** Old app versions send no token.
4. Only then, in Supabase: Authentication, then Attack Protection (name may differ), turn on CAPTCHA, choose **Cloudflare Turnstile**, and paste the **Secret key**. If you turn this on before step 3, sign-in breaks for anyone on an old version.
5. Phone apps need a **new build** because a new library (react-native-webview) was added.

## Testing safely
Cloudflare publishes dummy keys for testing (an "always passes" site key and secret, an "always fails" pair, and so on). I believe the always-pass site key is `1x00000000000000000000AA`, but please check Cloudflare's "testing" page for the current list before relying on it. Use dummy keys on a test Supabase project, never on production.

Check each of these: sign-in works; the same token cannot be reused (the app asks for a fresh check after every attempt); with the always-fail key, sign-in is refused; with CAPTCHA on in Supabase and no site key in the app, sign-in is refused.

## Not yet validated
The check was confirmed to appear on the web sign-in page and to request Cloudflare's script. The real token check could not be run from my environment (no Cloudflare access, and outbound traffic to Cloudflare is blocked here). The phone WebView part has not been run on a device.
