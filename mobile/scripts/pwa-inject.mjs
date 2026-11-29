// Runs after `expo export --platform web`. Adds the install tags (manifest, icons, colours) to dist/index.html and
// registers the service worker, so the web app can be added to a phone's home screen with the YOUcart logo.
import { readFileSync, writeFileSync } from 'node:fs';

const file = new URL('../dist/index.html', import.meta.url);
let html = readFileSync(file, 'utf8');
if (html.includes('rel="manifest"')) {
  console.log('pwa-inject: already done');
  process.exit(0);
}

const site = (process.env.EXPO_PUBLIC_WEB_URL ?? '').trim().replace(/\/+$/, '');
const og = [
  '<meta property="og:site_name" content="YOUcart" />',
  '<meta property="og:title" content="YOUcart" />',
  '<meta property="og:description" content="Buy, sell and get things delivered in Zambia." />',
  '<meta property="og:type" content="website" />',
];
// A share picture needs a full web address, so it is only added when the web address is configured.
if (/^https?:\/\//i.test(site)) og.push(`<meta property="og:image" content="${site}/icons/icon-512.png" />`);

const tags = [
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
html = html.replace('</head>', `    ${tags}\n  </head>`);
writeFileSync(file, html);
console.log('pwa-inject: added install tags');
