// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:cryptography/cryptography.dart';

/// Pure-Dart ASN.1 DER encoding helpers used to construct RFC 8410 Ed25519
/// PKCS#8 private keys and X.509 v3 self-signed certificates (`Phase 103`).
abstract final class _Der {
  static Uint8List lengthBytes(int length) {
    if (length < 0x80) {
      return Uint8List.fromList(<int>[length]);
    }
    final octets = <int>[];
    var v = length;
    while (v > 0) {
      octets.add(v & 0xff);
      v >>= 8;
    }
    return Uint8List.fromList(<int>[
      0x80 | octets.length,
      ...octets.reversed,
    ]);
  }

  static Uint8List tlv(int tag, List<int> value) {
    final len = lengthBytes(value.length);
    return Uint8List.fromList(<int>[tag, ...len, ...value]);
  }

  static Uint8List sequence(List<List<int>> children) =>
      tlv(0x30, _concat(children));

  static Uint8List setOf(List<List<int>> children) =>
      tlv(0x31, _concat(children));

  static Uint8List explicitTag(int index, List<int> inner) =>
      tlv(0xa0 | index, inner);

  static Uint8List oid(List<int> arcs) {
    if (arcs.length < 2) {
      throw ArgumentError('OID requires at least 2 arcs.');
    }
    final body = <int>[arcs[0] * 40 + arcs[1]];
    for (var i = 2; i < arcs.length; i++) {
      var v = arcs[i];
      if (v == 0) {
        body.add(0);
        continue;
      }
      final base128 = <int>[];
      while (v > 0) {
        base128.add(v & 0x7f);
        v >>= 7;
      }
      for (var j = base128.length - 1; j >= 0; j--) {
        body.add(j == 0 ? base128[j] : (base128[j] | 0x80));
      }
    }
    return tlv(0x06, body);
  }

  static Uint8List positiveInteger(List<int> bigEndianBytes) {
    var bytes = bigEndianBytes;
    while (bytes.length > 1 && bytes[0] == 0x00 && (bytes[1] & 0x80) == 0) {
      bytes = bytes.sublist(1);
    }
    if (bytes.isEmpty) {
      return tlv(0x02, const <int>[0x00]);
    }
    if ((bytes[0] & 0x80) != 0) {
      return tlv(0x02, <int>[0x00, ...bytes]);
    }
    return tlv(0x02, bytes);
  }

  static Uint8List integerInt(int value) {
    if (value == 0) return tlv(0x02, const <int>[0x00]);
    final out = <int>[];
    var v = value;
    while (v > 0) {
      out.add(v & 0xff);
      v >>= 8;
    }
    return positiveInteger(out.reversed.toList());
  }

  static Uint8List bitString(List<int> bytes, {int unusedBits = 0}) =>
      tlv(0x03, <int>[unusedBits, ...bytes]);

  static Uint8List octetString(List<int> bytes) => tlv(0x04, bytes);

  static Uint8List utf8String(String value) =>
      tlv(0x0c, utf8.encode(value));

  static Uint8List boolean(bool value) =>
      tlv(0x01, <int>[value ? 0xff : 0x00]);

  static Uint8List utcTime(DateTime dt) {
    final u = dt.toUtc();
    final yy = (u.year % 100).toString().padLeft(2, '0');
    final mm = u.month.toString().padLeft(2, '0');
    final dd = u.day.toString().padLeft(2, '0');
    final hh = u.hour.toString().padLeft(2, '0');
    final mi = u.minute.toString().padLeft(2, '0');
    final ss = u.second.toString().padLeft(2, '0');
    return tlv(0x17, ascii.encode('$yy$mm$dd$hh$mi${ss}Z'));
  }

  static List<int> _concat(List<List<int>> parts) {
    final out = <int>[];
    for (final p in parts) {
      out.addAll(p);
    }
    return out;
  }
}

/// Computes lowercase hex SHA-256 digest of [bytes].
Future<String> sha256Hex(List<int> bytes) async {
  final digest = await Sha256().hash(bytes);
  return _toHex(digest.bytes);
}

/// Pure-Dart synchronous FIPS 180-4 SHA-256 digest used inside synchronous
/// `SecureSocket.connect(..., onBadCertificate: ...)` TLS pinning hooks.
String sha256HexSync(List<int> bytes) {
  const k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  final h = Uint32List.fromList(<int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ]);
  final bitLen = bytes.length * 8;
  final paddedLen = ((bytes.length + 9 + 63) ~/ 64) * 64;
  final padded = Uint8List(paddedLen)..setRange(0, bytes.length, bytes);
  padded[bytes.length] = 0x80;
  for (var i = 0; i < 8; i++) {
    padded[paddedLen - 1 - i] = (bitLen >> (i * 8)) & 0xff;
  }

  int rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

  final w = Uint32List(64);
  for (var offset = 0; offset < paddedLen; offset += 64) {
    for (var i = 0; i < 16; i++) {
      final b = offset + i * 4;
      w[i] = ((padded[b] << 24) |
              (padded[b + 1] << 16) |
              (padded[b + 2] << 8) |
              padded[b + 3]) &
          0xffffffff;
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final sigma1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e) & g);
      final temp1 = (hh + sigma1 + ch + k[i] + w[i]) & 0xffffffff;
      final sigma0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (sigma0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }

  final out = Uint8List(32);
  for (var i = 0; i < 8; i++) {
    out[i * 4] = (h[i] >>> 24) & 0xff;
    out[i * 4 + 1] = (h[i] >>> 16) & 0xff;
    out[i * 4 + 2] = (h[i] >>> 8) & 0xff;
    out[i * 4 + 3] = h[i] & 0xff;
  }
  return _toHex(out);
}

String _toHex(List<int> bytes) {
  final buf = StringBuffer();
  for (final b in bytes) {
    buf.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return buf.toString();
}

String _encodePem(String label, List<int> derBytes) {
  final b64 = base64.encode(derBytes);
  final buf = StringBuffer()..writeln('-----BEGIN $label-----');
  for (var i = 0; i < b64.length; i += 64) {
    final end = (i + 64 < b64.length) ? i + 64 : b64.length;
    buf.writeln(b64.substring(i, end));
  }
  buf.write('-----END $label-----');
  return buf.toString();
}

bool constantTimeStringEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// Local counter identity holding an Ed25519 self-signed X.509 certificate,
/// PKCS#8 private key, X25519 key-exchange pair, and pinned SHA-256
/// certificate fingerprint (`Phase 103`).
class MeshNodeIdentity {
  const MeshNodeIdentity({
    required this.nodeId,
    required this.displayName,
    required this.certificateDer,
    required this.certificatePem,
    required this.privateKeyPem,
    required this.fingerprintSha256,
    required this.ed25519KeyPair,
    required this.ed25519PublicKey,
    required this.x25519KeyPair,
    required this.x25519PublicKey,
    required this.createdAt,
    required this.expiresAt,
  });

  final String nodeId;
  final String displayName;
  final Uint8List certificateDer;
  final String certificatePem;
  final String privateKeyPem;
  final String fingerprintSha256;
  final SimpleKeyPair ed25519KeyPair;
  final SimplePublicKey ed25519PublicKey;
  final SimpleKeyPair x25519KeyPair;
  final SimplePublicKey x25519PublicKey;
  final DateTime createdAt;
  final DateTime expiresAt;

  /// Builds a [SecurityContext] loaded with this node's self-signed TLS
  /// certificate and PKCS#8 private key, plus optional trusted peer PEM certs.
  SecurityContext createSecurityContext({
    Iterable<String> trustedPeerCertificatePems = const <String>[],
  }) {
    final context = SecurityContext(withTrustedRoots: false);
    context.useCertificateChainBytes(utf8.encode(certificatePem));
    context.usePrivateKeyBytes(utf8.encode(privateKeyPem));
    final joinedPeers = trustedPeerCertificatePems
        .map((String pem) => pem.trim())
        .where((String pem) => pem.isNotEmpty)
        .join('\n');
    if (joinedPeers.isNotEmpty) {
      context.setTrustedCertificatesBytes(utf8.encode(joinedPeers));
    }
    return context;
  }
}

/// Pure-Dart NIST P-256 (`prime256v1`) elliptic-curve keypair and ECDSA-SHA256
/// signer producing standard X.509 certificates accepted by BoringSSL TLS 1.2/1.3.
abstract final class _P256Ecdsa {
  static final BigInt _p = BigInt.parse(
    'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
    radix: 16,
  );
  static final BigInt _a = _p - BigInt.from(3);
  static final BigInt _n = BigInt.parse(
    'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551',
    radix: 16,
  );
  static final BigInt _gx = BigInt.parse(
    '6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296',
    radix: 16,
  );
  static final BigInt _gy = BigInt.parse(
    '4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5',
    radix: 16,
  );

  static BigInt _modP(BigInt v) {
    final r = v % _p;
    return r.isNegative ? r + _p : r;
  }

  static BigInt _modN(BigInt v) {
    final r = v % _n;
    return r.isNegative ? r + _n : r;
  }

  static ({BigInt x, BigInt y})? _add(
    ({BigInt x, BigInt y})? p1,
    ({BigInt x, BigInt y})? p2,
  ) {
    if (p1 == null) return p2;
    if (p2 == null) return p1;
    if (p1.x == p2.x) {
      if (_modP(p1.y + p2.y) == BigInt.zero) return null;
      return _double(p1);
    }
    final dx = _modP(p2.x - p1.x);
    final dy = _modP(p2.y - p1.y);
    final lambda = _modP(dy * dx.modInverse(_p));
    final rx = _modP(lambda * lambda - p1.x - p2.x);
    final ry = _modP(lambda * (p1.x - rx) - p1.y);
    return (x: rx, y: ry);
  }

  static ({BigInt x, BigInt y})? _double(({BigInt x, BigInt y}) p) {
    if (p.y == BigInt.zero) return null;
    final num = _modP(BigInt.from(3) * p.x * p.x + _a);
    final den = _modP(BigInt.two * p.y);
    final lambda = _modP(num * den.modInverse(_p));
    final rx = _modP(lambda * lambda - BigInt.two * p.x);
    final ry = _modP(lambda * (p.x - rx) - p.y);
    return (x: rx, y: ry);
  }

  static ({BigInt x, BigInt y}) _scalarMult(BigInt k) {
    ({BigInt x, BigInt y})? acc;
    ({BigInt x, BigInt y})? addend = (x: _gx, y: _gy);
    var scalar = k;
    while (scalar > BigInt.zero) {
      if (scalar.isOdd) {
        acc = _add(acc, addend);
      }
      addend = _double(addend!);
      scalar >>= 1;
    }
    return acc!;
  }

  static BigInt _randomScalar(Random rng) {
    while (true) {
      final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
      final k = _bytesToBigInt(bytes);
      if (k >= BigInt.one && k < _n) return k;
    }
  }

  static BigInt _bytesToBigInt(List<int> bytes) {
    var result = BigInt.zero;
    for (final b in bytes) {
      result = (result << 8) | BigInt.from(b);
    }
    return result;
  }

  static Uint8List _bigIntToFixedBytes(BigInt v, int length) {
    final out = Uint8List(length);
    var x = v;
    for (var i = length - 1; i >= 0; i--) {
      out[i] = (x & BigInt.from(0xff)).toInt();
      x >>= 8;
    }
    return out;
  }

  static ({Uint8List dBytes, Uint8List pubUncompressed}) generateKeyPair(
    Random rng,
  ) {
    final d = _randomScalar(rng);
    final pt = _scalarMult(d);
    final x = _bigIntToFixedBytes(pt.x, 32);
    final y = _bigIntToFixedBytes(pt.y, 32);
    return (
      dBytes: _bigIntToFixedBytes(d, 32),
      pubUncompressed: Uint8List.fromList(<int>[0x04, ...x, ...y]),
    );
  }

  static Future<Uint8List> signDerSha256({
    required Uint8List dBytes,
    required List<int> message,
    required Random rng,
  }) async {
    final digest = await Sha256().hash(message);
    final z = _modN(_bytesToBigInt(digest.bytes));
    final d = _bytesToBigInt(dBytes);
    final halfN = _n >> 1;

    while (true) {
      final k = _randomScalar(rng);
      final pt = _scalarMult(k);
      final r = _modN(pt.x);
      if (r == BigInt.zero) continue;
      var s = _modN(k.modInverse(_n) * _modN(z + _modN(r * d)));
      if (s == BigInt.zero) continue;
      if (s > halfN) {
        s = _n - s;
      }
      return _Der.sequence(<List<int>>[
        _Der.positiveInteger(_bigIntToFixedBytes(r, 32)),
        _Der.positiveInteger(_bigIntToFixedBytes(s, 32)),
      ]);
    }
  }
}

/// Generates self-signed ECDSA P-256 TLS identities without requiring any
/// external OpenSSL binary (`Phase 103`).
class MeshCertificateFactory {
  MeshCertificateFactory({
    this.clock = const SystemClock(),
    Random? random,
  }) : _random = random ?? Random.secure();

  static const List<int> _oidEcPublicKey = <int>[1, 2, 840, 10045, 2, 1];
  static const List<int> _oidPrime256v1 = <int>[1, 2, 840, 10045, 3, 1, 7];
  static const List<int> _oidEcdsaWithSha256 = <int>[1, 2, 840, 10045, 4, 3, 2];
  static const List<int> _oidCommonName = <int>[2, 5, 4, 3];
  static const List<int> _oidOrganization = <int>[2, 5, 4, 10];
  static const List<int> _oidBasicConstraints = <int>[2, 5, 29, 19];
  static const List<int> _oidKeyUsage = <int>[2, 5, 29, 15];
  static const List<int> _oidExtKeyUsage = <int>[2, 5, 29, 37];
  static const List<int> _oidServerAuth = <int>[1, 3, 6, 1, 5, 5, 7, 3, 1];
  static const List<int> _oidClientAuth = <int>[1, 3, 6, 1, 5, 5, 7, 3, 2];
  static const List<int> _oidSubjectAltName = <int>[2, 5, 29, 17];

  final AppClock clock;
  final Random _random;

  Future<MeshNodeIdentity> generateIdentity({
    required String nodeId,
    String displayName = 'BillBench Counter',
    Duration validity = const Duration(days: 365),
  }) async {
    final cleanNodeId = nodeId.trim();
    if (cleanNodeId.isEmpty || cleanNodeId.contains(':')) {
      throw ValidationFailure('Invalid mesh nodeId "$nodeId".');
    }

    final ed25519 = Ed25519();
    final x25519 = X25519();
    final edPair = await ed25519.newKeyPair();
    final edPub = await edPair.extractPublicKey();
    final xPair = await x25519.newKeyPair();
    final xPub = await xPair.extractPublicKey();
    final tlsEcPair = _P256Ecdsa.generateKeyPair(_random);

    final now = clock.now().toUtc();
    final notBefore = now.subtract(const Duration(minutes: 5));
    final notAfter = now.add(validity);

    final serialBytes = List<int>.generate(
      16,
      (int i) => i == 0 ? (_random.nextInt(0x7e) + 1) : _random.nextInt(256),
    );

    final ecAlgorithmId = _Der.sequence(<List<int>>[
      _Der.oid(_oidEcPublicKey),
      _Der.oid(_oidPrime256v1),
    ]);
    final sigAlgorithmId = _Der.sequence(<List<int>>[
      _Der.oid(_oidEcdsaWithSha256),
    ]);

    // PKCS#8 PrivateKeyInfo wrapping RFC 5915 ECPrivateKey
    final ecPrivateKeyDer = _Der.sequence(<List<int>>[
      _Der.integerInt(1),
      _Der.octetString(tlsEcPair.dBytes),
      _Der.explicitTag(1, _Der.bitString(tlsEcPair.pubUncompressed)),
    ]);
    final pkcs8Der = _Der.sequence(<List<int>>[
      _Der.integerInt(0),
      ecAlgorithmId,
      _Der.octetString(ecPrivateKeyDer),
    ]);

    final spki = _Der.sequence(<List<int>>[
      ecAlgorithmId,
      _Der.bitString(tlsEcPair.pubUncompressed),
    ]);

    final dnName = _Der.sequence(<List<int>>[
      _Der.setOf(<List<int>>[
        _Der.sequence(<List<int>>[
          _Der.oid(_oidOrganization),
          _Der.utf8String('BillBench Mesh'),
        ]),
      ]),
      _Der.setOf(<List<int>>[
        _Der.sequence(<List<int>>[
          _Der.oid(_oidCommonName),
          _Der.utf8String(cleanNodeId),
        ]),
      ]),
    ]);

    final extensions = _Der.sequence(<List<int>>[
      _Der.sequence(<List<int>>[
        _Der.oid(_oidBasicConstraints),
        _Der.boolean(true),
        _Der.octetString(_Der.sequence(<List<int>>[_Der.boolean(false)])),
      ]),
      _Der.sequence(<List<int>>[
        _Der.oid(_oidKeyUsage),
        _Der.boolean(true),
        // digitalSignature (bit 0) -> 0x80 with 7 unused bits
        _Der.octetString(_Der.bitString(const <int>[0x80], unusedBits: 7)),
      ]),
      _Der.sequence(<List<int>>[
        _Der.oid(_oidExtKeyUsage),
        _Der.octetString(
          _Der.sequence(<List<int>>[
            _Der.oid(_oidServerAuth),
            _Der.oid(_oidClientAuth),
          ]),
        ),
      ]),
      _Der.sequence(<List<int>>[
        _Der.oid(_oidSubjectAltName),
        _Der.octetString(
          _Der.sequence(<List<int>>[
            // dNSName [2]
            _Der.tlv(0x82, ascii.encode('localhost')),
            // iPAddress [7] 127.0.0.1
            _Der.tlv(0x87, const <int>[127, 0, 0, 1]),
          ]),
        ),
      ]),
    ]);

    final tbsCert = _Der.sequence(<List<int>>[
      // version [0] EXPLICIT INTEGER v3 (2)
      _Der.explicitTag(0, _Der.integerInt(2)),
      _Der.positiveInteger(serialBytes),
      sigAlgorithmId,
      dnName,
      _Der.sequence(<List<int>>[
        _Der.utcTime(notBefore),
        _Der.utcTime(notAfter),
      ]),
      dnName,
      spki,
      _Der.explicitTag(3, extensions),
    ]);

    final sigDer = await _P256Ecdsa.signDerSha256(
      dBytes: tlsEcPair.dBytes,
      message: tbsCert,
      rng: _random,
    );
    final certDer = _Der.sequence(<List<int>>[
      tbsCert,
      sigAlgorithmId,
      _Der.bitString(sigDer),
    ]);

    final fingerprint = await sha256Hex(certDer);

    return MeshNodeIdentity(
      nodeId: cleanNodeId,
      displayName: displayName.trim().isEmpty ? cleanNodeId : displayName.trim(),
      certificateDer: certDer,
      certificatePem: _encodePem('CERTIFICATE', certDer),
      privateKeyPem: _encodePem('PRIVATE KEY', pkcs8Der),
      fingerprintSha256: fingerprint,
      ed25519KeyPair: edPair,
      ed25519PublicKey: edPub,
      x25519KeyPair: xPair,
      x25519PublicKey: xPub,
      createdAt: now,
      expiresAt: notAfter,
    );
  }
}

/// QR / out-of-band pairing invite encoding a counter's TLS certificate
/// fingerprint, X25519 key, LAN endpoint, and 6-digit pairing PIN (`Phase 103`).
class PairingInviteQrPayload {
  const PairingInviteQrPayload({
    required this.nodeId,
    required this.displayName,
    required this.host,
    required this.port,
    required this.certFingerprintSha256,
    required this.x25519PublicKeyBase64,
    required this.pinCode,
    required this.nonceBase64,
    required this.expiresAtMs,
  });

  factory PairingInviteQrPayload.fromQrUri(String rawUri) {
    final uri = Uri.tryParse(rawUri.trim());
    if (uri == null || uri.scheme != 'billbench' || uri.host != 'pair') {
      throw const ValidationFailure('Invalid BillBench pairing QR URI.');
    }
    final q = uri.queryParameters;
    final nodeId = q['n']?.trim() ?? '';
    final host = q['h']?.trim() ?? '';
    final port = int.tryParse(q['p'] ?? '') ?? 0;
    final fp = q['fp']?.trim().toLowerCase() ?? '';
    final xPub = q['xk']?.trim() ?? '';
    final pin = q['pin']?.trim() ?? '';
    final nonce = q['r']?.trim() ?? '';
    final exp = int.tryParse(q['exp'] ?? '') ?? 0;
    final name = q['d']?.trim() ?? nodeId;

    if (nodeId.isEmpty || host.isEmpty || port <= 0 || port > 65535) {
      throw const ValidationFailure('Pairing QR missing valid endpoint.');
    }
    if (fp.length != 64 || !RegExp(r'^[0-9a-f]{64}$').hasMatch(fp)) {
      throw const ValidationFailure('Pairing QR has invalid SHA-256 fingerprint.');
    }
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const ValidationFailure('Pairing PIN must be exactly 6 digits.');
    }
    if (xPub.isEmpty || nonce.isEmpty || exp <= 0) {
      throw const ValidationFailure('Pairing QR missing cryptographic parameters.');
    }

    return PairingInviteQrPayload(
      nodeId: nodeId,
      displayName: name,
      host: host,
      port: port,
      certFingerprintSha256: fp,
      x25519PublicKeyBase64: xPub,
      pinCode: pin,
      nonceBase64: nonce,
      expiresAtMs: exp,
    );
  }

  final String nodeId;
  final String displayName;
  final String host;
  final int port;
  final String certFingerprintSha256;
  final String x25519PublicKeyBase64;
  final String pinCode;
  final String nonceBase64;
  final int expiresAtMs;

  bool isExpiredAt(int nowMs) => nowMs > expiresAtMs;

  /// Encodes the pairing offer without embedding the secret PIN unless
  /// [includePinInQr] is explicitly requested (for zero-typing QR scan mode).
  String toQrUri({bool includePinInQr = false}) {
    return Uri(
      scheme: 'billbench',
      host: 'pair',
      queryParameters: <String, String>{
        'n': nodeId,
        'd': displayName,
        'h': host,
        'p': port.toString(),
        'fp': certFingerprintSha256,
        'xk': x25519PublicKeyBase64,
        'r': nonceBase64,
        'exp': expiresAtMs.toString(),
        if (includePinInQr) 'pin': pinCode,
      },
    ).toString();
  }
}

/// Persisted mutual-trust record established after a successful 6-digit PIN/QR
/// X25519 + Ed25519 handshake (`Phase 103`).
class PairedPeerRecord {
  const PairedPeerRecord({
    required this.nodeId,
    required this.displayName,
    required this.certFingerprintSha256,
    required this.certificatePem,
    required this.sharedKeyBytes,
    required this.pairedAtMs,
    this.lastKnownHost,
    this.lastKnownPort,
  });

  final String nodeId;
  final String displayName;
  final String certFingerprintSha256;
  final String certificatePem;
  final Uint8List sharedKeyBytes;
  final int pairedAtMs;
  final String? lastKnownHost;
  final int? lastKnownPort;

  PairedPeerRecord withEndpoint(String host, int port) => PairedPeerRecord(
        nodeId: nodeId,
        displayName: displayName,
        certFingerprintSha256: certFingerprintSha256,
        certificatePem: certificatePem,
        sharedKeyBytes: sharedKeyBytes,
        pairedAtMs: pairedAtMs,
        lastKnownHost: host,
        lastKnownPort: port,
      );
}

/// Wire message sent by client during Phase 103 mutual pairing verification.
class PairingRequestMessage {
  const PairingRequestMessage({
    required this.clientNodeId,
    required this.clientDisplayName,
    required this.clientCertPem,
    required this.clientCertFingerprintSha256,
    required this.clientX25519PublicKeyBase64,
    required this.clientNonceBase64,
    required this.clientProofHmacHex,
  });

  factory PairingRequestMessage.fromJson(Map<String, dynamic> json) {
    return PairingRequestMessage(
      clientNodeId: json['clientNodeId'] as String,
      clientDisplayName: json['clientDisplayName'] as String,
      clientCertPem: json['clientCertPem'] as String,
      clientCertFingerprintSha256:
          (json['clientCertFingerprintSha256'] as String).toLowerCase(),
      clientX25519PublicKeyBase64:
          json['clientX25519PublicKeyBase64'] as String,
      clientNonceBase64: json['clientNonceBase64'] as String,
      clientProofHmacHex: (json['clientProofHmacHex'] as String).toLowerCase(),
    );
  }

  final String clientNodeId;
  final String clientDisplayName;
  final String clientCertPem;
  final String clientCertFingerprintSha256;
  final String clientX25519PublicKeyBase64;
  final String clientNonceBase64;
  final String clientProofHmacHex;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'clientNodeId': clientNodeId,
        'clientDisplayName': clientDisplayName,
        'clientCertPem': clientCertPem,
        'clientCertFingerprintSha256': clientCertFingerprintSha256,
        'clientX25519PublicKeyBase64': clientX25519PublicKeyBase64,
        'clientNonceBase64': clientNonceBase64,
        'clientProofHmacHex': clientProofHmacHex,
      };
}

/// Wire acknowledgment sent back by server proving knowledge of the same
/// 6-digit PIN and X25519 shared secret (`Phase 103`).
class PairingResponseMessage {
  const PairingResponseMessage({
    required this.accepted,
    required this.serverNodeId,
    required this.serverDisplayName,
    required this.serverCertPem,
    required this.serverCertFingerprintSha256,
    required this.serverProofHmacHex,
    this.errorReason,
  });

  factory PairingResponseMessage.fromJson(Map<String, dynamic> json) {
    return PairingResponseMessage(
      accepted: json['accepted'] as bool? ?? false,
      serverNodeId: json['serverNodeId'] as String? ?? '',
      serverDisplayName: json['serverDisplayName'] as String? ?? '',
      serverCertPem: json['serverCertPem'] as String? ?? '',
      serverCertFingerprintSha256:
          (json['serverCertFingerprintSha256'] as String? ?? '').toLowerCase(),
      serverProofHmacHex:
          (json['serverProofHmacHex'] as String? ?? '').toLowerCase(),
      errorReason: json['errorReason'] as String?,
    );
  }

  final bool accepted;
  final String serverNodeId;
  final String serverDisplayName;
  final String serverCertPem;
  final String serverCertFingerprintSha256;
  final String serverProofHmacHex;
  final String? errorReason;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'accepted': accepted,
        'serverNodeId': serverNodeId,
        'serverDisplayName': serverDisplayName,
        'serverCertPem': serverCertPem,
        'serverCertFingerprintSha256': serverCertFingerprintSha256,
        'serverProofHmacHex': serverProofHmacHex,
        if (errorReason != null) 'errorReason': errorReason,
      };
}

/// Coordinates 6-digit PIN / QR pairing using X25519 ECDH + HKDF-SHA256 +
/// constant-time HMAC proofs bound to both counters' X.509 certificate
/// fingerprints (`Phase 103`).
class PairingHandshakeCoordinator {
  PairingHandshakeCoordinator({
    required this.identity,
    this.clock = const SystemClock(),
    Random? random,
    this.maxFailedPinAttempts = 5,
  }) : _random = random ?? Random.secure();

  final MeshNodeIdentity identity;
  final AppClock clock;
  final Random _random;
  final int maxFailedPinAttempts;

  final Map<String, PairedPeerRecord> _pairedPeers =
      <String, PairedPeerRecord>{};

  PairingInviteQrPayload? _activeOffer;
  int _failedAttempts = 0;

  Map<String, PairedPeerRecord> get pairedPeers =>
      Map<String, PairedPeerRecord>.unmodifiable(_pairedPeers);

  PairingInviteQrPayload? get activeOffer => _activeOffer;

  void registerTrustedPeer(PairedPeerRecord record) {
    _pairedPeers[record.nodeId] = record;
  }

  PairedPeerRecord? peerByNodeId(String nodeId) => _pairedPeers[nodeId];

  PairedPeerRecord? peerByFingerprint(String fingerprintSha256) {
    final normalized = fingerprintSha256.trim().toLowerCase();
    for (final peer in _pairedPeers.values) {
      if (constantTimeStringEquals(peer.certFingerprintSha256, normalized)) {
        return peer;
      }
    }
    return null;
  }

  /// Creates an expiring 6-digit pairing offer bound to this node's TLS cert.
  PairingInviteQrPayload createPairingOffer({
    required String host,
    required int port,
    Duration ttl = const Duration(minutes: 5),
    String? overridePinCode,
  }) {
    final pin = overridePinCode ??
        _random.nextInt(1000000).toString().padLeft(6, '0');
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const ValidationFailure('Pairing PIN must be exactly 6 digits.');
    }
    final nonce = List<int>.generate(16, (_) => _random.nextInt(256));
    final offer = PairingInviteQrPayload(
      nodeId: identity.nodeId,
      displayName: identity.displayName,
      host: host.trim(),
      port: port,
      certFingerprintSha256: identity.fingerprintSha256,
      x25519PublicKeyBase64: base64.encode(identity.x25519PublicKey.bytes),
      pinCode: pin,
      nonceBase64: base64.encode(nonce),
      expiresAtMs: clock.now().toUtc().millisecondsSinceEpoch +
          ttl.inMilliseconds,
    );
    _activeOffer = offer;
    _failedAttempts = 0;
    return offer;
  }

  /// Client side: verifies [offer] freshness & builds signed pairing request.
  Future<({PairingRequestMessage message, Uint8List derivedSharedKey})>
      buildClientPairingRequest({
    required PairingInviteQrPayload offer,
    required String enteredPinCode,
  }) async {
    final cleanPin = enteredPinCode.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(cleanPin)) {
      throw const AuthFailure('Pairing PIN must be 6 digits.');
    }
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    if (offer.isExpiredAt(nowMs)) {
      throw const AuthFailure('Pairing QR/PIN code has expired.');
    }

    final clientNonce = List<int>.generate(16, (_) => _random.nextInt(256));
    final clientNonceB64 = base64.encode(clientNonce);

    final serverXPub = SimplePublicKey(
      base64.decode(offer.x25519PublicKeyBase64),
      type: KeyPairType.x25519,
    );

    final derivedKey = await _derivePairingKey(
      localX25519KeyPair: identity.x25519KeyPair,
      remoteX25519PublicKey: serverXPub,
      pinCode: cleanPin,
      serverFingerprint: offer.certFingerprintSha256,
      clientFingerprint: identity.fingerprintSha256,
      serverNonceB64: offer.nonceBase64,
      clientNonceB64: clientNonceB64,
    );

    final clientMac = await _computeRoleProof(
      keyBytes: derivedKey,
      role: 'client',
      localNodeId: identity.nodeId,
      remoteNodeId: offer.nodeId,
      localFingerprint: identity.fingerprintSha256,
      remoteFingerprint: offer.certFingerprintSha256,
      clientNonceB64: clientNonceB64,
      serverNonceB64: offer.nonceBase64,
    );

    return (
      message: PairingRequestMessage(
        clientNodeId: identity.nodeId,
        clientDisplayName: identity.displayName,
        clientCertPem: identity.certificatePem,
        clientCertFingerprintSha256: identity.fingerprintSha256,
        clientX25519PublicKeyBase64:
            base64.encode(identity.x25519PublicKey.bytes),
        clientNonceBase64: clientNonceB64,
        clientProofHmacHex: clientMac,
      ),
      derivedSharedKey: derivedKey,
    );
  }

  /// Client side: authenticates server response & stores trusted peer record.
  Future<PairedPeerRecord> finalizeClientPairing({
    required PairingInviteQrPayload offer,
    required String clientNonceBase64,
    required Uint8List derivedSharedKey,
    required PairingResponseMessage response,
    required String observedTlsCertFingerprintSha256,
  }) async {
    if (!response.accepted) {
      throw AuthFailure(
        response.errorReason ?? 'Peer rejected 6-digit pairing handshake.',
      );
    }
    if (!constantTimeStringEquals(
      observedTlsCertFingerprintSha256.toLowerCase(),
      offer.certFingerprintSha256,
    )) {
      throw const AuthFailure(
        'Server TLS certificate fingerprint mismatch during pairing.',
      );
    }
    if (!constantTimeStringEquals(
      response.serverCertFingerprintSha256,
      offer.certFingerprintSha256,
    )) {
      throw const AuthFailure(
        'Server pairing payload certificate fingerprint mismatch.',
      );
    }

    final expectedServerProof = await _computeRoleProof(
      keyBytes: derivedSharedKey,
      role: 'server',
      localNodeId: response.serverNodeId,
      remoteNodeId: identity.nodeId,
      localFingerprint: offer.certFingerprintSha256,
      remoteFingerprint: identity.fingerprintSha256,
      clientNonceB64: clientNonceBase64,
      serverNonceB64: offer.nonceBase64,
    );

    if (!constantTimeStringEquals(
      response.serverProofHmacHex,
      expectedServerProof,
    )) {
      throw const AuthFailure(
        'Server pairing proof HMAC verification failed (wrong PIN or MITM).',
      );
    }

    final record = PairedPeerRecord(
      nodeId: response.serverNodeId,
      displayName: response.serverDisplayName,
      certFingerprintSha256: offer.certFingerprintSha256,
      certificatePem: response.serverCertPem,
      sharedKeyBytes: derivedSharedKey,
      pairedAtMs: clock.now().toUtc().millisecondsSinceEpoch,
      lastKnownHost: offer.host,
      lastKnownPort: offer.port,
    );
    _pairedPeers[record.nodeId] = record;
    return record;
  }

  /// Server side: validates client's 6-digit PIN proof + X.509 cert digest,
  /// enforces lockout after repeated bad PIN attempts, and returns response.
  Future<({PairingResponseMessage response, PairedPeerRecord? pairedPeer})>
      verifyAndAcceptClientPairing({
    required PairingRequestMessage request,
    String? remoteHost,
    int? remotePort,
  }) async {
    final offer = _activeOffer;
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    if (offer == null || offer.isExpiredAt(nowMs)) {
      return (
        response: PairingResponseMessage(
          accepted: false,
          serverNodeId: identity.nodeId,
          serverDisplayName: identity.displayName,
          serverCertPem: '',
          serverCertFingerprintSha256: identity.fingerprintSha256,
          serverProofHmacHex: '',
          errorReason: 'No active non-expired pairing offer on server.',
        ),
        pairedPeer: null,
      );
    }
    if (_failedAttempts >= maxFailedPinAttempts) {
      return (
        response: PairingResponseMessage(
          accepted: false,
          serverNodeId: identity.nodeId,
          serverDisplayName: identity.displayName,
          serverCertPem: '',
          serverCertFingerprintSha256: identity.fingerprintSha256,
          serverProofHmacHex: '',
          errorReason: 'Pairing PIN locked out after too many failed attempts.',
        ),
        pairedPeer: null,
      );
    }

    // Verify client's claimed PEM cert actually hashes to clientCertFingerprintSha256
    final decodedPemDer = _decodePemBody(request.clientCertPem, 'CERTIFICATE');
    final computedFp = await sha256Hex(decodedPemDer);
    if (!constantTimeStringEquals(
      computedFp,
      request.clientCertFingerprintSha256,
    )) {
      _failedAttempts++;
      return (
        response: PairingResponseMessage(
          accepted: false,
          serverNodeId: identity.nodeId,
          serverDisplayName: identity.displayName,
          serverCertPem: '',
          serverCertFingerprintSha256: identity.fingerprintSha256,
          serverProofHmacHex: '',
          errorReason: 'Client certificate PEM does not match fingerprint.',
        ),
        pairedPeer: null,
      );
    }

    final clientXPub = SimplePublicKey(
      base64.decode(request.clientX25519PublicKeyBase64),
      type: KeyPairType.x25519,
    );

    final derivedKey = await _derivePairingKey(
      localX25519KeyPair: identity.x25519KeyPair,
      remoteX25519PublicKey: clientXPub,
      pinCode: offer.pinCode,
      serverFingerprint: identity.fingerprintSha256,
      clientFingerprint: request.clientCertFingerprintSha256,
      serverNonceB64: offer.nonceBase64,
      clientNonceB64: request.clientNonceBase64,
    );

    final expectedClientMac = await _computeRoleProof(
      keyBytes: derivedKey,
      role: 'client',
      localNodeId: request.clientNodeId,
      remoteNodeId: identity.nodeId,
      localFingerprint: request.clientCertFingerprintSha256,
      remoteFingerprint: identity.fingerprintSha256,
      clientNonceB64: request.clientNonceBase64,
      serverNonceB64: offer.nonceBase64,
    );

    if (!constantTimeStringEquals(
      request.clientProofHmacHex,
      expectedClientMac,
    )) {
      _failedAttempts++;
      return (
        response: PairingResponseMessage(
          accepted: false,
          serverNodeId: identity.nodeId,
          serverDisplayName: identity.displayName,
          serverCertPem: '',
          serverCertFingerprintSha256: identity.fingerprintSha256,
          serverProofHmacHex: '',
          errorReason: 'Invalid 6-digit pairing PIN proof.',
        ),
        pairedPeer: null,
      );
    }

    final serverMac = await _computeRoleProof(
      keyBytes: derivedKey,
      role: 'server',
      localNodeId: identity.nodeId,
      remoteNodeId: request.clientNodeId,
      localFingerprint: identity.fingerprintSha256,
      remoteFingerprint: request.clientCertFingerprintSha256,
      clientNonceB64: request.clientNonceBase64,
      serverNonceB64: offer.nonceBase64,
    );

    final record = PairedPeerRecord(
      nodeId: request.clientNodeId,
      displayName: request.clientDisplayName,
      certFingerprintSha256: request.clientCertFingerprintSha256,
      certificatePem: request.clientCertPem,
      sharedKeyBytes: derivedKey,
      pairedAtMs: nowMs,
      lastKnownHost: remoteHost,
      lastKnownPort: remotePort,
    );
    _pairedPeers[record.nodeId] = record;
    _failedAttempts = 0;

    return (
      response: PairingResponseMessage(
        accepted: true,
        serverNodeId: identity.nodeId,
        serverDisplayName: identity.displayName,
        serverCertPem: identity.certificatePem,
        serverCertFingerprintSha256: identity.fingerprintSha256,
        serverProofHmacHex: serverMac,
      ),
      pairedPeer: record,
    );
  }

  /// Signs a post-pairing TLS session challenge with this node's Ed25519 key
  /// and paired shared HMAC key to authenticate reconnects.
  Future<Map<String, dynamic>> buildSessionAuthHello({
    required PairedPeerRecord peer,
    required List<int> sessionChallenge,
  }) async {
    final transcript = _sessionTranscript(
      clientNodeId: identity.nodeId,
      serverNodeId: peer.nodeId,
      clientFp: identity.fingerprintSha256,
      serverFp: peer.certFingerprintSha256,
      challenge: sessionChallenge,
    );
    final edSig = await Ed25519().sign(
      transcript,
      keyPair: identity.ed25519KeyPair,
    );
    final mac = await Hmac.sha256().calculateMac(
      transcript,
      secretKey: SecretKey(peer.sharedKeyBytes),
    );
    return <String, dynamic>{
      'nodeId': identity.nodeId,
      'certFingerprintSha256': identity.fingerprintSha256,
      'ed25519PublicKeyBase64': base64.encode(identity.ed25519PublicKey.bytes),
      'ed25519SignatureBase64': base64.encode(edSig.bytes),
      'sessionMacHex': _toHex(mac.bytes),
    };
  }

  /// Verifies an incoming session authentication hello from a previously
  /// paired peer node.
  Future<PairedPeerRecord> verifySessionAuthHello({
    required Map<String, dynamic> hello,
    required List<int> sessionChallenge,
  }) async {
    final peerNodeId = (hello['nodeId'] as String? ?? '').trim();
    final claimedFp =
        (hello['certFingerprintSha256'] as String? ?? '').trim().toLowerCase();
    final peer = _pairedPeers[peerNodeId];
    if (peer == null ||
        !constantTimeStringEquals(peer.certFingerprintSha256, claimedFp)) {
      throw AuthFailure('Untrusted or unknown mesh peer "$peerNodeId".');
    }

    final transcript = _sessionTranscript(
      clientNodeId: peerNodeId,
      serverNodeId: identity.nodeId,
      clientFp: peer.certFingerprintSha256,
      serverFp: identity.fingerprintSha256,
      challenge: sessionChallenge,
    );

    final edPubBytes = base64.decode(hello['ed25519PublicKeyBase64'] as String);
    final edSigBytes = base64.decode(hello['ed25519SignatureBase64'] as String);
    final sigValid = await Ed25519().verify(
      transcript,
      signature: Signature(
        edSigBytes,
        publicKey: SimplePublicKey(edPubBytes, type: KeyPairType.ed25519),
      ),
    );
    if (!sigValid) {
      throw const AuthFailure('Peer Ed25519 session signature invalid.');
    }

    final expectedMac = await Hmac.sha256().calculateMac(
      transcript,
      secretKey: SecretKey(peer.sharedKeyBytes),
    );
    final receivedMac = (hello['sessionMacHex'] as String? ?? '').toLowerCase();
    if (!constantTimeStringEquals(receivedMac, _toHex(expectedMac.bytes))) {
      throw const AuthFailure('Peer session HMAC mismatch.');
    }
    return peer;
  }

  Future<Uint8List> _derivePairingKey({
    required SimpleKeyPair localX25519KeyPair,
    required SimplePublicKey remoteX25519PublicKey,
    required String pinCode,
    required String serverFingerprint,
    required String clientFingerprint,
    required String serverNonceB64,
    required String clientNonceB64,
  }) async {
    final ecdhSecret = await X25519().sharedSecretKey(
      keyPair: localX25519KeyPair,
      remotePublicKey: remoteX25519PublicKey,
    );
    final ecdhBytes = await ecdhSecret.extractBytes();
    final pinDigest = await Sha256().hash(
      utf8.encode(
        'billbench-pin-v1:$pinCode:$serverFingerprint:$clientFingerprint:$serverNonceB64:$clientNonceB64',
      ),
    );
    final ikm = SecretKey(<int>[...ecdhBytes, ...pinDigest.bytes]);
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final derived = await hkdf.deriveKey(
      secretKey: ikm,
      nonce: utf8.encode('$serverNonceB64|$clientNonceB64'),
      info: utf8.encode('billbench-mesh-session-key-v1'),
    );
    return Uint8List.fromList(await derived.extractBytes());
  }

  Future<String> _computeRoleProof({
    required Uint8List keyBytes,
    required String role,
    required String localNodeId,
    required String remoteNodeId,
    required String localFingerprint,
    required String remoteFingerprint,
    required String clientNonceB64,
    required String serverNonceB64,
  }) async {
    final payload = utf8.encode(
      '$role|$localNodeId|$remoteNodeId|$localFingerprint|$remoteFingerprint|$clientNonceB64|$serverNonceB64',
    );
    final mac = await Hmac.sha256().calculateMac(
      payload,
      secretKey: SecretKey(keyBytes),
    );
    return _toHex(mac.bytes);
  }

  static List<int> _sessionTranscript({
    required String clientNodeId,
    required String serverNodeId,
    required String clientFp,
    required String serverFp,
    required List<int> challenge,
  }) {
    return <int>[
      ...utf8.encode('session|$clientNodeId|$serverNodeId|$clientFp|$serverFp|'),
      ...challenge,
    ];
  }

  static Uint8List _decodePemBody(String pem, String expectedLabel) {
    final lines = pem
        .split(RegExp(r'\r?\n'))
        .map((String line) => line.trim())
        .where(
          (String line) =>
              line.isNotEmpty &&
              !line.startsWith('-----BEGIN $expectedLabel-----') &&
              !line.startsWith('-----END $expectedLabel-----'),
        )
        .join();
    if (lines.isEmpty) {
      throw ValidationFailure('Malformed $expectedLabel PEM block.');
    }
    return Uint8List.fromList(base64.decode(lines));
  }
}
