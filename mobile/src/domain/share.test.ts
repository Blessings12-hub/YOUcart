import assert from 'node:assert/strict';
import { test } from 'node:test';

import { listingLink, listingShareMessage, sellerLink, sellerShareMessage, siteBase, DEFAULT_WEB_URL, webBase } from './share';

const ID = '3f2b8c1e-5d4a-4b6f-9a7e-1c2d3e4f5a6b';

test('web address is used only when it is a real http(s) address', () => {
  assert.equal(webBase('https://youcart.example/'), 'https://youcart.example');
  assert.equal(webBase('  https://youcart.example//  '), 'https://youcart.example');
  assert.equal(webBase(''), null);
  assert.equal(webBase(undefined), null);
  assert.equal(webBase('youcart.example'), null);
  assert.equal(webBase('javascript:alert(1)'), null);
});

test('links are built only from a configured address and a real id', () => {
  const base = 'https://youcart.example';
  assert.equal(listingLink(base, ID), `${base}/listing/${ID}`);
  assert.equal(sellerLink(base, ID), `${base}/seller/${ID}`);
  assert.equal(listingLink(null, ID), null);
  assert.equal(listingLink(base, 'not-an-id'), null);
  assert.equal(sellerLink(base, '../../admin'), null);
});

test('share text carries the price in kwacha and a link only when there is one', () => {
  const withLink = listingShareMessage({ title: 'Samsung phone', price: 500, link: 'https://youcart.example/listing/x' });
  assert.match(withLink, /^Samsung phone for K ?500/);
  assert.match(withLink, /\nhttps:\/\/youcart\.example\/listing\/x$/);
  const noLink = listingShareMessage({ title: 'Samsung phone', price: 500, link: null });
  assert.equal(noLink.includes('http'), false);
  assert.equal(sellerShareMessage({ name: 'Mwila', link: null }), 'Mwila on YOUcart');
});

import { whatsappShareUrl } from './share';

test('the WhatsApp link carries the whole message, safely encoded', () => {
  const url = whatsappShareUrl('Chair for K100 on YOUcart\nhttps://zed.example/listing/1?a=b&c=d');
  assert.ok(url.startsWith('https://wa.me/?text='));
  assert.equal(decodeURIComponent(url.slice('https://wa.me/?text='.length)), 'Chair for K100 on YOUcart\nhttps://zed.example/listing/1?a=b&c=d');
  assert.equal(url.includes(' '), false);
  assert.equal(url.includes('\n'), false);
});

test('a share always has a link: configured address, then the current site, then the live site', () => {
  assert.equal(siteBase('https://a.example/', 'https://b.example'), 'https://a.example');
  assert.equal(siteBase('', 'https://b.example'), 'https://b.example');
  assert.equal(siteBase(undefined, null), DEFAULT_WEB_URL);
});
