import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

import '../../../core/utils/snackbar_helper.dart';
import '../../../core/widgets/state_views.dart';
import '../../../models/project_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/editor_service.dart';
import '../../../services/gallery_export_service.dart';

class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({
    super.key,
    required this.projectId,
    this.initialTool,
    this.canvasRatio,
    this.initialImportPath,
    this.initialImportType,
    this.initialImportName,
  });

  final String projectId;
  final String? initialTool;
  final String? canvasRatio;
  final String? initialImportPath;
  final String? initialImportType;
  final String? initialImportName;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  static const Color _bg = Color(0xFF050507);
  static const Color _surface = Color(0xFF101014);
  static const Color _surface2 = Color(0xFF17171F);
  static const Color _stroke = Color(0xFF2B2B36);
  static const Color _accent = Color(0xFF7767FF);
  static const Color _accent2 = Color(0xFF9F7CFF);
  static const int _previewTransitionDurationMs = 360;

  ProjectModel? _project;
  bool _isLoading = true;
  bool _isExporting = false;
  double _exportProgress = 0;
  double _timelineZoom = 1.0;
  double _zoomAtScaleStart = 1.0;
  bool _snapTimeline = true;
  int _timelinePlayheadMs = 0;
  int? _draggingClipIndex;
  double _clipDragAccumulator = 0;
  bool _timelineGestureLock = false;
  double? _trimPointerLastX;
  double? _longPressLastX;
  bool _isProgrammaticTimelineScroll = false;
  int _lastTimelineScrollSyncMs = 0;
  int _lastTimelinePreviewSeekMs = 0;
  String _activeTool = 'Edit';
  double _panelValue = 50;
  String _hexColor = '#FFFFFF';
  Color _selectedColor = Colors.white;
  String? _selectedTextId;
  String? _selectedAudioId;
  String? _selectedPipId;
  double _textGestureStartScale = 1.0;
  double _textGestureStartRotation = 0.0;
  double _pipGestureStartScale = 1.0;
  bool _isRecordingVoice = false;
  int _voiceRecordingStartMs = 0;
  String _canvasRatio = '9:16';
  bool _cropMode = false;
  bool _initialImportHandled = false;
  Color _keyColor = const Color(0xFF00FF00);
  double _keyTolerance = 0.35;
  String _selectedTransition = 'none';
  String _transitionCategory = 'Trending';

  // Undo/Redo stack for timeline + clip state edits
  final List<_ClipHistoryEntry> _undoStack = [];
  final List<_ClipHistoryEntry> _redoStack = [];
  Timer? _imagePlaybackTimer;
  Timer? _autosaveTimer;
  bool _timelineEditCaptured = false;
  bool _isAutosaving = false;

  ClipModel? _selectedClip;
  VideoPlayerController? _videoController;
  Future<void>? _videoControllerInitFuture;
  int _videoSelectionGeneration = 0;
  bool _isPlaying = false;
  bool _advancingClip = false;
  int _lastVideoUiTickMs = 0;
  int _lastTrimPreviewSeekMs = 0;
  int _lastTimelineAutoScrollMs = 0;

  final EditorService _editorService = EditorService();
  final GalleryExportService _galleryExportService = GalleryExportService();
  final ImagePicker _picker = ImagePicker();
  final AudioRecorder _voiceRecorder = AudioRecorder();
  final ScrollController _timelineScrollController = ScrollController();
  final ScrollController _auxTimelineScrollController = ScrollController();
  final Map<String, Future<String?>> _thumbnailFutures = {};
  final Map<String, Future<String?>> _transitionFrameFutures = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialTool != null && _validTools.contains(widget.initialTool)) {
      _activeTool = widget.initialTool!;
    }
    if (widget.canvasRatio != null && (_validRatios.contains(widget.canvasRatio) || widget.canvasRatio!.startsWith('custom:'))) {
      _canvasRatio = widget.canvasRatio!;
    }
    _timelineScrollController.addListener(_onTimelineScrolled);
    _loadProject();
  }

  @override
  void dispose() {
    _cancelImagePlaybackTimer();
    _autosaveTimer?.cancel();
    _voiceRecorder.dispose();
    _videoController?.removeListener(_onVideoTick);
    _videoController?.dispose();
    _timelineScrollController.removeListener(_onTimelineScrolled);
    _timelineScrollController.dispose();
    _auxTimelineScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadProject() async {
    try {
      var project = await ref.read(firestoreServiceProvider).getProject(widget.projectId);
      if (!mounted) return;
      if (project != null) {
        final savedRatio = project.exportSettings['canvasRatio']?.toString();
        if (savedRatio != null && (_validRatios.contains(savedRatio) || savedRatio.startsWith('custom:'))) {
          _canvasRatio = savedRatio;
        }
        project = project.copyWith(clips: _normalizedClips(project.clips));
      }
      setState(() {
        _project = project;
        _isLoading = false;
      });
      if (project != null && project.clips.isNotEmpty) {
        _selectClip(project.clips.first);
      }
      if (project != null) {
        await _maybeHandleInitialImport();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      SnackbarHelper.showError(context, 'Failed to load project');
    }
  }

  Future<void> _maybeHandleInitialImport() async {
    if (_initialImportHandled || _project == null) return;
    final path = widget.initialImportPath;
    final type = widget.initialImportType;
    if (path == null || type == null || path.trim().isEmpty) return;
    _initialImportHandled = true;
    final file = File(path);
    if (!await file.exists()) return;
    await _importMediaFile(
      filePath: path,
      type: type,
      fileName: widget.initialImportName,
      showSuccessMessage: false,
    );
  }

  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 900), () async {
      if (_project == null || !mounted) return;
      _isAutosaving = true;
      await _saveProject();
      if (mounted) {
        setState(() => _isAutosaving = false);
      } else {
        _isAutosaving = false;
      }
    });
  }

  Future<void> _saveProject({bool showMessage = false}) async {
    if (_project == null) return;
    try {
      await ref.read(firestoreServiceProvider).updateProject(
            _project!.projectId,
            _project!.toMap(),
          );
      _autosaveTimer?.cancel();
      if (showMessage && mounted) SnackbarHelper.showSuccess(context, 'Project saved');
    } catch (_) {
      if (mounted) SnackbarHelper.showError(context, 'Failed to save project');
    }
  }

  List<ClipModel> _normalizedClips(Iterable<ClipModel> clips) {
    final ordered = List<ClipModel>.from(clips)..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    if (ordered.length > 1) {
      final lastIndex = ordered.length - 1;
      final lastClip = ordered[lastIndex];
      final previousClip = ordered[lastIndex - 1];
      if (lastClip.transition != 'none') {
        if (previousClip.transition == 'none') {
          ordered[lastIndex - 1] = previousClip.copyWith(transition: lastClip.transition);
        }
        ordered[lastIndex] = lastClip.copyWith(transition: 'none');
      }
    }
    var cursorMs = 0;
    for (var index = 0; index < ordered.length; index++) {
      ordered[index] = ordered[index].copyWith(
        orderIndex: index,
        timelineStartMs: cursorMs,
      );
      cursorMs += ordered[index].effectiveDurationMs;
    }
    return ordered;
  }

  void _pushClipHistory() {
    if (_project == null) return;
    _undoStack.add(
      _ClipHistoryEntry(
        clips: List<ClipModel>.from(_orderedClips),
        selectedClipId: _selectedClip?.id,
        timelinePlayheadMs: _timelinePlayheadMs,
      ),
    );
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _redoStack.clear();
    if (mounted) setState(() {});
  }

  ClipModel? _clipById(List<ClipModel> clips, String? id) {
    if (id == null) return null;
    for (final clip in clips) {
      if (clip.id == id) return clip;
    }
    return null;
  }

  Future<void> _restoreClipHistory(_ClipHistoryEntry entry) async {
    if (_project == null) return;
    _stopPlayback();
    final restoredClips = _normalizedClips(entry.clips);
    final totalDuration = restoredClips.fold<int>(0, (sum, clip) => sum + clip.effectiveDurationMs);
    final restoredPlayhead = entry.timelinePlayheadMs.clamp(0, totalDuration).toInt();
    final restoredSelected = _clipById(restoredClips, entry.selectedClipId);

    setState(() {
      _project = _project!.copyWith(
        clips: restoredClips,
        updatedAt: DateTime.now(),
      );
      _selectedClip = restoredSelected;
      _selectedTransition = restoredSelected == null
          ? 'none'
          : _currentTransitionValue(selectedClip: restoredSelected, playheadMs: restoredPlayhead);
      _timelinePlayheadMs = restoredPlayhead;
    });

    if (restoredSelected != null) {
      _selectClip(
        restoredSelected,
        timelinePositionMs: restoredPlayhead,
        centerTimeline: true,
      );
    } else if (restoredClips.isNotEmpty) {
      _syncPreviewToTimeline(restoredPlayhead, centerTimeline: true);
    } else {
      _videoController?.removeListener(_onVideoTick);
      _videoController?.dispose();
      _videoController = null;
    }

    await _saveProject();
    if (mounted) setState(() {});
  }

  void _captureTimelineEditStart() {
    if (_timelineEditCaptured) return;
    _timelineEditCaptured = true;
    _pushClipHistory();
  }

  void _cancelImagePlaybackTimer() {
    _imagePlaybackTimer?.cancel();
    _imagePlaybackTimer = null;
  }

  Future<bool> _ensureSelectedPreviewReady() async {
    final clip = _selectedClip;
    if (clip == null) return false;
    if (clip.type != 'video') return true;
    final future = _videoControllerInitFuture;
    if (future != null) {
      try {
        await future;
      } catch (_) {
        return false;
      }
    }
    return _videoController?.value.isInitialized == true;
  }

  ClipModel? _transitionTargetClip({ClipModel? selectedClip, int? playheadMs}) {
    final selected = selectedClip ?? _selectedClip;
    if (selected == null) return null;
    final clips = _orderedClips;
    final index = clips.indexWhere((clip) => clip.id == selected.id);
    if (index < 0) return null;

    final hasPrevious = index > 0;
    final hasNext = index < clips.length - 1;
    if (!hasPrevious && !hasNext) return null;
    if (!hasNext && hasPrevious) return clips[index - 1];
    if (!hasPrevious) return clips[index];

    final localMs = ((playheadMs ?? _timelinePlayheadMs) - _clipStartMs(selected))
        .clamp(0, selected.effectiveDurationMs)
        .toInt();
    final switchWindowMs = math.min(800, math.max(250, selected.effectiveDurationMs ~/ 3));
    if (localMs <= switchWindowMs) return clips[index - 1];
    return clips[index];
  }

  String _currentTransitionValue({ClipModel? selectedClip, int? playheadMs}) {
    return _transitionTargetClip(selectedClip: selectedClip, playheadMs: playheadMs)?.transition ?? 'none';
  }

  int _currentTransitionDurationMs({ClipModel? selectedClip, int? playheadMs}) {
    return _transitionTargetClip(selectedClip: selectedClip, playheadMs: playheadMs)?.transitionMs ?? _previewTransitionDurationMs;
  }

  Future<void> _updateTransitionForCurrentCut(String transition) async {
    if (_selectedClip == null || _project == null) return;
    final targetClip = _transitionTargetClip();
    if (targetClip == null) {
      if (mounted) SnackbarHelper.showInfo(context, 'Add one more clip to use transitions');
      return;
    }
    final updatedTarget = targetClip.copyWith(transition: transition);
    final clips = _orderedClips
        .map((clip) => clip.id == updatedTarget.id ? updatedTarget : clip)
        .toList();
    setState(() => _selectedTransition = transition);
    await _applyClipOrder(clips, selected: _selectedClip);
  }

  Future<void> _updateTransitionDurationForCurrentCut(double durationMs) async {
    if (_selectedClip == null || _project == null) return;
    final targetClip = _transitionTargetClip();
    if (targetClip == null) return;
    final updatedTarget = targetClip.copyWith(transitionMs: durationMs.round().clamp(180, 1200).toInt());
    final clips = _orderedClips
        .map((clip) => clip.id == updatedTarget.id ? updatedTarget : clip)
        .toList();
    await _applyClipOrder(clips, selected: _selectedClip);
  }

  void _syncTimelineWhilePlaying() {
    if (!_isPlaying || !_timelineScrollController.hasClients) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastTimelineAutoScrollMs < 32) return;
    _lastTimelineAutoScrollMs = nowMs;

    final position = _timelineScrollController.position;
    final target = _contentXFromTimelineMs(_timelinePlayheadMs)
        .clamp(0.0, position.maxScrollExtent)
        .toDouble();
    if ((position.pixels - target).abs() < 1.0) return;

    _isProgrammaticTimelineScroll = true;
    _timelineScrollController.jumpTo(target);
    _isProgrammaticTimelineScroll = false;
    if (_hasAuxTimelineContent) _syncAuxTimelineOffset(target);
  }

  _TransitionPreviewState? get _transitionPreviewState {
    final selected = _selectedClip;
    if (selected == null) return null;
    final clips = _orderedClips;
    final index = clips.indexWhere((clip) => clip.id == selected.id);
    if (index < 0) return null;

    final clipStart = _clipStartMs(selected);
    final localMs = (_timelinePlayheadMs - clipStart).clamp(0, selected.effectiveDurationMs).toInt();

    if (index > 0) {
      final previous = clips[index - 1];
      final transition = previous.transition.toLowerCase();
      final durationMs = math.min(
        previous.transitionMs,
        math.min(previous.effectiveDurationMs, selected.effectiveDurationMs),
      ).toInt();
      if (transition != 'none' && durationMs > 0 && localMs <= durationMs) {
        final progress = (localMs / durationMs).clamp(0.0, 1.0).toDouble();
        final previousLocalMs = (previous.effectiveDurationMs - durationMs + localMs)
            .clamp(0, previous.effectiveDurationMs)
            .toInt();
        return _TransitionPreviewState(
          transition: transition,
          progress: progress,
          selectedClip: selected,
          otherClip: previous,
          selectedClipOnTop: true,
          otherSourceMs: previous.trimStartMs + previousLocalMs,
        );
      }
    }

    if (index < clips.length - 1) {
      final next = clips[index + 1];
      final transition = selected.transition.toLowerCase();
      final durationMs = math.min(
        selected.transitionMs,
        math.min(selected.effectiveDurationMs, next.effectiveDurationMs),
      ).toInt();
      final startMs = selected.effectiveDurationMs - durationMs;
      if (transition != 'none' && durationMs > 0 && localMs >= startMs) {
        final progress = ((localMs - startMs) / durationMs).clamp(0.0, 1.0).toDouble();
        final nextLocalMs = (progress * durationMs).round().clamp(0, next.effectiveDurationMs).toInt();
        return _TransitionPreviewState(
          transition: transition,
          progress: progress,
          selectedClip: selected,
          otherClip: next,
          selectedClipOnTop: false,
          otherSourceMs: next.trimStartMs + nextLocalMs,
        );
      }
    }

    return null;
  }

  Future<String?> _transitionPreviewImagePath(ClipModel clip, int timeMs) {
    if (clip.type == 'image') return Future<String?>.value(clip.filePath);
    return _thumbnailPath(clip);
  }

  void _stopPlayback() {
    _cancelImagePlaybackTimer();
    _advancingClip = false;
    _videoController?.pause();
    if (mounted) {
      setState(() => _isPlaying = false);
    } else {
      _isPlaying = false;
    }
  }

  Future<void> _startTimelinePlayback({bool restartIfAtEnd = false}) async {
    final clip = _selectedClip;
    if (clip == null) return;

    if (clip.type == 'video') {
      final ready = await _ensureSelectedPreviewReady();
      if (!ready || _videoController == null) {
        if (mounted) SnackbarHelper.showInfo(context, 'Preview abhi load ho raha hai, 1 sec mein phir try karo');
        return;
      }
      _cancelImagePlaybackTimer();
      final clipStart = _clipStartMs(clip);
      final clipEnd = clipStart + clip.effectiveDurationMs;
      var localMs = (_timelinePlayheadMs - clipStart).clamp(0, clip.effectiveDurationMs).toInt();
      if (restartIfAtEnd && _timelinePlayheadMs >= clipEnd - 100) {
        localMs = 0;
        if (mounted) setState(() => _timelinePlayheadMs = clipStart);
      }
      await _videoController!.seekTo(Duration(milliseconds: clip.trimStartMs + localMs));
      await _videoController!.play();
      if (mounted) {
        setState(() => _isPlaying = true);
      } else {
        _isPlaying = true;
      }
      return;
    }

    _startImagePlayback(clip, restartIfAtEnd: restartIfAtEnd);
  }

  void _startImagePlayback(ClipModel clip, {bool restartIfAtEnd = false}) {
    _cancelImagePlaybackTimer();
    final clipStart = _clipStartMs(clip);
    final clipEnd = clipStart + clip.effectiveDurationMs;
    var startTimelineMs = _timelinePlayheadMs.clamp(clipStart, clipEnd).toInt();
    if (restartIfAtEnd && startTimelineMs >= clipEnd - 50) {
      startTimelineMs = clipStart;
    }

    final startedAt = DateTime.now();
    if (mounted) {
      setState(() {
        _timelinePlayheadMs = startTimelineMs;
        _isPlaying = true;
      });
    } else {
      _timelinePlayheadMs = startTimelineMs;
      _isPlaying = true;
    }

    _imagePlaybackTimer = Timer.periodic(const Duration(milliseconds: 33), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final currentClip = _selectedClip;
      if (currentClip == null || currentClip.id != clip.id || currentClip.type != 'image') {
        timer.cancel();
        return;
      }
      final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
      final nextTimelineMs = (startTimelineMs + elapsedMs).clamp(clipStart, clipEnd).toInt();
      if (nextTimelineMs >= clipEnd - 16) {
        timer.cancel();
        setState(() => _timelinePlayheadMs = clipEnd);
        _syncTimelineWhilePlaying();
        _playNextClip(autoContinue: true);
        return;
      }
      setState(() => _timelinePlayheadMs = nextTimelineMs);
      _syncTimelineWhilePlaying();
    });
  }

  Future<void> _importMediaFile({
    required String filePath,
    required String type,
    String? fileName,
    bool showSuccessMessage = true,
  }) async {
    if (_project == null) return;
    final appDir = await getApplicationDocumentsDirectory();
    final source = File(filePath);
    final fallbackName = source.uri.pathSegments.isNotEmpty ? source.uri.pathSegments.last : '${const Uuid().v4()}.$type';
    final savedFile = await source.copy('${appDir.path}/${const Uuid().v4()}_${fileName ?? fallbackName}');

    var durationMs = 3000;
    if (type == 'video') {
      final tempController = VideoPlayerController.file(savedFile);
      await tempController.initialize();
      durationMs = tempController.value.duration.inMilliseconds;
      await tempController.dispose();
    }

    final clip = ClipModel(
      id: const Uuid().v4(),
      filePath: savedFile.path,
      type: type,
      durationMs: durationMs,
      orderIndex: _project!.clips.length,
      timelineStartMs: _totalTimelineDurationMs(),
      addedAt: DateTime.now(),
    );
    _pushClipHistory();
    setState(() {
      _project = _project!.copyWith(
        clips: _normalizedClips([..._project!.clips, clip]),
        updatedAt: DateTime.now(),
      );
    });
    await _saveProject();
    _selectClip(clip);
    if (showSuccessMessage && mounted) {
      SnackbarHelper.showSuccess(context, type == 'video' ? 'Video added to timeline' : 'Image added to timeline');
    }
  }

  Future<void> _importVideo() async {
    if (_project == null) return;
    try {
      final pickedFile = await _picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(minutes: 30),
      );
      if (pickedFile == null) return;
      await _importMediaFile(filePath: pickedFile.path, type: 'video', fileName: pickedFile.name);
    } catch (_) {
      if (mounted) SnackbarHelper.showError(context, 'Failed to import video');
    }
  }

  Future<void> _importImage() async {
    if (_project == null) return;
    try {
      final pickedFile = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 3840,
        maxHeight: 2160,
      );
      if (pickedFile == null) return;
      await _importMediaFile(filePath: pickedFile.path, type: 'image', fileName: pickedFile.name);
    } catch (_) {
      if (mounted) SnackbarHelper.showError(context, 'Failed to import image');
    }
  }

  void _selectClip(ClipModel clip, {int? timelinePositionMs, bool centerTimeline = false}) {
    _timelinePlayheadMs = timelinePositionMs ?? _clipStartMs(clip);
    _cancelImagePlaybackTimer();

    final canReuseController =
        clip.type == 'video' &&
        _selectedClip?.type == 'video' &&
        _selectedClip?.filePath == clip.filePath &&
        _videoController != null &&
        _videoController!.value.isInitialized;

    if (!canReuseController) {
      _videoController?.pause();
      _videoController?.removeListener(_onVideoTick);
      _videoController?.dispose();
      _videoController = null;
      _videoControllerInitFuture = null;
    } else {
      _videoController?.pause();
    }
    _advancingClip = false;

    setState(() {
      _selectedClip = clip;
      _isPlaying = false;
      _keyColor = _parseHexColor(clip.keyColor);
      _keyTolerance = clip.keyTolerance;
      _selectedTransition = _currentTransitionValue(selectedClip: clip, playheadMs: _timelinePlayheadMs);
    });

    if (centerTimeline) _centerTimelineOnPlayhead(_timelinePlayheadMs);
    if (clip.type != 'video') return;

    final localMs = (_timelinePlayheadMs - _clipStartMs(clip)).clamp(0, clip.effectiveDurationMs).toInt();
    if (canReuseController) {
      _videoController!.seekTo(Duration(milliseconds: clip.trimStartMs + localMs));
      if (mounted) setState(() {});
      return;
    }

    final file = File(clip.filePath);
    if (!file.existsSync()) return;

    final generation = ++_videoSelectionGeneration;
    final controller = VideoPlayerController.file(file);
    _videoController = controller;
    _videoControllerInitFuture = controller.initialize().then<void>((_) async {
      if (!mounted || _videoController != controller || generation != _videoSelectionGeneration) {
        controller.dispose();
        return;
      }
      controller.addListener(_onVideoTick);
      await controller.seekTo(Duration(milliseconds: clip.trimStartMs + localMs));
      if (!mounted || _videoController != controller) return;
      setState(() {});
    }).catchError((_) {
      if (_videoController == controller) {
        _videoController = null;
        _videoControllerInitFuture = null;
      }
      if (mounted) SnackbarHelper.showError(context, 'Unable to preview this video');
    });
  }

  void _onTimelineScrolled() {
    if (!mounted || _timelineGestureLock || _isProgrammaticTimelineScroll) return;
    if (_isPlaying) _stopPlayback();
    if (!_timelineScrollController.hasClients || _orderedClips.isEmpty) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastTimelineScrollSyncMs < 32) return;
    _lastTimelineScrollSyncMs = nowMs;

    _syncAuxTimelineOffset(_timelineScrollController.offset);
    final timelineMs = _timelinePositionFromContentX(_timelineScrollController.offset);
    _syncPreviewToTimeline(timelineMs, centerTimeline: false);
  }

  void _syncPreviewToTimeline(int timelineMs, {bool centerTimeline = false}) {
    final total = _totalTimelineDurationMs();
    final clamped = timelineMs.clamp(0, total).toInt();
    final clip = _clipAtTimelineMs(clamped);
    if (clip == null) {
      setState(() {
        _timelinePlayheadMs = clamped;
        _selectedTransition = 'none';
      });
      return;
    }

    final localMs = (clamped - _clipStartMs(clip)).clamp(0, clip.effectiveDurationMs).toInt();
    final sameClip = _selectedClip?.id == clip.id;

    if (!sameClip) {
      _selectClip(clip, timelinePositionMs: clamped, centerTimeline: false);
    } else {
      setState(() {
        _timelinePlayheadMs = clamped;
        _selectedTransition = _currentTransitionValue(selectedClip: clip, playheadMs: clamped);
      });
    }

    if (clip.type == 'video' && _videoController?.value.isInitialized == true) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs - _lastTimelinePreviewSeekMs > 42) {
        _lastTimelinePreviewSeekMs = nowMs;
        _videoController!.seekTo(Duration(milliseconds: clip.trimStartMs + localMs));
      }
    }

    if (centerTimeline) _centerTimelineOnPlayhead(clamped);
  }

  void _onVideoTick() {
    if (!mounted || _videoController == null) return;
    final value = _videoController!.value;
    if (value.isInitialized) {
      if (_selectedClip != null) {
        final localMs = (value.position.inMilliseconds - _selectedClip!.trimStartMs)
            .clamp(0, _selectedClip!.effectiveDurationMs)
            .toInt();
        _timelinePlayheadMs = _clipStartMs(_selectedClip!) + localMs;
      }
      final clipEndMs = _selectedClip == null
          ? value.duration.inMilliseconds
          : _selectedClip!.durationMs - _selectedClip!.trimEndMs;
      final nearEnd = value.duration.inMilliseconds > 0 &&
          value.position.inMilliseconds >= clipEndMs - 180;
      if (value.isPlaying && nearEnd && !_advancingClip) {
        _advancingClip = true;
        _playNextClip();
        return;
      }
      _syncTimelineWhilePlaying();
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastVideoUiTickMs > 80) {
      _lastVideoUiTickMs = nowMs;
      setState(() {});
    }
  }

  Future<void> _playNextClip({bool autoContinue = true}) async {
    final clips = _orderedClips;
    final selected = _selectedClip;
    if (selected == null) return;
    final index = clips.indexWhere((clip) => clip.id == selected.id);
    if (index >= 0 && index < clips.length - 1) {
      final next = clips[index + 1];
      _selectClip(next, timelinePositionMs: _clipStartMs(next), centerTimeline: true);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (autoContinue) {
        await _startTimelinePlayback(restartIfAtEnd: false);
      } else if (mounted) {
        setState(() => _isPlaying = false);
      }
    } else {
      _stopPlayback();
      if (_selectedClip?.type == 'video' && _videoController?.value.isInitialized == true) {
        final clip = _selectedClip!;
        await _videoController!.seekTo(Duration(milliseconds: clip.trimStartMs));
        if (mounted) setState(() => _timelinePlayheadMs = _clipStartMs(clip));
      }
    }
    _advancingClip = false;
  }

  void _togglePlayPause() {
    if (_selectedClip == null) return;
    if (_isPlaying) {
      _stopPlayback();
      return;
    }
    _startTimelinePlayback(restartIfAtEnd: true);
  }

  Future<void> _splitClip() async {
    if (_selectedClip == null) {
      SnackbarHelper.showInfo(context, 'Select a clip to split');
      return;
    }
    final selected = _selectedClip!;
    final clipStart = _clipStartMs(selected);
    final localPlayheadMs = (_timelinePlayheadMs - clipStart).clamp(0, selected.effectiveDurationMs).toInt();
    final splitSourceMs = (_snapTimeline ? _snapMs(localPlayheadMs.toDouble()).round() : localPlayheadMs) + selected.trimStartMs;

    if (splitSourceMs <= selected.trimStartMs + 120 ||
        splitSourceMs >= selected.durationMs - selected.trimEndMs - 120) {
      SnackbarHelper.showInfo(context, 'Move playhead inside the clip before splitting');
      return;
    }

    final first = selected.copyWith(
      id: const Uuid().v4(),
      trimEndMs: selected.durationMs - splitSourceMs,
      orderIndex: selected.orderIndex,
      timelineStartMs: selected.timelineStartMs,
      transition: 'none',
      addedAt: DateTime.now(),
    );
    final second = selected.copyWith(
      id: const Uuid().v4(),
      trimStartMs: splitSourceMs,
      orderIndex: selected.orderIndex + 1,
      timelineStartMs: selected.timelineStartMs + first.effectiveDurationMs,
      transition: selected.transition,
      transitionMs: selected.transitionMs,
      addedAt: DateTime.now(),
    );

    final newClips = <ClipModel>[];
    for (final clip in _orderedClips) {
      if (clip.id == selected.id) {
        newClips.add(first);
        newClips.add(second);
      } else {
        newClips.add(clip);
      }
    }

    _thumbnailFutures.remove(selected.id);
    await _applyClipOrder(newClips, selected: first);
    _seekTimelineToMs(first.timelineStartMs + first.effectiveDurationMs);
    if (mounted) SnackbarHelper.showSuccess(context, 'Clip split');
  }

  Future<void> _deleteClip() async {
    if (_selectedClip == null || _project == null) return;
    final newClips = _orderedClips.where((clip) => clip.id != _selectedClip!.id).toList();
    _videoController?.removeListener(_onVideoTick);
    _videoController?.dispose();
    _videoController = null;
    setState(() => _selectedClip = null);
    await _applyClipOrder(newClips);
    if (newClips.isNotEmpty) _selectClip(newClips.first);
    if (mounted) SnackbarHelper.showSuccess(context, 'Clip deleted');
  }

  Future<void> _duplicateClip() async {
    if (_selectedClip == null || _project == null) {
      SnackbarHelper.showInfo(context, 'Select a clip to duplicate');
      return;
    }
    final clips = List<ClipModel>.from(_orderedClips);
    final index = clips.indexWhere((clip) => clip.id == _selectedClip!.id);
    if (index < 0) return;
    final current = _selectedClip!;
    final duplicate = current.copyWith(
      id: const Uuid().v4(),
      orderIndex: index + 1,
      transition: current.transition,
      transitionMs: current.transitionMs,
      addedAt: DateTime.now(),
    );
    clips[index] = current.copyWith(transition: 'none');
    clips.insert(index + 1, duplicate);
    await _applyClipOrder(clips, selected: duplicate);
    _selectClip(duplicate);
    if (mounted) SnackbarHelper.showSuccess(context, 'Clip duplicated');
  }

  Future<void> _freezeFrame() async {
    if (_selectedClip == null || _selectedClip!.type != 'video') {
      SnackbarHelper.showInfo(context, 'Select a video clip to freeze');
      return;
    }
    try {
      final thumb = await _thumbnailPath(_selectedClip!);
      if (thumb == null) throw Exception('No frame thumbnail');
      final clips = List<ClipModel>.from(_orderedClips);
      final index = clips.indexWhere((clip) => clip.id == _selectedClip!.id);
      if (index < 0) return;
      final current = _selectedClip!;
      final freeze = ClipModel(
        id: const Uuid().v4(),
        filePath: thumb,
        type: 'image',
        durationMs: 1500,
        orderIndex: index + 1,
        transition: current.transition,
        transitionMs: current.transitionMs,
        addedAt: DateTime.now(),
      );
      clips[index] = current.copyWith(transition: 'none');
      clips.insert(index + 1, freeze);
      await _applyClipOrder(clips, selected: freeze);
      _selectClip(freeze);
      if (mounted) SnackbarHelper.showSuccess(context, 'Freeze frame added');
    } catch (_) {
      if (mounted) SnackbarHelper.showError(context, 'Failed to create freeze frame');
    }
  }

  Future<void> _moveSelectedClip(int direction) async {
    if (_selectedClip == null || _project == null) return;
    final clips = List<ClipModel>.from(_orderedClips);
    final index = clips.indexWhere((clip) => clip.id == _selectedClip!.id);
    final newIndex = index + direction;
    if (index < 0 || newIndex < 0 || newIndex >= clips.length) return;
    final item = clips.removeAt(index);
    clips.insert(newIndex, item);
    await _applyClipOrder(clips, selected: item);
  }

  Future<void> _applyClipOrder(
    List<ClipModel> clips, {
    ClipModel? selected,
    bool save = true,
    bool captureHistory = true,
  }) async {
    if (captureHistory) _pushClipHistory();

    final ordered = _normalizedClips(clips);
    setState(() {
      _project = _project!.copyWith(clips: ordered, updatedAt: DateTime.now());
      if (selected != null) {
        final selectedIndex = ordered.indexWhere((clip) => clip.id == selected.id);
        if (selectedIndex >= 0) _selectedClip = ordered[selectedIndex];
      }
    });
    if (save) await _saveProject();
  }

  Future<void> _undo() async {
    if (_undoStack.isEmpty) return;
    _redoStack.add(
      _ClipHistoryEntry(
        clips: List<ClipModel>.from(_orderedClips),
        selectedClipId: _selectedClip?.id,
        timelinePlayheadMs: _timelinePlayheadMs,
      ),
    );
    final previous = _undoStack.removeLast();
    await _restoreClipHistory(previous);
  }

  Future<void> _redo() async {
    if (_redoStack.isEmpty) return;
    _undoStack.add(
      _ClipHistoryEntry(
        clips: List<ClipModel>.from(_orderedClips),
        selectedClipId: _selectedClip?.id,
        timelinePlayheadMs: _timelinePlayheadMs,
      ),
    );
    final next = _redoStack.removeLast();
    await _restoreClipHistory(next);
  }

  void _showTrimPanel() {
    if (_selectedClip == null) {
      SnackbarHelper.showInfo(context, 'Select a clip, then drag its timeline edges to trim');
      return;
    }
    SnackbarHelper.showInfo(context, 'Trim directly on the timeline: drag the selected clip edge handles.');
  }

  void _trimClipEdge(ClipModel clip, bool leadingEdge, double deltaPixels) {
    if (_project == null || clip.type != 'video') return;
    final currentClip = _orderedClips.firstWhere((item) => item.id == clip.id, orElse: () => clip);
    final millisecondsPerPixel = 1000 / (18 * _timelineZoom);
    final rawDelta = deltaPixels * millisecondsPerPixel;
    final deltaMs = (_snapTimeline ? _snapMs(rawDelta) : rawDelta).round();
    const minimumDurationMs = 250;

    var newTrimStart = currentClip.trimStartMs;
    var newTrimEnd = currentClip.trimEndMs;
    if (leadingEdge) {
      final maxStart = math.max(0, currentClip.durationMs - currentClip.trimEndMs - minimumDurationMs);
      newTrimStart = (currentClip.trimStartMs + deltaMs).clamp(0, maxStart).toInt();
    } else {
      final maxEnd = math.max(0, currentClip.durationMs - currentClip.trimStartMs - minimumDurationMs);
      newTrimEnd = (currentClip.trimEndMs - deltaMs).clamp(0, maxEnd).toInt();
    }

    final updated = currentClip.copyWith(trimStartMs: newTrimStart, trimEndMs: newTrimEnd);
    final clips = _normalizedClips(
      _orderedClips.map((item) => item.id == updated.id ? updated : item),
    );
    final normalizedUpdated = clips.firstWhere((item) => item.id == updated.id);
    setState(() {
      _project = _project!.copyWith(clips: clips, updatedAt: DateTime.now());
      _selectedClip = normalizedUpdated;
      _timelinePlayheadMs = _clipStartMs(normalizedUpdated) + (leadingEdge ? 0 : normalizedUpdated.effectiveDurationMs);
    });

    if (_videoController != null && _videoController!.value.isInitialized && _selectedClip?.id == updated.id) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs - _lastTrimPreviewSeekMs > 45) {
        _lastTrimPreviewSeekMs = nowMs;
        final previewMs = leadingEdge
            ? normalizedUpdated.trimStartMs
            : normalizedUpdated.durationMs - normalizedUpdated.trimEndMs;
        _videoController!.seekTo(Duration(milliseconds: previewMs));
      }
    }
  }

  Future<void> _commitTimelineEdit() async {
    _timelineEditCaptured = false;
    await _saveProject();
  }

  Future<void> _updateSelectedClip(Map<String, dynamic> patch) async {
    if (_selectedClip == null || _project == null) return;
    var updated = _selectedClip!;
    if (patch.containsKey('filter')) updated = updated.copyWith(filter: patch['filter']?.toString() ?? 'none');
    if (patch.containsKey('effect')) updated = updated.copyWith(effect: patch['effect']?.toString() ?? 'none');
    if (patch.containsKey('effectIntensity')) {
      updated = updated.copyWith(effectIntensity: (patch['effectIntensity'] as num?)?.toDouble() ?? updated.effectIntensity);
    }
    if (patch.containsKey('transition')) {
      updated = updated.copyWith(transition: patch['transition']?.toString() ?? 'none');
    }
    if (patch.containsKey('keyColor')) {
      updated = updated.copyWith(keyColor: patch['keyColor']?.toString() ?? updated.keyColor);
    }
    if (patch.containsKey('keyTolerance')) {
      updated = updated.copyWith(keyTolerance: (patch['keyTolerance'] as num?)?.toDouble() ?? updated.keyTolerance);
    }
    if (patch.containsKey('brightness')) {
      updated = updated.copyWith(brightness: (patch['brightness'] as num?)?.toDouble() ?? updated.brightness);
    }
    if (patch.containsKey('contrast')) {
      updated = updated.copyWith(contrast: (patch['contrast'] as num?)?.toDouble() ?? updated.contrast);
    }
    if (patch.containsKey('saturation')) {
      updated = updated.copyWith(saturation: (patch['saturation'] as num?)?.toDouble() ?? updated.saturation);
    }
    if (patch.containsKey('speed')) {
      updated = updated.copyWith(speed: (patch['speed'] as num?)?.toDouble() ?? updated.speed);
    }
    final clips = _orderedClips.map((clip) => clip.id == updated.id ? updated : clip).toList();
    await _applyClipOrder(clips, selected: updated);
  }

  Future<void> _nudgeImageDuration(int deltaMs) async {
    if (_selectedClip == null || _selectedClip!.type != 'image') {
      SnackbarHelper.showInfo(context, 'Select an image clip to adjust duration');
      return;
    }
    final updatedDuration = (_selectedClip!.durationMs + deltaMs).clamp(1000, 30000).toInt();
    final updated = _selectedClip!.copyWith(durationMs: updatedDuration);
    final clips = _orderedClips.map((item) => item.id == updated.id ? updated : item).toList();
    await _applyClipOrder(clips, selected: updated);
  }

  void _showSpeedPanel() {
    if (_selectedClip == null) {
      SnackbarHelper.showInfo(context, 'Select a clip to adjust speed');
      return;
    }
    _showEditorSheet(
      title: 'Speed',
      subtitle: 'Adjust playback speed',
      builder: (ctx, setSheetState) => StatefulBuilder(
        builder: (context, setState) {
          final speed = _selectedClip!.speed;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Speed: ${speed.toStringAsFixed(2)}x',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
              ),
              Slider(
                value: speed,
                min: 0.5,
                max: 2.0,
                divisions: 15,
                onChanged: (value) async {
                  final updated = _selectedClip!.copyWith(speed: value);
                  final clips = _orderedClips.map((item) => item.id == updated.id ? updated : item).toList();
                  await _applyClipOrder(clips, selected: updated);
                  setState(() {});
                },
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                children: [
                  _speedChip('0.5x', 0.5),
                  _speedChip('0.75x', 0.75),
                  _speedChip('1.0x', 1.0),
                  _speedChip('1.25x', 1.25),
                  _speedChip('1.5x', 1.5),
                  _speedChip('2.0x', 2.0),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _speedChip(String label, double speed) {
    return ActionChip(
      label: Text(label),
      backgroundColor: Colors.white.withValues(alpha: 0.08),
      side: const BorderSide(color: Colors.white24),
      labelStyle: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700),
      onPressed: () async {
        final updated = _selectedClip!.copyWith(speed: speed);
        final clips = _orderedClips.map((item) => item.id == updated.id ? updated : item).toList();
        await _applyClipOrder(clips, selected: updated);
      },
    );
  }

  Future<void> _rotateClip() async {
    if (_selectedClip == null) {
      SnackbarHelper.showInfo(context, 'Select a clip to rotate');
      return;
    }
    SnackbarHelper.showInfo(context, 'Rotate transform coming in next update');
  }

  Future<void> _reverseClip() async {
    if (_selectedClip == null || _selectedClip!.type != 'video') {
      SnackbarHelper.showInfo(context, 'Select a video clip to reverse');
      return;
    }
    try {
      SnackbarHelper.showInfo(context, 'Reversing selected clip...');
      final reversedPath = await _editorService.reverseVideo(_selectedClip!.filePath);
      if (reversedPath == null) throw ExportException('Reverse did not produce a file.');
      final updated = _selectedClip!.copyWith(
        filePath: reversedPath,
        trimStartMs: 0,
        trimEndMs: 0,
      );
      final clips = _orderedClips.map((item) => item.id == updated.id ? updated : item).toList();
      _thumbnailFutures.remove(updated.id);
      await _applyClipOrder(clips, selected: updated);
      _selectClip(updated);
      if (mounted) SnackbarHelper.showSuccess(context, 'Clip reversed');
    } catch (error) {
      if (mounted) SnackbarHelper.showError(context, 'Reverse failed: $error');
    }
  }

  Future<void> _addAudioTrack() async {
    if (_project == null) return;
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.audio, allowMultiple: false);
      final picked = result?.files.single;
      if (picked == null || picked.path == null) return;
      final appDir = await getApplicationDocumentsDirectory();
      final savedFile = await File(picked.path!).copy('${appDir.path}/${const Uuid().v4()}_${picked.name}');
      final id = const Uuid().v4();
      final track = <String, dynamic>{
        'id': id,
        'path': savedFile.path,
        'name': picked.name,
        'startMs': _timelinePlayheadMs,
        'volume': 1.0,
        'fadeInMs': 0,
        'fadeOutMs': 0,
      };
      _selectedAudioId = id;
      await _saveAudioTracks([..._audioTracks, track]);
      if (mounted) SnackbarHelper.showSuccess(context, 'Audio added');
    } catch (error) {
      if (mounted) SnackbarHelper.showError(context, 'Failed to add audio: $error');
    }
  }

  Future<void> _updateSelectedAudioTrack(Map<String, dynamic> patch) async {
    final selected = _selectedAudioTrack;
    if (selected == null) return;
    final id = selected['id'];
    final tracks = _audioTracks.map((track) {
      if (track['id'] != id) return track;
      return {...track, ...patch};
    }).toList();
    await _saveAudioTracks(tracks);
  }

  Future<void> _deleteSelectedAudioTrack() async {
    final selected = _selectedAudioTrack;
    if (selected == null) return;
    final id = selected['id'];
    final tracks = _audioTracks.where((track) => track['id'] != id).toList();
    _selectedAudioId = tracks.isEmpty ? null : tracks.first['id']?.toString();
    await _saveAudioTracks(tracks);
  }

  Future<void> _addTextLayer() async {
    final id = const Uuid().v4();
    final layer = <String, dynamic>{
      'id': id,
      'text': 'Double tap to edit',
      'x': 0.5,
      'y': 0.5,
      'color': '#FFFFFF',
      'fontSize': 32.0,
      'scale': 1.0,
      'rotation': 0.0,
      'opacity': 1.0,
      'font': 'normal',
      'bgColor': '#000000',
      'bgOpacity': 0.0,
      'strokeColor': '#000000',
      'strokeWidth': 0.0,
      'shadowColor': '#000000',
      'shadowBlur': 4.0,
      'preset': 'clean',
      'startMs': _timelinePlayheadMs,
      'durationMs': 5000,
    };
    final layers = [..._textLayers, layer];
    _selectedTextId = id;
    await _saveTextLayers(layers);
  }

  Future<void> _updateSelectedTextLayer(Map<String, dynamic> patch) async {
    final id = _selectedTextId;
    if (id == null) return;
    await _setTextLayerPatch(id, patch);
  }

  Future<void> _deleteSelectedTextLayer() async {
    final id = _selectedTextId;
    if (id == null) return;
    await _deleteTextLayerById(id);
  }

  Future<void> _setTextLayerPatch(String id, Map<String, dynamic> patch, {bool save = true}) async {
    if (_project == null) return;
    final layers = _textLayers.map((layer) {
      if (layer['id'] != id) return layer;
      return {...layer, ...patch};
    }).toList();
    final settings = Map<String, dynamic>.from(_project!.exportSettings);
    settings['textLayers'] = layers;
    setState(() => _project = _project!.copyWith(exportSettings: settings, updatedAt: DateTime.now()));
    if (save) {
      await _saveProject();
    } else {
      _scheduleAutosave();
    }
  }

  Future<void> _deleteTextLayerById(String id) async {
    final layers = _textLayers.where((layer) => layer['id'] != id).toList();
    setState(() {
      if (_selectedTextId == id) _selectedTextId = null;
    });
    await _saveTextLayers(layers);
  }

  Future<void> _duplicateTextLayer(String id) async {
    final source = _textLayers.firstWhere((item) => item['id'] == id, orElse: () => const <String, dynamic>{});
    if (source.isEmpty) return;
    final copy = Map<String, dynamic>.from(source)
      ..['id'] = const Uuid().v4()
      ..['x'] = (((source['x'] as num?)?.toDouble() ?? 0.5) + 0.06).clamp(0.0, 1.0)
      ..['y'] = (((source['y'] as num?)?.toDouble() ?? 0.5) + 0.06).clamp(0.0, 1.0);
    setState(() => _selectedTextId = copy['id']?.toString());
    await _saveTextLayers([..._textLayers, copy]);
  }

  Future<void> _showInlineTextEditor(String id) async {
    final layer = _textLayers.firstWhere((item) => item['id'] == id, orElse: () => const <String, dynamic>{});
    if (layer.isEmpty || !mounted) return;
    final controller = TextEditingController(text: layer['text']?.toString() ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit text'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: null,
          decoration: const InputDecoration(hintText: 'Enter text'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (result != null) await _setTextLayerPatch(id, {'text': result});
  }

  Future<void> _exportProject(String resolution, {int fps = 30}) async {
    if (_project == null || _project!.clips.isEmpty) {
      SnackbarHelper.showError(context, 'Add clips before exporting');
      return;
    }
    setState(() {
      _isExporting = true;
      _exportProgress = 0;
    });
    try {
      final result = await _editorService.exportProject(
        clips: _orderedClips,
        textLayers: _textLayers,
        audioTracks: _audioTracks,
        pipLayers: _pipLayers,
        resolution: resolution,
        fps: fps,
        onProgress: (p) {
          if (mounted) setState(() => _exportProgress = p * 0.85);
        },
      );
      if (result == null) throw ExportException('FFmpeg did not return an export path.');
      final outputFile = File(result);
      if (!await outputFile.exists() || await outputFile.length() <= 0) {
        throw ExportException('Export file was not created or is empty: $result');
      }
      if (mounted) setState(() => _exportProgress = 0.9);
      final galleryResult = await _galleryExportService.saveVideoToGallery(result);
      if (!mounted) return;
      setState(() => _exportProgress = 1);
      SnackbarHelper.showSuccess(
        context,
        'Saved to Gallery • ${galleryResult.path}\n${(galleryResult.bytes / (1024 * 1024)).toStringAsFixed(1)} MB',
      );
    } catch (error) {
      if (mounted) SnackbarHelper.showError(context, 'Export failed: $error');
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
          _exportProgress = 0;
        });
      }
    }
  }

  void _showExportPanel() {
    _showEditorSheet(
      title: 'Export',
      subtitle: 'H.264 MP4 saved to Gallery / Movies / IND Editor',
      builder: (ctx, _) => Column(mainAxisSize: MainAxisSize.min, children: [
        _exportTile(ctx, '720p • 30fps', 'Fast export • smaller file', '720p', 30),
        const SizedBox(height: 10),
        _exportTile(ctx, '1080p • 30fps', 'Balanced quality', '1080p', 30),
        const SizedBox(height: 10),
        _exportTile(ctx, '1080p • 60fps', 'Smoother motion', '1080p', 60),
        const SizedBox(height: 10),
        _exportTile(ctx, '1080p • 120fps', 'Ultra smooth playback', '1080p', 120),
      ]),
    );
  }

  Widget _exportTile(BuildContext ctx, String title, String subtitle, String resolution, int fps) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        Navigator.pop(ctx);
        _exportProject(resolution, fps: fps);
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(children: [
          const Icon(Icons.high_quality_rounded, color: _accent),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          ])),
          const Icon(Icons.chevron_right_rounded, color: Colors.white54),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: _bg,
        body: LoadingStateView(message: 'Loading editor...'),
      );
    }
    if (_project == null) {
      return Scaffold(
        backgroundColor: _bg,
        body: ErrorStateView(
          title: 'Project not found',
          message: 'This project may have been deleted or failed to load.',
          onRetry: _loadProject,
        ),
      );
    }

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          _topBar(),
          if (_isExporting) _exportProgressBar(),
          Expanded(flex: 42, child: _previewSection()),
          _transportSection(),
          Expanded(flex: 34, child: _timelineSection()),
          _toolPanel(),
          _mainToolBar(),
        ]),
      ),
    );
  }

  Widget _topBar() {
    return Container(
      height: 64,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
      child: Row(children: [
        _roundIcon(Icons.close_rounded, () => Navigator.pop(context, true)),
        const SizedBox(width: 10),
        _roundIcon(Icons.undo_rounded, () { _undo(); }),
        const SizedBox(width: 8),
        _roundIcon(Icons.redo_rounded, () { _redo(); }),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white10),
          ),
          child: Text(_project!.title, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900)),
        ),
        const Spacer(),
        _roundIcon(Icons.fullscreen_rounded, () {}),
        const SizedBox(width: 8),
        _roundIcon(Icons.save_rounded, () => _saveProject(showMessage: true)),
        const SizedBox(width: 10),
        _exportButton(),
      ]),
    );
  }

  Widget _roundIcon(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white10),
        ),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }

  Widget _exportButton() {
    return InkWell(
      onTap: _showExportPanel,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [_accent, _accent2]),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: _accent.withValues(alpha: 0.28), blurRadius: 18)],
        ),
        child: const Row(children: [
          Icon(Icons.upload_rounded, color: Colors.white, size: 17),
          SizedBox(width: 6),
          Text('Export', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
        ]),
      ),
    );
  }

  Widget _exportProgressBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Column(children: [
        Row(children: [
          const Text('Exporting', style: TextStyle(color: Colors.white70, fontSize: 12)),
          const Spacer(),
          Text('${(_exportProgress * 100).clamp(0, 100).round()}%', style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ]),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            minHeight: 5,
            value: _exportProgress > 0 ? _exportProgress : null,
            backgroundColor: Colors.white12,
            valueColor: const AlwaysStoppedAnimation<Color>(_accent),
          ),
        ),
      ]),
    );
  }

  Widget _previewSection() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
      child: Center(
        child: AspectRatio(
          aspectRatio: _aspectRatioFromString(_canvasRatio),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: DecoratedBox(
              decoration: const BoxDecoration(color: Colors.black),
              child: LayoutBuilder(builder: (context, constraints) => Stack(children: [
                Positioned.fill(child: _previewCompositeContent()),
                ..._pipLayers.map((layer) => _previewPipLayer(layer, Size(constraints.maxWidth, constraints.maxHeight))),
                ..._textLayers.map((layer) => _previewTextLayer(layer, Size(constraints.maxWidth, constraints.maxHeight))),
                if (_cropMode) _cropOverlay(Size(constraints.maxWidth, constraints.maxHeight)),
                Center(child: _playOverlay()),
              ])),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cropOverlay(Size size) {
    return Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        border: Border.all(color: _accent, width: 2),
        color: Colors.black.withValues(alpha: 0.2),
      ),
      child: Center(
        child: Text(
          'Crop mode active',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontWeight: FontWeight.w800),
        ),
      ),
    );
  }

  Widget _previewCompositeContent() {
    final transition = _transitionPreviewState;
    if (transition != null) {
      return _transitionPreviewContent(transition);
    }
    return _processedPreviewContent();
  }

  Widget _transitionPreviewContent(_TransitionPreviewState preview) {
    final selectedWidget = RepaintBoundary(
      child: _processedPreviewContent(
        clipOverride: preview.selectedClip,
        controllerOverride: _videoController,
        showLoading: true,
      ),
    );

    return FutureBuilder<String?>(
      future: _transitionPreviewImagePath(preview.otherClip, preview.otherSourceMs),
      builder: (context, snapshot) {
        final otherPath = snapshot.data;
        final otherWidget = RepaintBoundary(
          child: _previewTransitionStill(preview.otherClip, otherPath),
        );
        final bottomChild = preview.selectedClipOnTop ? otherWidget : selectedWidget;
        final topChild = preview.selectedClipOnTop ? selectedWidget : otherWidget;

        return Stack(children: [
          Positioned.fill(child: bottomChild),
          Positioned.fill(
            child: IgnorePointer(
              child: _transitionPreviewLayer(
                transition: preview.transition,
                progress: Curves.easeInOut.transform(preview.progress.clamp(0.0, 1.0).toDouble()),
                child: topChild,
              ),
            ),
          ),
        ]);
      },
    );
  }

  Widget _previewTransitionStill(ClipModel clip, String? path) {
    if (clip.type == 'image') {
      return Image.file(File(clip.filePath), fit: BoxFit.contain);
    }
    if (path != null && File(path).existsSync()) {
      return Image.file(File(path), fit: BoxFit.contain);
    }
    return _processedPreviewContent(clipOverride: clip, showLoading: false);
  }

  String _transitionPreviewKind(String transition) {
    switch (transition) {
      case 'signal_glitch_2':
      case 'shred_glitch':
        return 'glitch';
      case 'soda_spin':
      case 'spin':
      case 'vignette_circle':
        return 'spin';
      case 'stretch_blur':
      case 'blur_swipe':
        return 'blur_swipe';
      case 'swoosh_left':
      case 'slide':
        return 'slide';
      case 'tremble_zoom':
      case 'shaky_inhale':
      case 'zoom':
      case 'thunderous_impact':
        return 'zoom';
      case 'matte_snapshots':
      case 'white_fade':
      case 'burned_portal':
      case 'blink':
        return 'flash';
      case 'comic_cut':
      case 'wipe':
        return 'wipe';
      case 'flip':
        return 'flip';
      case 'dissolve':
        return 'dissolve';
      case 'fade':
      case 'none':
      default:
        return 'fade';
    }
  }

  Widget _transitionPreviewLayer({
    required String transition,
    required double progress,
    required Widget child,
  }) {
    final clampedProgress = progress.clamp(0.0, 1.0).toDouble();
    switch (_transitionPreviewKind(transition)) {
      case 'slide':
        return LayoutBuilder(
          builder: (context, constraints) => Transform.translate(
            offset: Offset((1 - clampedProgress) * constraints.maxWidth, 0),
            child: child,
          ),
        );
      case 'wipe':
        return Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: clampedProgress,
            child: ClipRect(child: child),
          ),
        );
      case 'zoom':
        return Transform.scale(
          scale: 1.16 - (0.16 * clampedProgress),
          child: Opacity(opacity: 0.18 + (0.82 * clampedProgress), child: child),
        );
      case 'spin':
        return Transform.rotate(
          angle: (1 - clampedProgress) * math.pi * 0.55,
          child: Transform.scale(
            scale: 0.92 + (0.08 * clampedProgress),
            child: Opacity(opacity: 0.18 + (0.82 * clampedProgress), child: child),
          ),
        );
      case 'flip':
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()..setEntry(3, 2, 0.0015)..rotateY((1 - clampedProgress) * (math.pi / 2)),
          child: Opacity(opacity: 0.1 + (0.9 * clampedProgress), child: child),
        );
      case 'blur_swipe':
        return LayoutBuilder(
          builder: (context, constraints) => Transform.translate(
            offset: Offset((1 - clampedProgress) * constraints.maxWidth * 0.65, 0),
            child: ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 10 * (1 - clampedProgress), sigmaY: 2), child: Opacity(opacity: 0.22 + (0.78 * clampedProgress), child: child)),
          ),
        );
      case 'glitch':
        final shift = 8 * (1 - clampedProgress);
        return Opacity(
          opacity: 0.2 + (0.8 * clampedProgress),
          child: Stack(children: [
            Positioned(left: shift, child: child),
            Positioned(left: -shift, child: Opacity(opacity: 0.55, child: child)),
          ]),
        );
      case 'flash':
        return ColorFiltered(
          colorFilter: ColorFilter.mode(Colors.white.withValues(alpha: (1 - clampedProgress) * 0.35), BlendMode.screen),
          child: Opacity(opacity: clampedProgress, child: child),
        );
      case 'dissolve':
        return Opacity(opacity: 0.08 + (0.92 * clampedProgress), child: child);
      case 'fade':
      default:
        return Opacity(opacity: clampedProgress, child: child);
    }
  }

  Widget _processedPreviewContent({
    ClipModel? clipOverride,
    VideoPlayerController? controllerOverride,
    bool showLoading = true,
  }) {
    final clip = clipOverride ?? _selectedClip;
    Widget child = _previewMediaForClip(
      clip,
      controller: controllerOverride ?? (clip == _selectedClip ? _videoController : null),
      showLoading: showLoading,
    );
    if (clip == null) return child;

    switch (clip.filter) {
      case 'mono':
        child = ColorFiltered(colorFilter: const ColorFilter.mode(Colors.grey, BlendMode.saturation), child: child);
        break;
      case 'warm':
        child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.orange.withValues(alpha: 0.18), BlendMode.softLight), child: child);
        break;
      case 'cool':
        child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.blue.withValues(alpha: 0.18), BlendMode.softLight), child: child);
        break;
      case 'vivid':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          1.18, 0, 0, 0, 0,
          0, 1.18, 0, 0, 0,
          0, 0, 1.18, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        break;
      case 'noir':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          0.299, 0.587, 0.114, 0, 0,
          0.299, 0.587, 0.114, 0, 0,
          0.299, 0.587, 0.114, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          1.3, 0, 0, 0, 0,
          0, 1.3, 0, 0, 0,
          0, 0, 1.3, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        break;
      case 'chrome':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          1.35, -0.1, -0.1, 0, 0,
          -0.1, 1.35, -0.1, 0, 0,
          -0.1, -0.1, 1.35, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        break;
      case 'fade':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          0.85, 0.05, 0.05, 0, 0,
          0.05, 0.85, 0.05, 0, 0,
          0.05, 0.05, 0.85, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        break;
      case 'drama':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          1.25, 0, 0, 0, -30,
          0, 1.25, 0, 0, -30,
          0, 0, 1.25, 0, -30,
          0, 0, 0, 1, 0,
        ]), child: child);
        break;
      case 'vintage':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          0.9, 0.1, 0.05, 0, 0,
          0.05, 0.9, 0.05, 0, 0,
          0.05, 0.1, 0.8, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.brown.withValues(alpha: 0.12), BlendMode.softLight), child: child);
        break;
      case 'sunset':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          1.25, 0.15, 0.05, 0, 0,
          0.1, 1.05, 0.05, 0, 0,
          0.05, 0.1, 0.85, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.orange.withValues(alpha: 0.15), BlendMode.softLight), child: child);
        break;
      case 'night':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          0.6, 0.05, 0.15, 0, 0,
          0.05, 0.55, 0.25, 0, 0,
          0.1, 0.2, 0.7, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.blue.withValues(alpha: 0.18), BlendMode.multiply), child: child);
        break;
      case 'comic':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          1.6, -0.2, -0.2, 0, 0,
          -0.2, 1.6, -0.2, 0, 0,
          -0.2, -0.2, 1.6, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        break;
      case 'dream':
        child = ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[
          1.1, 0.05, 0.05, 0, 0,
          0.05, 1.1, 0.05, 0, 0,
          0.05, 0.05, 1.2, 0, 0,
          0, 0, 0, 1, 0,
        ]), child: child);
        child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.pink.withValues(alpha: 0.08), BlendMode.screen), child: child);
        break;
    }

    if (clip.effect == 'blur') {
      final sigma = 1 + clip.effectIntensity * 8;
      child = ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: child);
    } else if (clip.effect == 'cinematic') {
      child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.amber.withValues(alpha: 0.12), BlendMode.softLight), child: child);
    } else if (clip.effect == 'glow') {
      child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.white.withValues(alpha: 0.08 + clip.effectIntensity * 0.12), BlendMode.screen), child: child);
    } else if (clip.effect == 'zoom') {
      final scale = 1.0 + clip.effectIntensity * 0.25;
      child = Transform.scale(scale: scale, alignment: Alignment.center, child: child);
    } else if (clip.effect == 'mirror') {
      child = Transform.scale(scaleX: -1.0, alignment: Alignment.center, child: child);
    } else if (clip.effect == 'shake') {
      final offset = math.sin(clip.effectIntensity * math.pi * 2) * 4;
      child = Transform.translate(offset: Offset(offset, 0), child: child);
    } else if (clip.effect == 'glitch') {
      final shift = clip.effectIntensity * 8;
      child = Stack(children: [
        Positioned(left: shift, child: ColorFiltered(colorFilter: const ColorFilter.matrix([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0]), child: child)),
        Positioned(left: -shift, child: ColorFiltered(colorFilter: const ColorFilter.matrix([0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0]), child: child)),
      ]);
    } else if (clip.effect == 'vignette') {
      child = Stack(children: [
        child,
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [Colors.transparent, Colors.black.withValues(alpha: 0.5 + clip.effectIntensity * 0.4)],
                stops: const [0.6, 1.0],
              ),
            ),
          ),
        ),
      ]);
    } else if (clip.effect == 'spotlight') {
      child = Stack(children: [
        child,
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [Colors.white.withValues(alpha: 0.15 * clip.effectIntensity), Colors.transparent],
                stops: const [0.0, 0.7],
              ),
            ),
          ),
        ),
      ]);
    } else if (clip.effect == 'pixelate') {
      final sigma = 2 + clip.effectIntensity * 6;
      child = ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal), child: child);
    } else if (clip.effect == 'vhs') {
      child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.purple.withValues(alpha: 0.08 + clip.effectIntensity * 0.08), BlendMode.softLight), child: child);
      child = ColorFiltered(colorFilter: ColorFilter.mode(Colors.white.withValues(alpha: 0.04 + clip.effectIntensity * 0.06), BlendMode.screen), child: child);
      child = Stack(children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: 0.06 + clip.effectIntensity * 0.10,
              child: Column(
                children: List.generate(26, (_) => Expanded(child: Container(color: Colors.black.withValues(alpha: 0.05)))),
              ),
            ),
          ),
        ),
      ]);
    } else if (clip.effect == 'chromatic') {
      final shift = 2 + clip.effectIntensity * 6;
      child = Stack(children: [
        Positioned(left: shift, child: ColorFiltered(colorFilter: const ColorFilter.matrix([1, 0, 0, 0, 0, 0, 0.15, 0, 0, 0, 0, 0.15, 0, 0, 0, 0, 0, 0, 1, 0]), child: child)),
        Positioned(left: -shift, child: ColorFiltered(colorFilter: const ColorFilter.matrix([0.15, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0.15, 0, 1, 0, 0, 0, 0, 0, 1, 0]), child: child)),
      ]);
    } else if (clip.effect == 'chromakey') {
      child = ColorFiltered(
        colorFilter: _chromaKeyFilter(_parseHexColor(clip.keyColor), clip.keyTolerance),
        child: child,
      );
    }
    return child;
  }

  bool _isPipLayerVisible(Map<String, dynamic> layer) {
    final startMs = (layer['startMs'] as num?)?.toInt() ?? 0;
    final durationMs = (layer['durationMs'] as num?)?.toInt() ?? 0;
    return _timelinePlayheadMs >= startMs && _timelinePlayheadMs <= startMs + durationMs;
  }

  Widget _previewPipLayer(Map<String, dynamic> layer, Size previewSize) {
    final id = layer['id']?.toString() ?? '';
    final path = layer['path']?.toString() ?? '';
    if (id.isEmpty || path.isEmpty || !_isPipLayerVisible(layer)) return const SizedBox.shrink();

    final x = ((layer['x'] as num?)?.toDouble() ?? 0.78).clamp(0.0, 1.0);
    final y = ((layer['y'] as num?)?.toDouble() ?? 0.24).clamp(0.0, 1.0);
    final scale = ((layer['scale'] as num?)?.toDouble() ?? 0.34).clamp(0.15, 0.75);
    final opacity = ((layer['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.2, 1.0);
    final selected = _selectedPipId == id && _activeTool == 'PIP';
    final width = (previewSize.width * scale).clamp(78.0, previewSize.width * 0.78);
    final height = width * 1.15;

    return Positioned(
      left: x * previewSize.width - width / 2,
      top: y * previewSize.height - height / 2,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => setState(() {
          _selectedPipId = id;
          _activeTool = 'PIP';
        }),
        onScaleStart: (_) {
          setState(() {
            _selectedPipId = id;
            _activeTool = 'PIP';
          });
          _pipGestureStartScale = scale;
        },
        onScaleUpdate: (details) {
          final nextX = (x + details.focalPointDelta.dx / previewSize.width).clamp(0.0, 1.0);
          final nextY = (y + details.focalPointDelta.dy / previewSize.height).clamp(0.0, 1.0);
          final nextScale = (_pipGestureStartScale * details.scale).clamp(0.15, 0.75);
          _setPipLayerPatch(id, {'x': nextX, 'y': nextY, 'scale': nextScale}, save: false);
        },
        onScaleEnd: (_) => _saveProject(),
        child: SizedBox(
          width: width,
          height: height + (selected ? 34 : 0),
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              top: selected ? 34 : 0,
              left: 0,
              right: 0,
              bottom: 0,
              child: Opacity(
                opacity: opacity,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: selected ? _accent : Colors.white24, width: selected ? 2 : 1),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 12)],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _pipPreviewMedia(path, layer['type']?.toString() ?? 'video'),
                ),
              ),
            ),
            if (selected)
              Positioned(top: 0, left: 0, right: 0, child: _pipOverlayControls(id)),
          ]),
        ),
      ),
    );
  }

  Widget _pipPreviewMedia(String path, String type) {
    if (!File(path).existsSync()) {
      return Container(color: Colors.white10);
    }
    if (type == 'image') {
      return Image.file(File(path), fit: BoxFit.cover);
    }
    return FutureBuilder<String?>(
      future: _thumbnailPath(ClipModel(
        id: 'pip-preview-${path.hashCode}',
        filePath: path,
        type: 'video',
        durationMs: 1000,
        orderIndex: 0,
        addedAt: DateTime.now(),
      )),
      builder: (context, snapshot) {
        final thumb = snapshot.data;
        if (thumb != null && File(thumb).existsSync()) {
          return Image.file(File(thumb), fit: BoxFit.cover);
        }
        return Container(color: Colors.white10, child: const Center(child: Icon(Icons.picture_in_picture_alt_rounded, color: Colors.white38)));
      },
    );
  }

  Widget _pipOverlayControls(String id) {
    return Center(
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(999), border: Border.all(color: Colors.white24)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _textOverlayButton(Icons.copy_rounded, _duplicateSelectedPipLayer),
          _textOverlayButton(Icons.delete_rounded, _deleteSelectedPipLayer, danger: true),
        ]),
      ),
    );
  }

  Widget _previewTextLayer(Map<String, dynamic> layer, Size previewSize) {
    final id = layer['id']?.toString() ?? '';
    final text = layer['text']?.toString() ?? '';
    if (id.isEmpty || text.isEmpty) return const SizedBox.shrink();

    final x = ((layer['x'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0);
    final y = ((layer['y'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0);
    final color = _parseHexColor(layer['color']?.toString() ?? '#FFFFFF');
    final bgColor = _parseHexColor(layer['bgColor']?.toString() ?? '#000000');
    final bgOpacity = ((layer['bgOpacity'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0);
    final strokeColor = _parseHexColor(layer['strokeColor']?.toString() ?? '#000000');
    final strokeWidth = ((layer['strokeWidth'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 4.0);
    final shadowColor = _parseHexColor(layer['shadowColor']?.toString() ?? '#000000');
    final shadowBlur = ((layer['shadowBlur'] as num?)?.toDouble() ?? 4.0).clamp(0.0, 16.0);
    final font = layer['font']?.toString() ?? 'normal';
    final baseFontSize = ((layer['fontSize'] as num?)?.toDouble() ?? 32).clamp(12.0, 96.0);
    final scale = ((layer['scale'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 5.0);
    final rotation = ((layer['rotation'] as num?)?.toDouble() ?? 0.0);
    final opacity = ((layer['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0);
    final selected = _selectedTextId == id && _activeTool == 'Text';
    final boxWidth = (text.length * baseFontSize * scale * 0.68).clamp(100.0, previewSize.width * 0.94);
    final boxHeight = (baseFontSize * scale * 1.7).clamp(48.0, previewSize.height * 0.48);
    final controlsPad = selected ? 38.0 : 0.0;

    return Positioned(
      left: x * previewSize.width - boxWidth / 2,
      top: y * previewSize.height - boxHeight / 2 - controlsPad,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => _selectTextLayer(layer),
        onScaleStart: (_) {
          _selectTextLayer(layer);
          _textGestureStartScale = scale;
          _textGestureStartRotation = rotation;
        },
        onScaleUpdate: (details) {
          final nextX = (x + details.focalPointDelta.dx / previewSize.width).clamp(0.0, 1.0);
          final nextY = (y + details.focalPointDelta.dy / previewSize.height).clamp(0.0, 1.0);
          final patch = <String, dynamic>{'x': nextX, 'y': nextY};
          if (details.pointerCount > 1) {
            patch['scale'] = (_textGestureStartScale * details.scale).clamp(0.25, 5.0);
            patch['rotation'] = _textGestureStartRotation + details.rotation;
          }
          _setTextLayerPatch(id, patch, save: false);
        },
        onScaleEnd: (_) => _saveProject(),
        child: Transform.rotate(
          angle: rotation,
          child: SizedBox(
            width: boxWidth,
            height: boxHeight + controlsPad,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned(
                left: 0,
                right: 0,
                top: controlsPad,
                height: boxHeight,
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: selected ? _accent : strokeColor.withValues(alpha: strokeWidth > 0 ? 0.85 : 0.0),
                      width: selected ? 1.4 : strokeWidth,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    color: bgColor.withValues(alpha: bgOpacity),
                    boxShadow: [
                      if (shadowBlur > 0)
                        BoxShadow(
                          color: shadowColor.withValues(alpha: 0.42),
                          blurRadius: shadowBlur,
                          offset: const Offset(0, 3),
                        ),
                    ],
                  ),
                  child: Opacity(
                    opacity: opacity,
                    child: Text(
                      text,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.visible,
                      style: TextStyle(
                        color: color,
                        fontSize: baseFontSize * scale,
                        fontWeight: font == 'bold' ? FontWeight.w900 : FontWeight.w800,
                        fontStyle: font == 'italic' ? FontStyle.italic : FontStyle.normal,
                        fontFamily: font == 'mono' ? 'monospace' : null,
                        letterSpacing: font == 'mono' ? 0.4 : 0.1,
                        shadows: [
                          if (shadowBlur > 0)
                            Shadow(color: shadowColor.withValues(alpha: 0.85), blurRadius: shadowBlur),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (selected) ...[
                Positioned(top: 0, left: 0, right: 0, child: _textOverlayControls(id)),
                _textResizeHandle(id, Alignment.topLeft, controlsPad),
                _textResizeHandle(id, Alignment.topRight, controlsPad),
                _textResizeHandle(id, Alignment.bottomLeft, controlsPad),
                _textResizeHandle(id, Alignment.bottomRight, controlsPad),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  void _selectTextLayer(Map<String, dynamic> layer) {
    final color = _parseHexColor(layer['color']?.toString() ?? '#FFFFFF');
    setState(() {
      _selectedTextId = layer['id']?.toString();
      _activeTool = 'Text';
      _selectedColor = color;
      _hexColor = layer['color']?.toString() ?? '#FFFFFF';
      _panelValue = ((layer['fontSize'] as num?)?.toDouble() ?? 32).clamp(12.0, 96.0);
    });
  }

  Widget _textOverlayControls(String id) {
    return Center(
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(999), border: Border.all(color: Colors.white24)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _textOverlayButton(Icons.edit_rounded, () => _showInlineTextEditor(id)),
          _textOverlayButton(Icons.copy_rounded, () => _duplicateTextLayer(id)),
          _textOverlayButton(Icons.delete_rounded, () => _deleteTextLayerById(id), danger: true),
        ]),
      ),
    );
  }

  Widget _textOverlayButton(IconData icon, VoidCallback onTap, {bool danger = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Icon(icon, size: 15, color: danger ? Colors.redAccent : Colors.white),
      ),
    );
  }

  Widget _textResizeHandle(String id, Alignment alignment, double topOffset) {
    return Positioned(
      left: alignment.x < 0 ? -10 : null,
      right: alignment.x > 0 ? -10 : null,
      top: alignment.y < 0 ? topOffset - 10 : null,
      bottom: alignment.y > 0 ? -10 : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) {
          final layer = _textLayers.firstWhere((item) => item['id'] == id, orElse: () => const <String, dynamic>{});
          if (layer.isEmpty) return;
          final currentScale = ((layer['scale'] as num?)?.toDouble() ?? 1.0);
          final horizontalSign = alignment.x >= 0 ? 1 : -1;
          final verticalSign = alignment.y >= 0 ? 1 : -1;
          final delta = (details.delta.dx * horizontalSign + details.delta.dy * verticalSign) * 0.006;
          _setTextLayerPatch(id, {'scale': (currentScale + delta).clamp(0.25, 5.0)}, save: false);
        },
        onPanEnd: (_) => _saveProject(),
        child: Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(color: _accent, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
          ),
        ),
      ),
    );
  }

  Widget _previewMediaForClip(
    ClipModel? clip, {
    VideoPlayerController? controller,
    bool showLoading = true,
  }) {
    if (clip == null) {
      return const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.add_photo_alternate_outlined, color: Colors.white30, size: 54),
        SizedBox(height: 12),
        Text('Import media to start', style: TextStyle(color: Colors.white54)),
      ]));
    }
    if (!File(clip.filePath).existsSync()) {
      return const Center(child: Text('Media file missing', style: TextStyle(color: Colors.white54)));
    }
    if (clip.type == 'image') {
      return Image.file(File(clip.filePath), fit: BoxFit.contain);
    }
    if (controller != null && controller.value.isInitialized) {
      return FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      );
    }

    return FutureBuilder<String?>(
      future: _thumbnailPath(clip),
      builder: (context, snapshot) {
        final path = snapshot.data;
        if (path != null && File(path).existsSync()) {
          return Stack(
            children: [
              Positioned.fill(child: Image.file(File(path), fit: BoxFit.contain)),
              if (showLoading)
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.42),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        ),
                        SizedBox(width: 6),
                        Text('Loading preview', style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }
        return const Center(child: CircularProgressIndicator(color: _accent));
      },
    );
  }

  Widget _playOverlay() {
    return const SizedBox.shrink();
  }

  Widget _transportSection() {
    final clip = _selectedClip;
    final duration = clip == null ? Duration.zero : Duration(milliseconds: clip.effectiveDurationMs);
    final relativeMs = clip == null ? 0 : (_timelinePlayheadMs - _clipStartMs(clip)).clamp(0, clip.effectiveDurationMs).toInt();
    final position = Duration(milliseconds: relativeMs);
    final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1.0;
    final valueMs = relativeMs.toDouble().clamp(0.0, maxMs).toDouble();
    return Container(
      height: 70,
      margin: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(children: [
        _transportControl(Icons.skip_previous_rounded, clip == null ? null : () => _seekTimelineToMs(0), primary: false),
        const SizedBox(width: 8),
        _transportControl(_isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, clip == null ? null : _togglePlayPause, primary: true),
        const SizedBox(width: 8),
        _transportControl(Icons.skip_next_rounded, clip == null ? null : () => _seekTimelineToMs(_totalTimelineDurationMs()), primary: false),
        const SizedBox(width: 10),
        SizedBox(width: 64, child: Text(_fmt(position), style: const TextStyle(color: Colors.white60, fontWeight: FontWeight.w800))),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7)),
            child: Slider(
              value: valueMs,
              max: maxMs,
              onChanged: clip == null ? null : (value) => _seekTimelineToMs(_clipStartMs(clip) + value.round()),
            ),
          ),
        ),
        SizedBox(width: 64, child: Text(_fmt(duration), textAlign: TextAlign.end, style: const TextStyle(color: Colors.white38, fontWeight: FontWeight.w700))),
      ]),
    );
  }

  Widget _transportControl(IconData icon, VoidCallback? onTap, {bool primary = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: primary ? 38 : 32,
        height: primary ? 38 : 32,
        decoration: BoxDecoration(
          color: primary
              ? _accent.withValues(alpha: onTap == null ? 0.18 : 0.28)
              : Colors.white.withValues(alpha: onTap == null ? 0.03 : 0.07),
          shape: BoxShape.circle,
          border: Border.all(color: primary ? _accent.withValues(alpha: 0.5) : Colors.white10),
        ),
        child: Icon(icon, color: onTap == null ? Colors.white24 : Colors.white, size: primary ? 22 : 18),
      ),
    );
  }

  bool get _showTextLane => _activeTool == 'Text' && _textLayers.isNotEmpty;

  bool get _showPipLane => _activeTool == 'PIP' && _pipLayers.isNotEmpty;

  bool get _showAudioLane => _activeTool == 'Audio' && _audioTracks.isNotEmpty;

  bool get _hasAuxTimelineContent => _showTextLane || _showPipLane || _showAudioLane;

  Widget _timelineSection() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF070708),
        border: Border(top: BorderSide(color: _stroke), bottom: BorderSide(color: _stroke)),
      ),
      child: Column(children: [
        _timelineHeader(),
        SizedBox(height: 112, child: _timelineTrack()),
        if (_hasAuxTimelineContent) _auxTimelineLanes(),
      ]),
    );
  }

  Widget _timelineHeader() {
    final totalMs = _orderedClips.fold<int>(0, (sum, clip) => sum + clip.effectiveDurationMs);
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: _surface,
      child: Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [_accent, _accent2]),
            borderRadius: BorderRadius.circular(999),
          ),
          child: const Text('Clips', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(width: 10),
        Text(_fmt(Duration(milliseconds: totalMs)), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'Main timeline',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.white24, fontSize: 10, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 108,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6)),
            child: Slider(value: _timelineZoom, min: 0.7, max: 3, onChanged: (value) => setState(() => _timelineZoom = value)),
          ),
        ),
        InkWell(
          onTap: () => setState(() => _snapTimeline = !_snapTimeline),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: _snapTimeline ? _accent.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _snapTimeline ? _accent : Colors.white12),
            ),
            child: const Row(children: [
              Icon(Icons.check_rounded, color: Colors.white, size: 15),
              SizedBox(width: 4),
              Text('Snap', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
      ]),
    );
  }

  double get _cutButtonWidth => 38.0;

  double _timelineContentWidth() {
    if (_orderedClips.isEmpty) return 0;
    var width = 0.0;
    for (var index = 0; index < _orderedClips.length; index++) {
      width += _clipWidth(_orderedClips[index]);
      if (index < _orderedClips.length - 1) width += _cutButtonWidth;
    }
    return width;
  }

  double _clipWidth(ClipModel clip) {
    final seconds = (clip.effectiveDurationMs / 1000).clamp(1.0, 30.0).toDouble();
    return (92 + seconds * 18 * _timelineZoom).clamp(112.0, 430.0).toDouble();
  }

  int _clipStartMs(ClipModel clip) {
    var start = 0;
    for (final item in _orderedClips) {
      if (item.id == clip.id) return start;
      start += item.effectiveDurationMs;
    }
    return start;
  }

  int _totalTimelineDurationMs() {
    return _orderedClips.fold<int>(0, (sum, clip) => sum + clip.effectiveDurationMs);
  }

  double _contentXFromTimelineMs(int timelineMs) {
    var consumedPx = 0.0;
    var consumedMs = 0;
    for (var index = 0; index < _orderedClips.length; index++) {
      final clip = _orderedClips[index];
      final duration = math.max(1, clip.effectiveDurationMs);
      final width = _clipWidth(clip);
      final endMs = consumedMs + duration;
      if (timelineMs <= endMs) {
        final localRatio = ((timelineMs - consumedMs) / duration).clamp(0.0, 1.0);
        return consumedPx + width * localRatio;
      }
      consumedPx += width;
      if (index < _orderedClips.length - 1) consumedPx += _cutButtonWidth;
      consumedMs = endMs;
    }
    return consumedPx;
  }

  void _syncAuxTimelineOffset(double offset, {bool animate = false}) {
    if (!_auxTimelineScrollController.hasClients) return;
    final target = offset.clamp(0.0, _auxTimelineScrollController.position.maxScrollExtent).toDouble();
    if (animate) {
      _auxTimelineScrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
    } else {
      _auxTimelineScrollController.jumpTo(target);
    }
  }

  void _centerTimelineOnPlayhead(int timelineMs) {
    if (!_timelineScrollController.hasClients) return;
    final target = _contentXFromTimelineMs(timelineMs)
        .clamp(0.0, _timelineScrollController.position.maxScrollExtent)
        .toDouble();
    _isProgrammaticTimelineScroll = true;
    _timelineScrollController
        .animateTo(
          target,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
        )
        .whenComplete(() => _isProgrammaticTimelineScroll = false);
    _syncAuxTimelineOffset(target, animate: true);
  }

  void _seekTimelineFromViewportX(double viewportX, double sidePadding) {
    final contentX = (_timelineScrollController.hasClients ? _timelineScrollController.offset : 0) + viewportX - sidePadding;
    final positionMs = _timelinePositionFromContentX(contentX.clamp(0, double.infinity).toDouble());
    _seekTimelineToMs(positionMs);
  }

  int _timelinePositionFromContentX(double contentX) {
    var consumedPx = 0.0;
    var consumedMs = 0;
    for (var index = 0; index < _orderedClips.length; index++) {
      final clip = _orderedClips[index];
      final width = _clipWidth(clip);
      final clipEndPx = consumedPx + width;
      if (contentX <= clipEndPx) {
        final localRatio = ((contentX - consumedPx) / math.max(1, width)).clamp(0.0, 1.0);
        return consumedMs + (clip.effectiveDurationMs * localRatio).round();
      }
      consumedPx = clipEndPx;
      consumedMs += clip.effectiveDurationMs;
      if (index < _orderedClips.length - 1) {
        final gapEndPx = consumedPx + _cutButtonWidth;
        if (contentX <= gapEndPx) return consumedMs;
        consumedPx = gapEndPx;
      }
    }
    return _totalTimelineDurationMs();
  }

  void _seekTimelineToMs(int timelineMs) {
    if (_isPlaying) _stopPlayback();
    _syncPreviewToTimeline(timelineMs, centerTimeline: true);
  }

  ClipModel? _clipAtTimelineMs(int timelineMs) {
    var start = 0;
    for (var index = 0; index < _orderedClips.length; index++) {
      final clip = _orderedClips[index];
      final end = start + clip.effectiveDurationMs;
      final isLastClip = index == _orderedClips.length - 1;
      if (timelineMs >= start && (timelineMs < end || (isLastClip && timelineMs <= end))) {
        return clip;
      }
      start = end;
    }
    return _orderedClips.isEmpty ? null : _orderedClips.last;
  }

  void _openTransitionAtCut(int index) {
    if (index < 0 || index >= _orderedClips.length - 1) return;
    final trailingClip = _orderedClips[index + 1];
    setState(() => _activeTool = 'Transition');
    _selectClip(trailingClip, timelinePositionMs: _clipStartMs(trailingClip), centerTimeline: true);
  }

  void _seekToClip(ClipModel clip, int localMs) {
    final timelinePosition = _clipStartMs(clip) + localMs.clamp(0, clip.effectiveDurationMs).toInt();
    _seekTimelineToMs(timelinePosition);
  }

  void _beginClipMove(int index, ClipModel clip) {
    _pushClipHistory();
    _draggingClipIndex = index;
    _clipDragAccumulator = 0;
    _selectClip(clip, timelinePositionMs: _clipStartMs(clip));
    HapticFeedback.selectionClick();
  }

  Future<void> _dragClipMove(double deltaDx) async {
    if (_draggingClipIndex == null || _project == null) return;
    _clipDragAccumulator += deltaDx;
    final clips = List<ClipModel>.from(_orderedClips);
    var index = _draggingClipIndex!;
    if (index < 0 || index >= clips.length) return;
    final selected = clips[index];
    final threshold = math.max(48, _clipWidth(selected) * 0.35);

    if (_clipDragAccumulator > threshold && index < clips.length - 1) {
      final item = clips.removeAt(index);
      clips.insert(index + 1, item);
      _draggingClipIndex = index + 1;
      _clipDragAccumulator = 0;
      await _applyClipOrder(clips, selected: item, save: false, captureHistory: false);
      HapticFeedback.selectionClick();
    } else if (_clipDragAccumulator < -threshold && index > 0) {
      final item = clips.removeAt(index);
      clips.insert(index - 1, item);
      _draggingClipIndex = index - 1;
      _clipDragAccumulator = 0;
      await _applyClipOrder(clips, selected: item, save: false, captureHistory: false);
      HapticFeedback.selectionClick();
    }
  }

  Future<void> _endClipMove() async {
    setState(() => _draggingClipIndex = null);
    _clipDragAccumulator = 0;
    await _saveProject();
  }

  Widget _timelineTrack() {
    if (_orderedClips.isEmpty) {
      return Center(
        child: InkWell(
          onTap: _importVideo,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white12)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.add_rounded, color: _accent),
              SizedBox(width: 8),
              Text('Import media', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
      );
    }

    return LayoutBuilder(builder: (context, constraints) {
      final sidePadding = constraints.maxWidth / 2;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) => _seekTimelineFromViewportX(details.localPosition.dx, sidePadding),
        onScaleStart: (_) => _zoomAtScaleStart = _timelineZoom,
        onScaleUpdate: (details) {
          if ((details.scale - 1).abs() > 0.02) {
            setState(() => _timelineZoom = (_zoomAtScaleStart * details.scale).clamp(0.7, 3.0).toDouble());
          }
        },
        child: Stack(children: [
          SingleChildScrollView(
            controller: _timelineScrollController,
            scrollDirection: Axis.horizontal,
            physics: _timelineGestureLock
                ? const NeverScrollableScrollPhysics()
                : const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(sidePadding, 8, sidePadding, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _timelineRuler(),
                const SizedBox(height: 8),
                SizedBox(
                  height: 84,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _timelineRowChildren(),
                  ),
                ),
              ],
            ),
          ),
          Center(
            child: IgnorePointer(
              child: Column(children: [
                Container(width: 18, height: 18, decoration: const BoxDecoration(color: _accent, shape: BoxShape.circle)),
                Expanded(child: Container(width: 2, color: _accent)),
              ]),
            ),
          ),
        ]),
      );
    });
  }

  Widget _timelineRuler() {
    final children = <Widget>[];
    var cursorMs = 0;
    for (var index = 0; index < _orderedClips.length; index++) {
      final clip = _orderedClips[index];
      final width = _clipWidth(clip);
      final startMs = cursorMs;
      cursorMs += clip.effectiveDurationMs;
      children.add(_timelineRulerSegment(width, startMs, clip.effectiveDurationMs, showStart: index == 0));
      if (index < _orderedClips.length - 1) {
        children.add(SizedBox(width: _cutButtonWidth));
      }
    }
    return Row(children: children);
  }

  Widget _timelineRulerSegment(double width, int startMs, int durationMs, {required bool showStart}) {
    final divisions = math.max(2, math.min(8, (durationMs / 1000).round() + 1));
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 10,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(divisions, (index) {
                final isMajor = index == 0 || index == divisions - 1 || index.isEven;
                return Expanded(
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Container(
                      width: 1.5,
                      height: isMajor ? 8 : 5,
                      color: Colors.white.withValues(alpha: isMajor ? 0.42 : 0.22),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 3),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(showStart ? _fmt(Duration(milliseconds: startMs)) : '', style: const TextStyle(color: Colors.white38, fontSize: 9, fontWeight: FontWeight.w700)),
              Text(_fmt(Duration(milliseconds: startMs + durationMs)), style: const TextStyle(color: Colors.white24, fontSize: 9, fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _timelineRowChildren() {
    final children = <Widget>[];
    for (var index = 0; index < _orderedClips.length; index++) {
      children.add(_timelineClip(_orderedClips[index], index));
      if (index < _orderedClips.length - 1) {
        children.add(_timelineTransitionAddButton(index));
      }
    }
    return children;
  }

  Widget _timelineTransitionAddButton(int index) {
    final leadingClip = _orderedClips[index];
    final hasTransition = leadingClip.transition != 'none' && leadingClip.transition.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: SizedBox(
        width: _cutButtonWidth - 8,
        child: Center(
          child: GestureDetector(
            onTap: () => _openTransitionAtCut(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: hasTransition ? 26 : 22,
              height: hasTransition ? 26 : 22,
              decoration: BoxDecoration(
                color: hasTransition ? _accent.withValues(alpha: 0.20) : Colors.white.withValues(alpha: 0.04),
                shape: BoxShape.circle,
                border: Border.all(color: hasTransition ? _accent.withValues(alpha: 0.70) : Colors.white24, width: 1.2),
              ),
              child: Icon(
                hasTransition ? Icons.auto_awesome_rounded : Icons.add_rounded,
                size: 12,
                color: Colors.white70,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _timelineClip(ClipModel clip, int index) {
    final isSelected = _selectedClip?.id == clip.id;
    final isDragging = _draggingClipIndex == index;
    final width = _clipWidth(clip);
    return GestureDetector(
      key: ValueKey(clip.id),
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) {
        final localRatio = (details.localPosition.dx / math.max(1, width)).clamp(0.0, 1.0);
        _seekToClip(clip, (clip.effectiveDurationMs * localRatio).round());
      },
      onLongPressStart: (details) {
        _longPressLastX = details.globalPosition.dx;
        setState(() => _timelineGestureLock = true);
        _beginClipMove(index, clip);
      },
      onLongPressMoveUpdate: (details) {
        final lastX = _longPressLastX;
        if (lastX == null) return;
        final dx = details.globalPosition.dx - lastX;
        _longPressLastX = details.globalPosition.dx;
        _dragClipMove(dx);
      },
      onLongPressEnd: (_) {
        _longPressLastX = null;
        _endClipMove();
        if (mounted) setState(() => _timelineGestureLock = false);
      },
      child: AnimatedScale(
        scale: isDragging ? 1.02 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: AnimatedOpacity(
          opacity: isDragging ? 0.92 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            width: width,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: isSelected || isDragging ? _accent : Colors.white12, width: isSelected || isDragging ? 2.5 : 1),
              boxShadow: isSelected || isDragging ? [BoxShadow(color: _accent.withValues(alpha: 0.32), blurRadius: 16)] : null,
              color: _surface2,
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
          Positioned.fill(
            child: Column(children: [
              Expanded(child: _clipThumbnailStrip(clip)),
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                color: Colors.black.withValues(alpha: 0.34),
                child: Row(children: [
                  Icon(clip.type == 'video' ? Icons.videocam_rounded : Icons.image_rounded, color: isSelected ? _accent : Colors.white54, size: 15),
                  const SizedBox(width: 5),
                  Text('Clip ${index + 1}', style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Text(_fmt(Duration(milliseconds: clip.effectiveDurationMs)), style: const TextStyle(color: Colors.white54, fontSize: 10)),
                ]),
              ),
            ]),
          ),
          if (isSelected && clip.type == 'video') ...[
            _trimHandle(clip, leadingEdge: true),
            _trimHandle(clip, leadingEdge: false),
          ],
          if (isSelected && (clip.trimStartMs > 0 || clip.trimEndMs > 0))
            Positioned(
              top: 6,
              left: 32,
              right: 32,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(999)),
                  child: Text('Trim ${_fmt(Duration(milliseconds: clip.effectiveDurationMs))}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          if (isDragging)
            Positioned(
              left: 8,
              top: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white24),
                ),
                child: const Text('Drag', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700)),
              ),
            ),
        ]),
      ),
        ),
      ),
    );
  }

  Widget _trimHandle(ClipModel clip, {required bool leadingEdge}) {
    return Positioned(
      left: leadingEdge ? 0 : null,
      right: leadingEdge ? null : 0,
      top: 0,
      bottom: 0,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          _captureTimelineEditStart();
          _selectClip(clip);
          _trimPointerLastX = event.position.dx;
          setState(() => _timelineGestureLock = true);
          HapticFeedback.selectionClick();
        },
        onPointerMove: (event) {
          final lastX = _trimPointerLastX;
          if (lastX == null) return;
          final delta = event.position.dx - lastX;
          _trimPointerLastX = event.position.dx;
          _trimClipEdge(clip, leadingEdge, delta);
        },
        onPointerUp: (_) {
          _trimPointerLastX = null;
          _commitTimelineEdit();
          if (mounted) setState(() => _timelineGestureLock = false);
        },
        onPointerCancel: (_) {
          _trimPointerLastX = null;
          _commitTimelineEdit();
          if (mounted) setState(() => _timelineGestureLock = false);
        },
        child: Container(
          width: 34,
          decoration: BoxDecoration(
            color: _accent.withValues(alpha: 0.92),
            borderRadius: BorderRadius.horizontal(
              left: Radius.circular(leadingEdge ? 12 : 0),
              right: Radius.circular(leadingEdge ? 0 : 12),
            ),
          ),
          child: Center(
            child: Container(
              width: 4,
              height: 34,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _clipThumbnailStrip(ClipModel clip) {
    return FutureBuilder<String?>(
      future: _thumbnailPath(clip),
      builder: (context, snapshot) {
        final path = snapshot.data;
        if (path == null || !File(path).existsSync()) {
          return Container(
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF232356), Color(0xFF111118)])),
            child: Center(child: Icon(clip.type == 'video' ? Icons.movie_rounded : Icons.image_rounded, color: Colors.white24)),
          );
        }
        final frames = (_clipWidth(clip) / 70).clamp(3, 5).round();
        return Row(children: List.generate(frames, (index) {
          return Expanded(
            child: Container(
              decoration: BoxDecoration(
                image: DecorationImage(image: FileImage(File(path)), fit: BoxFit.cover),
                border: Border(right: BorderSide(color: Colors.black.withValues(alpha: index == frames - 1 ? 0 : 0.4))),
              ),
            ),
          );
        }));
      },
    );
  }

  Widget _auxTimelineLanes() {
    final laneSpecs = <({IconData icon, String label, VoidCallback onTap, List<Widget> children})>[
      if (_showTextLane) (icon: Icons.title_rounded, label: 'Text', onTap: () => setState(() => _activeTool = 'Text'), children: _timelineTextLaneItems()),
      if (_showPipLane) (icon: Icons.picture_in_picture_alt_rounded, label: 'PIP', onTap: () => setState(() => _activeTool = 'PIP'), children: _timelinePipLaneItems()),
      if (_showAudioLane) (icon: Icons.music_note_rounded, label: 'Audio', onTap: () => setState(() => _activeTool = 'Audio'), children: _timelineAudioLaneItems()),
    ];

    final laneHeight = math.min(34.0 * laneSpecs.length + 6.0 * (laneSpecs.length - 1), 154.0);
    return SizedBox(
      height: laneHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sidePadding = math.max(0.0, (constraints.maxWidth - 84) / 2);
          return Row(
            children: [
              SizedBox(
                width: 76,
                child: Column(
                  children: [
                    for (var i = 0; i < laneSpecs.length; i++) ...[
                      if (i > 0) const SizedBox(height: 6),
                      _laneHeaderChip(laneSpecs[i].icon, laneSpecs[i].label, laneSpecs[i].onTap),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  controller: _auxTimelineScrollController,
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(sidePadding, 0, sidePadding, 6),
                  child: SizedBox(
                    width: _timelineContentWidth(),
                    child: Column(
                      children: [
                        for (var i = 0; i < laneSpecs.length; i++) ...[
                          if (i > 0) const SizedBox(height: 6),
                          _laneTrackContent(laneSpecs[i].children),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _laneHeaderChip(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.035),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(children: [
          Icon(icon, color: Colors.white38, size: 15),
          const SizedBox(width: 8),
          Expanded(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white38, fontSize: 10, fontWeight: FontWeight.w800))),
        ]),
      ),
    );
  }

  Widget _laneTrackContent(List<Widget> children) {
    return Container(
      height: 34,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Stack(children: children),
    );
  }

  List<Widget> _timelineTextLaneItems() {
    return _timelineLayerItems(
      _textLayers,
      color: const Color(0xFF8B7CFF),
      icon: Icons.title_rounded,
      onTap: (layer, id) {
        setState(() {
          _selectedTextId = id;
          _activeTool = 'Text';
        });
        _seekTimelineToMs((layer['startMs'] as num?)?.toInt() ?? 0);
      },
      labelBuilder: (layer, index) => layer['text']?.toString().trim().isNotEmpty == true ? layer['text'].toString() : 'Text ${index + 1}',
    );
  }

  List<Widget> _timelinePipLaneItems() {
    return _timelineLayerItems(
      _pipLayers,
      color: const Color(0xFF00C2FF),
      icon: Icons.picture_in_picture_alt_rounded,
      onTap: (layer, id) {
        setState(() {
          _selectedPipId = id;
          _activeTool = 'PIP';
        });
        _seekTimelineToMs((layer['startMs'] as num?)?.toInt() ?? 0);
      },
      labelBuilder: (_, index) => 'PIP ${index + 1}',
    );
  }

  List<Widget> _timelineAudioLaneItems() {
    return _timelineLayerItems(
      _audioTracks,
      color: const Color(0xFF4ADE80),
      icon: Icons.music_note_rounded,
      onTap: (layer, id) {
        setState(() {
          _selectedAudioId = id;
          _activeTool = 'Audio';
        });
        _seekTimelineToMs((layer['startMs'] as num?)?.toInt() ?? 0);
      },
      labelBuilder: (layer, index) => layer['name']?.toString() ?? 'Audio ${index + 1}',
    );
  }

  List<Widget> _timelineLayerItems(
    List<Map<String, dynamic>> layers, {
    required Color color,
    required IconData icon,
    required void Function(Map<String, dynamic> layer, String id) onTap,
    required String Function(Map<String, dynamic> layer, int index) labelBuilder,
  }) {
    final children = <Widget>[];
    for (var index = 0; index < layers.length; index++) {
      final layer = layers[index];
      final id = layer['id']?.toString() ?? 'layer-$index';
      final startMs = (layer['startMs'] as num?)?.toInt() ?? 0;
      final durationMs = (layer['durationMs'] as num?)?.toInt() ?? 5000;
      final left = _contentXFromTimelineMs(startMs).clamp(0, double.infinity).toDouble();
      final right = _contentXFromTimelineMs(startMs + durationMs).clamp(left + 36, double.infinity).toDouble();
      final width = math.max(42.0, right - left);
      children.add(
        Positioned(
          left: left,
          top: 4,
          width: width,
          height: 26,
          child: GestureDetector(
            onTap: () => onTap(layer, id),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: color.withValues(alpha: 0.52)),
              ),
              child: Row(children: [
                Icon(icon, size: 12, color: Colors.white70),
                const SizedBox(width: 6),
                Expanded(child: Text(labelBuilder(layer, index), overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700))),
              ]),
            ),
          ),
        ),
      );
    }
    if (children.isEmpty) {
      children.add(
        Positioned.fill(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('No layers', style: TextStyle(color: Colors.white.withValues(alpha: 0.18), fontSize: 10)),
            ),
          ),
        ),
      );
    }
    return children;
  }

  Widget _toolPanel() {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final panelHeight = switch (_activeTool) {
      'Transition' => screenHeight < 720 ? 320.0 : 360.0,
      'Text' => screenHeight < 720 ? 210.0 : 236.0,
      'Audio' => screenHeight < 720 ? 230.0 : 250.0,
      'PIP' => screenHeight < 720 ? 230.0 : 250.0,
      _ => screenHeight < 720 ? 132.0 : 150.0,
    };
    return Container(
      height: panelHeight,
      decoration: BoxDecoration(
        color: _surface,
        border: const Border(top: BorderSide(color: _stroke)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, -6))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [_accent, _accent2]),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(_activeTool, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 8),
            if (_selectedClip != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white10),
                ),
                child: Text('${_selectedClip!.type} • ${_fmt(Duration(milliseconds: _selectedClip!.effectiveDurationMs))}', style: const TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.w700)),
              ),
            const Spacer(),
            if (_selectedClip != null)
              const Text('Clip actions', style: TextStyle(color: Colors.white30, fontSize: 10, fontWeight: FontWeight.w700)),
          ]),
        ),
        Expanded(child: _activeToolPanel()),
      ]),
    );
  }

  Widget _activeToolPanel() {
    switch (_activeTool) {
      case 'Edit':
        return _editToolPanel();
      case 'Audio':
        return _audioToolPanel();
      case 'Text':
        return _textToolPanel();
      case 'Color':
        return _colorToolPanel();
      case 'Effects':
        return _effectsToolPanel();
      case 'Filters':
        return _filterToolPanel();
      case 'Canvas':
        return _canvasToolPanel();
      case 'Remove BG':
        return _removeBgToolPanel();
      case 'Transition':
        return _transitionToolPanel();
      case 'PIP':
        return _pipToolPanel();
      default:
        return _editToolPanel();
    }
  }

  Widget _editToolPanel() {
    final clip = _selectedClip;
    if (clip == null) {
      return ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        children: [
          _panelButton(Icons.video_library_rounded, 'Add Video', _importVideo, selected: true),
          _panelButton(Icons.image_rounded, 'Add Image', _importImage),
          _panelButton(Icons.library_music_rounded, 'Audio', () => setState(() => _activeTool = 'Audio')),
          _panelButton(Icons.mic_rounded, 'Voice', _toggleVoiceRecording, selected: _isRecordingVoice),
          _panelButton(Icons.title_rounded, 'Text', () => setState(() => _activeTool = 'Text')),
          _panelButton(Icons.picture_in_picture_alt_rounded, 'PIP', () => setState(() => _activeTool = 'PIP')),
          _panelButton(Icons.animation_rounded, 'Transition', () => setState(() => _activeTool = 'Transition')),
          const SizedBox(
            width: 220,
            child: Center(
              child: Text('Select or import media to unlock split, trim, speed, freeze and reverse tools.', style: TextStyle(color: Colors.white38, fontSize: 12), textAlign: TextAlign.center),
            ),
          ),
        ],
      );
    }

    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      children: [
        _panelButton(Icons.animation_rounded, 'Transition', () => setState(() => _activeTool = 'Transition')),
        _panelButton(Icons.auto_awesome_rounded, 'Effects', () => setState(() => _activeTool = 'Effects')),
        _panelButton(Icons.filter_vintage_rounded, 'Filters', () => setState(() => _activeTool = 'Filters')),
        _panelButton(Icons.content_cut_rounded, 'Split', _splitClip, selected: true),
        _panelButton(Icons.tune_rounded, 'Trim', _showTrimPanel),
        _panelButton(Icons.copy_rounded, 'Duplicate', _duplicateClip),
        if (clip.type == 'video') _panelButton(Icons.ac_unit_rounded, 'Freeze', _freezeFrame),
        if (clip.type == 'video') _panelButton(Icons.flip_camera_android_rounded, 'Reverse', _reverseClip),
        _panelButton(Icons.keyboard_arrow_left_rounded, 'Move L', () => _moveSelectedClip(-1)),
        _panelButton(Icons.keyboard_arrow_right_rounded, 'Move R', () => _moveSelectedClip(1)),
        if (clip.type == 'image') _panelButton(Icons.remove_rounded, '-0.5s', () => _nudgeImageDuration(-500)),
        if (clip.type == 'image') _panelButton(Icons.add_rounded, '+0.5s', () => _nudgeImageDuration(500)),
        _panelButton(Icons.speed_rounded, 'Speed', _showSpeedPanel),
        _panelButton(Icons.rotate_right_rounded, 'Rotate', _rotateClip),
        _panelButton(Icons.delete_outline_rounded, 'Delete', _deleteClip, danger: true),
        _metricCard('In', _fmt(Duration(milliseconds: clip.trimStartMs))),
        _metricCard('Out', _fmt(Duration(milliseconds: clip.durationMs - clip.trimEndMs))),
      ],
    );
  }

  Widget _audioToolPanel() {
    final track = _selectedAudioTrack;
    final volume = ((track?['volume'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 2.0);
    final fadeIn = ((track?['fadeInMs'] as num?)?.toDouble() ?? 0).clamp(0.0, 5000.0);
    final fadeOut = ((track?['fadeOutMs'] as num?)?.toDouble() ?? 0).clamp(0.0, 5000.0);
    final startMs = (track?['startMs'] as num?)?.toInt() ?? _timelinePlayheadMs;
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      children: [
        _panelButton(Icons.library_music_rounded, 'Add Music', _addAudioTrack),
        _panelButton(Icons.mic_rounded, _isRecordingVoice ? 'Stop Voice' : 'Record Voice', _toggleVoiceRecording, selected: _isRecordingVoice),
        if (track != null) ...[
          _panelButton(Icons.delete_outline_rounded, 'Delete', _deleteSelectedAudioTrack, danger: true),
          Container(
            width: 318,
            margin: const EdgeInsets.only(left: 4, right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.055), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(track['name']?.toString() ?? 'Audio', overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(999), border: Border.all(color: Colors.white10)),
                  child: Text('Start ${_fmt(Duration(milliseconds: startMs))}', style: const TextStyle(color: Colors.white38, fontSize: 10, fontWeight: FontWeight.w700)),
                ),
              ]),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _miniAudioChip('Mute', () => _updateSelectedAudioTrack({'volume': 0.0})),
                  _miniAudioChip('50%', () => _updateSelectedAudioTrack({'volume': 0.5})),
                  _miniAudioChip('100%', () => _updateSelectedAudioTrack({'volume': 1.0})),
                  _miniAudioChip('Fade In', () => _updateSelectedAudioTrack({'fadeInMs': 500})),
                  _miniAudioChip('Fade Out', () => _updateSelectedAudioTrack({'fadeOutMs': 500})),
                  _miniAudioChip('To Playhead', () => _updateSelectedAudioTrack({'startMs': _timelinePlayheadMs})),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(child: Row(children: List.generate(20, (index) => Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    height: 8 + ((index * 5) % 24).toDouble(),
                    decoration: BoxDecoration(color: _accent.withValues(alpha: 0.28 + (index % 4) * 0.12), borderRadius: BorderRadius.circular(99)),
                  ),
                ),
              )))),
              Row(children: [
                const SizedBox(width: 44, child: Text('Volume', style: TextStyle(color: Colors.white38, fontSize: 10))),
                Expanded(child: Slider(value: volume, min: 0, max: 2, onChanged: (value) => _updateSelectedAudioTrack({'volume': value}))),
                SizedBox(width: 48, child: Text('${(volume * 100).round()}%', textAlign: TextAlign.end, style: const TextStyle(color: Colors.white38, fontSize: 10))),
              ]),
              Row(children: [
                const SizedBox(width: 24, child: Text('In', style: TextStyle(color: Colors.white38, fontSize: 10))),
                Expanded(child: Slider(value: fadeIn, min: 0, max: 5000, onChanged: (value) => _updateSelectedAudioTrack({'fadeInMs': value.round()}))),
                const SizedBox(width: 26, child: Text('Out', style: TextStyle(color: Colors.white38, fontSize: 10))),
                Expanded(child: Slider(value: fadeOut, min: 0, max: 5000, onChanged: (value) => _updateSelectedAudioTrack({'fadeOutMs': value.round()}))),
              ]),
            ]),
          ),
        ] else
          const SizedBox(
            width: 240,
            child: Center(child: Text('Add music or record voiceover to start mixing audio', style: TextStyle(color: Colors.white38, fontSize: 12))),
          ),
      ],
    );
  }

  Widget _miniAudioChip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label),
      onPressed: onTap,
      side: const BorderSide(color: Colors.white12),
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      labelStyle: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700),
    );
  }

  Widget _pipToolPanel() {
    final layer = _selectedPipLayer;
    final durationMs = ((layer?['durationMs'] as num?)?.toDouble() ?? 5000).clamp(1000.0, 30000.0);
    final opacity = ((layer?['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.2, 1.0);
    final scale = ((layer?['scale'] as num?)?.toDouble() ?? 0.34).clamp(0.15, 0.75);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Row(children: [
        _panelButton(Icons.video_library_rounded, 'PIP Video', () => _addPipFromMedia(true)),
        _panelButton(Icons.photo_library_rounded, 'PIP Image', () => _addPipFromMedia(false)),
        if (layer != null) ...[
          _panelButton(Icons.copy_rounded, 'Duplicate', _duplicateSelectedPipLayer),
          _panelButton(Icons.delete_outline_rounded, 'Delete', _deleteSelectedPipLayer, danger: true),
          const SizedBox(width: 10),
          Container(
            width: 330,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.055), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('PIP Controls', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _miniAudioChip('Top L', () => _moveSelectedPipTo(0.22, 0.22)),
                    _miniAudioChip('Top R', () => _moveSelectedPipTo(0.78, 0.22)),
                    _miniAudioChip('Bottom L', () => _moveSelectedPipTo(0.22, 0.78)),
                    _miniAudioChip('Bottom R', () => _moveSelectedPipTo(0.78, 0.78)),
                    _miniAudioChip('Center', () => _moveSelectedPipTo(0.50, 0.50)),
                    _miniAudioChip('S', () => _resizeSelectedPip(0.24)),
                    _miniAudioChip('M', () => _resizeSelectedPip(0.34)),
                    _miniAudioChip('L', () => _resizeSelectedPip(0.48)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(children: [
                  const Text('Duration', style: TextStyle(color: Colors.white38, fontSize: 10)),
                  Expanded(child: Slider(value: durationMs, min: 1000, max: 30000, onChanged: (value) => _setPipLayerPatch(layer['id'].toString(), {'durationMs': value.round()}))),
                  Text('${(durationMs / 1000).toStringAsFixed(1)}s', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                ]),
                Row(children: [
                  const Text('Opacity', style: TextStyle(color: Colors.white38, fontSize: 10)),
                  Expanded(child: Slider(value: opacity, min: 0.2, max: 1.0, onChanged: (value) => _setPipLayerPatch(layer['id'].toString(), {'opacity': value}))),
                  Text('${(opacity * 100).round()}%', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                ]),
                Row(children: [
                  const Text('Scale', style: TextStyle(color: Colors.white38, fontSize: 10)),
                  Expanded(child: Slider(value: scale, min: 0.15, max: 0.75, onChanged: (value) => _setPipLayerPatch(layer['id'].toString(), {'scale': value}))),
                  Text('${(scale * 100).round()}%', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                ]),
              ],
            ),
          ),
        ] else
          const SizedBox(width: 250, child: Center(child: Text('Add a PIP layer, then drag / scale it on preview', style: TextStyle(color: Colors.white38, fontSize: 12)))),
      ]),
    );
  }

  Widget _textToolPanel() {
    final layer = _selectedTextLayer;
    final children = <Widget>[
      _panelButton(Icons.add_rounded, 'Add Text', _addTextLayer),
    ];

    if (layer != null) {
      children.addAll([
        SizedBox(
          width: 190,
          child: TextFormField(
            key: ValueKey(layer['id']),
            initialValue: layer['text']?.toString() ?? '',
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
            decoration: InputDecoration(
              hintText: 'Edit text',
              hintStyle: const TextStyle(color: Colors.white38),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.055),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            onChanged: (value) => _updateSelectedTextLayer({'text': value}),
          ),
        ),
        ..._textPacks.map(_textPackCard),
        _fontButton('Normal', 'normal'),
        _fontButton('Bold', 'bold'),
        _fontButton('Italic', 'italic'),
        _fontButton('Mono', 'mono'),
        _paletteDot(Colors.white),
        _paletteDot(Colors.yellowAccent),
        _paletteDot(Colors.redAccent),
        _paletteDot(Colors.lightBlueAccent),
        _hexInput(),
        SizedBox(
          width: 150,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Size ${_panelValue.round()}', style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w800)),
            Slider(
              value: _panelValue.clamp(12, 96).toDouble(),
              min: 12,
              max: 96,
              onChanged: (value) {
                setState(() => _panelValue = value);
                _updateSelectedTextLayer({'fontSize': value});
              },
            ),
          ]),
        ),
        SizedBox(
          width: 150,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Opacity ${((((layer['opacity'] as num?)?.toDouble() ?? 1) * 100).round())}%', style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w800)),
            Slider(
              value: ((layer['opacity'] as num?)?.toDouble() ?? 1).clamp(0.0, 1.0),
              min: 0,
              max: 1,
              onChanged: (value) => _updateSelectedTextLayer({'opacity': value}),
            ),
          ]),
        ),
        _panelButton(Icons.copy_rounded, 'Duplicate', () => _duplicateTextLayer(layer['id'].toString())),
        _panelButton(Icons.delete_outline_rounded, 'Delete', _deleteSelectedTextLayer, danger: true),
      ]);
    } else {
      children.add(const SizedBox(
        width: 260,
        child: Center(child: Text('Add text, then drag / pinch it directly on preview', style: TextStyle(color: Colors.white38, fontSize: 12))),
      ));
    }

    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      itemCount: children.length,
      separatorBuilder: (_, __) => const SizedBox(width: 9),
      itemBuilder: (context, index) => children[index],
    );
  }

  Widget _textPackCard(_TextPack pack) {
    return InkWell(
      onTap: () => _applyTextPack(pack),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: 118,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: pack.previewColors),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(pack.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
            Text(pack.sample, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Future<void> _applyTextPack(_TextPack pack) async {
    final patch = <String, dynamic>{
      'font': pack.font,
      'color': pack.color,
      'fontSize': pack.fontSize,
      'bgColor': pack.bgColor,
      'bgOpacity': pack.bgOpacity,
      'strokeColor': pack.strokeColor,
      'strokeWidth': pack.strokeWidth,
      'shadowColor': pack.shadowColor,
      'shadowBlur': pack.shadowBlur,
      'preset': pack.id,
    };

    if (_selectedTextId == null) {
      final id = const Uuid().v4();
      final layer = <String, dynamic>{
        'id': id,
        'text': pack.sample,
        'x': 0.5,
        'y': 0.5,
        'scale': 1.0,
        'rotation': 0.0,
        'opacity': 1.0,
        'startMs': _timelinePlayheadMs,
        'durationMs': 5000,
        ...patch,
      };
      _selectedTextId = id;
      setState(() {
        _selectedColor = _parseHexColor(pack.color);
        _hexColor = pack.color;
        _panelValue = pack.fontSize;
      });
      await _saveTextLayers([..._textLayers, layer]);
      return;
    }

    setState(() {
      _selectedColor = _parseHexColor(pack.color);
      _hexColor = pack.color;
      _panelValue = pack.fontSize;
    });
    await _updateSelectedTextLayer(patch);
  }

  Widget _effectsToolPanel() {
    final intensity = _selectedClip?.effectIntensity ?? 0.5;
    return Row(children: [
      Expanded(
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          children: [
            _effectCard('None', Icons.block_rounded, const [Color(0xFF374151), Color(0xFF111827)], () => _updateSelectedClip({'effect': 'none'})),
            _effectCard('Blur', Icons.blur_on_rounded, const [Color(0xFF3B82F6), Color(0xFF111827)], () => _updateSelectedClip({'effect': 'blur'})),
            _effectCard('Cinematic', Icons.movie_filter_rounded, const [Color(0xFFF59E0B), Color(0xFF111827)], () => _updateSelectedClip({'effect': 'cinematic'})),
            _effectCard('Glow', Icons.light_mode_rounded, const [Color(0xFFFFF9C4), Color(0xFFFFA726)], () => _updateSelectedClip({'effect': 'glow'})),
            _effectCard('Zoom', Icons.zoom_in_map_rounded, const [Color(0xFFAB47BC), Color(0xFF7E57C2)], () => _updateSelectedClip({'effect': 'zoom'})),
            _effectCard('Mirror', Icons.flip_rounded, const [Color(0xFF26C6DA), Color(0xFF00838F)], () => _updateSelectedClip({'effect': 'mirror'})),
            _effectCard('Shake', Icons.vibration_rounded, const [Color(0xFFEF5350), Color(0xFF8E24AA)], () => _updateSelectedClip({'effect': 'shake'})),
            _effectCard('Glitch', Icons.bolt_rounded, const [Color(0xFF00E5FF), Color(0xFFFF5E8A), Color(0xFF7C5CFF)], () => _updateSelectedClip({'effect': 'glitch'})),
            _effectCard('VHS', Icons.blur_linear_rounded, const [Color(0xFF7C3AED), Color(0xFF1E1B4B)], () => _updateSelectedClip({'effect': 'vhs'})),
            _effectCard('Chromatic', Icons.gradient_rounded, const [Color(0xFF0EA5E9), Color(0xFF1D4ED8)], () => _updateSelectedClip({'effect': 'chromatic'})),
            _effectCard('Vignette', Icons.center_focus_strong_rounded, const [Color(0xFF212121), Color(0xFF000000)], () => _updateSelectedClip({'effect': 'vignette'})),
            _effectCard('Spotlight', Icons.highlight_rounded, const [Color(0xFFFFF9C4), Color(0xFFFF9800)], () => _updateSelectedClip({'effect': 'spotlight'})),
            _effectCard('Pixelate', Icons.grid_on_rounded, const [Color(0xFF90A4AE), Color(0xFF546E7A)], () => _updateSelectedClip({'effect': 'pixelate'})),
          ],
        ),
      ),
      if (_selectedClip != null && _selectedClip!.effect != 'none')
        SizedBox(
          width: 170,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 12, left: 4),
              child: Text('Intensity ${(intensity * 100).round()}%', style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w800)),
            ),
            Slider(value: intensity, min: 0, max: 1, onChanged: (value) => _updateSelectedClip({'effectIntensity': value})),
          ]),
        ),
    ]);
  }

  Widget _filterToolPanel() {
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      children: [
        _filterCard('Original', 'none'),
        _filterCard('Warm', 'warm'),
        _filterCard('Cool', 'cool'),
        _filterCard('Vivid', 'vivid'),
        _filterCard('Mono', 'mono'),
        _filterCard('Noir', 'noir'),
        _filterCard('Chrome', 'chrome'),
        _filterCard('Fade', 'fade'),
        _filterCard('Drama', 'drama'),
        _filterCard('Vintage', 'vintage'),
        _filterCard('Sunset', 'sunset'),
        _filterCard('Night', 'night'),
        _filterCard('Comic', 'comic'),
        _filterCard('Dream', 'dream'),
      ],
    );
  }

  Widget _canvasToolPanel() {
    final ratios = const [
      ('9:16', 'Vertical', Icons.smartphone_rounded),
      ('16:9', 'Widescreen', Icons.tv_rounded),
      ('1:1', 'Square', Icons.crop_square_rounded),
      ('4:3', 'Standard', Icons.crop_landscape_rounded),
      ('3:4', 'Portrait', Icons.portrait_rounded),
      ('custom', 'Custom', Icons.tune_rounded),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Text(
            'Canvas Ratio: $_canvasRatio',
            style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ),
        Expanded(
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            children: ratios.map((ratio) {
              final selected = _canvasRatio == ratio.$1;
              return InkWell(
                onTap: () async {
                  if (_project == null) return;
                  if (ratio.$1 == 'custom') {
                    await _showCustomRatioDialog();
                    return;
                  }
                  setState(() {
                    _canvasRatio = ratio.$1;
                    _cropMode = false;
                    final settings = Map<String, dynamic>.from(_project!.exportSettings);
                    settings['canvasRatio'] = ratio.$1;
                    _project = _project!.copyWith(exportSettings: settings, updatedAt: DateTime.now());
                  });
                  _saveProject(showMessage: true);
                },
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  width: 84,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    color: selected ? _accent.withValues(alpha: 0.20) : Colors.white.withValues(alpha: 0.055),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: selected ? _accent : Colors.white10),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(ratio.$3, color: selected ? Colors.white : Colors.white54, size: 24),
                      const SizedBox(height: 6),
                      Text(ratio.$1, style: TextStyle(color: selected ? Colors.white : Colors.white70, fontWeight: FontWeight.w900, fontSize: 12)),
                      const SizedBox(height: 2),
                      Text(ratio.$2, style: TextStyle(color: Colors.white38, fontSize: 9, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  double _aspectRatioFromString(String ratio) {
    if (ratio.startsWith('custom:')) {
      final parts = ratio.split(':');
      if (parts.length == 3) {
        final width = double.tryParse(parts[1]) ?? 9;
        final height = double.tryParse(parts[2]) ?? 16;
        if (height > 0) return width / height;
      }
      return 9 / 16;
    }
    switch (ratio) {
      case '16:9':
        return 16 / 9;
      case '1:1':
        return 1;
      case '4:3':
        return 4 / 3;
      case '3:4':
        return 3 / 4;
      case '9:16':
      default:
        return 9 / 16;
    }
  }

  Future<void> _showCustomRatioDialog() async {
    final widthController = TextEditingController(text: '9');
    final heightController = TextEditingController(text: '16');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surface,
        title: const Text('Custom Aspect Ratio', style: TextStyle(color: Colors.white)),
        content: Row(
          children: [
            Expanded(
              child: TextField(
                controller: widthController,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(labelText: 'Width', labelStyle: TextStyle(color: Colors.white54)),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(':', style: TextStyle(color: Colors.white, fontSize: 20)),
            ),
            Expanded(
              child: TextField(
                controller: heightController,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(labelText: 'Height', labelStyle: TextStyle(color: Colors.white54)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final width = widthController.text;
              final height = heightController.text;
              if (width.isNotEmpty && height.isNotEmpty) {
                Navigator.pop(ctx, 'custom:$width:$height');
              }
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    widthController.dispose();
    heightController.dispose();
    if (result == null || _project == null) return;
    setState(() {
      _canvasRatio = result;
      _cropMode = false;
      final settings = Map<String, dynamic>.from(_project!.exportSettings);
      settings['canvasRatio'] = result;
      _project = _project!.copyWith(exportSettings: settings, updatedAt: DateTime.now());
    });
    await _saveProject(showMessage: true);
  }

  Widget _removeBgToolPanel() {
    final presets = const [
      ('Green Screen', '#00FF00', Icons.check_circle_rounded),
      ('Blue Screen', '#0000FF', Icons.check_circle_rounded),
      ('White', '#FFFFFF', Icons.check_circle_rounded),
      ('Black', '#000000', Icons.check_circle_rounded),
      ('Custom', '#FF00FF', Icons.colorize_rounded),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Row(
            children: [
              const Icon(Icons.auto_fix_high_rounded, color: _accent, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Remove Background (Chroma Key)',
                  style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
              if (_selectedClip?.effect != 'chromakey')
                TextButton(
                  onPressed: () {
                    if (_selectedClip == null) return;
                    _updateSelectedClip({'effect': 'chromakey'});
                  },
                  child: const Text('Enable'),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            children: [
              ...presets.map((preset) {
                final color = _parseHexColor(preset.$2);
                final selected = _selectedClip?.effect == 'chromakey' && _keyColor == color;
                return InkWell(
                  onTap: () {
                    if (_selectedClip == null) return;
                    setState(() => _keyColor = color);
                    _updateSelectedClip({'effect': 'chromakey', 'keyColor': preset.$2});
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 78,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      color: selected ? _accent.withValues(alpha: 0.20) : Colors.white.withValues(alpha: 0.055),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: selected ? _accent : Colors.white10),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white24)),
                          child: Icon(preset.$3, color: color.computeLuminance() > 0.5 ? Colors.black : Colors.white, size: 16),
                        ),
                        const SizedBox(height: 6),
                        Text(preset.$1, style: TextStyle(color: selected ? Colors.white : Colors.white70, fontWeight: FontWeight.w800, fontSize: 10), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                );
              }),
              SizedBox(
                width: 160,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Tolerance ${(_keyTolerance * 100).round()}%', style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w800)),
                    Slider(
                      value: _keyTolerance,
                      min: 0.1,
                      max: 1.5,
                      onChanged: (value) {
                        if (_selectedClip == null) return;
                        setState(() => _keyTolerance = value);
                        _updateSelectedClip({'keyTolerance': value});
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _transitionToolPanel() {
    final durationMs = _currentTransitionDurationMs().toDouble().clamp(180, 1200).toDouble();
    final categories = const ['Trending', 'Blur', 'Motion', 'Light', 'Classic', 'Glitch'];
    final presets = _transitionPresets
        .where((preset) => _transitionCategory == 'Trending' || preset.category == _transitionCategory)
        .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 2),
            child: Text('Clip Transition', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final category = categories[index];
                final selected = _transitionCategory == category;
                return InkWell(
                  onTap: () => setState(() => _transitionCategory = category),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: selected ? _accent.withValues(alpha: 0.20) : Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: selected ? _accent : Colors.white10),
                    ),
                    child: Text(category, style: TextStyle(color: selected ? Colors.white : Colors.white54, fontSize: 11, fontWeight: FontWeight.w800)),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: GridView.builder(
              physics: const BouncingScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 0.92,
              ),
              itemCount: presets.length,
              itemBuilder: (context, index) {
                final preset = presets[index];
                final selected = _selectedTransition == preset.id;
                return InkWell(
                  onTap: () {
                    if (_selectedClip == null) return;
                    setState(() => _selectedTransition = preset.id);
                    _updateTransitionForCurrentCut(preset.id);
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      gradient: selected ? const LinearGradient(colors: [Color(0xFF8B7CFF), Color(0xFF655BFF)]) : null,
                      color: selected ? null : Colors.white.withValues(alpha: 0.055),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: selected ? Colors.transparent : Colors.white10),
                      boxShadow: selected ? [BoxShadow(color: _accent.withValues(alpha: 0.18), blurRadius: 12)] : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: LinearGradient(colors: preset.previewColors),
                            ),
                            child: Center(child: Icon(preset.icon, color: Colors.white, size: 20)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(preset.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: selected ? Colors.white : Colors.white70, fontSize: 11, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.055),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              children: [
                const Icon(Icons.timer_outlined, color: Colors.white38, size: 16),
                const SizedBox(width: 8),
                Text('Duration ${(durationMs / 1000).toStringAsFixed(2)}s', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 11)),
                const SizedBox(width: 10),
                Expanded(
                  child: Slider(
                    value: durationMs,
                    min: 180,
                    max: 1200,
                    onChanged: _transitionTargetClip() == null ? null : (value) => _updateTransitionDurationForCurrentCut(value),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _colorToolPanel() {
    if (_selectedClip == null) {
      return const Center(child: Text('Select a clip to adjust color', style: TextStyle(color: Colors.white38, fontSize: 12)));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      children: [
        _colorSlider('Brightness', _selectedClip!.brightness, -0.5, 0.5, (v) => _updateSelectedClip({'brightness': v})),
        const SizedBox(height: 12),
        _colorSlider('Contrast', _selectedClip!.contrast, 0.5, 1.5, (v) => _updateSelectedClip({'contrast': v})),
        const SizedBox(height: 12),
        _colorSlider('Saturation', _selectedClip!.saturation, 0.0, 2.0, (v) => _updateSelectedClip({'saturation': v})),
        const SizedBox(height: 12),
        InkWell(
          onTap: () {
            setState(() {
              _selectedClip = _selectedClip!.copyWith(brightness: 0, contrast: 1, saturation: 1);
              _updateSelectedClip({'brightness': 0.0, 'contrast': 1.0, 'saturation': 1.0});
            });
          },
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.055), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
            child: const Center(child: Text('Reset Color', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13))),
          ),
        ),
      ],
    );
  }

  Widget _colorSlider(String label, double value, double min, double max, ValueChanged<double> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label ${value.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w800)),
        Slider(value: value, min: min, max: max, onChanged: onChanged),
      ],
    );
  }

  Widget _panelButton(IconData icon, String label, VoidCallback onTap, {bool selected = false, bool danger = false}) {
    final iconColor = danger ? Colors.redAccent : Colors.white;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: 76,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            gradient: selected ? const LinearGradient(colors: [_accent, _accent2]) : null,
            color: selected ? null : Colors.white.withValues(alpha: 0.055),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? Colors.transparent : Colors.white10),
            boxShadow: selected ? [BoxShadow(color: _accent.withValues(alpha: 0.18), blurRadius: 12)] : null,
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: selected ? Colors.white : iconColor, size: 22),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: selected ? Colors.white : (danger ? Colors.redAccent : Colors.white70), fontSize: 10.5, fontWeight: FontWeight.w800),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _metricCard(String label, String value) {
    return Container(
      width: 92,
      margin: const EdgeInsets.only(right: 9),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.045), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(label, style: const TextStyle(color: Colors.white38, fontSize: 10, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
      ]),
    );
  }

  List<_TransitionPreset> get _transitionPresets => const [
        _TransitionPreset('none', 'None', 'Classic', Icons.block_rounded, [Color(0xFF2C2C33), Color(0xFF1A1A20)]),
        _TransitionPreset('fade', 'Fade', 'Classic', Icons.tonality_rounded, [Color(0xFF4B5563), Color(0xFF111827)]),
        _TransitionPreset('dissolve', 'Dissolve', 'Classic', Icons.blur_on_rounded, [Color(0xFF64748B), Color(0xFF1E293B)]),
        _TransitionPreset('signal_glitch_2', 'Signal Glitch 2', 'Glitch', Icons.bolt_rounded, [Color(0xFF00E5FF), Color(0xFFFF5E8A)]),
        _TransitionPreset('soda_spin', 'Soda Spin', 'Motion', Icons.rotate_right_rounded, [Color(0xFFFFC857), Color(0xFFEF476F)]),
        _TransitionPreset('stretch_blur', 'Stretch Blur', 'Blur', Icons.blur_linear_rounded, [Color(0xFFCBD5E1), Color(0xFF64748B)]),
        _TransitionPreset('swoosh_left', 'Swoosh Left', 'Motion', Icons.arrow_forward_rounded, [Color(0xFF7DD3FC), Color(0xFF2563EB)]),
        _TransitionPreset('tremble_zoom', 'Tremble Zoom', 'Motion', Icons.zoom_in_map_rounded, [Color(0xFFA78BFA), Color(0xFF3B82F6)]),
        _TransitionPreset('thunderous_impact', 'Thunderous Impact', 'Motion', Icons.flash_on_rounded, [Color(0xFF0EA5E9), Color(0xFFF59E0B)]),
        _TransitionPreset('matte_snapshots', 'Matte Snapshots', 'Light', Icons.photo_size_select_large_rounded, [Color(0xFFF8FAFC), Color(0xFFE2E8F0)]),
        _TransitionPreset('shred_glitch', 'Shred Glitch', 'Glitch', Icons.grid_view_rounded, [Color(0xFF22D3EE), Color(0xFF8B5CF6)]),
        _TransitionPreset('vignette_circle', 'Vignette Circle', 'Classic', Icons.circle_outlined, [Color(0xFF111827), Color(0xFF374151)]),
        _TransitionPreset('comic_cut', 'Comic Cut', 'Motion', Icons.auto_awesome_mosaic_rounded, [Color(0xFFF59E0B), Color(0xFFDB2777)]),
        _TransitionPreset('burned_portal', 'Burned Portal', 'Light', Icons.local_fire_department_rounded, [Color(0xFFF97316), Color(0xFF7C2D12)]),
        _TransitionPreset('white_fade', 'White Fade', 'Light', Icons.light_mode_rounded, [Color(0xFFFFFFFF), Color(0xFFE5E7EB)]),
        _TransitionPreset('blink', 'Blink', 'Classic', Icons.visibility_rounded, [Color(0xFF0F172A), Color(0xFF64748B)]),
        _TransitionPreset('shaky_inhale', 'Shaky Inhale', 'Motion', Icons.vibration_rounded, [Color(0xFF1E293B), Color(0xFF64748B)]),
        _TransitionPreset('blur_swipe', 'Blur Swipe', 'Blur', Icons.swipe_rounded, [Color(0xFFD1D5DB), Color(0xFF4B5563)]),
        _TransitionPreset('slide', 'Slide', 'Motion', Icons.arrow_forward_rounded, [Color(0xFF7B6CFF), Color(0xFF4B46FF)]),
        _TransitionPreset('wipe', 'Wipe', 'Classic', Icons.rectangle_outlined, [Color(0xFF1D4ED8), Color(0xFF0EA5E9)]),
        _TransitionPreset('zoom', 'Zoom', 'Motion', Icons.zoom_in_map_rounded, [Color(0xFFA78BFA), Color(0xFF06B6D4)]),
        _TransitionPreset('flip', 'Flip', 'Motion', Icons.flip_rounded, [Color(0xFF8B7CFF), Color(0xFF655BFF)]),
        _TransitionPreset('spin', 'Spin', 'Motion', Icons.rotate_right_rounded, [Color(0xFFF59E0B), Color(0xFFEF4444)]),
      ];

  List<_TextPack> get _textPacks => const [
        _TextPack(
          id: 'clean',
          title: 'Clean',
          sample: 'Clean subtitle',
          font: 'normal',
          color: '#FFFFFF',
          bgColor: '#000000',
          bgOpacity: 0.18,
          strokeColor: '#000000',
          strokeWidth: 0.0,
          shadowColor: '#000000',
          shadowBlur: 4.0,
          fontSize: 30,
          previewColors: [Color(0xFF2F3748), Color(0xFF111318)],
        ),
        _TextPack(
          id: 'pop',
          title: 'Pop',
          sample: 'Make it pop',
          font: 'bold',
          color: '#FFF176',
          bgColor: '#3D1B7A',
          bgOpacity: 0.55,
          strokeColor: '#FFFFFF',
          strokeWidth: 1.4,
          shadowColor: '#240046',
          shadowBlur: 8.0,
          fontSize: 34,
          previewColors: [Color(0xFF7C5CFF), Color(0xFF4520A8)],
        ),
        _TextPack(
          id: 'neon',
          title: 'Neon',
          sample: 'Night neon',
          font: 'bold',
          color: '#9EFBFF',
          bgColor: '#09141A',
          bgOpacity: 0.46,
          strokeColor: '#00E5FF',
          strokeWidth: 1.2,
          shadowColor: '#00E5FF',
          shadowBlur: 12.0,
          fontSize: 32,
          previewColors: [Color(0xFF0F172A), Color(0xFF164E63)],
        ),
        _TextPack(
          id: 'mono',
          title: 'Mono',
          sample: 'Tech mono',
          font: 'mono',
          color: '#E2E8F0',
          bgColor: '#020617',
          bgOpacity: 0.62,
          strokeColor: '#475569',
          strokeWidth: 0.8,
          shadowColor: '#000000',
          shadowBlur: 3.0,
          fontSize: 28,
          previewColors: [Color(0xFF111827), Color(0xFF1F2937)],
        ),
        _TextPack(
          id: 'italic',
          title: 'Italic',
          sample: 'Elegant italic',
          font: 'italic',
          color: '#FFFFFF',
          bgColor: '#7F1D1D',
          bgOpacity: 0.42,
          strokeColor: '#FECACA',
          strokeWidth: 0.8,
          shadowColor: '#000000',
          shadowBlur: 6.0,
          fontSize: 32,
          previewColors: [Color(0xFF7F1D1D), Color(0xFF450A0A)],
        ),
        _TextPack(
          id: 'headline',
          title: 'Headline',
          sample: 'Big headline',
          font: 'bold',
          color: '#FFFFFF',
          bgColor: '#111827',
          bgOpacity: 0.78,
          strokeColor: '#F59E0B',
          strokeWidth: 1.4,
          shadowColor: '#000000',
          shadowBlur: 10.0,
          fontSize: 36,
          previewColors: [Color(0xFFF59E0B), Color(0xFF7C2D12)],
        ),
        _TextPack(
          id: 'glass',
          title: 'Glass',
          sample: 'Glass title',
          font: 'normal',
          color: '#F8FAFC',
          bgColor: '#94A3B8',
          bgOpacity: 0.22,
          strokeColor: '#E2E8F0',
          strokeWidth: 0.6,
          shadowColor: '#0F172A',
          shadowBlur: 8.0,
          fontSize: 30,
          previewColors: [Color(0xFF334155), Color(0xFF0F172A)],
        ),
        _TextPack(
          id: 'cinema',
          title: 'Cinema',
          sample: 'Cinematic line',
          font: 'bold',
          color: '#FDE68A',
          bgColor: '#111111',
          bgOpacity: 0.72,
          strokeColor: '#78350F',
          strokeWidth: 1.0,
          shadowColor: '#000000',
          shadowBlur: 10.0,
          fontSize: 32,
          previewColors: [Color(0xFF1C1917), Color(0xFF78350F)],
        ),
        _TextPack(
          id: 'royal',
          title: 'Royal',
          sample: 'Royal mood',
          font: 'bold',
          color: '#FFFFFF',
          bgColor: '#312E81',
          bgOpacity: 0.68,
          strokeColor: '#C4B5FD',
          strokeWidth: 1.2,
          shadowColor: '#1E1B4B',
          shadowBlur: 9.0,
          fontSize: 34,
          previewColors: [Color(0xFF4C1D95), Color(0xFF1E1B4B)],
        ),
        _TextPack(
          id: 'sport',
          title: 'Sport',
          sample: 'Match day',
          font: 'bold',
          color: '#FFFFFF',
          bgColor: '#B91C1C',
          bgOpacity: 0.84,
          strokeColor: '#FCA5A5',
          strokeWidth: 1.0,
          shadowColor: '#450A0A',
          shadowBlur: 7.0,
          fontSize: 34,
          previewColors: [Color(0xFFB91C1C), Color(0xFF450A0A)],
        ),
        _TextPack(
          id: 'aqua',
          title: 'Aqua',
          sample: 'Fresh aqua',
          font: 'normal',
          color: '#ECFEFF',
          bgColor: '#155E75',
          bgOpacity: 0.56,
          strokeColor: '#67E8F9',
          strokeWidth: 0.8,
          shadowColor: '#083344',
          shadowBlur: 8.0,
          fontSize: 30,
          previewColors: [Color(0xFF0891B2), Color(0xFF164E63)],
        ),
        _TextPack(
          id: 'social',
          title: 'Social',
          sample: 'Swipe up now',
          font: 'bold',
          color: '#111827',
          bgColor: '#F9FAFB',
          bgOpacity: 0.88,
          strokeColor: '#111827',
          strokeWidth: 0.0,
          shadowColor: '#111827',
          shadowBlur: 4.0,
          fontSize: 30,
          previewColors: [Color(0xFFF9FAFB), Color(0xFFD1D5DB)],
        ),
        _TextPack(
          id: 'typewriter',
          title: 'Typewriter',
          sample: 'Old school note',
          font: 'mono',
          color: '#FAFAF9',
          bgColor: '#292524',
          bgOpacity: 0.78,
          strokeColor: '#78716C',
          strokeWidth: 0.8,
          shadowColor: '#000000',
          shadowBlur: 4.0,
          fontSize: 28,
          previewColors: [Color(0xFF44403C), Color(0xFF1C1917)],
        ),
        _TextPack(
          id: 'cleanline',
          title: 'Cleanline',
          sample: 'Minimal lower third',
          font: 'normal',
          color: '#FFFFFF',
          bgColor: '#0F172A',
          bgOpacity: 0.44,
          strokeColor: '#38BDF8',
          strokeWidth: 0.6,
          shadowColor: '#020617',
          shadowBlur: 5.0,
          fontSize: 28,
          previewColors: [Color(0xFF0F172A), Color(0xFF1D4ED8)],
        ),
        _TextPack(
          id: 'retro',
          title: 'Retro',
          sample: 'Retro vibes',
          font: 'bold',
          color: '#FCD34D',
          bgColor: '#78350F',
          bgOpacity: 0.72,
          strokeColor: '#FFF7ED',
          strokeWidth: 1.0,
          shadowColor: '#451A03',
          shadowBlur: 8.0,
          fontSize: 32,
          previewColors: [Color(0xFF92400E), Color(0xFF451A03)],
        ),
        _TextPack(
          id: 'gaming',
          title: 'Gaming',
          sample: 'LEVEL UP',
          font: 'bold',
          color: '#A7F3D0',
          bgColor: '#111827',
          bgOpacity: 0.76,
          strokeColor: '#10B981',
          strokeWidth: 1.2,
          shadowColor: '#000000',
          shadowBlur: 10.0,
          fontSize: 36,
          previewColors: [Color(0xFF111827), Color(0xFF065F46)],
        ),
        _TextPack(
          id: 'lux',
          title: 'Lux',
          sample: 'Luxury title',
          font: 'italic',
          color: '#FEF3C7',
          bgColor: '#1F2937',
          bgOpacity: 0.58,
          strokeColor: '#D97706',
          strokeWidth: 0.8,
          shadowColor: '#111827',
          shadowBlur: 9.0,
          fontSize: 34,
          previewColors: [Color(0xFF1F2937), Color(0xFF92400E)],
        ),
        _TextPack(
          id: 'vlog',
          title: 'Vlog',
          sample: 'Daily vlog',
          font: 'normal',
          color: '#111827',
          bgColor: '#FFFFFF',
          bgOpacity: 0.9,
          strokeColor: '#FFFFFF',
          strokeWidth: 0.0,
          shadowColor: '#111827',
          shadowBlur: 3.0,
          fontSize: 28,
          previewColors: [Color(0xFFFFFFFF), Color(0xFFD1D5DB)],
        ),
        _TextPack(
          id: 'alert',
          title: 'Alert',
          sample: 'Breaking now',
          font: 'bold',
          color: '#FFFFFF',
          bgColor: '#991B1B',
          bgOpacity: 0.92,
          strokeColor: '#FCA5A5',
          strokeWidth: 0.8,
          shadowColor: '#450A0A',
          shadowBlur: 7.0,
          fontSize: 30,
          previewColors: [Color(0xFF991B1B), Color(0xFF450A0A)],
        ),
        _TextPack(
          id: 'skyline',
          title: 'Skyline',
          sample: 'Night city',
          font: 'normal',
          color: '#E0F2FE',
          bgColor: '#082F49',
          bgOpacity: 0.62,
          strokeColor: '#38BDF8',
          strokeWidth: 0.8,
          shadowColor: '#082F49',
          shadowBlur: 8.0,
          fontSize: 30,
          previewColors: [Color(0xFF082F49), Color(0xFF0EA5E9)],
        ),
        _TextPack(
          id: 'soft',
          title: 'Soft',
          sample: 'Soft mood',
          font: 'italic',
          color: '#FFFFFF',
          bgColor: '#9D174D',
          bgOpacity: 0.32,
          strokeColor: '#F9A8D4',
          strokeWidth: 0.6,
          shadowColor: '#500724',
          shadowBlur: 8.0,
          fontSize: 28,
          previewColors: [Color(0xFF9D174D), Color(0xFF4A044E)],
        ),
        _TextPack(
          id: 'minimal',
          title: 'Minimal',
          sample: 'Minimal tag',
          font: 'normal',
          color: '#F8FAFC',
          bgColor: '#0F172A',
          bgOpacity: 0.18,
          strokeColor: '#CBD5E1',
          strokeWidth: 0.5,
          shadowColor: '#020617',
          shadowBlur: 3.0,
          fontSize: 26,
          previewColors: [Color(0xFF0F172A), Color(0xFF334155)],
        ),
      ];

  Widget _fontButton(String label, String value) {
    final selected = _selectedTextLayer?['font'] == value;
    return GestureDetector(
      onTap: () => _updateSelectedTextLayer({'font': value}),
      child: Container(
        margin: const EdgeInsets.only(right: 9),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? _accent.withValues(alpha: 0.20) : Colors.white.withValues(alpha: 0.055),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? _accent : Colors.white10),
        ),
        child: Center(child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800))),
      ),
    );
  }

  Widget _paletteDot(Color color) {
    return GestureDetector(
      onTap: () {
        final a = (color.a * 255).round();
        final r = (color.r * 255).round();
        final g = (color.g * 255).round();
        final b = (color.b * 255).round();
        final argb = (a << 24) | (r << 16) | (g << 8) | b;
        final hex = '#${argb.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
        setState(() {
          _selectedColor = color;
          _hexColor = hex;
        });
        _updateSelectedTextLayer({'color': hex});
      },
      child: Container(
        width: 44,
        margin: const EdgeInsets.only(right: 9),
        decoration: BoxDecoration(shape: BoxShape.circle, color: color, border: Border.all(color: _selectedColor == color ? _accent : Colors.white24, width: 3)),
      ),
    );
  }

  Widget _hexInput() {
    return Container(
      width: 104,
      margin: const EdgeInsets.only(right: 9),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.055), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
      child: Center(
        child: TextFormField(
          initialValue: _hexColor,
          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
          decoration: const InputDecoration(border: InputBorder.none, isDense: true),
          textCapitalization: TextCapitalization.characters,
          onChanged: (value) => _hexColor = value,
          onFieldSubmitted: _applyHexColor,
        ),
      ),
    );
  }

  Widget _effectCard(String label, IconData icon, List<Color> colors, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: 96,
        margin: const EdgeInsets.only(right: 9),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: LinearGradient(colors: colors), border: Border.all(color: Colors.white12)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: Colors.white, size: 26),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _filterCard(String label, String value) {
    final selected = _selectedClip?.filter == value;
    return InkWell(
      onTap: () => _updateSelectedClip({'filter': value}),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: 84,
        margin: const EdgeInsets.only(right: 9),
        decoration: BoxDecoration(
          color: selected ? _accent.withValues(alpha: 0.18) : Colors.white.withValues(alpha: 0.055),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? _accent : Colors.white10),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(width: 46, height: 30, decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), gradient: const LinearGradient(colors: [Color(0xFF6D5DFB), Color(0xFFFFB86B)]))),
          const SizedBox(height: 7),
          Text(label, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 11)),
        ]),
      ),
    );
  }

  Color _parseHexColor(String value) {
    final normalized = value.replaceAll('#', '').trim();
    final parsed = normalized.length == 6
        ? int.tryParse('FF$normalized', radix: 16)
        : normalized.length == 8
            ? int.tryParse(normalized, radix: 16)
            : null;
    return parsed == null ? Colors.white : Color(parsed);
  }

  ColorFilter _chromaKeyFilter(Color color, double tolerance) {
    final r = color.r;
    final g = color.g;
    final b = color.b;
    final scale = tolerance.clamp(0.1, 2.0);
    return ColorFilter.matrix(<double>[
      1 - r * scale, -g * scale, -b * scale, 0, 255 * r * scale,
      -r * scale, 1 - g * scale, -b * scale, 0, 255 * g * scale,
      -r * scale, -g * scale, 1 - b * scale, 0, 255 * b * scale,
      -r * scale, -g * scale, -b * scale, 1, 255 * scale,
    ]);
  }

  void _applyHexColor(String value) {
    final normalized = value.replaceAll('#', '').trim();
    if (normalized.length != 6) return;
    final parsed = int.tryParse('FF$normalized', radix: 16);
    if (parsed == null) return;
    final hex = '#${normalized.toUpperCase()}';
    setState(() {
      _selectedColor = Color(parsed);
      _hexColor = hex;
    });
    _updateSelectedTextLayer({'color': hex});
  }

  Widget _mainToolBar() {
    final tools = _mainTools;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      height: 92 + bottomInset,
      padding: EdgeInsets.fromLTRB(10, 8, 10, 16 + bottomInset),
      decoration: const BoxDecoration(color: Colors.black, border: Border(top: BorderSide(color: _stroke))),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.035),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white10),
        ),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          itemCount: tools.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final tool = tools[index];
            final selected = tool.label == _activeTool;
            return InkWell(
              onTap: () => setState(() => _activeTool = tool.label),
              borderRadius: BorderRadius.circular(22),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: selected ? 96 : 82,
                decoration: BoxDecoration(
                  gradient: selected ? const LinearGradient(colors: [_accent, _accent2]) : null,
                  color: selected ? null : Colors.transparent,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: selected ? [BoxShadow(color: _accent.withValues(alpha: 0.22), blurRadius: 16)] : null,
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: selected ? Colors.white.withValues(alpha: 0.18) : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(tool.icon, color: selected ? Colors.white : Colors.white54, size: 20),
                  ),
                  const SizedBox(height: 6),
                  Text(tool.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: selected ? Colors.white : Colors.white54, fontSize: 10.5, fontWeight: FontWeight.w800)),
                ]),
              ),
            );
          },
        ),
      ),
    );
  }

  List<_EditorTool> get _mainTools => const [
        _EditorTool(Icons.tune_rounded, 'Edit'),
        _EditorTool(Icons.music_note_rounded, 'Audio'),
        _EditorTool(Icons.title_rounded, 'Text'),
        _EditorTool(Icons.picture_in_picture_alt_rounded, 'PIP'),
        _EditorTool(Icons.palette_rounded, 'Color'),
        _EditorTool(Icons.auto_awesome_rounded, 'Effects'),
        _EditorTool(Icons.filter_vintage_rounded, 'Filters'),
        _EditorTool(Icons.crop_free_rounded, 'Canvas'),
        _EditorTool(Icons.auto_fix_high_rounded, 'Remove BG'),
        _EditorTool(Icons.animation_rounded, 'Transition'),
      ];

  static const Set<String> _validTools = {
    'Edit',
    'Audio',
    'Text',
    'PIP',
    'Color',
    'Effects',
    'Filters',
    'Canvas',
    'Remove BG',
    'Transition',
  };

  static const Set<String> _validRatios = {
    '9:16',
    '16:9',
    '1:1',
    '4:3',
    '3:4',
  };


  void _showEditorSheet({
    required String title,
    required String subtitle,
    required Widget Function(BuildContext context, StateSetter setSheetState) builder,
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
            decoration: const BoxDecoration(
              color: _surface2,
              borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              border: Border(top: BorderSide(color: _stroke)),
            ),
            child: SafeArea(
              top: false,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)),
                  ),
                ),
                Text(title, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 13)),
                const SizedBox(height: 22),
                builder(ctx, setSheetState),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Future<String?> _thumbnailPath(ClipModel clip) {
    if (clip.type == 'image') return Future<String?>.value(clip.filePath);
    return _thumbnailFutures.putIfAbsent(clip.id, () async {
      try {
        final tempDir = await getTemporaryDirectory();
        return await VideoThumbnail.thumbnailFile(
          video: clip.filePath,
          thumbnailPath: tempDir.path,
          imageFormat: ImageFormat.JPEG,
          maxHeight: 160,
          quality: 75,
        );
      } catch (_) {
        return null;
      }
    });
  }

  List<ClipModel> get _orderedClips => _project == null
      ? const []
      : (List<ClipModel>.from(_project!.clips)..sort((a, b) => a.orderIndex.compareTo(b.orderIndex)));

  List<Map<String, dynamic>> get _textLayers {
    final raw = _project?.exportSettings['textLayers'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Map<String, dynamic>? get _selectedTextLayer {
    final id = _selectedTextId;
    if (id == null) return null;
    for (final layer in _textLayers) {
      if (layer['id'] == id) return layer;
    }
    return null;
  }

  Future<void> _saveTextLayers(List<Map<String, dynamic>> layers) async {
    if (_project == null) return;
    final settings = Map<String, dynamic>.from(_project!.exportSettings);
    settings['textLayers'] = layers;
    setState(() => _project = _project!.copyWith(exportSettings: settings, updatedAt: DateTime.now()));
    await _saveProject();
  }

  List<Map<String, dynamic>> get _pipLayers {
    final raw = _project?.exportSettings['pipLayers'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Map<String, dynamic>? get _selectedPipLayer {
    final id = _selectedPipId;
    if (id == null) return null;
    for (final layer in _pipLayers) {
      if (layer['id'] == id) return layer;
    }
    return null;
  }

  Future<void> _savePipLayers(List<Map<String, dynamic>> layers) async {
    if (_project == null) return;
    final settings = Map<String, dynamic>.from(_project!.exportSettings);
    settings['pipLayers'] = layers;
    setState(() => _project = _project!.copyWith(exportSettings: settings, updatedAt: DateTime.now()));
    await _saveProject();
  }

  Future<void> _setPipLayerPatch(String id, Map<String, dynamic> patch, {bool save = true}) async {
    final layers = _pipLayers.map((layer) => layer['id'] == id ? {...layer, ...patch} : layer).toList();
    if (_project == null) return;
    final settings = Map<String, dynamic>.from(_project!.exportSettings);
    settings['pipLayers'] = layers;
    setState(() => _project = _project!.copyWith(exportSettings: settings, updatedAt: DateTime.now()));
    if (save) {
      await _saveProject();
    } else {
      _scheduleAutosave();
    }
  }

  Future<void> _addPipFromMedia(bool video) async {
    if (_project == null) return;
    try {
      XFile? picked;
      if (video) {
        picked = await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 10));
      } else {
        picked = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 3840, maxHeight: 2160);
      }
      if (picked == null) return;
      final appDir = await getApplicationDocumentsDirectory();
      final savedFile = await File(picked.path).copy('${appDir.path}/${const Uuid().v4()}_${picked.name}');
      var durationMs = 5000;
      if (video) {
        final tempController = VideoPlayerController.file(savedFile);
        await tempController.initialize();
        durationMs = tempController.value.duration.inMilliseconds.clamp(1000, 30000).toInt();
        await tempController.dispose();
      }
      final id = const Uuid().v4();
      final layer = <String, dynamic>{
        'id': id,
        'path': savedFile.path,
        'type': video ? 'video' : 'image',
        'startMs': _timelinePlayheadMs,
        'durationMs': durationMs,
        'x': 0.78,
        'y': 0.24,
        'scale': 0.34,
        'opacity': 1.0,
      };
      _selectedPipId = id;
      await _savePipLayers([..._pipLayers, layer]);
      if (mounted) {
        setState(() => _activeTool = 'PIP');
        SnackbarHelper.showSuccess(context, 'PIP added');
      }
    } catch (error) {
      if (mounted) SnackbarHelper.showError(context, 'Failed to add PIP: $error');
    }
  }

  Future<void> _moveSelectedPipTo(double x, double y) async {
    final layer = _selectedPipLayer;
    if (layer == null) return;
    await _setPipLayerPatch(layer['id'].toString(), {'x': x, 'y': y});
  }

  Future<void> _resizeSelectedPip(double scale) async {
    final layer = _selectedPipLayer;
    if (layer == null) return;
    await _setPipLayerPatch(layer['id'].toString(), {'scale': scale.clamp(0.15, 0.75)});
  }

  int get _voiceTrackCount => _audioTracks.where((track) => (track['name']?.toString() ?? '').toLowerCase().startsWith('voiceover')).length;

  Future<void> _duplicateSelectedPipLayer() async {
    final layer = _selectedPipLayer;
    if (layer == null) return;
    final copy = Map<String, dynamic>.from(layer)
      ..['id'] = const Uuid().v4()
      ..['x'] = (((layer['x'] as num?)?.toDouble() ?? 0.78) - 0.08).clamp(0.0, 1.0)
      ..['y'] = (((layer['y'] as num?)?.toDouble() ?? 0.24) + 0.08).clamp(0.0, 1.0);
    _selectedPipId = copy['id']?.toString();
    await _savePipLayers([..._pipLayers, copy]);
  }

  Future<void> _deleteSelectedPipLayer() async {
    final id = _selectedPipId;
    if (id == null) return;
    final layers = _pipLayers.where((layer) => layer['id'] != id).toList();
    _selectedPipId = null;
    await _savePipLayers(layers);
  }

  Future<void> _toggleVoiceRecording() async {
    if (_project == null) return;
    try {
      if (_isRecordingVoice) {
        final savedPath = await _voiceRecorder.stop();
        if (savedPath == null || savedPath.isEmpty) throw Exception('Voice file missing');
        final id = const Uuid().v4();
        final track = <String, dynamic>{
          'id': id,
          'path': savedPath,
          'name': 'Voiceover ${_voiceTrackCount + 1}',
          'startMs': _voiceRecordingStartMs,
          'volume': 1.0,
          'fadeInMs': 80,
          'fadeOutMs': 120,
        };
        _selectedAudioId = id;
        await _saveAudioTracks([..._audioTracks, track]);
        if (!mounted) return;
        setState(() => _isRecordingVoice = false);
        SnackbarHelper.showSuccess(context, 'Voiceover added');
        return;
      }

      final hasPermission = await _voiceRecorder.hasPermission();
      if (!hasPermission) {
        if (mounted) SnackbarHelper.showError(context, 'Microphone permission denied');
        return;
      }
      final appDir = await getApplicationDocumentsDirectory();
      final path = '${appDir.path}/voice_${const Uuid().v4()}.m4a';
      _voiceRecordingStartMs = _timelinePlayheadMs;
      await _voiceRecorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 128000,
          sampleRate: 44100,
        ),
        path: path,
      );
      if (!mounted) return;
      setState(() => _isRecordingVoice = true);
      SnackbarHelper.showInfo(context, 'Recording voiceover... tap again to stop');
    } catch (error) {
      if (mounted) SnackbarHelper.showError(context, 'Voice recording failed: $error');
    }
  }

  List<Map<String, dynamic>> get _audioTracks {
    final raw = _project?.exportSettings['audioTracks'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Map<String, dynamic>? get _selectedAudioTrack {
    final id = _selectedAudioId;
    if (id == null) return _audioTracks.isEmpty ? null : _audioTracks.first;
    for (final track in _audioTracks) {
      if (track['id'] == id) return track;
    }
    return _audioTracks.isEmpty ? null : _audioTracks.first;
  }

  Future<void> _saveAudioTracks(List<Map<String, dynamic>> tracks) async {
    if (_project == null) return;
    final settings = Map<String, dynamic>.from(_project!.exportSettings);
    settings['audioTracks'] = tracks;
    setState(() => _project = _project!.copyWith(exportSettings: settings, updatedAt: DateTime.now()));
    await _saveProject();
  }

  double _snapMs(double value) => (value / 100).round() * 100;

  String _fmt(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final centiseconds = (duration.inMilliseconds.remainder(1000) ~/ 10).toString().padLeft(2, '0');
    return '$minutes:$seconds.$centiseconds';
  }
}

class _ClipHistoryEntry {
  const _ClipHistoryEntry({
    required this.clips,
    required this.selectedClipId,
    required this.timelinePlayheadMs,
  });

  final List<ClipModel> clips;
  final String? selectedClipId;
  final int timelinePlayheadMs;
}

class _TransitionPreviewState {
  const _TransitionPreviewState({
    required this.transition,
    required this.progress,
    required this.selectedClip,
    required this.otherClip,
    required this.selectedClipOnTop,
    required this.otherSourceMs,
  });

  final String transition;
  final double progress;
  final ClipModel selectedClip;
  final ClipModel otherClip;
  final bool selectedClipOnTop;
  final int otherSourceMs;
}

class _TransitionPreset {
  const _TransitionPreset(this.id, this.title, this.category, this.icon, this.previewColors);

  final String id;
  final String title;
  final String category;
  final IconData icon;
  final List<Color> previewColors;
}

class _TextPack {
  const _TextPack({
    required this.id,
    required this.title,
    required this.sample,
    required this.font,
    required this.color,
    required this.bgColor,
    required this.bgOpacity,
    required this.strokeColor,
    required this.strokeWidth,
    required this.shadowColor,
    required this.shadowBlur,
    required this.fontSize,
    required this.previewColors,
  });

  final String id;
  final String title;
  final String sample;
  final String font;
  final String color;
  final String bgColor;
  final double bgOpacity;
  final String strokeColor;
  final double strokeWidth;
  final String shadowColor;
  final double shadowBlur;
  final double fontSize;
  final List<Color> previewColors;
}

class _EditorTool {
  const _EditorTool(this.icon, this.label);

  final IconData icon;
  final String label;
}
