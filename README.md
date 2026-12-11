# Memoir — Flutter MVP

A local-first personal memory timeline app.

## Included
- Create, edit and delete memories
- Attach multiple photos to each memory (copied into app storage)
- Export memories and photos to a ZIP backup, and import that backup on another device
- Save date, emotion, people and a manually entered place
- Reverse-geocode the current GPS position to a place name
- Search for a place or select a pin on an OpenStreetMap map
- Home dashboard with one daily-stable random memory from a date other than today
- Chronological month-grouped timeline
- Keyword search across title, story, people, place and emotion
- SQLite persistence

## Requirements
- Flutter stable SDK
- Android Studio or VS Code with Flutter/Dart extensions
- Android emulator or Android phone

## Run
1. Install Flutter and verify it:
   ```bash
   flutter doctor
   ```
2. Create a new Flutter project:
   ```bash
   flutter create memoir
   ```
3. Replace its `pubspec.yaml` and `lib/main.dart` with the files in this package.
4. Replace `android/app/src/main/AndroidManifest.xml` with the provided manifest.
5. From the project folder:
   ```bash
   flutter pub get
   flutter run
   ```

If your generated Android project uses a newer Gradle/Kotlin configuration, keep the generated Gradle files; this package intentionally supplies only the app manifest.

## Important MVP limitations
- Search is keyword-based, not semantic AI search.
- Weekly/monthly grouping is currently represented by the month-grouped timeline; automated narrative summaries are not included yet.
- Map tiles and address lookup require an internet connection; selected locations include coordinates for precision.
- Data and photos are stored locally. Uninstalling the app can remove them; use the ZIP export regularly to keep a transferable backup.
- No automatic cloud sync, authentication, or encryption. Moving data between devices requires manually transferring and importing the ZIP backup.
