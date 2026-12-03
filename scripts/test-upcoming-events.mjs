// Unit tests for assets/js/upcoming-events.js. The date is passed in, so the
// result never depends on when the test runs. No browser, no network:
//
//   node --test scripts/test-upcoming-events.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { hidePastEvents, isoDate } = require('../assets/js/upcoming-events.js');

// A minimal stand-in for the DOM: only what hidePastEvents touches.
function el(attrs = {}) {
  return { hidden: false, getAttribute: (k) => (k in attrs ? attrs[k] : null) };
}
function page(ends, { withPill = true, withSection = true } = {}) {
  const items = ends.map((end) => el({ 'data-event-end': end }));
  const li = { hidden: false, tagName: 'LI' };
  const pill = { ...el({ href: '#events' }), parentNode: li };
  const barLink = { ...el({ href: '#events' }), parentNode: { tagName: 'NAV' } };
  const section = {
    hidden: false,
    querySelectorAll: (sel) => (sel === '.event-item[data-event-end]' ? items : []),
  };
  const doc = {
    getElementById: (id) => (id === 'events' && withSection ? section : null),
    querySelectorAll: (sel) => (sel === '.intro-nav a[href="#events"], .rh-nav a[href="#events"]' && withPill ? [pill, barLink] : []),
  };
  return { doc, items, section, pill, li, barLink };
}

test('an event stays through its last day and goes the day after', () => {
  const onLastDay = page(['2026-11-18']);
  assert.equal(hidePastEvents(onLastDay.doc, '2026-11-18'), 1);
  assert.equal(onLastDay.items[0].hidden, false);

  const dayAfter = page(['2026-11-18', '2027-03-02']);
  assert.equal(hidePastEvents(dayAfter.doc, '2026-11-19'), 1);
  assert.equal(dayAfter.items[0].hidden, true);
  assert.equal(dayAfter.items[1].hidden, false);
  assert.equal(dayAfter.section.hidden, false);
  assert.equal(dayAfter.li.hidden, false);
  assert.equal(dayAfter.barLink.hidden, false);
});

test('the section and both nav links go when every event has passed', () => {
  const p = page(['2026-11-18', '2026-10-01']);
  assert.equal(hidePastEvents(p.doc, '2026-12-01'), 0);
  assert.ok(p.items.every((i) => i.hidden));
  assert.equal(p.section.hidden, true);
  assert.equal(p.li.hidden, true, 'intro nav hides the whole list item');
  assert.equal(p.barLink.hidden, true, 'reading-bar nav hides the link');
});

test('a malformed or empty date is never hidden', () => {
  const p = page(['', 'next week', '2026-1-5']);
  assert.equal(hidePastEvents(p.doc, '2030-01-01'), 3);
  assert.equal(p.section.hidden, false);
});

test('a page without the events section is left alone', () => {
  const p = page([], { withSection: false });
  assert.equal(hidePastEvents(p.doc, '2026-12-01'), 0);
  assert.equal(p.li.hidden, false);
});

test('isoDate zero-pads month and day in local time', () => {
  assert.equal(isoDate(new Date(2026, 0, 5)), '2026-01-05');
  assert.equal(isoDate(new Date(2026, 11, 31)), '2026-12-31');
});
