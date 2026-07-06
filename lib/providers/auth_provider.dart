import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';

final authServiceProvider = Provider<AuthService>((ref) => AuthService());
final firestoreServiceProvider = Provider<FirestoreService>((ref) => FirestoreService());
final authStateProvider = StreamProvider<User?>((ref) => ref.watch(authServiceProvider).authStateChanges);
final currentUserProvider = Provider<User?>((ref) => ref.watch(authStateProvider).valueOrNull);
final userModelProvider = FutureProvider<UserModel?>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return null;

  final firestoreUser = await ref.watch(firestoreServiceProvider).getUser(user.uid);
  if (firestoreUser != null) return firestoreUser;

  final now = DateTime.now();
  return UserModel(
    uid: user.uid,
    name: user.displayName ?? 'Creator',
    email: user.email ?? '',
    profilePhoto: user.photoURL ?? '',
    createdAt: user.metadata.creationTime ?? now,
    lastLogin: user.metadata.lastSignInTime ?? now,
  );
});
