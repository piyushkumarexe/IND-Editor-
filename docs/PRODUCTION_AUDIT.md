# Production Audit Status

Last updated: 2026-06-22

This document is intentionally strict: a feature is not marked verified unless it was validated by GitHub Actions or requires an external real-device/Firebase check.

## Verified by GitHub Actions

- Flutter dependency resolution
- `flutter analyze --no-fatal-infos`
- `flutter test`
- Release APK build
- APK signature report generation

## Fixed in code / CI

### APK update installation

- `applicationId` is pinned to `com.example.videoeditor`.
- `versionCode` is incremented through `pubspec.yaml`.
- GitHub Actions now uses repository secrets for a stable upload/release signing certificate.
- The release signing SHA fingerprints are documented in `docs/ANDROID_RELEASE_SIGNING_SHA.md`.
- APK signature verification is uploaded as a workflow artifact.

Important: APKs signed before this stable release certificate may still require uninstall once. After installing the first APK signed by the stable GitHub Actions certificate, future artifacts signed with the same certificate should install as updates.

### Export visibility

- FFmpeg export path is verified for existence and non-zero size.
- Export is saved to Android Gallery via MediaStore.
- Android 10+ scoped storage is supported through `MediaStore.Video.Media.RELATIVE_PATH`.
- Export success is only shown after Gallery save verification succeeds.
- User sees the Gallery location (`Movies/IND Editor/...`) and file size.

### Google Sign-In

- App code uses the Firebase web client ID for Google Sign-In.
- Runtime error handling now exposes the actual Firebase SHA/package configuration issue.
- Release signing SHA fingerprints are available in `docs/ANDROID_RELEASE_SIGNING_SHA.md`.

Still required outside code: Add the release SHA-1 and SHA-256 to Firebase Console and download a new `android/app/google-services.json`.

## Requires real-device verification

- Google Sign-In after Firebase Console SHA update.
- Installing APK `1.0.4+5` over the first APK signed by the stable GitHub Actions release certificate.
- Exporting multiple videos/images on Android 10+ and confirming the video appears in Gallery → Movies/IND Editor.
- Long-running/background export behavior under Android battery restrictions.

## Not yet complete as a professional editor

The editor has functional project/media operations, but advanced pro-editing features still need deeper implementation and real-device testing:

- True multi-track compositing
- Keyframe engine
- Frame-accurate trim UI
- Advanced filters/effects/transitions
- Music/audio mixing timeline
- Background export service/notification

These should not be marked production-complete until implemented and device-tested.
