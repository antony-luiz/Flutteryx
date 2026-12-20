// Supabase authentication of a Flutteryx app (FlutterFlow projects keep
// theirs in `lib/auth/supabase_auth/`).

/// Where Flutteryx writes the auth helper.
const authHelperFile = 'lib/auth/supabase_auth.dart';

/// `home: AuthGate(loggedIn: const A(), loggedOut: const B())` → A, B.
final authGateHome = RegExp(
  r'AuthGate\(\s*loggedIn:\s*(?:const\s+)?(\w+)\([^)]*\)\s*,\s*loggedOut:\s*(?:const\s+)?(\w+)\(',
);

/// Same API as FlutterFlow's `auth_util.dart` (`authManager.signInWithEmail`,
/// `currentUserUid`…), so actions read the same in both kinds of project.
const supabaseAuthHelper = r'''
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Supabase authentication (written by Flutteryx). The app opens on
// AuthGate: the signed-in page or the entry page.

GoTrueClient get _auth => Supabase.instance.client.auth;

User? get currentUser => _auth.currentUser;

bool get loggedIn => currentUser != null;

String get currentUserUid => currentUser?.id ?? '';

String get currentUserEmail => currentUser?.email ?? '';

String get currentUserDisplayName =>
    (currentUser?.userMetadata?['display_name'] ?? currentUser?.userMetadata?['name'] ?? '')
        .toString();

String get currentPhoneNumber => currentUser?.phone ?? '';

String get currentJwtToken => _auth.currentSession?.accessToken ?? '';

bool get currentUserEmailVerified => currentUser?.emailConfirmedAt != null;

final authManager = SupabaseAuthManager();

class SupabaseAuthManager {
  /// Signs in; null (and a SnackBar with the reason) when it fails.
  Future<User?> signInWithEmail(BuildContext context, String email, String password) =>
      _run(context, () async {
        final r = await _auth.signInWithPassword(email: email.trim(), password: password);
        return r.user;
      });

  /// Creates the account (signed in right after, unless email confirmation
  /// is on in Supabase).
  Future<User?> createAccountWithEmail(BuildContext context, String email, String password) =>
      _run(context, () async {
        final r = await _auth.signUp(email: email.trim(), password: password);
        return r.user;
      });

  Future<void> signOut() => _auth.signOut();

  Future<void> resetPassword({
    required String email,
    required BuildContext context,
    String? redirectTo,
  }) => _run(context, () async {
    await _auth.resetPasswordForEmail(email.trim(), redirectTo: redirectTo);
    return null;
  });

  Future<void> updatePassword({required String newPassword, required BuildContext context}) =>
      _run(context, () async {
        await _auth.updateUser(UserAttributes(password: newPassword));
        return null;
      });

  Future<void> updateEmail({required String email, required BuildContext context}) =>
      _run(context, () async {
        await _auth.updateUser(UserAttributes(email: email.trim()));
        return null;
      });

  Future<T?> _run<T>(BuildContext context, Future<T?> Function() action) async {
    try {
      return await action();
    } on AuthException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
      return null;
    }
  }
}

/// Shows [loggedIn] while a user is signed in and [loggedOut] otherwise,
/// following sign in / sign out.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.loggedIn, required this.loggedOut});

  final Widget loggedIn;
  final Widget loggedOut;

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: _auth.onAuthStateChange,
    builder: (context, _) => _auth.currentUser != null ? loggedIn : loggedOut,
  );
}

/// A page only a signed-in user sees ("Exige login"): signed out, the app
/// goes back to its first page, where AuthGate shows the entry page.
class AuthRequired extends StatelessWidget {
  const AuthRequired({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: _auth.onAuthStateChange,
    builder: (context, _) {
      if (_auth.currentUser != null) return child;
      if (ModalRoute.of(context)?.settings.name != '/') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
          }
        });
      }
      return const Scaffold();
    },
  );
}
''';
