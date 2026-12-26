// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

(function (root, factory) {
  let vendor = null;
  if (typeof module === 'object' && module.exports) {
    vendor = require('./vendor/qr_svg.js');
  } else if (root.BillBenchVendor) {
    vendor = root.BillBenchVendor;
  }
  const api = factory(vendor);
  if (typeof module === 'object' && module.exports) {
    module.exports = api;
  }
  root.BillBenchViewer = api;

  if (typeof document !== 'undefined') {
    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', function () {
        api.bootBrowserApp();
      });
    } else {
      api.bootBrowserApp();
    }
  }
})(typeof globalThis !== 'undefined' ? globalThis : this, function (vendor) {
  'use strict';

  const MAX_FRAGMENT_CHARS = 16384;
  const MAX_JSON_BYTES = 65536;
  const UPI_ID_PATTERN = /^[a-zA-Z0-9._-]{2,256}@[a-zA-Z0-9.-]{2,64}$/;

  /**
   * Escapes untrusted text before inserting into HTML strings or attributes.
   * @param {unknown} value
   * @returns {string}
   */
  function escapeHtml(value) {
    return String(value == null ? '' : value)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  /**
   * Decodes an unpadded URL-safe Base64 string into a Uint8Array.
   * @param {string} raw
   * @returns {Uint8Array}
   */
  function base64UrlToBytes(raw) {
    if (typeof raw !== 'string' || raw.length === 0) {
      throw new Error('Empty digital bill payload');
    }
    const clean = raw.startsWith('#') ? raw.slice(1) : raw;
    if (!/^[A-Za-z0-9\-_]+$/.test(clean)) {
      throw new Error('Malformed digital bill encoding');
    }

    const paddedLen = clean.length + ((4 - (clean.length % 4)) % 4);
    const stdBase64 = clean
      .replace(/-/g, '+')
      .replace(/_/g, '/')
      .padEnd(paddedLen, '=');

    if (typeof atob === 'function') {
      const bin = atob(stdBase64);
      const out = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) {
        out[i] = bin.charCodeAt(i);
      }
      return out;
    }

    const buf = Buffer.from(stdBase64, 'base64');
    return new Uint8Array(buf.buffer, buf.byteOffset, buf.byteLength);
  }

  function utf8Decode(bytes) {
    if (typeof TextDecoder !== 'undefined') {
      return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
    }
    return Buffer.from(bytes).toString('utf8');
  }

  async function decompressRawDeflate(bytes) {
    if (typeof DecompressionStream === 'function') {
      try {
        const ds = new DecompressionStream('deflate-raw');
        const writer = ds.writable.getWriter();
        const writePromise = writer
          .write(bytes)
          .then(function () {
            return writer.close();
          })
          .catch(function () {
            // Stream read errors propagate cleanly through ds.readable.
          });
        const buf = await new Response(ds.readable).arrayBuffer();
        await writePromise;
        if (buf.byteLength > MAX_JSON_BYTES) {
          throw new Error('Digital bill exceeds size limit');
        }
        return new Uint8Array(buf);
      } catch (_nativeErr) {
        // Fall back to pure-JS inflate if browser lacks deflate-raw support.
      }
    }
    if (!vendor || typeof vendor.inflateRaw !== 'function') {
      throw new Error('Inflate decoder unavailable');
    }
    const inflated = vendor.inflateRaw(bytes);
    if (inflated.length > MAX_JSON_BYTES) {
      throw new Error('Digital bill exceeds size limit');
    }
    return inflated;
  }

  function assertNonNegativeInt(val, fieldName) {
    if (
      typeof val !== 'number' ||
      !Number.isInteger(val) ||
      !Number.isSafeInteger(val) ||
      val < 0
    ) {
      throw new Error(`Invalid integer amount for ${fieldName}`);
    }
    return val;
  }

  function optionalCleanString(val, maxLen) {
    if (val == null) return null;
    if (typeof val !== 'string') return null;
    const trimmed = val.trim();
    if (!trimmed) return null;
    return trimmed.slice(0, maxLen || 256);
  }

  function isValidUpiId(upiId) {
    return typeof upiId === 'string' && UPI_ID_PATTERN.test(upiId.trim());
  }

  /**
   * Validates decoded JSON against the v1 BillBench fragment schema.
   * Strips any unexpected fields (e.g., customer phone or khata balance).
   * @param {unknown} rawObj
   */
  function validateAndNormalizePayload(rawObj) {
    if (!rawObj || typeof rawObj !== 'object' || Array.isArray(rawObj)) {
      throw new Error('Invalid bill payload object');
    }
    if (rawObj.v !== 1) {
      throw new Error('Unsupported digital bill version');
    }

    const shopName = optionalCleanString(rawObj.s, 120);
    const billNo = optionalCleanString(rawObj.b, 64);
    const createdAt = optionalCleanString(rawObj.d, 64);
    if (!shopName || !billNo || !createdAt) {
      throw new Error('Missing required shop or bill metadata');
    }

    const status = rawObj.st === 'cancelled' ? 'cancelled' : 'final';
    if (!Array.isArray(rawObj.i) || rawObj.i.length === 0) {
      throw new Error('Bill must include at least one item');
    }

    const items = rawObj.i.map(function (entry, idx) {
      if (!entry || typeof entry !== 'object') {
        throw new Error(`Invalid item at index ${idx}`);
      }
      const name = optionalCleanString(entry.n, 160);
      const qtyLabel = optionalCleanString(entry.q, 64);
      if (!name || !qtyLabel) {
        throw new Error(`Missing item name or quantity at index ${idx}`);
      }
      const lineTotalPaise = assertNonNegativeInt(entry.t, `i[${idx}].t`);
      return { name, qtyLabel, lineTotalPaise };
    });

    const subtotalPaise = assertNonNegativeInt(rawObj.sub, 'sub');
    const discountPaise =
      rawObj.disc == null ? 0 : assertNonNegativeInt(rawObj.disc, 'disc');
    const totalPaise = assertNonNegativeInt(rawObj.tot, 'tot');
    const cashPaise =
      rawObj.cash == null ? 0 : assertNonNegativeInt(rawObj.cash, 'cash');
    const upiPaise =
      rawObj.upi == null ? 0 : assertNonNegativeInt(rawObj.upi, 'upi');
    const khataPaise =
      rawObj.khata == null ? 0 : assertNonNegativeInt(rawObj.khata, 'khata');

    const rawUpiId = optionalCleanString(rawObj.su, 256);
    const shopUpiId = isValidUpiId(rawUpiId) ? rawUpiId : null;

    return {
      version: 1,
      shopName,
      shopPhone: optionalCleanString(rawObj.sp, 32),
      shopAddress: optionalCleanString(rawObj.sa, 240),
      shopUpiId,
      billNo,
      createdAt,
      status,
      customerName: optionalCleanString(rawObj.cn, 120),
      items,
      subtotalPaise,
      discountPaise,
      totalPaise,
      cashPaise,
      upiPaise,
      khataPaise,
    };
  }

  /**
   * Decodes a URL hash fragment synchronously using pure-JS raw inflate.
   * Useful for both unit testing and fallback paths.
   * @param {string} hashFragment
   */
  function decodeBillFragmentSync(hashFragment) {
    if (typeof hashFragment !== 'string') {
      throw new Error('Missing URL fragment');
    }
    const clean = hashFragment.startsWith('#')
      ? hashFragment.slice(1)
      : hashFragment;
    if (!clean) {
      throw new Error('No digital bill found in URL');
    }
    if (clean.length > MAX_FRAGMENT_CHARS) {
      throw new Error('Digital bill link is too large');
    }
    const compressed = base64UrlToBytes(clean);
    const jsonBytes = vendor.inflateRaw(compressed);
    if (jsonBytes.length > MAX_JSON_BYTES) {
      throw new Error('Digital bill exceeds maximum size');
    }
    const parsed = JSON.parse(utf8Decode(jsonBytes));
    return validateAndNormalizePayload(parsed);
  }

  /**
   * Decodes a URL hash fragment asynchronously, preferring native
   * DecompressionStream('deflate-raw') with pure-JS inflate fallback.
   * @param {string} hashFragment
   */
  async function decodeBillFragment(hashFragment) {
    if (typeof hashFragment !== 'string') {
      throw new Error('Missing URL fragment');
    }
    const clean = hashFragment.startsWith('#')
      ? hashFragment.slice(1)
      : hashFragment;
    if (!clean) {
      throw new Error('No digital bill found in URL');
    }
    if (clean.length > MAX_FRAGMENT_CHARS) {
      throw new Error('Digital bill link is too large');
    }
    const compressed = base64UrlToBytes(clean);
    const jsonBytes = await decompressRawDeflate(compressed);
    const parsed = JSON.parse(utf8Decode(jsonBytes));
    return validateAndNormalizePayload(parsed);
  }

  function formatIndianDigits(intStr) {
    if (intStr.length <= 3) return intStr;
    const last3 = intStr.slice(-3);
    let head = intStr.slice(0, -3);
    const groups = [];
    while (head.length > 2) {
      groups.unshift(head.slice(-2));
      head = head.slice(0, -2);
    }
    if (head.length > 0) {
      groups.unshift(head);
    }
    return groups.join(',') + ',' + last3;
  }

  /**
   * Formats integer paise into Indian Rupee display string without float drift.
   * Examples: 3300 -> "₹33.00", 125050 -> "₹1,250.50"
   * @param {number} paise
   * @returns {string}
   */
  function formatPaise(paise) {
    const p = assertNonNegativeInt(paise, 'paise');
    const rupees = Math.floor(p / 100);
    const rem = p % 100;
    return '₹' + formatIndianDigits(String(rupees)) + '.' + String(rem).padStart(2, '0');
  }

  /**
   * Formats integer paise into plain decimal string for NPCI UPI am= param.
   * Example: 3300 -> "33.00", 5 -> "0.05"
   * @param {number} paise
   * @returns {string}
   */
  function formatPlainPaise(paise) {
    const p = assertNonNegativeInt(paise, 'paise');
    const rupees = Math.floor(p / 100);
    const rem = p % 100;
    return String(rupees) + '.' + String(rem).padStart(2, '0');
  }

  /**
   * Builds an NPCI-compliant upi://pay deep link when UPI payment applies.
   * Returns null if cancelled, upiPaise === 0, or shopUpiId is missing/invalid.
   */
  function buildUpiUri(bill) {
    if (
      !bill ||
      bill.status === 'cancelled' ||
      bill.upiPaise <= 0 ||
      !isValidUpiId(bill.shopUpiId)
    ) {
      return null;
    }
    const params = [
      `pa=${encodeURIComponent(bill.shopUpiId)}`,
      `pn=${encodeURIComponent(bill.shopName)}`,
      `am=${formatPlainPaise(bill.upiPaise)}`,
      'cu=INR',
      `tn=${encodeURIComponent('Bill #' + bill.billNo)}`,
    ];
    return `upi://pay?${params.join('&')}`;
  }

  /**
   * Renders the complete receipt HTML fragment (sans modal state) cleanly
   * so tests can verify XSS escaping, B2 branding, B4 CTA visibility, and payee warning.
   */
  function renderReceiptHtml(bill) {
    const isCancelled = bill.status === 'cancelled';
    const upiUri = buildUpiUri(bill);

    const shopMetaParts = [];
    if (bill.shopPhone) {
      shopMetaParts.push(`Ph: ${escapeHtml(bill.shopPhone)}`);
    }
    if (bill.shopAddress) {
      shopMetaParts.push(escapeHtml(bill.shopAddress));
    }

    const itemRowsHtml = bill.items
      .map(function (item) {
        return (
          '<tr>' +
          `<td class="col-item">${escapeHtml(item.name)}</td>` +
          `<td class="col-qty">${escapeHtml(item.qtyLabel)}</td>` +
          `<td class="col-amt">${formatPaise(item.lineTotalPaise)}</td>` +
          '</tr>'
        );
      })
      .join('');

    const discountRowHtml =
      bill.discountPaise > 0
        ? '<div class="summary-row summary-discount">' +
          '<span>Discount</span>' +
          `<span>-${formatPaise(bill.discountPaise)}</span>` +
          '</div>'
        : '';

    const paymentChips = [];
    if (bill.cashPaise > 0) {
      paymentChips.push(
        `<div class="pay-row"><span>Cash</span><span>${formatPaise(bill.cashPaise)}</span></div>`
      );
    }
    if (bill.upiPaise > 0) {
      paymentChips.push(
        `<div class="pay-row"><span>UPI</span><span>${formatPaise(bill.upiPaise)}</span></div>`
      );
    }
    if (bill.khataPaise > 0) {
      paymentChips.push(
        `<div class="pay-row"><span>Khata (Credit)</span><span>${formatPaise(bill.khataPaise)}</span></div>`
      );
    }
    if (paymentChips.length === 0) {
      paymentChips.push(
        `<div class="pay-row"><span>Total Amount</span><span>${formatPaise(bill.totalPaise)}</span></div>`
      );
    }

    const customerLineHtml = bill.customerName
      ? `<div class="meta-customer">Customer: <strong>${escapeHtml(bill.customerName)}</strong></div>`
      : '';

    let upiSectionHtml = '';
    if (upiUri) {
      const safeUpiUri = escapeHtml(upiUri);
      const safeShop = escapeHtml(bill.shopName);
      const amountText = formatPaise(bill.upiPaise);
      upiSectionHtml =
        '<section class="upi-action-panel no-print" aria-label="UPI Payment">' +
        `<a class="btn btn-primary btn-block" href="${safeUpiUri}" data-testid="pay-upi-btn">` +
        `Pay ${amountText} by UPI` +
        '</a>' +
        '<button type="button" class="btn btn-secondary btn-block" id="btn-show-payment-qr" data-testid="show-payment-qr-btn">' +
        'Show Payment QR' +
        '</button>' +
        '<div class="security-banner" role="note" data-testid="payee-warning">' +
        `<strong>Verify before paying:</strong> Check payee name &ldquo;${safeShop}&rdquo; in your UPI app before confirming.` +
        '</div>' +
        '</section>';
    } else if (!isCancelled && bill.upiPaise > 0 && !bill.shopUpiId) {
      upiSectionHtml =
        '<div class="info-banner no-print" role="note">' +
        'Ask the shopkeeper for their UPI QR or ID to complete the UPI payment of ' +
        `<strong>${formatPaise(bill.upiPaise)}</strong>.` +
        '</div>';
    }

    const statusBadgeHtml = isCancelled
      ? '<span class="badge badge-danger">CANCELLED</span>'
      : '<span class="badge badge-paid">BILL RECORDED</span>';

    return (
      `<article class="receipt-card ${isCancelled ? 'is-cancelled' : ''}">` +
      '<header class="shop-header">' +
      `<h1 class="shop-name">${escapeHtml(bill.shopName)}</h1>` +
      (shopMetaParts.length
        ? `<p class="shop-meta">${shopMetaParts.join(' &middot; ')}</p>`
        : '') +
      '</header>' +
      '<div class="bill-meta-bar">' +
      '<div>' +
      `<div class="bill-no">Bill #${escapeHtml(bill.billNo)}</div>` +
      `<div class="bill-date">${escapeHtml(bill.createdAt)}</div>` +
      customerLineHtml +
      '</div>' +
      `<div>${statusBadgeHtml}</div>` +
      '</div>' +
      '<table class="items-table">' +
      '<thead><tr>' +
      '<th class="col-item">Item</th>' +
      '<th class="col-qty">Qty</th>' +
      '<th class="col-amt">Amount</th>' +
      '</tr></thead>' +
      `<tbody>${itemRowsHtml}</tbody>` +
      '</table>' +
      '<div class="summary-block">' +
      '<div class="summary-row">' +
      '<span>Subtotal</span>' +
      `<span>${formatPaise(bill.subtotalPaise)}</span>` +
      '</div>' +
      discountRowHtml +
      '<div class="summary-row summary-total">' +
      '<span>Total</span>' +
      `<span>${formatPaise(bill.totalPaise)}</span>` +
      '</div>' +
      '</div>' +
      '<div class="payment-breakdown">' +
      '<div class="section-caption">Payment Split</div>' +
      paymentChips.join('') +
      '</div>' +
      upiSectionHtml +
      '<footer class="receipt-footer">Powered by BillBench</footer>' +
      '</article>'
    );
  }

  function renderQrMarkup(text, eccLevel, label) {
    if (!vendor || typeof vendor.renderQrSvg !== 'function') {
      throw new Error('QR renderer unavailable');
    }
    return vendor.renderQrSvg(text, {
      eccLevel: eccLevel || 'M',
      quietZone: 4,
      fg: '#0F172A',
      bg: '#FFFFFF',
      label: label || 'QR Code',
    });
  }

  function renderErrorState(message) {
    return (
      '<section class="error-card" role="alert">' +
      '<h1>Unable to Open Digital Bill</h1>' +
      `<p>${escapeHtml(message)}</p>` +
      '<p class="error-hint">Ask the shopkeeper to share the bill link or QR code again. No data was sent to any server.</p>' +
      '</section>'
    );
  }

  function bootBrowserApp() {
    const mainEl = document.getElementById('bill-root');
    const shareBtn = document.getElementById('btn-share-pdf');
    const sheetOverlay = document.getElementById('qr-sheet-overlay');
    const sheetTitle = document.getElementById('qr-sheet-title');
    const sheetBody = document.getElementById('qr-sheet-body');
    const sheetCloseBtn = document.getElementById('btn-close-sheet');

    if (!mainEl) return;

    let currentBill = null;
    let currentUpiUri = null;
    let lastFocusedEl = null;

    function closeSheet() {
      if (!sheetOverlay) return;
      sheetOverlay.hidden = true;
      sheetBody.innerHTML = '';
      if (lastFocusedEl && typeof lastFocusedEl.focus === 'function') {
        lastFocusedEl.focus();
      }
    }

    function openSheet(title, htmlBody) {
      if (!sheetOverlay) return;
      lastFocusedEl = document.activeElement;
      sheetTitle.textContent = title;
      sheetBody.innerHTML = htmlBody;
      sheetOverlay.hidden = false;
      if (sheetCloseBtn) {
        sheetCloseBtn.focus();
      }
    }

    function openPaymentQrSheet() {
      if (!currentBill || !currentUpiUri) return;
      const qrSvg = renderQrMarkup(
        currentUpiUri,
        'M',
        `UPI QR for ${currentBill.shopName}`
      );
      const safeShop = escapeHtml(currentBill.shopName);
      const safeUpiId = escapeHtml(currentBill.shopUpiId || '');
      const amount = formatPaise(currentBill.upiPaise);
      const safeUri = escapeHtml(currentUpiUri);

      openSheet(
        'Scan & Pay by UPI',
        '<div class="sheet-qr-wrap">' +
          `<div class="qr-frame">${qrSvg}</div>` +
          `<div class="sheet-payee-name">${safeShop}</div>` +
          `<div class="sheet-upi-id">${safeUpiId}</div>` +
          `<div class="sheet-amount">${amount}</div>` +
          '<div class="security-banner" role="note">' +
          `<strong>Check payee name:</strong> Verify &ldquo;${safeShop}&rdquo; in your UPI app before paying.` +
          '</div>' +
          `<a class="btn btn-primary btn-block" href="${safeUri}">Open UPI App</a>` +
          '</div>'
      );
    }

    function openSharePdfSheet() {
      if (!currentBill) return;
      const shareUrl = window.location.href;
      let qrSection = '';
      try {
        const qrSvg = renderQrMarkup(
          shareUrl,
          'L',
          `Digital receipt QR for Bill ${currentBill.billNo}`
        );
        qrSection =
          `<div class="qr-frame">${qrSvg}</div>` +
          '<p class="sheet-caption">Scan with another phone camera to open this exact receipt &amp; save PDF offline.</p>';
      } catch (_qrErr) {
        qrSection =
          '<p class="sheet-caption">This bill link is longer than a QR code capacity. Use Download PDF or Copy Link below.</p>';
      }

      openSheet(
        'Share / Save Bill PDF',
        '<div class="sheet-qr-wrap">' +
          qrSection +
          '<button type="button" class="btn btn-primary btn-block" id="btn-download-pdf">Download PDF on This Phone</button>' +
          '<button type="button" class="btn btn-secondary btn-block" id="btn-copy-link">Copy Bill Link</button>' +
          '<div class="copy-status" id="copy-status" aria-live="polite"></div>' +
          '</div>'
      );

      const printBtn = document.getElementById('btn-download-pdf');
      if (printBtn) {
        printBtn.addEventListener('click', function () {
          closeSheet();
          window.print();
        });
      }

      const copyBtn = document.getElementById('btn-copy-link');
      const statusEl = document.getElementById('copy-status');
      if (copyBtn) {
        copyBtn.addEventListener('click', async function () {
          try {
            if (navigator.clipboard && navigator.clipboard.writeText) {
              await navigator.clipboard.writeText(shareUrl);
              if (statusEl) statusEl.textContent = 'Bill link copied!';
            } else {
              if (statusEl) statusEl.textContent = 'Copy the URL directly from your browser address bar.';
            }
          } catch (_err) {
            if (statusEl) statusEl.textContent = 'Copy the URL directly from your browser address bar.';
          }
        });
      }
    }

    async function loadFromHash() {
      closeSheet();
      const hash = window.location.hash || '';
      if (!hash || hash === '#') {
        currentBill = null;
        currentUpiUri = null;
        if (shareBtn) shareBtn.hidden = true;
        mainEl.innerHTML = renderErrorState(
          'No digital bill link was found in this page address.'
        );
        return;
      }

      try {
        const bill = await decodeBillFragment(hash);
        currentBill = bill;
        currentUpiUri = buildUpiUri(bill);
        document.title = `Bill #${bill.billNo} — ${bill.shopName} | BillBench`;
        mainEl.innerHTML = renderReceiptHtml(bill);
        if (shareBtn) shareBtn.hidden = false;

        const showPayQrBtn = document.getElementById('btn-show-payment-qr');
        if (showPayQrBtn) {
          showPayQrBtn.addEventListener('click', openPaymentQrSheet);
        }
      } catch (err) {
        currentBill = null;
        currentUpiUri = null;
        if (shareBtn) shareBtn.hidden = true;
        const msg =
          err && err.message
            ? err.message
            : 'The digital bill link appears incomplete or corrupted.';
        mainEl.innerHTML = renderErrorState(msg);
      }
    }

    if (shareBtn) {
      shareBtn.addEventListener('click', openSharePdfSheet);
    }
    if (sheetCloseBtn) {
      sheetCloseBtn.addEventListener('click', closeSheet);
    }
    if (sheetOverlay) {
      sheetOverlay.addEventListener('click', function (evt) {
        if (evt.target === sheetOverlay) {
          closeSheet();
        }
      });
    }
    document.addEventListener('keydown', function (evt) {
      if (evt.key === 'Escape' && sheetOverlay && !sheetOverlay.hidden) {
        closeSheet();
      }
    });
    window.addEventListener('hashchange', loadFromHash);

    loadFromHash();
  }

  return {
    escapeHtml,
    base64UrlToBytes,
    validateAndNormalizePayload,
    decodeBillFragmentSync,
    decodeBillFragment,
    formatPaise,
    formatPlainPaise,
    isValidUpiId,
    buildUpiUri,
    renderReceiptHtml,
    renderQrMarkup,
    bootBrowserApp,
  };
});
