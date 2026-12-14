// Runs after `expo export --platform web`. Adds the install tags (manifest, icons, colours) to dist/index.html and
// registers the service worker, so the web app can be added to a phone's home screen with the YOUcart logo.
import { readFileSync, writeFileSync } from 'node:fs';

const file = new URL('../dist/index.html', import.meta.url);
let html = readFileSync(file, 'utf8');
if (html.includes('rel="manifest"')) {
  console.log('pwa-inject: already done');
  process.exit(0);
}

// The web address: the one set by hand, else the address Vercel gives this build (so the share picture is always added).
const vercelHost = process.env.VERCEL_ENV === 'production' ? process.env.VERCEL_PROJECT_PRODUCTION_URL : process.env.VERCEL_BRANCH_URL || process.env.VERCEL_URL;
const site = ((process.env.EXPO_PUBLIC_WEB_URL ?? '').trim() || (vercelHost ? `https://${vercelHost}` : '')).replace(/\/+$/, '');
const og = [
  '<meta property="og:site_name" content="YOUcart" />',
  '<meta property="og:title" content="YOUcart" />',
  '<meta property="og:description" content="Buy, sell and get things delivered in Zambia." />',
  '<meta property="og:type" content="website" />',
];
// A share picture needs a full web address, so it is only added when the web address is configured.
if (/^https?:\/\//i.test(site)) {
  og.push(
    `<meta property="og:url" content="${site}/" />`,
    `<meta property="og:image" content="${site}/icons/og-image.png" />`,
    '<meta property="og:image:width" content="1200" />',
    '<meta property="og:image:height" content="630" />',
    '<meta property="og:image:alt" content="YOUcart logo" />',
    '<meta name="twitter:card" content="summary_large_image" />',
    `<meta name="twitter:image" content="${site}/icons/og-image.png" />`,
  );
}

const css = `<style id="youcart-polish">
      html, body { height: 100%; height: 100svh; overflow-x: hidden; overscroll-behavior: none; -webkit-text-size-adjust: 100%; text-size-adjust: 100%; -webkit-font-smoothing: antialiased; }
      html, body, #root { touch-action: pan-x pan-y; }
      #root { height: 100%; height: 100svh; max-width: 100vw; }
      :focus-visible { outline: 3px solid #B8500A; outline-offset: 2px; border-radius: 4px; }
    </style>`;

const tags = [
  css,
  '<link rel="manifest" href="/manifest.webmanifest" />',
  '<meta name="theme-color" content="#FFF6EA" />',
  '<meta name="description" content="Buy, sell and get things delivered in Zambia." />',
  '<link rel="icon" type="image/png" sizes="32x32" href="/icons/favicon-32.png" />',
  '<link rel="apple-touch-icon" href="/icons/apple-touch-icon.png" />',
  '<meta name="mobile-web-app-capable" content="yes" />',
  '<meta name="apple-mobile-web-app-capable" content="yes" />',
  '<meta name="apple-mobile-web-app-title" content="YOUcart" />',
  '<meta name="apple-mobile-web-app-status-bar-style" content="default" />',
  ...og,
  "<script>if('serviceWorker' in navigator){window.addEventListener('load',function(){navigator.serviceWorker.register('/sw.js').catch(function(){});});}</script>",
].join('\n    ');

if (!html.includes('</head>')) throw new Error('pwa-inject: no </head> in dist/index.html');
// No pinch-zoom or stretching: the app is built for the phone screen as it is.
html = html.replace(/<meta name="viewport"[^>]*>/, '<meta name="viewport" content="width=device-width, initial-scale=1, minimum-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover" />');
html = html.replace('</head>', `    ${tags}\n  </head>`);
writeFileSync(file, html);
console.log('pwa-inject: added install tags');
