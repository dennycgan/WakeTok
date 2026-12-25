import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/browse/access_scope_authority.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';

/// Records Photos access on a true background pause and compares it on resume.
///
/// When [PlatformCapabilities.accessScopeMayChangeWhileRunning] is false, every
/// method returns without reading authorization or resolving All.
final accessScopeResumeCheckProvider = Provider<AccessScopeResumeCheck>((ref) {
  return AccessScopeResumeCheck(ref);
});

class AccessScopeResumeCheck {
  AccessScopeResumeCheck(this._ref);

  final Ref _ref;

  _PausedRecord? _record;
  Future<void>? _pauseResolve;

  bool get _enabled => _ref
      .read(platformCapabilitiesProvider)
      .accessScopeMayChangeWhileRunning;

  /// Called for [AppLifecycleState.paused] only. Inactive overlays are ignored
  /// by the caller.
  ///
  /// An uncompared record is kept. It is the baseline for what the current
  /// round is showing; a later pause must not replace it.
  Future<void> recordOnPaused() async {
    if (!_enabled) {
      return;
    }
    if (_record != null) {
      return;
    }
    if (_ref.read(photosAuthorizationProvider.notifier).isRequestAccessInFlight) {
      return;
    }

    final access = _ref.read(photosAuthorizationProvider).asData?.value;
    if (access == null) {
      return;
    }

    if (access != PhotosAccess.limited) {
      _record = _PausedRecord(access: access);
      _pauseResolve = null;
      return;
    }

    final record = _PausedRecord(access: access);
    _record = record;
    final resolve = _resolveLimitedIds(record);
    _pauseResolve = resolve;
    await resolve;
  }

  /// Waits for the resume-time authorization refresh, then compares it with
  /// the record taken on pause.
  Future<void> compareAfterResume() async {
    if (!_enabled) {
      return;
    }

    try {
      await _ref.read(photosAuthorizationProvider.future);
    } catch (_) {
      _clear();
      return;
    }

    if (_ref.read(photosAuthorizationProvider.notifier).isRequestAccessInFlight) {
      _clear();
      return;
    }

    final pauseResolve = _pauseResolve;
    if (pauseResolve != null) {
      await pauseResolve;
    }

    final record = _record;
    _clear();
    if (record == null) {
      return;
    }

    final resumed = _ref.read(photosAuthorizationProvider).asData?.value;
    if (resumed == null) {
      return;
    }
    if (!_isBrowsable(record.access) || !_isBrowsable(resumed)) {
      return;
    }

    if (record.access != resumed) {
      _notify();
      return;
    }
    if (record.access != PhotosAccess.limited) {
      return;
    }

    final before = record.limitedIds;
    if (before == null) {
      return;
    }
    final after = await _resolveIdsOrNull();
    if (after == null) {
      return;
    }
    if (!_sameIds(before, after)) {
      _notify();
    }
  }

  Future<void> _resolveLimitedIds(_PausedRecord record) async {
    final ids = await _resolveIdsOrNull();
    if (!identical(_record, record)) {
      return;
    }
    record.limitedIds = ids;
  }

  Future<Set<String>?> _resolveIdsOrNull() async {
    try {
      final resolved = await _ref
          .read(assetSourceRepositoryProvider)
          .resolve(SourceReference.all);
      return resolved.assetIdentifiers.toSet();
    } catch (_) {
      return null;
    }
  }

  void _notify() {
    _ref
        .read(accessScopeAuthorityProvider.notifier)
        .notifyAccessScopePossiblyChanged();
  }

  void _clear() {
    _record = null;
    _pauseResolve = null;
  }

  static bool _isBrowsable(PhotosAccess access) {
    return access == PhotosAccess.limited || access == PhotosAccess.full;
  }

  static bool _sameIds(Set<String> left, Set<String> right) {
    return left.length == right.length && left.containsAll(right);
  }
}

class _PausedRecord {
  _PausedRecord({required this.access});

  final PhotosAccess access;
  Set<String>? limitedIds;
}
