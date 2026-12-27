// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/domain/labels/label_template.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef LabelTemplateDirectoryProvider = Future<Directory> Function();

/// Persisted bundle containing all custom/preset sticker templates and the active ID.
class LabelTemplateBundle {
  const LabelTemplateBundle({
    required this.activeTemplateId,
    required this.templates,
  });

  factory LabelTemplateBundle.defaults({DateTime? updatedAt}) {
    return LabelTemplateBundle(
      activeTemplateId: LabelTemplate.default50x25Id,
      templates: <LabelTemplate>[
        LabelTemplate.default38x25(updatedAt: updatedAt),
        LabelTemplate.default50x25(updatedAt: updatedAt),
        LabelTemplate.defaultA43x8(updatedAt: updatedAt),
      ],
    );
  }

  factory LabelTemplateBundle.fromJson(Map<String, Object?> json) {
    final activeId = (json['activeTemplateId'] as String?)?.trim() ?? '';
    final rawTemplates = json['templates'];
    if (activeId.isEmpty || rawTemplates is! List<dynamic>) {
      throw const StorageFailure('Invalid label template bundle JSON.');
    }
    final templates = rawTemplates
        .map(
          (dynamic e) => LabelTemplate.fromJson(
            Map<String, Object?>.from(e as Map<dynamic, dynamic>),
          ),
        )
        .toList(growable: false);
    if (templates.isEmpty) {
      throw const StorageFailure('Label template bundle cannot be empty.');
    }
    final resolvedActive = templates.any((LabelTemplate t) => t.id == activeId)
        ? activeId
        : templates.first.id;
    return LabelTemplateBundle(
      activeTemplateId: resolvedActive,
      templates: templates,
    );
  }

  final String activeTemplateId;
  final List<LabelTemplate> templates;

  LabelTemplate get activeTemplate {
    for (final t in templates) {
      if (t.id == activeTemplateId) return t;
    }
    return templates.first;
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'activeTemplateId': activeTemplateId,
        'templates': templates.map((LabelTemplate t) => t.toJson()).toList(),
      };
}

/// Persistence seam for custom barcode label templates (`Phase 110`).
abstract interface class LabelTemplateStore {
  Future<LabelTemplateBundle> load();
  Future<void> save(LabelTemplateBundle bundle);
}

/// Offline JSON file-backed [LabelTemplateStore] (`label_templates.json`).
class FileLabelTemplateStore implements LabelTemplateStore {
  FileLabelTemplateStore({LabelTemplateDirectoryProvider? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'label_templates.json';

  final LabelTemplateDirectoryProvider _directoryProvider;

  Future<File> _resolveFile() async {
    final dir = await _directoryProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, fileName));
  }

  @override
  Future<LabelTemplateBundle> load() async {
    try {
      final file = await _resolveFile();
      if (!file.existsSync()) {
        return LabelTemplateBundle.defaults();
      }
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map<dynamic, dynamic>) {
        return LabelTemplateBundle.defaults();
      }
      return LabelTemplateBundle.fromJson(Map<String, Object?>.from(raw));
    } on MissingPluginException {
      return LabelTemplateBundle.defaults();
    } on Object {
      return LabelTemplateBundle.defaults();
    }
  }

  @override
  Future<void> save(LabelTemplateBundle bundle) async {
    for (final template in bundle.templates) {
      template.validate();
    }
    try {
      final file = await _resolveFile();
      await file.writeAsString(jsonEncode(bundle.toJson()), flush: true);
    } on MissingPluginException {
      // Safe no-op in headless widget tests without path_provider.
    } on Object catch (error) {
      throw StorageFailure('Unable to save label templates.', cause: error);
    }
  }
}

/// In-memory [LabelTemplateStore] for deterministic widget and unit tests.
class InMemoryLabelTemplateStore implements LabelTemplateStore {
  InMemoryLabelTemplateStore([LabelTemplateBundle? initial])
      : _bundle = initial ?? LabelTemplateBundle.defaults();

  LabelTemplateBundle _bundle;

  @override
  Future<LabelTemplateBundle> load() async => _bundle;

  @override
  Future<void> save(LabelTemplateBundle bundle) async {
    for (final template in bundle.templates) {
      template.validate();
    }
    _bundle = bundle;
  }
}

/// Shared Riverpod store provider for custom sticker templates (`Phase 110`).
final labelTemplateStoreProvider = Provider<LabelTemplateStore>(
  (Ref ref) => FileLabelTemplateStore(),
);

/// Reactive Riverpod notifier managing custom & preset label templates (`Phase 110`).
final labelTemplatesProvider =
    NotifierProvider<LabelTemplatesNotifier, LabelTemplateBundle>(
  LabelTemplatesNotifier.new,
);

class LabelTemplatesNotifier extends Notifier<LabelTemplateBundle> {
  bool _mutatedLocally = false;

  @override
  LabelTemplateBundle build() {
    _mutatedLocally = false;
    unawaited(Future<void>.microtask(_restore));
    return LabelTemplateBundle.defaults(updatedAt: _clock.now());
  }

  LabelTemplateStore get _store => ref.read(labelTemplateStoreProvider);
  AppClock get _clock => ref.read(appClockProvider);

  Future<void> _restore() async {
    final loaded = await _store.load();
    if (!ref.mounted || _mutatedLocally) return;
    state = loaded;
  }

  Future<void> selectTemplate(String templateId) async {
    if (!state.templates.any((LabelTemplate t) => t.id == templateId)) {
      throw ValidationFailure('Template "$templateId" was not found.');
    }
    _mutatedLocally = true;
    final next = LabelTemplateBundle(
      activeTemplateId: templateId,
      templates: state.templates,
    );
    state = next;
    await _store.save(next);
  }

  Future<void> saveActiveTemplate(LabelTemplate updated) async {
    updated.validate();
    _mutatedLocally = true;
    final stamped = updated.copyWith(updatedAt: _clock.now());
    final found = state.templates.any((LabelTemplate t) => t.id == stamped.id);
    final nextList = found
        ? state.templates
            .map((LabelTemplate t) => t.id == stamped.id ? stamped : t)
            .toList(growable: false)
        : <LabelTemplate>[...state.templates, stamped];

    final next = LabelTemplateBundle(
      activeTemplateId: stamped.id,
      templates: nextList,
    );
    state = next;
    await _store.save(next);
  }

  Future<LabelTemplate> createCustomTemplate({
    required LabelPresetSize presetSize,
    required String name,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw const ValidationFailure('Template name is required.');
    }
    final now = _clock.now();
    final created = LabelTemplate.forPreset(
      presetSize,
      id: 'custom_${now.microsecondsSinceEpoch}',
      name: cleanName,
      updatedAt: now,
    );
    await saveActiveTemplate(created);
    return created;
  }

  Future<void> resetActiveToPresetDefault() async {
    final current = state.activeTemplate;
    final reset = LabelTemplate.forPreset(
      current.presetSize,
      id: current.id,
      name: current.name,
      updatedAt: _clock.now(),
    );
    await saveActiveTemplate(reset);
  }

  Future<void> deleteTemplate(String templateId) async {
    if (state.templates.length <= 1) {
      throw const ValidationFailure('At least one label template is required.');
    }
    final remaining = state.templates
        .where((LabelTemplate t) => t.id != templateId)
        .toList(growable: false);
    if (remaining.length == state.templates.length) return;
    _mutatedLocally = true;
    final nextActive = state.activeTemplateId == templateId
        ? remaining.first.id
        : state.activeTemplateId;
    final next = LabelTemplateBundle(
      activeTemplateId: nextActive,
      templates: remaining,
    );
    state = next;
    await _store.save(next);
  }
}
