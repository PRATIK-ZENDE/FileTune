# Music Scanner App - Development Guide

A step-by-step guide to build a Flutter music scanner application.

## Step 1: Project Setup
1. Create a new Flutter project:
   ```bash
   flutter create music_app
   cd music_app
   ```

2. Add required dependencies in `pubspec.yaml`:
   ```yaml
   dependencies:
     flutter:
       sdk: flutter
     permission_handler: ^10.4.5
     just_audio: ^0.9.46
     path_provider: ^2.1.2
   ```

3. Run:
   ```bash
   flutter pub get
   ```

## Step 2: Basic App Structure
1. Create the main app structure in `lib/main.dart`:
   ```dart
   import 'package:flutter/material.dart';
   import 'screens/music_list_screen.dart';

   void main() {
     runApp(const MyApp());
   }

   class MyApp extends StatelessWidget {
     const MyApp({super.key});

     @override
     Widget build(BuildContext context) {
       return MaterialApp(
         title: 'Music Scanner',
         theme: ThemeData(
           primarySwatch: Colors.blue,
           useMaterial3: true,
         ),
         home: const MusicListScreen(),
       );
     }
   }
   ```

## Step 3: Permission Handling
1. Create `lib/models/music_file_scanner.dart`:
   - Implement permission checking
   - Handle both Android 13+ and legacy permissions
   - Add error handling for permission denials

2. Add required permissions in `android/app/src/main/AndroidManifest.xml`:
   ```xml
   <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"/>
   <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE"/>
   <uses-permission android:name="android.permission.READ_MEDIA_AUDIO"/>
   ```

## Step 4: Music File Scanner
1. Create the `MusicFile` model class
2. Implement file scanning functionality:
   - Scan internal storage
   - Filter for music file extensions
   - Extract metadata (duration, name)
3. Add sorting capabilities (by name, date, duration)

## Step 5: UI Implementation
1. Create `lib/screens/music_list_screen.dart`:
   - Implement loading state
   - Create scrollable list
   - Add music item widgets
   - Implement sort functionality

2. Create list item widget with:
   - Music icon
   - Song name
   - Duration
   - Artist name (if available)

## Step 6: Music Player
1. Implement basic playback:
   - Play/pause functionality
   - Duration display
   - Play queue system

2. Add player controls:
   - Play/pause button
   - Queue management
   - Error handling

## Step 7: Testing and Refinement
1. Test on different Android versions
2. Verify permission handling
3. Test with various music file formats
4. Optimize performance
5. Add error handling and user feedback

## Step 8: Final Polish
1. Add loading indicators
2. Implement error messages
3. Add refresh functionality
4. Optimize UI/UX
5. Add app icon and splash screen

## Project Structure
```
lib/
├── main.dart
├── models/
│   └── music_file_scanner.dart
├── screens/
│   └── music_list_screen.dart
└── utils/
    └── duration_formatter.dart
```

## Running the App
1. Connect Android device or start emulator
2. Run:
   ```bash
   flutter run
   ```
3. Grant required permissions when prompted
4. Wait for music files to be scanned
5. Browse and play your music!

## Troubleshooting
- If permissions are denied, uninstall and reinstall the app
- For scanning issues, verify music files are in supported formats
- Check Android version compatibility
- Verify storage permissions in device settings

## Next Steps
- Add search functionality
- Implement playlists
- Add background playback
- Support more audio formats
- Add equalizer
- Implement shuffle and repeat modes