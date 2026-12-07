import assert from 'node:assert/strict';
import { test } from 'node:test';

import { captchaHelp, captchaOptions, captchaProblem, cleanSiteKey, parseWidgetMessage, widgetHtml } from './turnstile';

test('only plausible site keys are accepted', () => {
  assert.equal(cleanSiteKey('0x4AAAAAAABBBBcccc-dddd'), '0x4AAAAAAABBBBcccc-dddd');
  assert.equal(cleanSiteKey('  1x00000000000000000000AA '), '1x00000000000000000000AA');
  assert.equal(cleanSiteKey(''), null);
  assert.equal(cleanSiteKey(undefined), null);
  assert.equal(cleanSiteKey("abc'); alert(1); ('"), null);
  assert.equal(cleanSiteKey('short'), null);
});

test('nothing is asked of people when the check is not in use', () => {
  assert.equal(captchaProblem(false, null), null);
  assert.notEqual(captchaProblem(true, null), null);
  assert.equal(captchaProblem(true, 'tok'), null);
  assert.equal(captchaOptions(null), undefined);
  assert.deepEqual(captchaOptions('tok'), { captchaToken: 'tok' });
});

test('messages from the widget are read safely', () => {
  assert.deepEqual(parseWidgetMessage('{"type":"token","token":"abc"}'), { type: 'token', token: 'abc' });
  assert.deepEqual(parseWidgetMessage('{"type":"expired"}'), { type: 'expired' });
  assert.deepEqual(parseWidgetMessage('{"type":"error"}'), { type: 'error' });
  assert.deepEqual(parseWidgetMessage('{"type":"error","code":"300030"}'), { type: 'error', code: '300030' });
  assert.deepEqual(parseWidgetMessage('{"type":"error","code":"<script>"}'), { type: 'error' });
  assert.equal(parseWidgetMessage('{"type":"token","token":""}'), null);
  assert.equal(parseWidgetMessage('not json'), null);
  assert.equal(parseWidgetMessage(42), null);
  assert.equal(parseWidgetMessage(JSON.stringify({ type: 'token', token: 'x'.repeat(3000) })), null);
});

test('the WebView page carries the key and action, and refuses odd values', () => {
  const html = widgetHtml('1x00000000000000000000AA', 'sign_in');
  assert.match(html, /sitekey:'1x00000000000000000000AA'/);
  assert.match(html, /action:'sign_in'/);
  assert.match(html, /challenges\.cloudflare\.com\/turnstile\/v0\/api\.js/);
  assert.equal(widgetHtml("x'};alert(1);//", 'sign_in'), '');
  assert.equal(widgetHtml('1x00000000000000000000AA', "sign_in');alert(1)//" as never), '');
});

test('captchaHelp speaks plainly for each kind of failure', () => {
  assert.match(captchaHelp('110200'), /not set up for this address/);
  assert.match(captchaHelp('200100'), /date or time/);
  assert.match(captchaHelp('200500'), /blocking/);
  assert.match(captchaHelp('300030'), /Update Chrome/);
  assert.match(captchaHelp(null), /Update Chrome/);
});
