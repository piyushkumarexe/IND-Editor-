# IND Editor

IND Editor ek modern mobile video editing app hai jo maine, Piyush, Flutter me build ki hai. Is project ka focus smooth editing workflow, clean interface, fast timeline controls, layered media editing, aur creator-friendly export pipeline par hai.

## Mere baare me
Main is app ka creator aur developer hoon. Is repository me jo product flow, screens, editor logic, timeline system, transitions, text packs, audio workflow, PIP overlays, export pipeline aur overall structure hai, woh maine khud design aur develop kiya hai.

## App overview
IND Editor short videos, reels, status edits, montage clips, text-based edits, photo-video compositions aur social media exports ke liye banaaya gaya hai.

App ka workflow media-first rakha gaya hai:
- gallery se video choose karo
- gallery se photo choose karo
- ya blank black canvas ke saath new project start karo

## Main features
- Email/Password aur Google Sign-In
- Home screen with import-first workflow
- Project create, open, rename, duplicate, delete
- Timeline-based editing
- Clip trim, split, duplicate, reorder, delete
- Image aur video import
- Transition picker with categories
- Transition duration control
- Effects aur filters browser
- Text layers with multiple premium text packs
- PIP overlays
- Audio import
- Voiceover recording
- 720p / 1080p export
- 30fps / 60fps / 120fps export options
- Firebase sync with local persistence fallback

## Editor features
### Timeline
- main clip lane
- snap support
- clip drag and reorder
- cut point transition add button
- ruler and playhead tracking

### Clip tools
- trim
- split
- speed
- duplicate
- freeze frame
- reverse
- move left / move right
- delete

### Transition system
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

### Text system
Text packs include multiple preset styles such as:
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

### Audio system
- background music import
- voiceover recording
- volume control
- fade in / fade out
- start position adjustment

### PIP system
- image PIP
- video PIP
- drag / scale overlay
- preset positions
- opacity and duration control

## Tech stack
This project is written in:
- Dart
- Flutter

Core packages and services used:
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

## Project structure
Important folders:
- `lib/features/` → app screens and feature modules
- `lib/services/` → auth, editor, firestore, storage, export logic
- `lib/models/` → project and user models
- `lib/providers/` → Riverpod state management
- `android/` → Android build setup
- `assets/` → app assets
- `docs/` → setup and signing notes

## Run locally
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

## Firebase notes
Google Sign-In aur Firebase Android app setup ke liye correct package name aur SHA fingerprints required hote hain. Fresh signing setup ya repo migration ke baad `google-services.json` ko update karna zaroori ho sakta hai.

## Goal of this project
Mera goal IND Editor ko ek strong creator app banaana hai jisme:
- fast editing ho
- export reliable ho
- timeline clear ho
- transitions visually strong ho
- text, audio aur overlays practical tareeke se kaam karein

## Author
Built and maintained by **Piyush**.
