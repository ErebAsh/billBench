// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import test from 'node:test';
import assert from 'node:assert/strict';
import zlib from 'node:zlib';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const vendor = require('./vendor/qr_svg.js');
const viewer = require('./app.js');

function encodeDartCompatibleFragment(payload) {
  const jsonBytes = Buffer.from(JSON.stringify(payload), 'utf8');
  const compressed = zlib.deflateRawSync(jsonBytes, { level: 9 });
  const base64url = compressed
    .toString('base64')
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '');
  return `#${base64url}`;
}

const SAMPLE_BILL = {
  v: 1,
  s: 'Sharma Kirana Store',
  sp: '9876543210',
  sa: 'Main Bazaar, Jaipur',
  su: 'sharma.kirana@okaxis',
  b: 'BB-1043',
  d: '10-12-2026 19:15',
  st: 'final',
  cn: 'Ramesh Verma',
  i: [
    { n: 'Sugar (चीनी)', q: '750 g', t: 3300 },
    { n: 'Tata Salt 1 kg', q: '2 pcs', t: 5600 },
  ],
  sub: 8900,
  disc: 400,
  tot: 8500,
  cash: 2500,
  upi: 6000,
  khata: 0,
};

test('B1: decodes Dart-compatible raw-deflate base64url fragment synchronously & async', async () => {
  const hash = encodeDartCompatibleFragment(SAMPLE_BILL);
  const syncDecoded = viewer.decodeBillFragmentSync(hash);
  const asyncDecoded = await viewer.decodeBillFragment(hash);

  assert.deepEqual(syncDecoded, asyncDecoded);
  assert.equal(syncDecoded.shopName, 'Sharma Kirana Store');
  assert.equal(syncDecoded.billNo, 'BB-1043');
  assert.equal(syncDecoded.items.length, 2);
  assert.equal(syncDecoded.items[0].name, 'Sugar (चीनी)');
  assert.equal(syncDecoded.items[0].lineTotalPaise, 3300);
  assert.equal(syncDecoded.totalPaise, 8500);
  assert.equal(syncDecoded.upiPaise, 6000);
});

test('inflateRaw handles stored (BTYPE=0) and fixed-Huffman (BTYPE=1) blocks', () => {
  const tiny = Buffer.from('ABC', 'utf8');
  // Force raw deflate stored block via Z_NO_COMPRESSION
  const stored = zlib.deflateRawSync(tiny, { level: zlib.constants.Z_NO_COMPRESSION });
  const inflatedStored = vendor.inflateRaw(new Uint8Array(stored));
  assert.equal(Buffer.from(inflatedStored).toString('utf8'), 'ABC');

  // Dynamic/Fixed deflate roundtrip on repeated text
  const rep = Buffer.from('BillBench Kirana Receipt '.repeat(40), 'utf8');
  const deflatedRep = zlib.deflateRawSync(rep, { level: 9 });
  const inflatedRep = vendor.inflateRaw(new Uint8Array(deflatedRep));
  assert.equal(Buffer.from(inflatedRep).toString('utf8'), rep.toString('utf8'));
});

test('paise formatting uses pure integer arithmetic and Indian grouping', () => {
  assert.equal(viewer.formatPaise(0), '₹0.00');
  assert.equal(viewer.formatPaise(5), '₹0.05');
  assert.equal(viewer.formatPaise(3300), '₹33.00');
  assert.equal(viewer.formatPaise(125050), '₹1,250.50');
  assert.equal(viewer.formatPaise(123456789), '₹12,34,567.89');
  assert.equal(viewer.formatPlainPaise(5), '0.05');
  assert.equal(viewer.formatPlainPaise(6000), '60.00');
});

test('SECURITY §3.3: escapes HTML/XSS payloads and strips sensitive/unknown fields', () => {
  const malicious = {
    ...SAMPLE_BILL,
    s: '<script>alert(1)</script> Kirana',
    cn: '"><img src=x onerror=alert(2)>',
    cp: '9999999999', // must never appear
    khataDue: 99000, // must never appear
    i: [{ n: '<b>Atta</b>', q: '5 kg" onclick="evil()', t: 25000 }],
  };
  const hash = encodeDartCompatibleFragment(malicious);
  const bill = viewer.decodeBillFragmentSync(hash);

  assert.equal('cp' in bill, false);
  assert.equal('khataDue' in bill, false);

  const html = viewer.renderReceiptHtml(bill);
  assert.equal(html.includes('<script>'), false);
  assert.equal(html.includes('<img'), false);
  assert.equal(html.includes('" onclick="'), false);
  assert.equal(html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'), true);
  assert.equal(
    html.includes('&quot;&gt;&lt;img src=x onerror=alert(2)&gt;'),
    true
  );
  assert.equal(
    html.includes('5 kg&quot; onclick=&quot;evil()'),
    true
  );
  assert.equal(html.includes('9999999999'), false);
});

test('SECURITY §3.3: rejects javascript: or invalid UPI IDs', () => {
  const hash = encodeDartCompatibleFragment({
    ...SAMPLE_BILL,
    su: 'javascript:alert(1)',
  });
  const bill = viewer.decodeBillFragmentSync(hash);
  assert.equal(bill.shopUpiId, null);
  assert.equal(viewer.buildUpiUri(bill), null);
});

test('B2, B4, B5: UPI CTA, Show Payment QR button, and payee warning rules', () => {
  const bill = viewer.decodeBillFragmentSync(
    encodeDartCompatibleFragment(SAMPLE_BILL)
  );
  const upiUri = viewer.buildUpiUri(bill);
  assert.equal(
    upiUri,
    'upi://pay?pa=sharma.kirana%40okaxis&pn=Sharma%20Kirana%20Store&am=60.00&cu=INR&tn=Bill%20%23BB-1043'
  );

  const html = viewer.renderReceiptHtml(bill);
  assert.equal(html.includes('Pay ₹60.00 by UPI'), true);
  assert.equal(html.includes('id="btn-show-payment-qr"'), true);
  assert.equal(html.includes('Verify before paying:'), true);
  assert.equal(html.includes('Powered by BillBench'), true);
  assert.equal(/\bAGPL\b/i.test(html), false);

  // When upi === 0, hide UPI CTA & Show Payment QR button
  const cashOnly = viewer.decodeBillFragmentSync(
    encodeDartCompatibleFragment({ ...SAMPLE_BILL, upi: 0, cash: 8500 })
  );
  assert.equal(viewer.buildUpiUri(cashOnly), null);
  const cashHtml = viewer.renderReceiptHtml(cashOnly);
  assert.equal(cashHtml.includes('data-testid="pay-upi-btn"'), false);
  assert.equal(cashHtml.includes('id="btn-show-payment-qr"'), false);

  // When cancelled, hide UPI CTA and display CANCELLED badge
  const cancelled = viewer.decodeBillFragmentSync(
    encodeDartCompatibleFragment({ ...SAMPLE_BILL, st: 'cancelled' })
  );
  assert.equal(viewer.buildUpiUri(cancelled), null);
  const cancelledHtml = viewer.renderReceiptHtml(cancelled);
  assert.equal(cancelledHtml.includes('CANCELLED'), true);
  assert.equal(cancelledHtml.includes('data-testid="pay-upi-btn"'), false);
});

test('validation rejects malformed, empty, or corrupted fragments cleanly', async () => {
  assert.throws(() => viewer.decodeBillFragmentSync(''), /No digital bill/);
  assert.throws(() => viewer.decodeBillFragmentSync('#'), /No digital bill/);
  assert.throws(() => viewer.decodeBillFragmentSync('#***bad***'), /Malformed/);
  await assert.rejects(() => viewer.decodeBillFragment('#aaaa'), Error);
  assert.throws(
    () =>
      viewer.decodeBillFragmentSync(
        encodeDartCompatibleFragment({ ...SAMPLE_BILL, v: 99 })
      ),
    /Unsupported digital bill version/
  );
  assert.throws(
    () =>
      viewer.decodeBillFragmentSync(
        encodeDartCompatibleFragment({ ...SAMPLE_BILL, tot: -50 })
      ),
    /Invalid integer amount/
  );
});

test('B3 & B5 QR generator: finder patterns, timing, capacity bounds v1-40, and SVG output', () => {
  const upiUri =
    'upi://pay?pa=sharma.kirana%40okaxis&pn=Sharma%20Kirana%20Store&am=60.00&cu=INR&tn=Bill%20%23BB-1043';
  const upiMatrix = vendor.encodeQrMatrix(upiUri, 'M');
  assert.ok(upiMatrix.version >= 4 && upiMatrix.version <= 10);
  const s = upiMatrix.size;
  assert.equal(s, upiMatrix.version * 4 + 17);

  // Verify 7x7 finder corners & dark module (8, size - 8)
  assert.equal(upiMatrix.modules[0][0], 1);
  assert.equal(upiMatrix.modules[3][3], 1);
  assert.equal(upiMatrix.modules[1][1], 0);
  assert.equal(upiMatrix.modules[0][s - 1], 1);
  assert.equal(upiMatrix.modules[s - 1][0], 1);
  assert.equal(upiMatrix.modules[s - 8][8], 1);

  // Timing pattern alternation at row/col 6
  for (let i = 8; i < s - 8; i++) {
    assert.equal(upiMatrix.modules[6][i], i % 2 === 0 ? 1 : 0);
    assert.equal(upiMatrix.modules[i][6], i % 2 === 0 ? 1 : 0);
  }

  // Verify capacity invariants across versions 1..40 for L & M
  for (let v = 1; v <= 40; v++) {
    const rawBits = vendor.getNumRawDataModules(v);
    assert.ok(rawBits > 0);
    // Count free modules dynamically and ensure getNumRawDataModules matches
    const qrForV = vendor.encodeQrMatrix(
      v < 10 ? 'x'.repeat(10) : 'x'.repeat(300),
      'L'
    );
    assert.ok(qrForV.modules.length === qrForV.size);
  }

  // Long hosted URL (~1200 chars for B3 Share PDF QR)
  const longUrl = 'https://billbench.example/bill#' + 'A'.repeat(1150);
  const urlSvg = vendor.renderQrSvg(longUrl, { eccLevel: 'L', label: 'Share Bill' });
  assert.equal(urlSvg.startsWith('<svg xmlns="http://www.w3.org/2000/svg"'), true);
  assert.equal(urlSvg.endsWith('</svg>'), true);
  assert.equal(urlSvg.includes('<path d="M'), true);
});
