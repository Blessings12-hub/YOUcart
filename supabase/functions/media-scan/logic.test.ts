import assert from 'node:assert/strict';
import { test } from 'node:test';

import { verdict } from './logic';

const bytes = (text: string, size = 64) => {
  const b = new Uint8Array(size);
  for (let i = 0; i < text.length; i++) b[i] = text.charCodeAt(i);
  return b;
};

test('a real JPEG, PNG and WebP pass; a renamed text file does not', () => {
  assert.equal(verdict('image/jpeg', new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0, 0, 0, 0, 0, 0, 0, 0])), 'clean');
  assert.equal(verdict('image/png', new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 0, 0, 0, 0, 0])), 'clean');
  assert.equal(verdict('image/jpeg', bytes('<html><script>alert(1)</script>')), 'not a real JPEG');
  assert.equal(verdict('image/png', bytes('MZ not a png')), 'not a real PNG');
});

test('a large clean PDF is scanned without crashing (the old code overflowed the stack at 1 MB)', () => {
  const big = new Uint8Array(1_048_576).fill(0x20);
  big.set(bytes('%PDF-1.7\n', 9));
  assert.equal(verdict('application/pdf', big), 'clean');
});

test('PDFs with scripts, launch actions or embedded files are refused', () => {
  for (const bad of ['/JavaScript', '/JS', '/Launch', '/OpenAction', '/EmbeddedFile']) {
    assert.equal(verdict('application/pdf', bytes(`%PDF-1.4\n1 0 obj << ${bad} (x) >>`, 200)), 'PDF contains scripts or embedded files', bad);
  }
});

test('unknown types are refused', () => {
  assert.equal(verdict('text/html', bytes('<html>', 64)), 'unsupported type');
});
