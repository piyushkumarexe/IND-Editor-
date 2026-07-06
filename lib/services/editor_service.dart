import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;

import 'package:easy_video_editor/easy_video_editor.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/project_model.dart';

class ExportException implements Exception {
  ExportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class EditorService {
  static const String _androidFontFile = '/system/fonts/Roboto-Regular.ttf';

  String? _lastFfmpegError;

  Future<Map<String, String>?> splitVideo(String inputPath, int splitAtMs) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final id = const Uuid().v4();
      final part1Path = '${appDir.path}/split_${id}_part1.mp4';
      final part2Path = '${appDir.path}/split_${id}_part2.mp4';

      final metadata = await VideoEditorBuilder(videoPath: inputPath).getVideoMetadata();
      final totalMs = metadata.duration;
      if (splitAtMs <= 0 || splitAtMs >= totalMs) return null;

      final part1Result = await VideoEditorBuilder(videoPath: inputPath)
          .trim(startTimeMs: 0, endTimeMs: splitAtMs)
          .export();
      if (part1Result == null) return null;
      await File(part1Result).copy(part1Path);
      await _deleteIfExists(part1Result);

      final part2Result = await VideoEditorBuilder(videoPath: inputPath)
          .trim(startTimeMs: splitAtMs, endTimeMs: totalMs)
          .export();
      if (part2Result == null) return null;
      await File(part2Result).copy(part2Path);
      await _deleteIfExists(part2Result);

      return {'part1': part1Path, 'part2': part2Path};
    } catch (error, stackTrace) {
      _log('Split video failed', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  Future<String?> reverseVideo(String inputPath) async {
    _lastFfmpegError = null;
    try {
      final source = File(inputPath);
      if (!await source.exists()) {
        throw ExportException('Source clip does not exist.');
      }
      final appDir = await getApplicationDocumentsDirectory();
      final outputPath = '${appDir.path}/reverse_${const Uuid().v4()}.mp4';
      final hasAudio = await _hasAudioStream(inputPath);
      final args = <String>[
        '-y',
        '-i',
        inputPath,
        '-vf',
        'reverse',
        if (hasAudio) ...[
          '-af',
          'areverse',
        ] else ...[
          '-an',
        ],
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '24',
        if (hasAudio) ...[
          '-c:a',
          'aac',
          '-b:a',
          '128k',
        ],
        '-movflags',
        '+faststart',
        outputPath,
      ];
      final ok = await _runFfmpeg(args, label: 'reverse clip');
      if (!ok) throw ExportException(_lastFfmpegError ?? 'Failed to reverse clip.');
      return outputPath;
    } on ExportException {
      rethrow;
    } catch (error) {
      throw ExportException('Failed to reverse clip: $error');
    }
  }

  Future<String?> exportProject({
    required List<ClipModel> clips,
    List<Map<String, dynamic>> textLayers = const [],
    List<Map<String, dynamic>> audioTracks = const [],
    List<Map<String, dynamic>> pipLayers = const [],
    required String resolution,
    int fps = 30,
    required void Function(double progress) onProgress,
  }) async {
    _lastFfmpegError = null;
    final orderedClips = List<ClipModel>.from(clips)
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    if (orderedClips.isEmpty) {
      throw ExportException('No clips in timeline. Add media before exporting.');
    }

    final appDir = await getApplicationDocumentsDirectory();
    final exportsDir = Directory('${appDir.path}/exports');
    final tempDir = Directory('${appDir.path}/export_work/${const Uuid().v4()}');
    await exportsDir.create(recursive: true);
    await tempDir.create(recursive: true);

    final preparedPaths = <String>[];
    try {
      onProgress(0.02);
      final size = _targetSize(resolution);

      for (var i = 0; i < orderedClips.length; i++) {
        final clip = orderedClips[i];
        if (!await File(clip.filePath).exists()) {
          throw ExportException('Missing media file for clip ${i + 1}. Re-import it and try again.');
        }

        final preparedPath = '${tempDir.path}/clip_${i}_${const Uuid().v4()}.mp4';
        final prepared = clip.type == 'image'
            ? await _prepareImageClip(clip, preparedPath, size, fps)
            : await _prepareVideoClip(clip, preparedPath, size, fps);

        if (!prepared) {
          throw ExportException(_lastFfmpegError ?? 'Failed to prepare clip ${i + 1}.');
        }

        preparedPaths.add(preparedPath);
        onProgress(0.05 + (0.55 * (i + 1) / orderedClips.length));
      }

      final combinedPath = preparedPaths.length == 1
          ? preparedPaths.first
          : '${tempDir.path}/combined_${const Uuid().v4()}.mp4';

      if (preparedPaths.length > 1) {
        final cutTransitions = <String>[];
        final transitionDurationsSec = <double>[];
        for (var i = 0; i < orderedClips.length - 1; i++) {
          final leading = orderedClips[i];
          final trailing = orderedClips[i + 1];
          final leadingTransition = leading.transition.toLowerCase();
          final trailingTransition = trailing.transition.toLowerCase();
          final resolvedTransition = leadingTransition != 'none' ? leadingTransition : trailingTransition;
          final resolvedDurationMs = leadingTransition != 'none'
              ? leading.transitionMs
              : trailingTransition != 'none'
                  ? trailing.transitionMs
                  : 360;
          cutTransitions.add(resolvedTransition);
          transitionDurationsSec.add(resolvedDurationMs / 1000);
        }
        final clipDurationsSec = orderedClips
            .map((clip) => clip.effectiveDurationMs / 1000)
            .toList(growable: false);
        final concatenated = await _concatVideosWithTransitions(
          preparedPaths,
          combinedPath,
          cutTransitions,
          transitionDurationsSec,
          clipDurationsSec,
          fps,
        );
        if (!concatenated) {
          throw ExportException(_lastFfmpegError ?? 'Failed to combine clips.');
        }
      }

      onProgress(0.75);
      final outputPath = '${exportsDir.path}/export_${const Uuid().v4()}.mp4';
      final pipPath = '${tempDir.path}/pip_${const Uuid().v4()}.mp4';
      final pipRenderedPath = pipLayers.isEmpty ? combinedPath : pipPath;
      if (pipLayers.isNotEmpty) {
        final pipApplied = await _applyPipLayers(combinedPath, pipPath, pipLayers, fps);
        if (!pipApplied) {
          throw ExportException(_lastFfmpegError ?? 'Failed to apply PIP layers.');
        }
      }
      final visualPath = audioTracks.isEmpty ? outputPath : '${tempDir.path}/visual_${const Uuid().v4()}.mp4';
      final textRendered = await _applyTextOverlays(pipRenderedPath, visualPath, textLayers, fps);
      if (!textRendered) {
        throw ExportException(_lastFfmpegError ?? 'Failed to apply text overlays.');
      }

      if (audioTracks.isNotEmpty) {
        onProgress(0.9);
        final mixed = await _mixAudioTracks(visualPath, outputPath, audioTracks);
        if (!mixed) {
          throw ExportException(_lastFfmpegError ?? 'Failed to mix audio tracks.');
        }
      }

      onProgress(1.0);
      return outputPath;
    } on ExportException {
      rethrow;
    } catch (error, stackTrace) {
      _log('Export failed', error: error, stackTrace: stackTrace);
      throw ExportException('Unexpected export error: $error');
    } finally {
      try {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      } catch (error, stackTrace) {
        _log('Temp export cleanup failed', error: error, stackTrace: stackTrace);
      }
    }
  }

  Future<int> getVideoDurationMs(String filePath) async {
    try {
      final metadata = await VideoEditorBuilder(videoPath: filePath).getVideoMetadata();
      return metadata.duration;
    } catch (error, stackTrace) {
      _log('Failed to read video duration', error: error, stackTrace: stackTrace);
      return 0;
    }
  }

  Future<bool> _prepareVideoClip(
    ClipModel clip,
    String outputPath,
    ({int width, int height}) size,
    int fps,
  ) async {
    final durationMs = clip.effectiveDurationMs;
    if (durationMs <= 0) {
      _lastFfmpegError = 'Clip duration is invalid.';
      return false;
    }

    final hasAudio = await _hasAudioStream(clip.filePath);
    final speed = clip.speed;
    final videoSpeedFilter = 'setpts=${(1/speed).toStringAsFixed(3)}*PTS';
    final audioSpeedFilter = 'atempo=${speed.toStringAsFixed(3)}';

    final args = <String>[
      '-y',
      '-ss',
      _seconds(clip.trimStartMs),
      '-i',
      clip.filePath,
      if (!hasAudio) ...[
        '-f',
        'lavfi',
        '-t',
        _seconds(durationMs),
        '-i',
        'anullsrc=channel_layout=stereo:sample_rate=44100',
      ],
      '-t',
      _seconds(durationMs),
      '-map',
      '0:v:0',
      '-map',
      hasAudio ? '0:a:0?' : '1:a:0',
      '-vf',
      '${_fitVideoFilter(size, clip)},$videoSpeedFilter',
      '-r',
      '$fps',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '24',
      '-af',
      hasAudio ? audioSpeedFilter : 'anull',
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      '-ar',
      '44100',
      '-ac',
      '2',
      '-shortest',
      '-movflags',
      '+faststart',
      outputPath,
    ];

    return _runFfmpeg(args, label: 'prepare video clip');
  }

  Future<bool> _prepareImageClip(
    ClipModel clip,
    String outputPath,
    ({int width, int height}) size,
    int fps,
  ) {
    final durationMs = clip.effectiveDurationMs > 0 ? clip.effectiveDurationMs : 3000;
    final duration = _seconds(durationMs);
    final args = <String>[
      '-y',
      '-loop',
      '1',
      '-t',
      duration,
      '-i',
      clip.filePath,
      '-f',
      'lavfi',
      '-t',
      duration,
      '-i',
      'anullsrc=channel_layout=stereo:sample_rate=44100',
      '-map',
      '0:v:0',
      '-map',
      '1:a:0',
      '-vf',
      _fitVideoFilter(size, clip),
      '-r',
      '$fps',
      '-shortest',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '24',
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      '-pix_fmt',
      'yuv420p',
      outputPath,
    ];

    return _runFfmpeg(args, label: 'prepare image clip');
  }

  // ignore: unused_element
  Future<bool> _concatVideos(List<String> inputPaths, String outputPath, int fps) async {
    final listFile = File('$outputPath.txt');
    final buffer = StringBuffer();
    for (final path in inputPaths) {
      buffer.writeln("file '${path.replaceAll("'", "'\\''")}'");
    }
    await listFile.writeAsString(buffer.toString());

    final args = <String>[
      '-y',
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      listFile.path,
      '-r',
      '$fps',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '24',
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      '-movflags',
      '+faststart',
      outputPath,
    ];

    return _runFfmpeg(args, label: 'concat videos');
  }

  Future<bool> _applyPipLayers(
    String inputPath,
    String outputPath,
    List<Map<String, dynamic>> pipLayers,
    int fps,
  ) async {
    final existingLayers = <Map<String, dynamic>>[];
    for (final layer in pipLayers) {
      final path = layer['path']?.toString() ?? '';
      if (path.isEmpty || !await File(path).exists()) continue;
      existingLayers.add(layer);
    }
    if (existingLayers.isEmpty) {
      await File(inputPath).copy(outputPath);
      return true;
    }

    final args = <String>['-y', '-i', inputPath];
    for (final layer in existingLayers) {
      final type = layer['type']?.toString() ?? 'video';
      if (type == 'image') {
        args.addAll(['-loop', '1', '-i', layer['path'].toString()]);
      } else {
        args.addAll(['-i', layer['path'].toString()]);
      }
    }

    final filterParts = <String>[];
    var currentVideo = '[0:v]';
    for (var i = 0; i < existingLayers.length; i++) {
      final layer = existingLayers[i];
      final inputIndex = i + 1;
      final scale = ((layer['scale'] as num?)?.toDouble() ?? 0.34).clamp(0.12, 0.85).toDouble();
      final xNorm = ((layer['x'] as num?)?.toDouble() ?? 0.78).clamp(0.0, 1.0).toDouble();
      final yNorm = ((layer['y'] as num?)?.toDouble() ?? 0.24).clamp(0.0, 1.0).toDouble();
      final opacity = ((layer['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.2, 1.0).toDouble();
      final startSec = (((layer['startMs'] as num?)?.toDouble() ?? 0) / 1000).toStringAsFixed(3);
      final endSec = ((((layer['startMs'] as num?)?.toDouble() ?? 0) + ((layer['durationMs'] as num?)?.toDouble() ?? 5000)) / 1000).toStringAsFixed(3);
      final pipLabel = '[pip$inputIndex]';
      final outLabel = '[pipv$inputIndex]';
      filterParts.add(
        '[$inputIndex:v]setpts=PTS-STARTPTS+${startSec}/TB,'
        'scale=ceil(iw*${scale.toStringAsFixed(3)}/2)*2:ceil(ih*${scale.toStringAsFixed(3)}/2)*2,'
        'format=rgba,colorchannelmixer=aa=${opacity.toStringAsFixed(2)}$pipLabel',
      );
      filterParts.add(
        '$currentVideo$pipLabel'
        'overlay=x=(W-w)*${xNorm.toStringAsFixed(4)}:y=(H-h)*${yNorm.toStringAsFixed(4)}:'
        "enable='between(t,$startSec,$endSec)':eof_action=pass$outLabel",
      );
      currentVideo = outLabel;
    }

    args.addAll([
      '-filter_complex',
      filterParts.join(';'),
      '-map',
      currentVideo,
      '-map',
      '0:a?',
      '-r',
      '$fps',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '24',
      '-c:a',
      'copy',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      outputPath,
    ]);

    return _runFfmpeg(args, label: 'apply pip layers');
  }

  Future<bool> _applyTextOverlays(
    String inputPath,
    String outputPath,
    List<Map<String, dynamic>> textLayers,
    int fps,
  ) {
    final filters = <String>[];

    for (final layer in textLayers) {
      final text = layer['text']?.toString() ?? '';
      if (text.trim().isEmpty) continue;
      final xNorm = ((layer['x'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0);
      final yNorm = ((layer['y'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0);
      final baseFontSize = ((layer['fontSize'] as num?)?.toDouble() ?? 32).clamp(12.0, 96.0);
      final scale = ((layer['scale'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 5.0);
      final opacity = ((layer['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0);
      final fontSize = baseFontSize * scale;
      final color = _ffmpegColor(layer['color']?.toString() ?? '#FFFFFF');
      final bgColor = _ffmpegColor(layer['bgColor']?.toString() ?? '#000000');
      final bgOpacity = ((layer['bgOpacity'] as num?)?.toDouble() ?? 0.18).clamp(0.0, 1.0);
      final strokeColor = _ffmpegColor(layer['strokeColor']?.toString() ?? '#000000');
      final strokeWidth = ((layer['strokeWidth'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 4.0);
      final shadowColor = _ffmpegColor(layer['shadowColor']?.toString() ?? '#000000');
      final shadowBlur = ((layer['shadowBlur'] as num?)?.toDouble() ?? 4.0).clamp(0.0, 16.0);
      final startSec = (((layer['startMs'] as num?)?.toDouble() ?? 0) / 1000).toStringAsFixed(3);
      final endMs = ((layer['startMs'] as num?)?.toDouble() ?? 0) + ((layer['durationMs'] as num?)?.toDouble() ?? 5000);
      final endSec = (endMs / 1000).toStringAsFixed(3);
      filters.add(_drawTextFilter(
        text,
        x: '(w-tw)*${xNorm.toStringAsFixed(4)}',
        y: '(h-th)*${yNorm.toStringAsFixed(4)}',
        fontSize: fontSize.toStringAsFixed(0),
        alpha: opacity.toStringAsFixed(2),
        color: color,
        font: layer['font']?.toString() ?? 'normal',
        boxOpacity: bgOpacity.toStringAsFixed(2),
        boxColor: bgColor,
        borderColor: strokeColor,
        borderWidth: strokeWidth.toStringAsFixed(1),
        shadowColor: shadowColor,
        shadowOffset: shadowBlur > 0 ? '2' : '0',
        enable: "between(t\\,$startSec\\,$endSec)",
      ));
    }

    final args = <String>[
      '-y',
      '-i',
      inputPath,
      if (filters.isNotEmpty) ...[
        '-vf',
        filters.join(','),
      ],
      '-r',
      '$fps',
      '-c:v',
      filters.isEmpty ? 'copy' : 'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '24',
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      '-movflags',
      '+faststart',
      outputPath,
    ];

    return _runFfmpeg(args, label: 'apply text overlays');
  }

  String _drawTextFilter(
    String text, {
    required String x,
    required String y,
    required String fontSize,
    required String alpha,
    String color = 'white',
    String font = 'normal',
    String boxOpacity = '0.18',
    String boxColor = '0x000000',
    String borderColor = '0x000000',
    String borderWidth = '0.0',
    String shadowColor = '0x000000',
    String shadowOffset = '2',
    String? enable,
  }) {
    final fontPath = _fontPath(font);
    final fontFilter = File(fontPath).existsSync() ? 'fontfile=$fontPath:' : '';
    final escaped = _escapeDrawText(text);
    final enablePart = enable == null ? '' : ':enable=$enable';
    final boxEnabled = double.tryParse(boxOpacity) != null && (double.parse(boxOpacity) > 0);
    final borderEnabled = double.tryParse(borderWidth) != null && (double.parse(borderWidth) > 0);
    return "drawtext=${fontFilter}text='$escaped':fontcolor=$color@$alpha:fontsize=$fontSize:"
        "borderw=${borderEnabled ? borderWidth : '0'}:bordercolor=${borderColor}@1.0:"
        "shadowcolor=${shadowColor}@0.70:shadowx=$shadowOffset:shadowy=$shadowOffset:"
        "box=${boxEnabled ? 1 : 0}:boxcolor=${boxColor}@${boxEnabled ? boxOpacity : '0'}:boxborderw=8:x=$x:y=$y$enablePart";
  }

  String _fontPath(String font) {
    switch (font) {
      case 'bold':
        return '/system/fonts/Roboto-Bold.ttf';
      case 'italic':
        return '/system/fonts/Roboto-Italic.ttf';
      case 'mono':
        return '/system/fonts/DroidSansMono.ttf';
      default:
        return _androidFontFile;
    }
  }

  String _escapeDrawText(String text) {
    return text
        .replaceAll('\\', '\\\\')
        .replaceAll(':', '\\:')
        .replaceAll("'", "\\'")
        .replaceAll('%', '\\%')
        .replaceAll(',', '\\,');
  }

  String _ffmpegColor(String hex) {
    final normalized = hex.replaceAll('#', '').trim();
    return normalized.length == 6 ? '0x$normalized' : 'white';
  }

  Future<bool> _mixAudioTracks(
    String videoPath,
    String outputPath,
    List<Map<String, dynamic>> audioTracks,
  ) async {
    final existingTracks = <Map<String, dynamic>>[];
    for (final track in audioTracks) {
      final path = track['path']?.toString() ?? '';
      if (path.isEmpty || !await File(path).exists()) continue;
      existingTracks.add(track);
    }
    if (existingTracks.isEmpty) {
      await File(videoPath).copy(outputPath);
      return true;
    }

    final args = <String>['-y', '-i', videoPath];
    for (final track in existingTracks) {
      args.addAll(['-i', track['path'].toString()]);
    }

    final filterParts = <String>[];
    final mixInputs = <String>['[0:a]'];
    for (var i = 0; i < existingTracks.length; i++) {
      final track = existingTracks[i];
      final inputIndex = i + 1;
      final volume = ((track['volume'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 2.0).toStringAsFixed(2);
      final startMs = ((track['startMs'] as num?)?.toInt() ?? 0).clamp(0, 1 << 31);
      final fadeInMs = ((track['fadeInMs'] as num?)?.toInt() ?? 0).clamp(0, 10000);
      final fadeOutMs = ((track['fadeOutMs'] as num?)?.toInt() ?? 0).clamp(0, 10000);
      final durationMs = await _mediaDurationMs(track['path'].toString());
      final filters = <String>['volume=$volume'];
      if (fadeInMs > 0) filters.add('afade=t=in:st=0:d=${(fadeInMs / 1000).toStringAsFixed(3)}');
      if (fadeOutMs > 0 && durationMs > fadeOutMs) {
        filters.add('afade=t=out:st=${((durationMs - fadeOutMs) / 1000).toStringAsFixed(3)}:d=${(fadeOutMs / 1000).toStringAsFixed(3)}');
      }
      filters.add('adelay=$startMs|$startMs');
      filterParts.add('[$inputIndex:a]${filters.join(',')}[a$i]');
      mixInputs.add('[a$i]');
    }
    filterParts.add('${mixInputs.join()}amix=inputs=${mixInputs.length}:duration=first:dropout_transition=2[aout]');

    args.addAll([
      '-filter_complex',
      filterParts.join(';'),
      '-map',
      '0:v:0',
      '-map',
      '[aout]',
      '-c:v',
      'copy',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-movflags',
      '+faststart',
      outputPath,
    ]);
    return _runFfmpeg(args, label: 'mix audio tracks');
  }

  Future<int> _mediaDurationMs(String path) async {
    try {
      final session = await FFprobeKit.getMediaInformation(path);
      final information = session.getMediaInformation();
      final duration = double.tryParse(information?.getDuration() ?? '0') ?? 0;
      return (duration * 1000).round();
    } catch (_) {
      return 0;
    }
  }

  Future<bool> _hasAudioStream(String path) async {
    try {
      final session = await FFprobeKit.getMediaInformation(path);
      final information = session.getMediaInformation();
      return information
              ?.getStreams()
              .any((stream) => stream.getType() == 'audio') ??
          false;
    } catch (error, stackTrace) {
      _log('Audio stream probe failed', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  Future<bool> _runFfmpeg(List<String> args, {required String label}) async {
    _lastFfmpegError = null;
    final session = await FFmpegKit.executeWithArguments(args);
    final returnCode = await session.getReturnCode();
    if (ReturnCode.isSuccess(returnCode)) return true;

    final output = await session.getOutput();
    final failStackTrace = await session.getFailStackTrace();
    final message = output?.trim().isNotEmpty == true
        ? output!.trim()
        : failStackTrace?.trim().isNotEmpty == true
            ? failStackTrace!.trim()
            : 'FFmpeg $label failed with code $returnCode.';
    _lastFfmpegError = _shortError(message);
    _log('FFmpeg $label failed. code=$returnCode output=$output stack=$failStackTrace');
    return false;
  }

  ({int width, int height}) _targetSize(String resolution) {
    return resolution == '1080p' ? (width: 1920, height: 1080) : (width: 1280, height: 720);
  }

  String _fitVideoFilter(({int width, int height}) size, ClipModel clip) {
    final filters = <String>[
      'scale=${size.width}:${size.height}:force_original_aspect_ratio=decrease',
      'pad=${size.width}:${size.height}:(ow-iw)/2:(oh-ih)/2',
      'setsar=1',
    ];

    final eqFilter = 'eq=brightness=${clip.brightness.toStringAsFixed(2)}:contrast=${clip.contrast.toStringAsFixed(2)}:saturation=${clip.saturation.toStringAsFixed(2)}';
    filters.add(eqFilter);

    switch (clip.filter) {
      case 'mono':
        filters.add('hue=s=0');
        break;
      case 'warm':
        filters.add('colorchannelmixer=rr=1.08:gg=1.02:bb=0.92');
        break;
      case 'cool':
        filters.add('colorchannelmixer=rr=0.92:gg=1.02:bb=1.10');
        break;
      case 'vivid':
        filters.add('eq=saturation=1.35:contrast=1.08');
        break;
      case 'noir':
        filters.add('hue=s=0,eq=contrast=1.3:brightness=0.02');
        break;
      case 'chrome':
        filters.add('eq=saturation=1.5:contrast=1.15');
        break;
      case 'fade':
        filters.add('colorchannelmixer=rr=0.85:gg=0.85:bb=0.85');
        break;
      case 'drama':
        filters.add('eq=contrast=1.25:brightness=-0.03');
        break;
      case 'vintage':
        filters.add('colorchannelmixer=rr=0.9:rg=0.1:rb=0.05:gr=0.05:gg=0.9:gb=0.05:br=0.05:bg=0.1:bb=0.8');
        break;
      case 'sunset':
        filters.add('colorchannelmixer=rr=1.25:rg=0.15:rb=0.05:gr=0.1:gg=1.05:gb=0.05:br=0.05:bg=0.1:bb=0.85');
        break;
      case 'night':
        filters.add('colorchannelmixer=rr=0.6:rg=0.05:rb=0.15:gr=0.05:gg=0.55:gb=0.25:br=0.1:bg=0.2:bb=0.7');
        break;
      case 'comic':
        filters.add('eq=saturation=1.6:contrast=1.6');
        break;
      case 'dream':
        filters.add('colorchannelmixer=rr=1.1:rg=0.05:rb=0.05:gr=0.05:gg=1.1:gb=0.05:br=0.05:bg=0.05:bb=1.2');
        break;
    }

    switch (clip.effect) {
      case 'blur':
        final radius = (2 + clip.effectIntensity * 12).toStringAsFixed(1);
        filters.add('boxblur=$radius:1');
        break;
      case 'cinematic':
        final contrast = (1 + clip.effectIntensity * 0.25).toStringAsFixed(2);
        final saturation = (1 + clip.effectIntensity * 0.18).toStringAsFixed(2);
        final brightness = (-0.06 * clip.effectIntensity).toStringAsFixed(2);
        filters.add('eq=contrast=$contrast:saturation=$saturation:brightness=$brightness');
        break;
      case 'glow':
        final glow = (0.1 + clip.effectIntensity * 0.15).toStringAsFixed(2);
        filters.add('glow=radius=10:strength=$glow');
        break;
      case 'zoom':
        final zoom = 1.0 + clip.effectIntensity * 0.25;
        filters.add('zoom=z=$zoom:d=1');
        break;
      case 'mirror':
        filters.add('hflip');
        break;
      case 'glitch':
        final shift = (2 + clip.effectIntensity * 8).toStringAsFixed(1);
        filters.add('colorchannelmixer=rr=1:gg=0.2:bb=0.2:gr=0.2:gg=1:gb=0.2:br=0.2:bg=0.2:bb=1');
        filters.add('geq=\\r=mod(X+$shift,\\W):\\g=mod(X,\\W):\\b=mod(X-$shift,\\W)');
        break;
      case 'vignette':
        final strength = (0.3 + clip.effectIntensity * 0.5).toStringAsFixed(2);
        filters.add('vignette=PI*$strength');
        break;
      case 'spotlight':
        final brightness = (0.05 + clip.effectIntensity * 0.1).toStringAsFixed(2);
        filters.add('eq=brightness=$brightness');
        break;
      case 'pixelate':
        final size = (4 + clip.effectIntensity * 20).toStringAsFixed(0);
        filters.add('scale=iw/$size:ih/$size,scale=iw:ih:flags=neighbor');
        break;
      case 'shake':
        final shift = (2 + clip.effectIntensity * 6).toStringAsFixed(1);
        filters.add('crop=iw:ih:(in_w-out_w)/2+$shift:(in_h-out_h)/2');
        break;
      case 'chromakey':
        final color = _ffmpegColor(clip.keyColor);
        final similarity = (0.1 + clip.keyTolerance * 0.5).toStringAsFixed(2);
        filters.add('colorkey=$color:$similarity:0.05');
        break;
      case 'vhs':
        final noise = (2 + clip.effectIntensity * 10).toStringAsFixed(1);
        filters.add('noise=alls=${noise}:all_f=t+u');
        filters.add('hue=h=10:s=0.8');
        filters.add('boxblur=1:1');
        break;
      case 'chromatic':
        final shift = (1 + clip.effectIntensity * 5).toStringAsFixed(1);
        filters.add('geq=\\r=mod(X+$shift,\\W):\\g=mod(X,\\W):\\b=mod(X-$shift,\\W)');
        filters.add('eq=saturation=1.3');
        break;
    }

    filters.add('format=yuv420p');
    return filters.join(',');
  }

  String _seconds(int milliseconds) {
    return (milliseconds / 1000).toStringAsFixed(3);
  }

  String _shortError(String message) {
    final lines = message
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    final relevant = lines.reversed.firstWhere(
      (line) => line.toLowerCase().contains('error') || line.toLowerCase().contains('failed'),
      orElse: () => lines.isNotEmpty ? lines.last : message,
    );
    return relevant.length > 220 ? '${relevant.substring(0, 220)}...' : relevant;
  }

  Future<void> _deleteIfExists(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (error, stackTrace) {
      _log('File cleanup failed: $path', error: error, stackTrace: stackTrace);
    }
  }

  void _log(String message, {Object? error, StackTrace? stackTrace}) {
    developer.log(
      message,
      name: 'EditorService',
      error: error,
      stackTrace: stackTrace,
    );
  }

  // ==================== REAL TRANSITIONS ====================
  Future<bool> _concatVideosWithTransitions(
    List<String> inputPaths,
    String outputPath,
    List<String> transitions,
    List<double> transitionDurationsSec,
    List<double> clipDurationsSec,
    int fps,
  ) async {
    if (inputPaths.length == 1) {
      await File(inputPaths.first).copy(outputPath);
      return true;
    }

    final hasTransitions = transitions.any((value) => value.toLowerCase() != 'none');
    if (!hasTransitions) {
      return _concatVideos(inputPaths, outputPath, fps);
    }

    final args = <String>['-y'];
    for (final path in inputPaths) {
      args.addAll(['-i', path]);
    }

    final durations = List<double>.generate(
      inputPaths.length,
      (index) => index < clipDurationsSec.length ? clipDurationsSec[index] : 0,
      growable: false,
    );

    var currentVideo = '[0:v]';
    var currentAudio = '[0:a]';
    var compositionDuration = durations.isEmpty ? 0.0 : durations.first;
    final filterParts = <String>[];

    for (var i = 1; i < inputPaths.length; i++) {
      final transitionKey = (i - 1 < transitions.length ? transitions[i - 1] : 'fade').toLowerCase();
      final requestedDuration = transitionKey == 'none'
          ? 0.001
          : ((i - 1) < transitionDurationsSec.length ? transitionDurationsSec[i - 1] : 0.36).clamp(0.18, 1.2).toDouble();
      final maxSafeDuration = math.max(
        0.001,
        math.min(durations[i - 1], durations[i]) - 0.05,
      );
      final transitionDuration = math.min(requestedDuration, maxSafeDuration);
      final offset = math.max(0.0, compositionDuration - transitionDuration);
      final videoOutput = '[v$i]';
      final audioOutput = '[a$i]';

      filterParts.add(
        '$currentVideo[$i:v]xfade='
        'transition=${_xfadeNameFor(transitionKey)}:'
        'duration=${transitionDuration.toStringAsFixed(3)}:'
        'offset=${offset.toStringAsFixed(3)}$videoOutput',
      );
      filterParts.add(
        '$currentAudio[$i:a]acrossfade='
        'd=${transitionDuration.toStringAsFixed(3)}$audioOutput',
      );

      currentVideo = videoOutput;
      currentAudio = audioOutput;
      compositionDuration += durations[i] - transitionDuration;
    }

    args.addAll([
      '-filter_complex',
      filterParts.join(';'),
      '-map',
      currentVideo,
      '-map',
      currentAudio,
      '-r',
      '$fps',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '23',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-movflags',
      '+faststart',
      outputPath,
    ]);

    return _runFfmpeg(args, label: 'transitions');
  }

  String _xfadeNameFor(String transition) {
    switch (transition) {
      case 'dissolve':
        return 'dissolve';
      case 'slide':
      case 'swoosh_left':
        return 'smoothleft';
      case 'wipe':
      case 'comic_cut':
        return 'revealleft';
      case 'zoom':
      case 'tremble_zoom':
      case 'shaky_inhale':
      case 'thunderous_impact':
        return 'zoomin';
      case 'flip':
        return 'vertopen';
      case 'spin':
      case 'soda_spin':
      case 'vignette_circle':
        return 'radial';
      case 'signal_glitch_2':
      case 'stretch_blur':
      case 'blur_swipe':
        return 'hblur';
      case 'shred_glitch':
        return 'pixelize';
      case 'matte_snapshots':
      case 'burned_portal':
      case 'blink':
        return 'fadeblack';
      case 'white_fade':
        return 'fadewhite';
      case 'none':
      case 'fade':
      default:
        return 'fade';
    }
  }
}
