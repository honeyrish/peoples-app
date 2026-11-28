import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../data/repositories.dart';

/// Pure timing rule for auto-lock (unit-tested).
class AutoLockPolicy {
  /// Grace periods offered in Settings (seconds). 0 = lock immediately.
  static const graceOptions = [0, 60, 300];
  static const defaultGraceSeconds = 60;

  /// Lock again when the app was in the background at least [grace].
  static bool shouldLock({
    required bool enabled,
    required DateTime? backgroundedAt,
    required DateTime now,
    required Duration grace,
  }) =>
      enabled && backgroundedAt != null && now.difference(backgroundedAt) >= grace;
}

/// Result of an unlock attempt, phrased for the user.
enum UnlockResult { unlocked, cancelled, noScreenLock, unavailable }

/// App lock using the phone's own security (fingerprint, face, PIN, pattern
/// or password) via local_auth. The app never stores a PIN of its own.
class AppLock extends ChangeNotifier {
  AppLock._();
  static final instance = AppLock._();

  static const _enabledKey = 'app_lock_enabled';
  static const _graceKey = 'app_lock_grace_seconds';
  static const _privacy = MethodChannel('peoples_app/privacy');

  final _auth = LocalAuthentication();
  bool _enabled = false;
  int _graceSeconds = AutoLockPolicy.defaultGraceSeconds;
  bool _locked = false;
  bool _authenticating = false;
  DateTime? _backgroundedAt;

  bool get enabled => _enabled;
  bool get locked => _locked;
  int get graceSeconds => _graceSeconds;

  /// Loads settings; locks at startup when enabled.
  Future<void> init() async {
    const settings = SettingsRepository();
    _enabled = await settings.get(_enabledKey) == 'true';
    _graceSeconds =
        int.tryParse(await settings.get(_graceKey) ?? '') ?? AutoLockPolicy.defaultGraceSeconds;
    _locked = _enabled;
    await _applyPrivacyFlag();
  }

  void onBackgrounded() {
    if (!_authenticating) _backgroundedAt = DateTime.now();
  }

  /// Bumped whenever the lock screen should (re)open the system prompt: each
  /// time the app comes to the foreground while locked.
  final promptRequests = ValueNotifier<int>(0);

  void onResumed() {
    if (AutoLockPolicy.shouldLock(
      enabled: _enabled,
      backgroundedAt: _backgroundedAt,
      now: DateTime.now(),
      grace: Duration(seconds: _graceSeconds),
    )) {
      _locked = true;
      notifyListeners();
    }
    _backgroundedAt = null;
    if (_locked && !_authenticating) promptRequests.value++;
  }

  /// Shows the system authentication prompt.
  Future<UnlockResult> authenticate(String reason) async {
    if (_authenticating) return UnlockResult.cancelled;
    _authenticating = true;
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        // Allow the phone's PIN/pattern/password as well as biometrics.
        biometricOnly: false,
        // Not "sticky": on Android 9 and older the PIN/pattern screen is a
        // separate system screen, and a sticky prompt restarts itself when
        // that screen returns, throwing away the successful unlock (an endless
        // loop). If you do leave mid-prompt, the lock screen asks again.
        persistAcrossBackgrounding: false,
      );
      return ok ? UnlockResult.unlocked : UnlockResult.cancelled;
    } on LocalAuthException catch (e) {
      switch (e.code) {
        case LocalAuthExceptionCode.noCredentialsSet:
          return UnlockResult.noScreenLock;
        case LocalAuthExceptionCode.userCanceled:
        case LocalAuthExceptionCode.systemCanceled:
        case LocalAuthExceptionCode.timeout:
        case LocalAuthExceptionCode.authInProgress:
          return UnlockResult.cancelled;
        default:
          debugPrint('App lock unavailable: ${e.code}');
          return UnlockResult.unavailable;
      }
    } on PlatformException catch (e) {
      debugPrint('App lock unavailable: ${e.code}');
      return UnlockResult.unavailable;
    } finally {
      _authenticating = false;
    }
  }

  /// Unlocks the app. If the phone has no screen lock (e.g. after restoring
  /// onto a new phone), the lock cannot be enforced, so it is switched off
  /// rather than locking the user out of their own data.
  Future<UnlockResult> unlock() async {
    final result = await authenticate("Unlock People's App");
    if (result == UnlockResult.unlocked) {
      _locked = false;
      notifyListeners();
    } else if (result == UnlockResult.noScreenLock) {
      await setEnabled(false);
      _locked = false;
      notifyListeners();
    }
    return result;
  }

  /// Turns the lock on/off. Both directions require authenticating first, so
  /// someone holding an unlocked phone can't silently disable it, and enabling
  /// proves the phone actually has a screen lock.
  Future<UnlockResult> requestEnabled(bool on) async {
    final result = await authenticate(
        on ? 'Confirm to turn on app lock' : 'Confirm to turn off app lock');
    if (result == UnlockResult.unlocked) await setEnabled(on);
    return result;
  }

  Future<void> setEnabled(bool on) async {
    _enabled = on;
    await const SettingsRepository().set(_enabledKey, on.toString());
    await _applyPrivacyFlag();
    notifyListeners();
  }

  Future<void> setGraceSeconds(int seconds) async {
    _graceSeconds = seconds;
    await const SettingsRepository().set(_graceKey, seconds.toString());
    notifyListeners();
  }

  Future<void> _applyPrivacyFlag() async {
    try {
      await _privacy.invokeMethod('setSecure', _enabled);
    } on MissingPluginException {
      // Not available on this platform (e.g. iOS); nothing to do.
    }
  }
}
