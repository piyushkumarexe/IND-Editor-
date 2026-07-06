import 'package:cloud_firestore/cloud_firestore.dart';

class ClipModel {
  final String id;
  final String filePath;
  final String type;
  final int durationMs;
  final int trimStartMs;
  final int trimEndMs;
  final int orderIndex;
  final int timelineStartMs;
  final DateTime addedAt;
  final String filter;
  final String effect;
  final double effectIntensity;
  final String keyColor;
  final double keyTolerance;
  final String transition;
  final int transitionMs;
  final double speed;
  final double brightness;
  final double contrast;
  final double saturation;

  ClipModel({
    required this.id,
    required this.filePath,
    required this.type,
    required this.durationMs,
    this.trimStartMs = 0,
    this.trimEndMs = 0,
    required this.orderIndex,
    this.timelineStartMs = 0,
    required this.addedAt,
    this.filter = 'none',
    this.effect = 'none',
    this.effectIntensity = 0.5,
    this.keyColor = '#00FF00',
    this.keyTolerance = 0.35,
    this.transition = 'none',
    this.transitionMs = 360,
    this.speed = 1.0,
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.saturation = 1.0,
  });

  factory ClipModel.fromMap(Map<String, dynamic> data) {
    return ClipModel(
      id: data['id'] ?? '',
      filePath: data['filePath'] ?? '',
      type: data['type'] ?? 'video',
      durationMs: data['durationMs'] ?? 0,
      trimStartMs: data['trimStartMs'] ?? 0,
      trimEndMs: data['trimEndMs'] ?? 0,
      orderIndex: data['orderIndex'] ?? 0,
      timelineStartMs: data['timelineStartMs'] ?? 0,
      addedAt: _dateFromValue(data['addedAt']),
      filter: data['filter'] ?? 'none',
      effect: data['effect'] ?? 'none',
      effectIntensity: (data['effectIntensity'] as num?)?.toDouble() ?? 0.5,
      keyColor: data['keyColor'] ?? '#00FF00',
      keyTolerance: (data['keyTolerance'] as num?)?.toDouble() ?? 0.35,
      transition: data['transition'] ?? 'none',
      transitionMs: (data['transitionMs'] as num?)?.toInt() ?? 360,
      speed: (data['speed'] as num?)?.toDouble() ?? 1.0,
      brightness: (data['brightness'] as num?)?.toDouble() ?? 0.0,
      contrast: (data['contrast'] as num?)?.toDouble() ?? 1.0,
      saturation: (data['saturation'] as num?)?.toDouble() ?? 1.0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id, 'filePath': filePath, 'type': type,
      'durationMs': durationMs, 'trimStartMs': trimStartMs,
      'trimEndMs': trimEndMs, 'orderIndex': orderIndex,
      'timelineStartMs': timelineStartMs,
      'addedAt': Timestamp.fromDate(addedAt),
      'filter': filter,
      'effect': effect,
      'effectIntensity': effectIntensity,
      'keyColor': keyColor,
      'keyTolerance': keyTolerance,
      'transition': transition,
      'transitionMs': transitionMs,
      'speed': speed,
      'brightness': brightness,
      'contrast': contrast,
      'saturation': saturation,
    };
  }

  ClipModel copyWith({String? id, String? filePath, String? type, int? durationMs, int? trimStartMs, int? trimEndMs, int? orderIndex, int? timelineStartMs, DateTime? addedAt, String? filter, String? effect, double? effectIntensity, String? keyColor, double? keyTolerance, String? transition, int? transitionMs, double? speed, double? brightness, double? contrast, double? saturation}) {
    return ClipModel(
      id: id ?? this.id, filePath: filePath ?? this.filePath,
      type: type ?? this.type, durationMs: durationMs ?? this.durationMs,
      trimStartMs: trimStartMs ?? this.trimStartMs,
      trimEndMs: trimEndMs ?? this.trimEndMs,
      orderIndex: orderIndex ?? this.orderIndex,
      timelineStartMs: timelineStartMs ?? this.timelineStartMs,
      addedAt: addedAt ?? this.addedAt,
      filter: filter ?? this.filter,
      effect: effect ?? this.effect,
      effectIntensity: effectIntensity ?? this.effectIntensity,
      keyColor: keyColor ?? this.keyColor,
      keyTolerance: keyTolerance ?? this.keyTolerance,
      transition: transition ?? this.transition,
      transitionMs: transitionMs ?? this.transitionMs,
      speed: speed ?? this.speed,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
    );
  }

  int get effectiveDurationMs {
    final baseDuration = (durationMs - trimStartMs - trimEndMs);
    final effective = (baseDuration / speed).round();
    return effective > 0 ? effective : 0;
  }
}


DateTime _dateFromValue(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
  return DateTime.now();
}

class ProjectModel {
  final String projectId;
  final String userId;
  final String title;
  final String thumbnail;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<ClipModel> clips;
  final Map<String, dynamic> exportSettings;

  ProjectModel({
    required this.projectId,
    required this.userId,
    required this.title,
    required this.thumbnail,
    required this.createdAt,
    required this.updatedAt,
    this.clips = const [],
    this.exportSettings = const {},
  });

  factory ProjectModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return ProjectModel.fromMap(data, fallbackId: doc.id);
  }

  factory ProjectModel.fromMap(Map<String, dynamic> data, {String fallbackId = ''}) {
    final clipsData = data['clips'] as List<dynamic>? ?? [];
    return ProjectModel(
      projectId: data['projectId'] ?? fallbackId,
      userId: data['userId'] ?? '',
      title: data['title'] ?? '',
      thumbnail: data['thumbnail'] ?? '',
      createdAt: _dateFromValue(data['createdAt']),
      updatedAt: _dateFromValue(data['updatedAt']),
      clips: clipsData
          .whereType<Map>()
          .map((c) => ClipModel.fromMap(Map<String, dynamic>.from(c)))
          .toList(),
      exportSettings: Map<String, dynamic>.from(data['exportSettings'] ?? {}),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'projectId': projectId, 'userId': userId, 'title': title,
      'thumbnail': thumbnail,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'clips': clips.map((c) => c.toMap()).toList(),
      'exportSettings': exportSettings,
    };
  }

  ProjectModel copyWith({String? projectId, String? userId, String? title, String? thumbnail, DateTime? createdAt, DateTime? updatedAt, List<ClipModel>? clips, Map<String, dynamic>? exportSettings}) {
    return ProjectModel(
      projectId: projectId ?? this.projectId,
      userId: userId ?? this.userId,
      title: title ?? this.title,
      thumbnail: thumbnail ?? this.thumbnail,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      clips: clips ?? this.clips,
      exportSettings: exportSettings ?? this.exportSettings,
    );
  }
}
