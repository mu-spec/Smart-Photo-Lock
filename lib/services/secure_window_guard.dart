import 'dart:async';
import 'dart:collection';

import '../utilities/result.dart';
import 'overlay_lock_service.dart';

/// Owns the Activity-wide screenshot-protection flag by visible owners.
///
/// Sensitive routes and lock challenges share one native window. A plain
/// `true`/`false` toggle lets one route clear FLAG_SECURE while another is
/// still displaying sensitive content. Leases serialize native updates and
/// keep the flag enabled until the final owner releases it.
class SecureWindowGuard {
  SecureWindowGuard._();

  static final Map<OverlayLockService, _SecureWindowState> _states =
      HashMap<OverlayLockService, _SecureWindowState>.identity();

  static SecureWindowLease acquire(OverlayLockService service) {
    final _SecureWindowState state = _states.putIfAbsent(
      service,
      () => _SecureWindowState(service),
    );
    return SecureWindowLease._(state);
  }

  static void _removeIfIdle(_SecureWindowState state) {
    if (state.owners.isEmpty && identical(_states[state.service], state)) {
      _states.remove(state.service);
    }
  }
}

/// One owner's handle to FLAG_SECURE. Call [enable] before sensitive pixels
/// are read or shown and [release] when that screen/challenge is finished.
class SecureWindowLease {
  SecureWindowLease._(this._state) : _owner = Object();

  final _SecureWindowState _state;
  final Object _owner;
  bool _closed = false;
  bool _active = false;

  Future<Result<void>> enable() {
    if (_closed) {
      return Future<Result<void>>.value(
        Result<void>.failure(StateError('Secure-window lease is closed')),
      );
    }
    _active = true;
    _state.owners.add(_owner);
    return _state.enqueue(() async {
      if (!_state.owners.contains(_owner)) {
        return Result<void>.failure(
          StateError('Secure-window lease ended before activation'),
        );
      }
      return _state.service.setSecureWindow(true);
    });
  }

  /// Temporarily releases this owner but allows a lock challenge to enable
  /// the same lease again if it is re-presented.
  Future<Result<void>> disable() {
    if (!_active) return Future<Result<void>>.value(Result<void>.success(null));
    _active = false;
    _state.owners.remove(_owner);
    return _syncOwners();
  }

  /// Permanently releases this owner. Safe to call more than once.
  Future<Result<void>> release() {
    _closed = true;
    return disable();
  }

  Future<Result<void>> _syncOwners() => _state.enqueue(() async {
        final Result<void> result =
            await _state.service.setSecureWindow(_state.owners.isNotEmpty);
        if (_state.owners.isEmpty) SecureWindowGuard._removeIfIdle(_state);
        return result;
      });
}

class _SecureWindowState {
  _SecureWindowState(this.service);

  final OverlayLockService service;
  final Set<Object> owners = <Object>{};
  Future<void> _tail = Future<void>.value();

  Future<Result<void>> enqueue(Future<Result<void>> Function() action) {
    final Completer<Result<void>> completer = Completer<Result<void>>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await action());
      } catch (error) {
        completer.complete(Result<void>.failure(error));
      }
    });
    return completer.future;
  }
}
