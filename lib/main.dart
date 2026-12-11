// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MemoryDatabase.instance.database;
  runApp(const MemoirApp());
}

const ink = Color(0xFF292821);
const muted = Color(0xFF817E73);
const paper = Color(0xFFFAF8F2);
const accent = Color(0xFF8B7655);

String _coordinatesText(LatLng point) =>
    '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';

String _placeText(Placemark? placemark, LatLng point) {
  final parts = [
    placemark?.name,
    placemark?.street,
    placemark?.subLocality,
    placemark?.locality,
    placemark?.administrativeArea,
    placemark?.postalCode,
    placemark?.country,
  ]
      .whereType<String>()
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toSet()
      .toList();
  final coordinates = _coordinatesText(point);
  return parts.isEmpty ? coordinates : '${parts.join(', ')} ($coordinates)';
}

LatLng? _coordinatesFromText(String value) {
  final match =
      RegExp(r'(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)').firstMatch(value);
  if (match == null) return null;
  final latitude = double.tryParse(match.group(1)!);
  final longitude = double.tryParse(match.group(2)!);
  if (latitude == null ||
      longitude == null ||
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180) {
    return null;
  }
  return LatLng(latitude, longitude);
}

class MemoirApp extends StatelessWidget {
  const MemoirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Memoir',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: paper,
        colorScheme: ColorScheme.fromSeed(
            seedColor: accent, surface: paper, brightness: Brightness.light),
        appBarTheme: const AppBarTheme(
            backgroundColor: paper, foregroundColor: ink, elevation: 0),
        inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none),
            contentPadding: const EdgeInsets.all(16)),
      ),
      home: const HomeScreen(),
    );
  }
}

class Memory {
  final String id;
  final String title;
  final String body;
  final String date;
  final String emotion;
  final String people;
  final String location;
  final String? photoPath;
  final List<String> photoPaths;

  Memory(
      {required this.id,
      required this.title,
      required this.body,
      required this.date,
      required this.emotion,
      required this.people,
      required this.location,
      this.photoPath,
      List<String>? photoPaths})
      : photoPaths = photoPaths ?? (photoPath == null ? const [] : [photoPath]);

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'body': body,
        'date': date,
        'emotion': emotion,
        'people': people,
        'location': location,
        'photoPath': photoPaths.isEmpty ? photoPath : photoPaths.first,
        'photoPaths': jsonEncode(photoPaths),
      };

  factory Memory.fromMap(Map<String, Object?> map) {
    final savedPhotoPaths = map['photoPaths'] as String?;
    final photoPaths = savedPhotoPaths == null || savedPhotoPaths.isEmpty
        ? null
        : (jsonDecode(savedPhotoPaths) as List<dynamic>).cast<String>();
    return Memory(
      id: map['id'] as String,
      title: map['title'] as String,
      body: map['body'] as String,
      date: map['date'] as String,
      emotion: map['emotion'] as String,
      people: map['people'] as String,
      location: map['location'] as String,
      photoPath: map['photoPath'] as String?,
      photoPaths: photoPaths,
    );
  }
}

List<Memory> selectDailyMemoryHighlights(
    List<Memory> memories, DateTime today) {
  final candidates = memories.where((memory) {
    final date = DateTime.tryParse(memory.date);
    return date != null &&
        (date.year != today.year ||
            date.month != today.month ||
            date.day != today.day);
  }).toList()
    ..shuffle(Random(today.year * 10000 + today.month * 100 + today.day));
  return candidates.take(1).toList();
}

class MemoryDatabase {
  MemoryDatabase._();
  static final instance = MemoryDatabase._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(p.join(dir, 'memoir.db'), version: 2,
        onCreate: (db, version) async {
      await db.execute('''
          CREATE TABLE memories(
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            date TEXT NOT NULL,
            emotion TEXT NOT NULL,
            people TEXT NOT NULL,
            location TEXT NOT NULL,
            photoPath TEXT,
            photoPaths TEXT
          )
        ''');
      await db.execute('CREATE INDEX memory_date_idx ON memories(date)');
    }, onUpgrade: (db, oldVersion, newVersion) async {
      if (oldVersion < 2) {
        await db.execute('ALTER TABLE memories ADD COLUMN photoPaths TEXT');
      }
    });
    return _db!;
  }

  Future<List<Memory>> all() async {
    final rows = await (await database).query('memories', orderBy: 'date DESC');
    return rows.map(Memory.fromMap).toList();
  }

  Future<void> save(Memory memory) async {
    await (await database).insert('memories', memory.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> delete(String id) async {
    await (await database).delete('memories', where: 'id = ?', whereArgs: [id]);
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  String query = '';
  Future<List<Memory>> load() => MemoryDatabase.instance.all();

  Future<void> refresh() async => setState(() {});

  Future<void> exportMemories() async {
    try {
      final memories = await MemoryDatabase.instance.all();
      final archive = Archive();
      final exportedMemories = <Map<String, Object?>>[];

      for (final memory in memories) {
        final map = memory.toMap();
        final exportedPhotoPaths = <String>[];
        for (var index = 0; index < memory.photoPaths.length; index++) {
          final photoPath = memory.photoPaths[index];
          if (!await File(photoPath).exists()) continue;
          final photoName =
              'photos/${memory.id}/$index${p.extension(photoPath).toLowerCase()}';
          final photoBytes = await File(photoPath).readAsBytes();
          archive
              .addFile(ArchiveFile(photoName, photoBytes.length, photoBytes));
          exportedPhotoPaths.add(photoName);
        }
        map['photoPaths'] = exportedPhotoPaths;
        map['photoPath'] =
            exportedPhotoPaths.isEmpty ? null : exportedPhotoPaths.first;
        exportedMemories.add(map);
      }

      final metadata = jsonEncode({
        'format': 'memoir-export',
        'version': 2,
        'exportedAt': DateTime.now().toIso8601String(),
        'memories': exportedMemories,
      });
      archive.addFile(ArchiveFile('memories.json', utf8.encode(metadata).length,
          utf8.encode(metadata)));

      final zipBytes = ZipEncoder().encode(archive);
      final directory = await getTemporaryDirectory();
      final timestamp = DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());
      final file = File(p.join(directory.path, 'memoir-$timestamp.zip'));
      await file.writeAsBytes(zipBytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: 'Memoir export',
        text: 'Memoir backup for ${memories.length} memories',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not export memories.')),
      );
    }
  }

  Future<void> importMemories() async {
    try {
      final selectedFile = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Memoir backup', extensions: ['zip']),
        ],
      );
      if (selectedFile == null) return;
      final bytes = await selectedFile.readAsBytes();

      final archive = ZipDecoder().decodeBytes(bytes);
      final metadataFile = archive.findFile('memories.json');
      if (metadataFile == null) {
        throw Exception('The selected file is not a Memoir export');
      }
      final metadata = jsonDecode(
        utf8.decode(metadataFile.content as List<int>),
      ) as Map<String, dynamic>;
      if (metadata['format'] != 'memoir-export') {
        throw Exception('The selected file is not a Memoir export');
      }

      final rows = (metadata['memories'] as List).cast<Map<String, dynamic>>();
      final documents = await getApplicationDocumentsDirectory();
      var imported = 0;

      for (final row in rows) {
        final exportedPhotoPaths =
            (row['photoPaths'] as List<dynamic>?)?.cast<String>() ??
                [
                  if (row['photoPath'] is String &&
                      (row['photoPath'] as String).isNotEmpty)
                    row['photoPath'] as String,
                ];
        final photoPaths = <String>[];
        for (var index = 0; index < exportedPhotoPaths.length; index++) {
          final exportedPhotoPath = exportedPhotoPaths[index];
          final photoFile = archive.findFile(exportedPhotoPath);
          if (photoFile != null) {
            final extension = p.extension(exportedPhotoPath);
            final photoPath = p.join(
                documents.path, '${row['id'] as String}_$index$extension');
            await File(photoPath).writeAsBytes(
              photoFile.content as List<int>,
              flush: true,
            );
            photoPaths.add(photoPath);
          }
        }

        await MemoryDatabase.instance.save(Memory(
          id: row['id'] as String,
          title: row['title'] as String,
          body: row['body'] as String,
          date: row['date'] as String,
          emotion: row['emotion'] as String,
          people: row['people'] as String,
          location: row['location'] as String,
          photoPath: photoPaths.isEmpty ? null : photoPaths.first,
          photoPaths: photoPaths,
        ));
        imported++;
      }

      refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported $imported memories')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> addMemory() async {
    final result = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => const MemoryEditor()));
    if (result == true) refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<List<Memory>>(
          future: load(),
          builder: (context, snapshot) {
            final memories = snapshot.data ?? [];
            final filtered = memories.where((m) {
              final haystack =
                  '${m.title} ${m.body} ${m.people} ${m.location} ${m.emotion}'
                      .toLowerCase();
              return haystack.contains(query.toLowerCase());
            }).toList();
            return IndexedStack(index: tab, children: [
              _home(memories),
              _timeline(filtered),
              _search(filtered),
            ]);
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: addMemory,
        backgroundColor: ink,
        foregroundColor: Colors.white,
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        backgroundColor: paper,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined), label: 'Timeline'),
          NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
        ],
      ),
    );
  }

  Widget _home(List<Memory> memories) {
    final now = DateTime.now();
    final today = DateFormat('EEEE, d MMMM').format(now);
    final highlights = selectDailyMemoryHighlights(memories, now);
    return ListView(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 100),
        children: [
          Row(children: [
            const Text('MEMOIR',
                style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.2,
                    color: ink)),
            const Spacer(),
            IconButton(
              tooltip: 'Import memories',
              onPressed: importMemories,
              icon: const Icon(Icons.download_outlined, color: accent),
            ),
            IconButton(
              tooltip: 'Export memories',
              onPressed: exportMemories,
              icon: const Icon(Icons.upload_outlined, color: accent),
            ),
            const Icon(Icons.auto_awesome_outlined, color: accent),
          ]),
          const SizedBox(height: 26),
          Text(today.toUpperCase(),
              style: const TextStyle(
                  letterSpacing: 1.8,
                  color: muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          const FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('Life is made of little moments.',
                  style: TextStyle(
                      fontSize: 34,
                      height: 1.12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -1.2,
                      color: ink))),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
                color: const Color(0xFFECE6DA),
                borderRadius: BorderRadius.circular(20)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('A moment worth keeping?',
                  style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w600, color: ink)),
              const SizedBox(height: 6),
              const Text('Save the small things. They become the big things.',
                  style: TextStyle(color: muted)),
              const SizedBox(height: 16),
              FilledButton.icon(
                  onPressed: addMemory,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Capture a memory'),
                  style: FilledButton.styleFrom(
                      backgroundColor: ink, foregroundColor: Colors.white)),
            ]),
          ),
          const SizedBox(height: 28),
          Row(children: [
            const Text('From another day',
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w600, color: ink)),
            const Spacer(),
            Text('${highlights.length} memories',
                style: const TextStyle(color: muted)),
          ]),
          const SizedBox(height: 12),
          if (highlights.isEmpty)
            _emptyCard('Your past is waiting here.',
                'Memories from other days will appear here.')
          else
            ...highlights.map(_memoryCard),
          const SizedBox(height: 26),
          Row(children: [
            const Text('Recently remembered',
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w600, color: ink)),
            const Spacer(),
            Text('${memories.length} total',
                style: const TextStyle(color: muted)),
          ]),
          const SizedBox(height: 12),
          if (memories.isEmpty)
            _emptyCard('Your story starts here.',
                'Add your first memory. It can be something ordinary.')
          else
            ...memories.take(5).map(_memoryCard),
        ]);
  }

  Widget _timeline(List<Memory> memories) {
    final grouped = <String, List<Memory>>{};
    for (final m in memories) {
      final d = DateTime.parse(m.date);
      final key = DateFormat('MMMM yyyy').format(d);
      grouped.putIfAbsent(key, () => []).add(m);
    }
    return ListView(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 100),
        children: [
          const Text('Your timeline',
              style: TextStyle(
                  fontSize: 30, fontWeight: FontWeight.w700, color: ink)),
          const SizedBox(height: 6),
          const Text('Every moment has a place in your story.',
              style: TextStyle(color: muted)),
          const SizedBox(height: 24),
          if (memories.isEmpty)
            _emptyCard('Nothing here yet.',
                'Your saved moments will appear chronologically.')
          else
            ...grouped.entries.map((entry) =>
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                      padding: const EdgeInsets.only(bottom: 10, top: 12),
                      child: Text(entry.key.toUpperCase(),
                          style: const TextStyle(
                              color: accent,
                              letterSpacing: 1.5,
                              fontWeight: FontWeight.w700,
                              fontSize: 12))),
                  ...entry.value.map(_memoryCard),
                ])),
        ]);
  }

  Widget _search(List<Memory> memories) {
    return ListView(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 100),
        children: [
          const Text('Find a memory',
              style: TextStyle(
                  fontSize: 30, fontWeight: FontWeight.w700, color: ink)),
          const SizedBox(height: 8),
          const Text('Search by a word, person, place or feeling.',
              style: TextStyle(color: muted)),
          const SizedBox(height: 20),
          TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(
                hintText: 'e.g. beach, college, happy...',
                prefixIcon: Icon(Icons.search)),
          ),
          const SizedBox(height: 18),
          if (memories.isEmpty)
            _emptyCard('No matching memories.', 'Try another search term.')
          else
            ...memories.map(_memoryCard),
        ]);
  }

  Widget _emptyCard(String title, String subtitle) => Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(fontWeight: FontWeight.w600, color: ink)),
        const SizedBox(height: 5),
        Text(subtitle, style: const TextStyle(color: muted)),
      ]));

  Widget _memoryCard(Memory m) {
    final date = DateFormat('d MMM yyyy').format(DateTime.parse(m.date));
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () async {
          await Navigator.push(context,
              MaterialPageRoute(builder: (_) => MemoryDetail(memory: m)));
          refresh();
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (m.photoPath != null && File(m.photoPath!).existsSync())
              ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(m.photoPath!),
                      width: 82, height: 82, fit: BoxFit.cover))
            else
              Container(
                  width: 82,
                  height: 82,
                  decoration: BoxDecoration(
                      color: const Color(0xFFF0EDE6),
                      borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.photo_outlined,
                      color: accent, size: 28)),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(m.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: ink)),
                  const SizedBox(height: 5),
                  Text(m.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, height: 1.3)),
                  const SizedBox(height: 8),
                  Text('$date  ·  ${m.emotion}',
                      style: const TextStyle(fontSize: 11, color: accent)),
                ])),
          ]),
        ),
      ),
    );
  }
}

class MemoryEditor extends StatefulWidget {
  final Memory? existing;
  const MemoryEditor({super.key, this.existing});
  @override
  State<MemoryEditor> createState() => _MemoryEditorState();
}

class _MemoryEditorState extends State<MemoryEditor> {
  final title = TextEditingController();
  final body = TextEditingController();
  final people = TextEditingController();
  final location = TextEditingController();
  final picker = ImagePicker();
  Geocoding? _geocoding;
  Geocoding get geocoding => _geocoding ??= Geocoding();
  DateTime date = DateTime.now();
  String emotion = 'Grateful';
  List<String> photoPaths = [];
  bool saving = false;
  bool locating = false;

  final emotions = [
    'Happy',
    'Grateful',
    'Peaceful',
    'Excited',
    'Nostalgic',
    'Sad',
    'Anxious',
    'Loved',
    'Inspired'
  ];

  @override
  void initState() {
    super.initState();
    final m = widget.existing;
    if (m != null) {
      title.text = m.title;
      body.text = m.body;
      people.text = m.people;
      location.text = m.location;
      date = DateTime.parse(m.date);
      emotion = m.emotion;
      photoPaths = List.of(m.photoPaths);
    }
  }

  Future<void> choosePhoto() async {
    final images =
        await picker.pickMultiImage(imageQuality: 85, maxWidth: 1800);
    if (images.isEmpty) return;
    final dir = await getApplicationDocumentsDirectory();
    final savedPaths = <String>[];
    for (final image in images) {
      final ext = p.extension(image.path);
      final saved = await File(image.path)
          .copy(p.join(dir.path, '${const Uuid().v4()}$ext'));
      savedPaths.add(saved.path);
    }
    setState(() => photoPaths = [...photoPaths, ...savedPaths]);
  }

  Future<void> getLocation() async {
    if (locating) return;
    setState(() => locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _message(
          'Enable location services to add your current coordinates.',
          action: SnackBarAction(
            label: 'Settings',
            onPressed: Geolocator.openLocationSettings,
          ),
        );
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        _message(
          'Allow location access in app settings to use GPS.',
          action: SnackBarAction(
            label: 'Settings',
            onPressed: Geolocator.openAppSettings,
          ),
        );
        return;
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        _message('Location permission was not granted.');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      final point = LatLng(pos.latitude, pos.longitude);
      Placemark? placemark;
      try {
        final placemarks = await geocoding.placemarkFromCoordinates(
            point.latitude, point.longitude);
        if (placemarks.isNotEmpty) placemark = placemarks.first;
      } catch (_) {
        if (mounted) {
          _message('Address lookup failed; saving the GPS coordinates.');
        }
      }
      if (!mounted) return;
      location.text = _placeText(placemark, point);
      setState(() {});
    } on TimeoutException {
      if (mounted) _message('Could not get a GPS fix. Try again outdoors.');
    } on LocationServiceDisabledException {
      if (mounted) {
        _message(
          'Enable location services to use GPS.',
          action: SnackBarAction(
            label: 'Settings',
            onPressed: Geolocator.openLocationSettings,
          ),
        );
      }
    } on PermissionDeniedException {
      if (mounted) {
        _message(
          'Allow location access in app settings to use GPS.',
          action: SnackBarAction(
            label: 'Settings',
            onPressed: Geolocator.openAppSettings,
          ),
        );
      }
    } catch (error) {
      if (mounted) _message('Could not get your location: $error');
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  Future<void> openMapPicker() async {
    final selectedLocation = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => LocationPicker(
          initialLocation: _coordinatesFromText(location.text),
        ),
      ),
    );
    if (selectedLocation != null && mounted) {
      setState(() => location.text = selectedLocation);
    }
  }

  void _message(String value, {SnackBarAction? action}) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value), action: action));

  Future<void> save() async {
    if (title.text.trim().isEmpty || body.text.trim().isEmpty) {
      _message('Add a title and a description first.');
      return;
    }
    setState(() => saving = true);
    final old = widget.existing;
    final memory = Memory(
        id: old?.id ?? const Uuid().v4(),
        title: title.text.trim(),
        body: body.text.trim(),
        date: DateFormat('yyyy-MM-dd').format(date),
        emotion: emotion,
        people: people.text.trim(),
        location: location.text.trim(),
        photoPath: photoPaths.isEmpty ? null : photoPaths.first,
        photoPaths: photoPaths);
    await MemoryDatabase.instance.save(memory);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    people.dispose();
    location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title:
              Text(widget.existing == null ? 'A new memory' : 'Edit memory')),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
          children: [
            const Text('Capture the moment.',
                style: TextStyle(
                    fontSize: 29, fontWeight: FontWeight.w700, color: ink)),
            const SizedBox(height: 8),
            const Text('It does not have to be extraordinary to be remembered.',
                style: TextStyle(color: muted)),
            const SizedBox(height: 22),
            TextField(
                controller: title,
                decoration: const InputDecoration(
                    labelText: 'Give this memory a title')),
            const SizedBox(height: 12),
            TextField(
                controller: body,
                minLines: 5,
                maxLines: 9,
                decoration: const InputDecoration(
                    alignLabelWithHint: true,
                    labelText: 'What happened?',
                    hintText:
                        'Write about the moment, the details, or how it felt...')),
            const SizedBox(height: 18),
            const Text('WHEN DID IT HAPPEN?',
                style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.4,
                    color: muted,
                    fontWeight: FontWeight.w700)),
            ListTile(
                contentPadding: EdgeInsets.zero,
                leading:
                    const Icon(Icons.calendar_today_outlined, color: accent),
                title: Text(DateFormat('EEEE, d MMMM yyyy').format(date)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final picked = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(1900),
                      lastDate: DateTime.now().add(const Duration(days: 365)));
                  if (picked != null) setState(() => date = picked);
                }),
            const SizedBox(height: 8),
            const Text('HOW DID IT FEEL?',
                style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.4,
                    color: muted,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
                initialValue: emotion,
                decoration: const InputDecoration(),
                items: emotions
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setState(() => emotion = v ?? emotion)),
            const SizedBox(height: 18),
            TextField(
                controller: people,
                decoration: const InputDecoration(
                    labelText: 'People', hintText: 'Who was with you?')),
            const SizedBox(height: 12),
            TextField(
                controller: location,
                decoration: InputDecoration(
                    labelText: 'Place or location',
                    hintText: 'Where did it happen?',
                    helperText:
                        'Enter a place, use GPS, or choose it on a map.',
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (locating)
                          const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        else
                          IconButton(
                            tooltip: 'Find current address',
                            onPressed: getLocation,
                            icon: const Icon(Icons.my_location_outlined),
                          ),
                        IconButton(
                          tooltip: 'Choose on map',
                          onPressed: openMapPicker,
                          icon: const Icon(Icons.map_outlined),
                        ),
                      ],
                    ))),
            const SizedBox(height: 18),
            OutlinedButton.icon(
                onPressed: choosePhoto,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: Text(photoPaths.isEmpty
                    ? 'Add photographs'
                    : 'Add more photographs (${photoPaths.length})')),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Select multiple photos at once, or add another batch.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
            if (photoPaths.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 112,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: photoPaths.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final path = photoPaths[index];
                    return Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(
                            File(path),
                            width: 112,
                            height: 112,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: IconButton.filledTonal(
                            onPressed: () =>
                                setState(() => photoPaths.removeAt(index)),
                            icon: const Icon(Icons.close),
                            tooltip: 'Remove photograph',
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 22),
            FilledButton(
                onPressed: saving ? null : save,
                style: FilledButton.styleFrom(
                    backgroundColor: ink,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.all(16)),
                child: Text(saving ? 'Saving...' : 'Save this memory')),
          ]),
    );
  }
}

class LocationPicker extends StatefulWidget {
  final LatLng? initialLocation;

  const LocationPicker({super.key, this.initialLocation});

  @override
  State<LocationPicker> createState() => _LocationPickerState();
}

class _LocationPickerState extends State<LocationPicker> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  Geocoding? _geocoding;
  Geocoding get _geocodingInstance => _geocoding ??= Geocoding();
  LatLng? _selectedLocation;
  String? _selectedPlace;
  bool _searching = false;
  bool _resolving = false;

  @override
  void initState() {
    super.initState();
    _selectedLocation = widget.initialLocation;
    if (_selectedLocation != null) {
      unawaited(_resolvePlace(_selectedLocation!));
    }
  }

  Future<void> _searchPlace() async {
    final query = _searchController.text.trim();
    if (query.isEmpty || _searching) return;
    setState(() => _searching = true);
    try {
      final matches = await _geocodingInstance.locationFromAddress(query);
      if (matches.isEmpty) {
        _message('No matching places found.');
        return;
      }
      final match = matches.first;
      final point = LatLng(match.latitude, match.longitude);
      _mapController.move(point, 15);
      await _resolvePlace(point);
    } catch (error) {
      _message('Place search failed: $error');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _resolvePlace(LatLng point) async {
    setState(() {
      _selectedLocation = point;
      _selectedPlace = null;
      _resolving = true;
    });
    try {
      final placemarks = await _geocodingInstance.placemarkFromCoordinates(
          point.latitude, point.longitude);
      if (!mounted) return;
      setState(() {
        _selectedPlace =
            _placeText(placemarks.isEmpty ? null : placemarks.first, point);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _selectedPlace = _coordinatesText(point));
      _message(
          'Address lookup failed; the selected coordinates are available.');
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initialCenter = widget.initialLocation ?? const LatLng(0, 0);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose a place'),
        actions: [
          TextButton(
            onPressed: _selectedPlace == null
                ? null
                : () => Navigator.pop(context, _selectedPlace),
            child: const Text('Use place'),
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: initialCenter,
              initialZoom: widget.initialLocation == null ? 2 : 15,
              onTap: (_, point) => _resolvePlace(point),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.memoir',
              ),
              if (_selectedLocation != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _selectedLocation!,
                      width: 44,
                      height: 52,
                      child: const Icon(
                        Icons.location_pin,
                        color: Colors.red,
                        size: 44,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(14),
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _searchPlace(),
                decoration: InputDecoration(
                  hintText: 'Search for an address or place',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searching
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : IconButton(
                          onPressed: _searchPlace,
                          icon: const Icon(Icons.arrow_forward),
                        ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 12,
            bottom: 160,
            child: FloatingActionButton.small(
              heroTag: 'map-location-picker',
              tooltip: 'Use current GPS coordinates',
              onPressed: _locateCurrentPosition,
              child: const Icon(Icons.my_location),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text(
                      '© OpenStreetMap contributors',
                      style: TextStyle(
                        color: ink,
                        fontSize: 10,
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ),
                ),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _resolving
                              ? 'Finding address...'
                              : _selectedPlace ??
                                  'Search for a place or tap the map to drop a pin.',
                          style: const TextStyle(color: ink),
                        ),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: _selectedPlace == null
                              ? null
                              : () => Navigator.pop(context, _selectedPlace),
                          style: FilledButton.styleFrom(
                            backgroundColor: ink,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Use this place'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _locateCurrentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _message('Enable location services to find your current position.');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        _message('Allow location access to use your current position.');
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      final point = LatLng(position.latitude, position.longitude);
      _mapController.move(point, 15);
      await _resolvePlace(point);
    } on TimeoutException {
      _message('Could not get a GPS fix. Try again outdoors.');
    } catch (error) {
      _message('Could not get your location: $error');
    }
  }
}

class MemoryDetail extends StatelessWidget {
  final Memory memory;
  const MemoryDetail({super.key, required this.memory});

  @override
  Widget build(BuildContext context) {
    final date =
        DateFormat('EEEE, d MMMM yyyy').format(DateTime.parse(memory.date));
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                await Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => MemoryEditor(existing: memory)));
                if (context.mounted) Navigator.pop(context);
              }),
          IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                            title: const Text('Delete this memory?'),
                            content: const Text('This cannot be undone.'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancel')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Delete')),
                            ]));
                if (confirm == true) {
                  await MemoryDatabase.instance.delete(memory.id);
                  if (context.mounted) Navigator.pop(context);
                }
              }),
        ],
      ),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 40),
          children: [
            Text(date.toUpperCase(),
                style: const TextStyle(
                    color: accent,
                    letterSpacing: 1.4,
                    fontSize: 11,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Text(memory.title,
                style: const TextStyle(
                    fontSize: 32,
                    height: 1.12,
                    fontWeight: FontWeight.w700,
                    color: ink)),
            const SizedBox(height: 20),
            if (memory.photoPaths.any((path) => File(path).existsSync()))
              SizedBox(
                height: 300,
                child: PageView(
                  children: memory.photoPaths
                      .where((path) => File(path).existsSync())
                      .map((path) => Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: Image.file(File(path), fit: BoxFit.cover),
                            ),
                          ))
                      .toList(),
                ),
              ),
            const SizedBox(height: 20),
            Text(memory.body,
                style: const TextStyle(fontSize: 17, height: 1.65, color: ink)),
            const SizedBox(height: 24),
            _detailRow(Icons.favorite_border, 'Felt ${memory.emotion}'),
            if (memory.people.isNotEmpty)
              _detailRow(Icons.people_outline, memory.people),
            if (memory.location.isNotEmpty)
              _detailRow(Icons.place_outlined, memory.location),
          ]),
    );
  }

  Widget _detailRow(IconData icon, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        Icon(icon, size: 19, color: accent),
        const SizedBox(width: 10),
        Expanded(child: Text(value, style: const TextStyle(color: muted))),
      ]));
}
