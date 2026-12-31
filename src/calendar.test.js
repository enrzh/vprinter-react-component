import test from 'node:test';
import assert from 'node:assert/strict';
import { formatOrderDate } from './receipt.js';

test('receipt dates support calendars with a related year', () => {
  const locale = 'en-u-ca-chinese';
  const date = '2026-08-27T00:00:00Z';
  const parts = new Intl.DateTimeFormat(locale, {
    day: '2-digit', month: 'short', year: 'numeric', timeZone: 'UTC',
  }).formatToParts(new Date(date));
  const year = parts.find(part => part.type === 'relatedYear' || part.type === 'year');
  assert.ok(formatOrderDate(date, locale, 'UTC').includes(year.value));
});
