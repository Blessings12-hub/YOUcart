import assert from 'node:assert/strict';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';

// "Could not embed because more than one relationship was found for 'listings' and 'profiles'":
// the database has more than one path from a table to profiles (a direct link and links through other tables),
// so every embed of profiles must name the exact link it means, like profiles!listings_seller_id_fkey.
function sourceFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) return sourceFiles(p);
    return /\.(ts|tsx)$/.test(name) && !name.endsWith('.test.ts') ? [p] : [];
  });
}

test('every embed of profiles names its link', () => {
  const loose: string[] = [];
  for (const file of [...sourceFiles(join(__dirname, '..')), ...sourceFiles(join(__dirname, '..', '..', 'app'))]) {
    const text = readFileSync(file, 'utf8');
    for (const m of text.matchAll(/\w+:profiles(?:!inner)?\(|\bprofiles!inner\(/g)) {
      loose.push(`${file}: ${m[0]}`);
    }
  }
  assert.deepEqual(loose, []);
});
