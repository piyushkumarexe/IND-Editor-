import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/project_model.dart';
import 'auth_provider.dart';

final userProjectsProvider = StreamProvider<List<ProjectModel>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream<List<ProjectModel>>.value(const []);
  return ref.watch(firestoreServiceProvider).getUserProjects(user.uid);
});
