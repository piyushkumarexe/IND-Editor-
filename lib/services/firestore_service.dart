import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../models/project_model.dart';
import '../models/user_model.dart';

class FirestoreService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> createUser(UserModel user) async {
    await _saveLocalUser(user);
    unawaited(_firestore
        .collection(AppConstants.usersCollection)
        .doc(user.uid)
        .set(user.toMap())
        .catchError((_) {}));
  }

  Future<UserModel?> getUser(String uid) async {
    final local = await _getLocalUser(uid);
    if (local != null) {
      unawaited(_refreshRemoteUser(uid));
      return local;
    }

    try {
      final doc = await _firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 2));
      if (!doc.exists) return null;
      final user = UserModel.fromFirestore(doc);
      await _saveLocalUser(user);
      return user;
    } on FirebaseException catch (error) {
      if (!_isPermissionDenied(error)) rethrow;
      return null;
    } on TimeoutException {
      return null;
    }
  }

  Future<void> updateUser(String uid, Map<String, dynamic> data) async {
    final existing = await _getLocalUser(uid);
    if (existing != null) {
      await _saveLocalUser(existing.copyWith(
        name: data['name'] as String?,
        profilePhoto: data['profilePhoto'] as String?,
        lastLogin: data['lastLogin'] is Timestamp
            ? (data['lastLogin'] as Timestamp).toDate()
            : null,
      ));
    }

    unawaited(_firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .set(data, SetOptions(merge: true))
        .catchError((_) {}));
  }

  Future<void> updateLastLogin(String uid) async {
    final existing = await _getLocalUser(uid);
    if (existing != null) {
      await _saveLocalUser(existing.copyWith(lastLogin: DateTime.now()));
    }

    unawaited(_firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .set({'lastLogin': Timestamp.fromDate(DateTime.now())}, SetOptions(merge: true))
        .catchError((_) {}));
  }

  Future<bool> userExists(String uid) async {
    if (await _getLocalUser(uid) != null) return true;
    try {
      return (await _firestore
              .collection(AppConstants.usersCollection)
              .doc(uid)
              .get()
              .timeout(const Duration(seconds: 2)))
          .exists;
    } catch (_) {
      return false;
    }
  }

  Future<String> createProject(ProjectModel project) async {
    final id = project.projectId.isNotEmpty ? project.projectId : const Uuid().v4();
    final local = project.copyWith(projectId: id, updatedAt: DateTime.now());
    await _upsertLocalProject(local);

    unawaited(_firestore
        .collection(AppConstants.projectsCollection)
        .doc(id)
        .set(local.toMap())
        .catchError((_) {}));

    return id;
  }

  Stream<List<ProjectModel>> getUserProjects(String userId) {
    final controller = StreamController<List<ProjectModel>>();
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subscription;

    Future<void> emitLocal() async {
      if (controller.isClosed) return;
      controller.add(await _getLocalProjects(userId));
    }

    emitLocal();

    subscription = _firestore
        .collection(AppConstants.projectsCollection)
        .where('userId', isEqualTo: userId)
        .snapshots()
        .listen((snapshot) async {
      final remoteProjects = snapshot.docs.map((doc) => ProjectModel.fromFirestore(doc)).toList();
      remoteProjects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      for (final project in remoteProjects) {
        await _upsertLocalProject(project, emit: false);
      }
      if (!controller.isClosed) controller.add(await _getLocalProjects(userId));
    }, onError: (Object error) async {
      if (error is FirebaseException && _isPermissionDenied(error)) {
        await emitLocal();
      } else if (!controller.isClosed) {
        controller.addError(error);
      }
    });

    controller.onCancel = () => subscription?.cancel();
    return controller.stream;
  }

  Future<ProjectModel?> getProject(String projectId) async {
    final local = await _getLocalProject(projectId);
    if (local != null) {
      unawaited(_refreshRemoteProject(projectId));
      return local;
    }

    try {
      final doc = await _firestore
          .collection(AppConstants.projectsCollection)
          .doc(projectId)
          .get()
          .timeout(const Duration(seconds: 2));
      if (!doc.exists) return null;
      final project = ProjectModel.fromFirestore(doc);
      await _upsertLocalProject(project);
      return project;
    } on FirebaseException catch (error) {
      if (!_isPermissionDenied(error)) rethrow;
      return null;
    } on TimeoutException {
      return null;
    }
  }

  Future<void> updateProject(String projectId, Map<String, dynamic> data) async {
    final existing = await _getLocalProject(projectId);
    final now = DateTime.now();
    data['updatedAt'] = now.toIso8601String();

    if (existing != null) {
      final merged = Map<String, dynamic>.from(_projectToLocalMap(existing))..addAll(data);
      await _upsertLocalProject(ProjectModel.fromMap(merged, fallbackId: projectId));
    }

    final remoteData = Map<String, dynamic>.from(data)..['updatedAt'] = Timestamp.fromDate(now);
    try {
      await _firestore
          .collection(AppConstants.projectsCollection)
          .doc(projectId)
          .set(remoteData, SetOptions(merge: true))
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      // Local persistence is already updated; remote sync can recover later.
    }
  }

  Future<void> deleteProject(String projectId) async {
    await _deleteLocalProject(projectId);
    unawaited(_firestore
        .collection(AppConstants.projectsCollection)
        .doc(projectId)
        .delete()
        .catchError((_) {}));
  }

  Future<String> duplicateProject(ProjectModel original) async {
    final now = DateTime.now();
    final duplicate = ProjectModel(
      projectId: '',
      userId: original.userId,
      title: '${original.title} (Copy)',
      thumbnail: original.thumbnail,
      createdAt: now,
      updatedAt: now,
      clips: List.from(original.clips),
      exportSettings: Map.from(original.exportSettings),
    );
    return createProject(duplicate);
  }

  bool _isPermissionDenied(FirebaseException error) {
    return error.plugin == 'cloud_firestore' && error.code == 'permission-denied';
  }

  Future<void> _refreshRemoteUser(String uid) async {
    try {
      final doc = await _firestore.collection(AppConstants.usersCollection).doc(uid).get();
      if (doc.exists) await _saveLocalUser(UserModel.fromFirestore(doc));
    } catch (_) {}
  }

  Future<void> _refreshRemoteProject(String projectId) async {
    try {
      final doc = await _firestore.collection(AppConstants.projectsCollection).doc(projectId).get();
      if (doc.exists) await _upsertLocalProject(ProjectModel.fromFirestore(doc));
    } catch (_) {}
  }

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  String _localUserKey(String uid) => 'local_user_$uid';
  String _localProjectsKey(String userId) => 'local_projects_$userId';

  Future<void> _saveLocalUser(UserModel user) async {
    final prefs = await _prefs;
    await prefs.setString(_localUserKey(user.uid), jsonEncode(_userToLocalMap(user)));
  }

  Future<UserModel?> _getLocalUser(String uid) async {
    final prefs = await _prefs;
    final raw = prefs.getString(_localUserKey(uid));
    if (raw == null) return null;
    final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    return UserModel(
      uid: data['uid'] ?? uid,
      name: data['name'] ?? '',
      email: data['email'] ?? '',
      profilePhoto: data['profilePhoto'] ?? '',
      createdAt: DateTime.tryParse(data['createdAt'] ?? '') ?? DateTime.now(),
      lastLogin: DateTime.tryParse(data['lastLogin'] ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> _userToLocalMap(UserModel user) {
    return {
      'uid': user.uid,
      'name': user.name,
      'email': user.email,
      'profilePhoto': user.profilePhoto,
      'createdAt': user.createdAt.toIso8601String(),
      'lastLogin': user.lastLogin.toIso8601String(),
    };
  }

  Future<List<ProjectModel>> _getLocalProjects(String userId) async {
    final prefs = await _prefs;
    final raw = prefs.getString(_localProjectsKey(userId));
    if (raw == null) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    final projects = list
        .whereType<Map>()
        .map((item) => ProjectModel.fromMap(Map<String, dynamic>.from(item)))
        .toList();
    projects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return projects;
  }

  Future<ProjectModel?> _getLocalProject(String projectId) async {
    final prefs = await _prefs;
    final keys = prefs.getKeys().where((key) => key.startsWith('local_projects_'));
    for (final key in keys) {
      final raw = prefs.getString(key);
      if (raw == null) continue;
      final list = jsonDecode(raw) as List<dynamic>;
      for (final item in list.whereType<Map>()) {
        final map = Map<String, dynamic>.from(item);
        if (map['projectId'] == projectId) return ProjectModel.fromMap(map, fallbackId: projectId);
      }
    }
    return null;
  }

  Future<void> _upsertLocalProject(ProjectModel project, {bool emit = true}) async {
    final prefs = await _prefs;
    final key = _localProjectsKey(project.userId);
    final projects = await _getLocalProjects(project.userId);
    final index = projects.indexWhere((item) => item.projectId == project.projectId);
    if (index >= 0) {
      projects[index] = project;
    } else {
      projects.add(project);
    }
    await prefs.setString(key, jsonEncode(projects.map(_projectToLocalMap).toList()));
  }

  Future<void> _deleteLocalProject(String projectId) async {
    final prefs = await _prefs;
    final keys = prefs.getKeys().where((key) => key.startsWith('local_projects_'));
    for (final key in keys) {
      final raw = prefs.getString(key);
      if (raw == null) continue;
      final list = (jsonDecode(raw) as List<dynamic>)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .where((item) => item['projectId'] != projectId)
          .toList();
      await prefs.setString(key, jsonEncode(list));
    }
  }

  Map<String, dynamic> _projectToLocalMap(ProjectModel project) {
    return {
      'projectId': project.projectId,
      'userId': project.userId,
      'title': project.title,
      'thumbnail': project.thumbnail,
      'createdAt': project.createdAt.toIso8601String(),
      'updatedAt': project.updatedAt.toIso8601String(),
      'clips': project.clips.map(_clipToLocalMap).toList(),
      'exportSettings': project.exportSettings,
    };
  }

  Map<String, dynamic> _clipToLocalMap(ClipModel clip) {
    return {
      'id': clip.id,
      'filePath': clip.filePath,
      'type': clip.type,
      'durationMs': clip.durationMs,
      'trimStartMs': clip.trimStartMs,
      'trimEndMs': clip.trimEndMs,
      'orderIndex': clip.orderIndex,
      'timelineStartMs': clip.timelineStartMs,
      'addedAt': clip.addedAt.toIso8601String(),
      'filter': clip.filter,
      'effect': clip.effect,
      'effectIntensity': clip.effectIntensity,
      'keyColor': clip.keyColor,
      'keyTolerance': clip.keyTolerance,
      'transition': clip.transition,
      'transitionMs': clip.transitionMs,
      'speed': clip.speed,
      'brightness': clip.brightness,
      'contrast': clip.contrast,
      'saturation': clip.saturation,
    };
  }
}
