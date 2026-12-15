import assert from 'node:assert/strict';
import test from 'node:test';

import { friendlyError, stepError } from './errors';

test('a vague failure says which step it happened in', () => {
  assert.equal(stepError('Photo 2 of 3 did not upload.', new Error('Network request failed')).message,
    'Photo 2 of 3 did not upload. Check your internet connection and try again.');
  assert.equal(stepError('Your listing could not be saved.', { message: 'duplicate key value' }).message,
    'Your listing could not be saved. Something went wrong. Please try again.');
});

test('a message written by our own database passes through unchanged', () => {
  assert.equal(stepError('Your listing could not be saved.', { message: 'Add at least one photo before publishing.' }).message,
    'Add at least one photo before publishing.');
});

test('friendlyError still hides technical words', () => {
  assert.equal(friendlyError(new Error('Failed to fetch')), 'Check your internet connection and try again.');
});
