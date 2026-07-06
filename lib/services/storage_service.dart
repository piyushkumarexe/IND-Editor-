import 'dart:io';
import 'package:firebase_storage/firebase_storage.dart';
import '../core/constants/app_constants.dart';

class StorageService {
  final FirebaseStorage _storage = FirebaseStorage.instance;

  Future<String> uploadProfilePhoto(String uid, File file) async {
    final ref = _storage.ref().child(AppConstants.profilePhotosPath).child('$uid.jpg');
    await ref.putFile(file);
    return await ref.getDownloadURL();
  }

  Future<String> uploadProjectThumbnail(String projectId, File file) async {
    final ref = _storage.ref().child(AppConstants.projectThumbnailsPath).child('$projectId.jpg');
    await ref.putFile(file);
    return await ref.getDownloadURL();
  }
}
