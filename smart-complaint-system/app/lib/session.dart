import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';

enum AuthState { loading, signedOut, needsProfile, error, ready }

/// Who is logged in. The role always comes from the server, never the device.
class Session extends ChangeNotifier {
  AuthState state = AuthState.loading;
  Json user = {};
  String error = '';

  String get role => user['role'] as String? ?? '';
  String get userId => user['userId'] as String? ?? '';

  void _set(AuthState next) {
    state = next;
    notifyListeners();
  }

  Future<void> restore() async {
    await FirebaseAuth.instance.authStateChanges().first;
    await load();
  }

  Future<void> load() async {
    if (FirebaseAuth.instance.currentUser == null)
      return _set(AuthState.signedOut);
    try {
      user = await api.get('/me') as Json;
      _set(AuthState.ready);
    } catch (e) {
      // Catch everything, so the app never stays stuck on the splash screen.
      if ('$e' == 'Profile not found') return _set(AuthState.needsProfile);
      error = '$e';
      _set(AuthState.error);
    }
  }

  Future<void> login(String email, String password) async {
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    await load();
  }

  Future<void> register(String email, String password, Json profile) async {
    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    }
    try {
      await api.post('/auth/register', profile);
    } on ApiException {
      // The account exists but the profile does not: ask for it again.
      _set(AuthState.needsProfile);
      rethrow;
    }
    await load();
  }

  Future<void> logout() async {
    await FirebaseAuth.instance.signOut();
    user = {};
    _set(AuthState.signedOut);
  }
}

final session = Session();
