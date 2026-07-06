# IND Editor

IND Editor is a mobile video editing app built for short videos, reels, status edits, photo-video compositions, and social media exports.

**Made by Piyush**

## Overview
IND Editor follows a media-first workflow:
- choose a video from the gallery
- choose a photo from the gallery
- or start with a blank black canvas

The app is focused on a fast editing flow, clear timeline control, layered media editing, and reliable export.

## Main Features
- Email/Password sign-in
- Google Sign-In
- Home screen with import-first project creation
- Create, open, rename, duplicate, and delete projects
- Timeline-based editing
- Video and image import
- Trim, split, duplicate, reorder, and delete clips
- Transition picker with categories
- Transition duration control
- Filters and effects browser
- Text layers with multiple text packs
- PIP overlays
- Audio import
- Voiceover recording
- 720p and 1080p export
- 30fps, 60fps, and 120fps export options
- Firebase sync with local persistence fallback
- Autosave support

## Editor Tools
### Timeline
- main clip lane
- snap support
- drag and reorder
- cut-point transition button
- ruler and playhead tracking

### Clip Tools
- trim
- split
- speed
- duplicate
- freeze frame
- reverse
- move left / move right
- delete

### Transition Library
Available transition families include:
- Fade
- Dissolve
- Slide
- Wipe
- Zoom
- Flip
- Spin
- Signal Glitch 2
- Soda Spin
- Stretch Blur
- Swoosh Left
- Tremble Zoom
- Thunderous Impact
- Matte Snapshots
- Shred Glitch
- Vignette Circle
- Comic Cut
- Burned Portal
- White Fade
- Blink
- Shaky Inhale
- Blur Swipe

### Text System
Text packs include styles such as:
- Clean
- Pop
- Neon
- Mono
- Italic
- Headline
- Glass
- Cinema
- Royal
- Sport
- Aqua
- Social
- Typewriter
- Cleanline
- Retro
- Gaming
- Lux
- Vlog
- Alert
- Skyline
- Soft
- Minimal

### Audio System
- background music import
- voiceover recording
- volume control
- fade in / fade out
- start position adjustment

### PIP System
- image PIP
- video PIP
- drag and scale overlay
- preset positions
- opacity and duration control

## Tech Stack
Languages and framework:
- Dart
- Flutter

Core packages and services:
- Flutter Riverpod
- Firebase Core
- Firebase Auth
- Cloud Firestore
- Firebase Storage
- Google Sign-In
- Shared Preferences
- Video Player
- FFmpeg Kit
- Easy Video Editor
- Video Thumbnail
- File Picker
- Record

## Project Structure
Important folders:
- `lib/features/` — app screens and feature modules
- `lib/services/` — auth, editor, firestore, storage, and export logic
- `lib/models/` — project and user models
- `lib/providers/` — Riverpod state management
- `android/` — Android build setup
- `assets/` — app assets
- `docs/` — setup and signing notes

## Run Locally
```bash
flutter pub get
flutter run
```

## Build APK
```bash
flutter analyze
flutter test
flutter build apk --release
```

## Firebase Notes
Google Sign-In and Firebase Android setup require the correct package name and SHA fingerprints. After a fresh signing setup or repo migration, `google-services.json` may need to be updated.

## Goal
The goal of IND Editor is to provide a strong creator workflow with:
- fast editing
- reliable export
- a clear timeline
- strong visual transitions
- practical text, audio, and overlay tools

## Credits
Made by Piyush.
