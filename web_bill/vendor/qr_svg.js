// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors
//
// Zero-dependency client-side RFC 1951 raw-deflate decoder and
// ISO/IEC 18004 QR Code (Byte mode, Versions 1-40, ECC L/M) SVG renderer.

(function (root, factory) {
  const exportsObj = factory();
  if (typeof module === 'object' && module.exports) {
    module.exports = exportsObj;
  }
  root.BillBenchVendor = exportsObj;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  // ---------------------------------------------------------------------------
  // 1. RFC 1951 Raw Inflate (pure JS fallback for older mobile WebViews)
  // ---------------------------------------------------------------------------

  const LENGTH_BASE = [
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
    67, 83, 99, 115, 131, 163, 195, 227, 258,
  ];
  const LENGTH_EXTRA = [
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4,
    5, 5, 5, 5, 0,
  ];
  const DIST_BASE = [
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513,
    769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
  ];
  const DIST_EXTRA = [
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10,
    11, 11, 12, 12, 13, 13,
  ];
  const CL_ORDER = [
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
  ];

  function buildHuffmanTable(lengths, numSymbols) {
    const MAX_BITS = 15;
    const count = new Int32Array(MAX_BITS + 1);
    for (let i = 0; i < numSymbols; i++) {
      const len = lengths[i];
      if (len > MAX_BITS) {
        throw new Error('Invalid Huffman code length');
      }
      if (len > 0) {
        count[len]++;
      }
    }

    const offsets = new Int32Array(MAX_BITS + 1);
    let left = 1;
    for (let bits = 1; bits <= MAX_BITS; bits++) {
      left <<= 1;
      left -= count[bits];
      if (left < 0) {
        throw new Error('Oversubscribed Huffman tree');
      }
      offsets[bits] = offsets[bits - 1] + count[bits - 1];
    }

    const symbols = new Int32Array(numSymbols);
    const nextOffset = new Int32Array(offsets);
    for (let sym = 0; sym < numSymbols; sym++) {
      const len = lengths[sym];
      if (len > 0) {
        symbols[nextOffset[len]++] = sym;
      }
    }
    return { count, symbols };
  }

  function decodeHuffmanSymbol(reader, table) {
    const { count, symbols } = table;
    let code = 0;
    let first = 0;
    let index = 0;
    for (let len = 1; len <= 15; len++) {
      code |= reader.readBits(1);
      const cnt = count[len];
      if (code - cnt < first) {
        return symbols[index + (code - first)];
      }
      index += cnt;
      first += cnt;
      first <<= 1;
      code <<= 1;
    }
    throw new Error('Corrupt Huffman stream');
  }

  function buildFixedTables() {
    const litLengths = new Uint8Array(288);
    for (let i = 0; i <= 143; i++) litLengths[i] = 8;
    for (let i = 144; i <= 255; i++) litLengths[i] = 9;
    for (let i = 256; i <= 279; i++) litLengths[i] = 7;
    for (let i = 280; i <= 287; i++) litLengths[i] = 8;

    const distLengths = new Uint8Array(32);
    distLengths.fill(5);

    return {
      litLen: buildHuffmanTable(litLengths, 288),
      dist: buildHuffmanTable(distLengths, 32),
    };
  }

  const FIXED_TABLES = buildFixedTables();

  function createBitReader(bytes) {
    let bytePos = 0;
    let bitBuf = 0;
    let bitCount = 0;

    return {
      readBits(n) {
        while (bitCount < n) {
          if (bytePos >= bytes.length) {
            throw new Error('Unexpected end of compressed bill data');
          }
          bitBuf |= bytes[bytePos++] << bitCount;
          bitCount += 8;
        }
        const val = bitBuf & ((1 << n) - 1);
        bitBuf >>>= n;
        bitCount -= n;
        return val;
      },
      alignToByte() {
        bitBuf = 0;
        bitCount = 0;
      },
      readUint16LE() {
        this.alignToByte();
        if (bytePos + 2 > bytes.length) {
          throw new Error('Unexpected end of stored deflate block');
        }
        const val = bytes[bytePos] | (bytes[bytePos + 1] << 8);
        bytePos += 2;
        return val;
      },
      readBytes(len) {
        this.alignToByte();
        if (bytePos + len > bytes.length) {
          throw new Error('Unexpected end of stored deflate payload');
        }
        const slice = bytes.subarray(bytePos, bytePos + len);
        bytePos += len;
        return slice;
      },
    };
  }

  function decodeDynamicTables(reader) {
    const hlit = reader.readBits(5) + 257;
    const hdist = reader.readBits(5) + 1;
    const hclen = reader.readBits(4) + 4;

    if (hlit > 286 || hdist > 30) {
      throw new Error('Invalid dynamic Huffman header');
    }

    const clLengths = new Uint8Array(19);
    for (let i = 0; i < hclen; i++) {
      clLengths[CL_ORDER[i]] = reader.readBits(3);
    }
    const clTable = buildHuffmanTable(clLengths, 19);

    const total = hlit + hdist;
    const lengths = new Uint8Array(total);
    let idx = 0;
    while (idx < total) {
      const sym = decodeHuffmanSymbol(reader, clTable);
      if (sym < 16) {
        lengths[idx++] = sym;
      } else {
        let repeat = 0;
        let value = 0;
        if (sym === 16) {
          if (idx === 0) throw new Error('Invalid RLE repeat in Huffman table');
          value = lengths[idx - 1];
          repeat = 3 + reader.readBits(2);
        } else if (sym === 17) {
          repeat = 3 + reader.readBits(3);
        } else {
          repeat = 11 + reader.readBits(7);
        }
        if (idx + repeat > total) {
          throw new Error('Huffman code lengths overflow');
        }
        while (repeat-- > 0) {
          lengths[idx++] = value;
        }
      }
    }

    return {
      litLen: buildHuffmanTable(lengths.subarray(0, hlit), hlit),
      dist: buildHuffmanTable(lengths.subarray(hlit), hdist),
    };
  }

  /**
   * Decompresses an RFC 1951 raw deflate byte stream.
   * @param {Uint8Array} bytes
   * @returns {Uint8Array}
   */
  function inflateRaw(bytes) {
    if (!(bytes instanceof Uint8Array)) {
      throw new TypeError('Expected Uint8Array');
    }
    const reader = createBitReader(bytes);
    const out = [];
    let isFinal = 0;

    do {
      isFinal = reader.readBits(1);
      const btype = reader.readBits(2);

      if (btype === 0) {
        const len = reader.readUint16LE();
        const nlen = reader.readUint16LE();
        if ((len ^ 0xffff) !== nlen) {
          throw new Error('Corrupt stored deflate block length');
        }
        const chunk = reader.readBytes(len);
        for (let i = 0; i < chunk.length; i++) {
          out.push(chunk[i]);
        }
      } else if (btype === 1 || btype === 2) {
        const tables =
          btype === 1 ? FIXED_TABLES : decodeDynamicTables(reader);

        while (true) {
          const sym = decodeHuffmanSymbol(reader, tables.litLen);
          if (sym < 256) {
            out.push(sym);
          } else if (sym === 256) {
            break;
          } else {
            const lenIdx = sym - 257;
            if (lenIdx >= LENGTH_BASE.length) {
              throw new Error('Invalid deflate length symbol');
            }
            const length =
              LENGTH_BASE[lenIdx] + reader.readBits(LENGTH_EXTRA[lenIdx]);

            const distSym = decodeHuffmanSymbol(reader, tables.dist);
            if (distSym >= DIST_BASE.length) {
              throw new Error('Invalid deflate distance symbol');
            }
            const distance =
              DIST_BASE[distSym] + reader.readBits(DIST_EXTRA[distSym]);

            if (distance > out.length) {
              throw new Error('Invalid deflate back-reference distance');
            }
            for (let i = 0; i < length; i++) {
              out.push(out[out.length - distance]);
            }
          }
        }
      } else {
        throw new Error('Reserved deflate block type');
      }
    } while (!isFinal);

    return Uint8Array.from(out);
  }

  // ---------------------------------------------------------------------------
  // 2. ISO/IEC 18004 QR Code Generator (Byte Mode, Versions 1-40, ECC L / M)
  // ---------------------------------------------------------------------------

  const ECC_LEVELS = {
    L: {
      formatBits: 1,
      eccPerBlock: [
        0,
        7, 10, 15, 20, 26, 18, 20, 24, 30, 18,
        20, 24, 26, 30, 22, 24, 28, 30, 28, 28,
        28, 28, 30, 30, 26, 28, 30, 30, 30, 30,
        30, 30, 30, 30, 30, 30, 30, 30, 30, 30,
      ],
      numBlocks: [
        0,
        1, 1, 1, 1, 1, 2, 2, 2, 2, 4,
        4, 4, 4, 4, 6, 6, 6, 6, 7, 8,
        8, 9, 9, 10, 12, 12, 12, 13, 14, 15,
        16, 17, 18, 19, 19, 20, 21, 22, 24, 25,
      ],
    },
    M: {
      formatBits: 0,
      eccPerBlock: [
        0,
        10, 16, 26, 18, 24, 16, 18, 22, 22, 26,
        30, 22, 22, 24, 24, 28, 28, 26, 26, 26,
        26, 28, 28, 28, 28, 28, 28, 28, 28, 28,
        28, 28, 28, 28, 28, 28, 28, 28, 28, 28,
      ],
      numBlocks: [
        0,
        1, 1, 1, 2, 2, 4, 4, 4, 5, 5,
        5, 8, 9, 9, 10, 10, 11, 13, 14, 16,
        17, 17, 18, 20, 21, 23, 25, 26, 28, 29,
        31, 33, 35, 37, 38, 40, 43, 45, 47, 49,
      ],
    },
  };

  function utf8Encode(text) {
    if (typeof TextEncoder !== 'undefined') {
      return new TextEncoder().encode(text);
    }
    return Uint8Array.from(Buffer.from(text, 'utf8'));
  }

  function getAlignmentPatternPositions(version) {
    if (version === 1) return [];
    const numAlign = Math.floor(version / 7) + 2;
    const step =
      version === 32
        ? 26
        : Math.ceil((version * 4 + 4) / (numAlign * 2 - 2)) * 2;
    const result = [6];
    for (let pos = version * 4 + 10; result.length < numAlign; pos -= step) {
      result.splice(1, 0, pos);
    }
    return result;
  }

  function getNumRawDataModules(version) {
    let result = (16 * version + 128) * version + 64;
    if (version >= 2) {
      const numAlign = Math.floor(version / 7) + 2;
      result -= (25 * numAlign - 10) * numAlign - 55;
      if (version >= 7) {
        result -= 36;
      }
    }
    return result;
  }

  function getNumDataCodewords(version, levelSpec) {
    return (
      Math.floor(getNumRawDataModules(version) / 8) -
      levelSpec.eccPerBlock[version] * levelSpec.numBlocks[version]
    );
  }

  function chooseMinVersion(byteLength, levelSpec) {
    for (let v = 1; v <= 40; v++) {
      const charCountBits = v < 10 ? 8 : 16;
      const neededBits = 4 + charCountBits + byteLength * 8;
      const capacityBits = getNumDataCodewords(v, levelSpec) * 8;
      if (neededBits <= capacityBits) {
        return v;
      }
    }
    throw new Error('QR payload exceeds Version 40 capacity');
  }

  function gfMultiply(x, y) {
    let z = 0;
    for (let i = 7; i >= 0; i--) {
      z = (z << 1) ^ ((z >>> 7) * 0x11d);
      z ^= ((y >>> i) & 1) * x;
    }
    return z;
  }

  function reedSolomonDivisor(degree) {
    const result = new Uint8Array(degree);
    result[degree - 1] = 1;
    let root = 1;
    for (let i = 0; i < degree; i++) {
      for (let j = 0; j < result.length; j++) {
        result[j] = gfMultiply(result[j], root);
        if (j + 1 < result.length) {
          result[j] ^= result[j + 1];
        }
      }
      root = gfMultiply(root, 0x02);
    }
    return result;
  }

  function reedSolomonRemainder(data, divisor) {
    const result = new Uint8Array(divisor.length);
    for (let i = 0; i < data.length; i++) {
      const factor = data[i] ^ result[0];
      result.copyWithin(0, 1);
      result[result.length - 1] = 0;
      for (let j = 0; j < divisor.length; j++) {
        result[j] ^= gfMultiply(divisor[j], factor);
      }
    }
    return result;
  }

  function buildDataCodewords(bytes, version, levelSpec) {
    const capacityCodewords = getNumDataCodewords(version, levelSpec);
    const charCountBits = version < 10 ? 8 : 16;
    const bitStream = [];

    function pushBits(val, len) {
      for (let i = len - 1; i >= 0; i--) {
        bitStream.push((val >>> i) & 1);
      }
    }

    pushBits(0x4, 4); // Byte mode
    pushBits(bytes.length, charCountBits);
    for (let i = 0; i < bytes.length; i++) {
      pushBits(bytes[i], 8);
    }

    const capacityBits = capacityCodewords * 8;
    const terminatorLen = Math.min(4, capacityBits - bitStream.length);
    pushBits(0, terminatorLen);

    while (bitStream.length % 8 !== 0) {
      bitStream.push(0);
    }
    for (let padByte = 0xec; bitStream.length < capacityBits; padByte ^= 0xec ^ 0x11) {
      pushBits(padByte, 8);
    }

    const dataCodewords = new Uint8Array(capacityCodewords);
    for (let i = 0; i < bitStream.length; i++) {
      dataCodewords[i >>> 3] |= bitStream[i] << (7 - (i & 7));
    }
    return dataCodewords;
  }

  function addEccAndInterleave(data, version, levelSpec) {
    const numBlocks = levelSpec.numBlocks[version];
    const blockEccLen = levelSpec.eccPerBlock[version];
    const rawCodewords = Math.floor(getNumRawDataModules(version) / 8);
    const numShortBlocks = numBlocks - (rawCodewords % numBlocks);
    const shortBlockLen = Math.floor(rawCodewords / numBlocks);

    const blocks = [];
    const rsDiv = reedSolomonDivisor(blockEccLen);
    let offset = 0;

    for (let i = 0; i < numBlocks; i++) {
      const dataLen = shortBlockLen - blockEccLen + (i < numShortBlocks ? 0 : 1);
      const dat = data.subarray(offset, offset + dataLen);
      offset += dataLen;
      const ecc = reedSolomonRemainder(dat, rsDiv);
      if (i < numShortBlocks) {
        // Store short blocks with placeholder 0 at tail during data interleaving.
        blocks.push({ dat, ecc, isShort: true });
      } else {
        blocks.push({ dat, ecc, isShort: false });
      }
    }

    const result = new Uint8Array(rawCodewords);
    let pos = 0;
    const maxDataLen = shortBlockLen - blockEccLen + (numShortBlocks < numBlocks ? 1 : 0);
    for (let i = 0; i < maxDataLen; i++) {
      for (let j = 0; j < blocks.length; j++) {
        if (i < blocks[j].dat.length) {
          result[pos++] = blocks[j].dat[i];
        }
      }
    }
    for (let i = 0; i < blockEccLen; i++) {
      for (let j = 0; j < blocks.length; j++) {
        result[pos++] = blocks[j].ecc[i];
      }
    }
    return result;
  }

  function createMatrix(size) {
    const modules = Array.from({ length: size }, () => new Uint8Array(size));
    const isFunction = Array.from({ length: size }, () => new Uint8Array(size));

    function setFunctionModule(x, y, isDark) {
      modules[y][x] = isDark ? 1 : 0;
      isFunction[y][x] = 1;
    }

    return { size, modules, isFunction, setFunctionModule };
  }

  function drawFinderPattern(grid, cx, cy) {
    for (let dy = -4; dy <= 4; dy++) {
      for (let dx = -4; dx <= 4; dx++) {
        const x = cx + dx;
        const y = cy + dy;
        if (x < 0 || x >= grid.size || y < 0 || y >= grid.size) continue;
        const dist = Math.max(Math.abs(dx), Math.abs(dy));
        const dark = dist !== 2 && dist !== 4;
        grid.setFunctionModule(x, y, dark);
      }
    }
  }

  function drawAlignmentPattern(grid, cx, cy) {
    for (let dy = -2; dy <= 2; dy++) {
      for (let dx = -2; dx <= 2; dx++) {
        const dist = Math.max(Math.abs(dx), Math.abs(dy));
        grid.setFunctionModule(cx + dx, cy + dy, dist !== 1);
      }
    }
  }

  function drawFormatBits(grid, formatBits, mask) {
    const data = (formatBits << 3) | mask;
    let rem = data;
    for (let i = 0; i < 10; i++) {
      rem = (rem << 1) ^ ((rem >>> 9) * 0x537);
    }
    const bits = ((data << 10) | rem) ^ 0x5412;

    for (let i = 0; i <= 5; i++) {
      grid.setFunctionModule(8, i, ((bits >>> i) & 1) !== 0);
    }
    grid.setFunctionModule(8, 7, ((bits >>> 6) & 1) !== 0);
    grid.setFunctionModule(8, 8, ((bits >>> 7) & 1) !== 0);
    grid.setFunctionModule(7, 8, ((bits >>> 8) & 1) !== 0);
    for (let i = 9; i < 15; i++) {
      grid.setFunctionModule(14 - i, 8, ((bits >>> i) & 1) !== 0);
    }

    for (let i = 0; i < 8; i++) {
      grid.setFunctionModule(grid.size - 1 - i, 8, ((bits >>> i) & 1) !== 0);
    }
    for (let i = 8; i < 15; i++) {
      grid.setFunctionModule(8, grid.size - 15 + i, ((bits >>> i) & 1) !== 0);
    }
    grid.setFunctionModule(8, grid.size - 8, true);
  }

  function drawVersionBits(grid, version) {
    if (version < 7) return;
    let rem = version;
    for (let i = 0; i < 12; i++) {
      rem = (rem << 1) ^ ((rem >>> 11) * 0x1f25);
    }
    const bits = (version << 12) | rem;
    for (let i = 0; i < 18; i++) {
      const bit = ((bits >>> i) & 1) !== 0;
      const a = grid.size - 11 + (i % 3);
      const b = Math.floor(i / 3);
      grid.setFunctionModule(a, b, bit);
      grid.setFunctionModule(b, a, bit);
    }
  }

  function drawFunctionPatterns(grid, version, levelSpec) {
    const size = grid.size;
    for (let i = 0; i < size; i++) {
      grid.setFunctionModule(6, i, i % 2 === 0);
      grid.setFunctionModule(i, 6, i % 2 === 0);
    }

    drawFinderPattern(grid, 3, 3);
    drawFinderPattern(grid, size - 4, 3);
    drawFinderPattern(grid, 3, size - 4);

    const alignPos = getAlignmentPatternPositions(version);
    for (let i = 0; i < alignPos.length; i++) {
      for (let j = 0; j < alignPos.length; j++) {
        const isCorner =
          (i === 0 && j === 0) ||
          (i === 0 && j === alignPos.length - 1) ||
          (i === alignPos.length - 1 && j === 0);
        if (!isCorner) {
          drawAlignmentPattern(grid, alignPos[i], alignPos[j]);
        }
      }
    }

    drawFormatBits(grid, levelSpec.formatBits, 0);
    drawVersionBits(grid, version);
  }

  function drawCodewords(grid, codewords) {
    const size = grid.size;
    let bitIdx = 0;
    const totalBits = codewords.length * 8;

    for (let right = size - 1; right >= 1; right -= 2) {
      if (right === 6) right = 5;
      for (let vert = 0; vert < size; vert++) {
        for (let j = 0; j < 2; j++) {
          const x = right - j;
          const upward = ((right + 1) & 2) === 0;
          const y = upward ? size - 1 - vert : vert;
          if (!grid.isFunction[y][x] && bitIdx < totalBits) {
            const bit = (codewords[bitIdx >>> 3] >>> (7 - (bitIdx & 7))) & 1;
            grid.modules[y][x] = bit;
            bitIdx++;
          }
        }
      }
    }
  }

  function shouldInvertForMask(mask, x, y) {
    switch (mask) {
      case 0:
        return (x + y) % 2 === 0;
      case 1:
        return y % 2 === 0;
      case 2:
        return x % 3 === 0;
      case 3:
        return (x + y) % 3 === 0;
      case 4:
        return (Math.floor(x / 3) + Math.floor(y / 2)) % 2 === 0;
      case 5:
        return ((x * y) % 2) + ((x * y) % 3) === 0;
      case 6:
        return (((x * y) % 2) + ((x * y) % 3)) % 2 === 0;
      case 7:
        return (((x + y) % 2) + ((x * y) % 3)) % 2 === 0;
      default:
        return false;
    }
  }

  function applyMask(grid, mask) {
    const size = grid.size;
    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        if (!grid.isFunction[y][x] && shouldInvertForMask(mask, x, y)) {
          grid.modules[y][x] ^= 1;
        }
      }
    }
  }

  function finderPenaltyCountPatterns(runHistory) {
    const n = runHistory[1];
    const core =
      n > 0 &&
      runHistory[2] === n &&
      runHistory[3] === n * 3 &&
      runHistory[4] === n &&
      runHistory[5] === n;
    return (
      (core && runHistory[0] >= n * 4 && runHistory[6] >= n ? 1 : 0) +
      (core && runHistory[6] >= n * 4 && runHistory[0] >= n ? 1 : 0)
    );
  }

  function getPenaltyScore(grid) {
    const size = grid.size;
    let penalty = 0;

    for (let y = 0; y < size; y++) {
      let runColor = 0;
      let runX = 0;
      const runHistory = [0, 0, 0, 0, 0, 0, 0];
      for (let x = 0; x < size; x++) {
        const dark = grid.modules[y][x];
        if (dark === runColor) {
          runX++;
          if (runX === 5) penalty += 3;
          else if (runX > 5) penalty++;
        } else {
          runHistory.pop();
          runHistory.unshift(runX);
          if (!runColor) {
            penalty += finderPenaltyCountPatterns(runHistory) * 40;
          }
          runColor = dark;
          runX = 1;
        }
      }
      runHistory.pop();
      runHistory.unshift(runX);
      if (!runColor) {
        penalty += finderPenaltyCountPatterns(runHistory) * 40;
      }
    }

    for (let x = 0; x < size; x++) {
      let runColor = 0;
      let runY = 0;
      const runHistory = [0, 0, 0, 0, 0, 0, 0];
      for (let y = 0; y < size; y++) {
        const dark = grid.modules[y][x];
        if (dark === runColor) {
          runY++;
          if (runY === 5) penalty += 3;
          else if (runY > 5) penalty++;
        } else {
          runHistory.pop();
          runHistory.unshift(runY);
          if (!runColor) {
            penalty += finderPenaltyCountPatterns(runHistory) * 40;
          }
          runColor = dark;
          runY = 1;
        }
      }
      runHistory.pop();
      runHistory.unshift(runY);
      if (!runColor) {
        penalty += finderPenaltyCountPatterns(runHistory) * 40;
      }
    }

    for (let y = 0; y < size - 1; y++) {
      for (let x = 0; x < size - 1; x++) {
        const c = grid.modules[y][x];
        if (
          c === grid.modules[y][x + 1] &&
          c === grid.modules[y + 1][x] &&
          c === grid.modules[y + 1][x + 1]
        ) {
          penalty += 3;
        }
      }
    }

    let darkCount = 0;
    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        darkCount += grid.modules[y][x];
      }
    }
    const total = size * size;
    const k = Math.ceil(Math.abs(darkCount * 20 - total * 10) / total) - 1;
    penalty += k * 10;

    return penalty;
  }

  /**
   * Generates a binary QR matrix for UTF-8 text.
   * @param {string} text
   * @param {'L'|'M'} [eccLevel='M']
   * @returns {{version: number, size: number, eccLevel: string, mask: number, modules: Uint8Array[]}}
   */
  function encodeQrMatrix(text, eccLevel) {
    const levelKey = eccLevel === 'L' ? 'L' : 'M';
    const levelSpec = ECC_LEVELS[levelKey];
    const bytes = utf8Encode(String(text));
    const version = chooseMinVersion(bytes.length, levelSpec);
    const size = version * 4 + 17;

    const dataCodewords = buildDataCodewords(bytes, version, levelSpec);
    const allCodewords = addEccAndInterleave(dataCodewords, version, levelSpec);

    const grid = createMatrix(size);
    drawFunctionPatterns(grid, version, levelSpec);
    drawCodewords(grid, allCodewords);

    let bestMask = 0;
    let minPenalty = Infinity;
    for (let mask = 0; mask < 8; mask++) {
      applyMask(grid, mask);
      drawFormatBits(grid, levelSpec.formatBits, mask);
      const penalty = getPenaltyScore(grid);
      if (penalty < minPenalty) {
        minPenalty = penalty;
        bestMask = mask;
      }
      applyMask(grid, mask);
    }

    applyMask(grid, bestMask);
    drawFormatBits(grid, levelSpec.formatBits, bestMask);

    return {
      version,
      size,
      eccLevel: levelKey,
      mask: bestMask,
      modules: grid.modules,
    };
  }

  /**
   * Renders crisp inline SVG markup for UTF-8 text.
   * @param {string} text
   * @param {{eccLevel?: 'L'|'M', quietZone?: number, fg?: string, bg?: string, label?: string}} [options]
   * @returns {string}
   */
  function renderQrSvg(text, options) {
    const opts = options || {};
    const eccLevel = opts.eccLevel === 'L' ? 'L' : 'M';
    const quietZone = typeof opts.quietZone === 'number' ? opts.quietZone : 4;
    const fg = opts.fg || '#0F172A';
    const bg = opts.bg || '#FFFFFF';
    const label = opts.label || 'QR Code';

    const qr = encodeQrMatrix(text, eccLevel);
    const totalSize = qr.size + quietZone * 2;
    const parts = [];

    for (let y = 0; y < qr.size; y++) {
      const row = qr.modules[y];
      let x = 0;
      while (x < qr.size) {
        if (row[x]) {
          let run = 1;
          while (x + run < qr.size && row[x + run]) {
            run++;
          }
          parts.push(`M${x + quietZone},${y + quietZone}h${run}v1h-${run}z`);
          x += run;
        } else {
          x++;
        }
      }
    }

    const safeLabel = String(label).replace(/[<>&"']/g, '');
    return (
      `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${totalSize} ${totalSize}" ` +
      `role="img" aria-label="${safeLabel}" shape-rendering="crispEdges">` +
      `<rect width="${totalSize}" height="${totalSize}" fill="${bg}"/>` +
      `<path d="${parts.join('')}" fill="${fg}"/>` +
      `</svg>`
    );
  }

  return {
    inflateRaw,
    encodeQrMatrix,
    renderQrSvg,
    getAlignmentPatternPositions,
    getNumRawDataModules,
    getNumDataCodewords,
  };
});
