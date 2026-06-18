import 'package:flutter/foundation.dart';

import '../../high_q_dio_exports.dart';

class TokenManager {
  final ValueNotifier<TokenStore> _tokenStoreNotifier;
  final TokenPersistenceCallback? onPersist;
  final Future<void> Function()? onClear;

  TokenManager({TokenStore? initialTokenStore, this.onPersist, this.onClear})
    : _tokenStoreNotifier = ValueNotifier(
        initialTokenStore ??
            const TokenStore(accessToken: null, refreshToken: null),
      );

  /// A notifier that emits the current [TokenStore] when changed.
  ValueNotifier<TokenStore> get tokenStoreNotifier => _tokenStoreNotifier;

  /// Returns the current [TokenStore].
  TokenStore get tokenStore => _tokenStoreNotifier.value;

  /// Returns the current access token.
  String? get accessToken => tokenStore.accessToken;

  /// Returns the current refresh token.
  String? get refreshToken => tokenStore.refreshToken;

  /// Returns whether an access token exists and is not empty.
  bool get hasAccessToken => accessToken?.trim().isNotEmpty == true;

  /// Returns whether a refresh token exists and is not empty.
  bool get hasRefreshToken => refreshToken?.trim().isNotEmpty == true;

  /// Updates the current token store after successfully persisting it.
  Future<void> setToken(TokenStore store) async {
    if (onPersist != null) {
      await onPersist!(store);
    }
    _tokenStoreNotifier.value = store;
  }

  /// Clears all tokens and resets persistence before notifying listeners.
  Future<void> clear() async {
    if (onClear != null) {
      await onClear!();
    }
    _tokenStoreNotifier.value = const TokenStore(
      accessToken: null,
      refreshToken: null,
    );
  }

  /// Clears the in-memory token state without triggering the [onClear] callback.
  /// Use this when the storage has already been cleared externally (e.g. [LogoutService])
  /// to avoid double-clearing or infinite callback loops.
  Future<void> clearWithoutCallback() async {
    _tokenStoreNotifier.value = const TokenStore(
      accessToken: null,
      refreshToken: null,
    );
  }
}
