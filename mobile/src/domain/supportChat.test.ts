import assert from 'node:assert/strict';
import test from 'node:test';

import { assistantPayload, assistantProblem, caseNoteProblem, phoneProblem, replyByLabel, secretRequestWarning, senderLabel, splitPhoneNumbers, supportNumberMessage, telHref } from './supportChat';

test('the helper payload keeps the latest messages and starts with the person', () => {
  const turns = Array.from({ length: 20 }, (_, i) => ({ role: i % 2 === 0 ? 'user' as const : 'assistant' as const, content: `m${i}` }));
  const p = assistantPayload(turns);
  assert.equal(p.length <= 12, true);
  assert.equal(p[0]?.role, 'user');
  assert.equal(p[p.length - 1]?.role, 'assistant');
  assert.equal(assistantPayload([{ role: 'assistant', content: 'hi' }]).length, 0);
  assert.equal(assistantPayload([{ role: 'user', content: `  a${' '.repeat(5)}b ${'x'.repeat(700)}` }])[0]?.content.length, 600);
});

test('questions to the helper', () => {
  assert.equal(assistantProblem(''), 'Write your question first.');
  assert.equal(assistantProblem('How do I report a listing?'), null);
  assert.ok(assistantProblem('x'.repeat(601)));
});

test('phone numbers become tap-to-call links and are checked', () => {
  assert.equal(telHref('+260 97 123 4567'), 'tel:+260971234567');
  assert.equal(telHref('097-123 4567'), 'tel:0971234567');
  assert.equal(phoneProblem('+260 97 1234567'), null);
  assert.equal(phoneProblem('0971234567'), null);
  assert.ok(phoneProblem('call me'));
  assert.ok(phoneProblem('123'));
  assert.ok(phoneProblem('+260 97; drop'));
});

test('case notes follow the type of message', () => {
  assert.equal(caseNoteProblem('question', ''), null);
  assert.ok(caseNoteProblem('warning', 'too short'));
  assert.equal(caseNoteProblem('warning', 'This listing broke the rules about banned items.'), null);
  assert.ok(caseNoteProblem('notice', 'x'.repeat(1001)));
});

test('asking for secrets is warned about, warning people not to share them is fine', () => {
  assert.ok(secretRequestWarning('Please send me your password'));
  assert.ok(secretRequestWarning('Reply with your card number'));
  assert.ok(secretRequestWarning('Tell us the OTP code'));
  assert.equal(secretRequestWarning('Never share your password with anyone.'), null);
  assert.equal(secretRequestWarning('Please show the receipt for the phone.'), null);
});

test('who said it', () => {
  assert.equal(senderLabel('staff', false), 'YOUcart team');
  assert.equal(senderLabel('customer', true), 'You');
});

test('reply-by wording', () => {
  const now = new Date('2026-12-05T10:00:00Z');
  assert.equal(replyByLabel(null, now), null);
  assert.equal(replyByLabel('2026-12-12T10:00:00Z', now), 'Please reply within 7 days');
  assert.equal(replyByLabel('2026-12-06T09:00:00Z', now), 'Please reply within 1 day');
  assert.equal(replyByLabel('2026-12-05T09:00:00Z', now), 'Please reply today');
});

test('a support number message names the line and hours', () => {
  assert.equal(supportNumberMessage(' Customer support ', '+260 97 1234567', '8am to 5pm'), 'You can call Customer support on +260 97 1234567 (8am to 5pm). Tap the number to call.');
  assert.equal(supportNumberMessage('Help', '0971234567', null), 'You can call Help on 0971234567. Tap the number to call.');
});

test('phone numbers inside a message are picked out', () => {
  const parts = splitPhoneNumbers('Call us on +260 97 1234567 today, order 123 is fine.');
  assert.deepEqual(parts.map((p) => p.phone), [null, '+260 97 1234567', null]);
  assert.equal(parts.map((p) => p.text).join(''), 'Call us on +260 97 1234567 today, order 123 is fine.');
  assert.deepEqual(splitPhoneNumbers('No numbers here'), [{ text: 'No numbers here', phone: null }]);
  assert.deepEqual(splitPhoneNumbers('Ref 123456 only'), [{ text: 'Ref 123456 only', phone: null }]);
});
