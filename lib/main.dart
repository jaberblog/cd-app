import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path/path.dart' as p;
import 'id3_parser.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SlotCdApp());
}

class SlotCdApp extends StatelessWidget {
  const SlotCdApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Slot-CD Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFFE8EBF2),
        useMaterial3: true,
      ),
      home: const SlotCdPlayerScreen(),
    );
  }
}

class SlotCdPlayerScreen extends StatefulWidget {
  const SlotCdPlayerScreen({super.key});

  @override
  State<SlotCdPlayerScreen> createState() => _SlotCdPlayerScreenState();
}

class _SlotCdPlayerScreenState extends State<SlotCdPlayerScreen>
    with TickerProviderStateMixin {
  final AudioPlayer _audioPlayer = AudioPlayer();
  late final AnimationController _spinController;
  late final AnimationController _eqController;

  List<SongMetadata> _playlist = [];
  int _currentIndex = 0;
  bool _isPlaying = false;
  bool _isScanning = true;
  Duration _position = Duration.zero;
  Duration _duration = const Duration(minutes: 4, seconds: 54);

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    _eqController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..repeat(reverse: true);

    _setupAudioListeners();
    _scanSystemMp3Files();
  }

  void _setupAudioListeners() {
    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      final playing = state == PlayerState.playing;
      setState(() => _isPlaying = playing);
      if (playing) {
        _spinController.repeat();
      } else {
        _spinController.stop();
      }
    });

    _audioPlayer.onPositionChanged.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });

    _audioPlayer.onDurationChanged.listen((dur) {
      if (mounted && dur.inMilliseconds > 0) {
        setState(() => _duration = dur);
      }
    });

    _audioPlayer.onPlayerComplete.listen((_) {
      _nextTrack();
    });
  }

  Future<void> _scanSystemMp3Files() async {
    setState(() => _isScanning = true);
    final foundFiles = <File>[];
    final userProfile = Platform.environment['USERPROFILE'];

    final searchDirs = <Directory>[];
    if (userProfile != null) {
      searchDirs.addAll([
        Directory(p.join(userProfile, 'Music')),
        Directory(p.join(userProfile, 'Downloads')),
        Directory(p.join(userProfile, 'Desktop')),
      ]);
    }

    for (final dir in searchDirs) {
      if (await dir.exists()) {
        try {
          await for (final entity
              in dir.list(recursive: true, followLinks: false)) {
            if (entity is File &&
                entity.path.toLowerCase().endsWith('.mp3')) {
              foundFiles.add(entity);
              if (foundFiles.length >= 250) break;
            }
          }
        } catch (_) {
          // Skip protected OS subfolders
        }
      }
    }

    final parsedSongs = <SongMetadata>[];
    for (final file in foundFiles) {
      parsedSongs.add(await Id3Parser.parse(file));
    }

    if (!mounted) return;
    setState(() {
      _playlist = parsedSongs;
      _isScanning = false;
      _currentIndex = 0;
    });

    if (_playlist.isNotEmpty) {
      await _loadTrack(0, autoPlay: false);
    }
  }

  Future<void> _pickFolderAndScan() async {
    final selectedDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'انتخاب پوشه آهنگ‌ها (MP3)',
    );
    if (selectedDir == null) return;

    setState(() => _isScanning = true);
    final foundFiles = <File>[];
    final dir = Directory(selectedDir);
    if (await dir.exists()) {
      try {
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is File && entity.path.toLowerCase().endsWith('.mp3')) {
            foundFiles.add(entity);
          }
        }
      } catch (_) {}
    }

    final parsedSongs = <SongMetadata>[];
    for (final file in foundFiles) {
      parsedSongs.add(await Id3Parser.parse(file));
    }

    if (!mounted) return;
    setState(() {
      _playlist = parsedSongs;
      _isScanning = false;
      _currentIndex = 0;
    });

    if (_playlist.isNotEmpty) {
      await _loadTrack(0, autoPlay: true);
    }
  }

  Future<void> _loadTrack(int index, {bool autoPlay = true}) async {
    if (_playlist.isEmpty || index < 0 || index >= _playlist.length) return;
    setState(() {
      _currentIndex = index;
      _position = Duration.zero;
    });
    final song = _playlist[index];
    await _audioPlayer.stop();
    await _audioPlayer.setSourceDeviceFile(song.filePath);
    if (autoPlay) {
      await _audioPlayer.resume();
    }
  }

  Future<void> _togglePlayPause() async {
    if (_playlist.isEmpty) {
      await _pickFolderAndScan();
      return;
    }
    if (_isPlaying) {
      await _audioPlayer.pause();
    } else {
      await _audioPlayer.resume();
    }
  }

  Future<void> _nextTrack() async {
    if (_playlist.isEmpty) return;
    final next = (_currentIndex + 1) % _playlist.length;
    await _loadTrack(next, autoPlay: true);
  }

  Future<void> _prevTrack() async {
    if (_playlist.isEmpty) return;
    if (_position.inSeconds > 3) {
      await _audioPlayer.seek(Duration.zero);
    } else {
      final prev = (_currentIndex - 1 + _playlist.length) % _playlist.length;
      await _loadTrack(prev, autoPlay: true);
    }
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds.clamp(0, 35999);
    final mins = totalSeconds ~/ 60;
    final secs = totalSeconds % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  void _showPlaylistSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFFBFBFD),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'TRACKS (${_playlist.length})',
                      style: GoogleFonts.interTight(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF16171B),
                        letterSpacing: 1.1,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _pickFolderAndScan();
                      },
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Select Folder'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _playlist.isEmpty
                    ? const Center(
                        child: Text('No MP3 files found. Click Select Folder.'),
                      )
                    : ListView.builder(
                        itemCount: _playlist.length,
                        itemBuilder: (context, idx) {
                          final song = _playlist[idx];
                          final selected = idx == _currentIndex;
                          return ListTile(
                            selected: selected,
                            selectedTileColor:
                                const Color(0xFF42BAEA).withOpacity(0.12),
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFFE8EBF2),
                              backgroundImage: song.artwork != null
                                  ? MemoryImage(song.artwork!)
                                  : null,
                              child: song.artwork == null
                                  ? const Icon(Icons.music_note_rounded,
                                      color: Color(0xFF8A8F9C))
                                  : null,
                            ),
                            title: Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: const Color(0xFF16171B),
                              ),
                            ),
                            subtitle: Text(
                              song.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF8A8F9C),
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _loadTrack(idx, autoPlay: true);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    _spinController.dispose();
    _eqController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentSong =
        _playlist.isNotEmpty ? _playlist[_currentIndex] : null;
    final titleText = currentSong?.title ??
        (_isScanning ? 'Scanning MP3s...' : 'Billie Jean');
    final subtitleText = currentSong?.subtitle ??
        (_isScanning
            ? 'Searching Music, Downloads & Desktop'
            : 'Michael Jackson · Thriller · 1982');

    final progressRatio = _duration.inMilliseconds > 0
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final remaining = (_duration - _position).isNegative
        ? Duration.zero
        : (_duration - _position);

    return Scaffold(
      backgroundColor: const Color(0xFFE8EBF2),
      body: Stack(
        children: [
          Center(
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1080,
                height: 1350,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // 1. Main Card (x: 251, y: 458, w: 578, h: 581)
                    Positioned(
                      left: 251,
                      top: 458,
                      width: 578,
                      height: 581,
                      child: _buildPlayerCard(
                        titleText: titleText,
                        subtitleText: subtitleText,
                        progressRatio: progressRatio,
                        remaining: remaining,
                      ),
                    ),

                    // 2. Disc · Above Slot (x: 129, y: 195, w: 822, h: 344)
                    Positioned(
                      left: 129,
                      top: 195,
                      width: 822,
                      height: 344,
                      child: ClipRect(
                        child: Stack(
                          clipBehavior: Clip.hardEdge,
                          children: [
                            // Rotating Disc (x: 183, y: 116, w: 457, h: 457)
                            Positioned(
                              left: 183,
                              top: 116,
                              width: 457,
                              height: 457,
                              child: RotationTransition(
                                turns: _spinController,
                                child: _buildSpinningDisc(currentSong),
                              ),
                            ),
                            // Fixed Reflection & Rim Light Overlays
                            Positioned(
                              left: 183,
                              top: 116,
                              width: 457,
                              height: 457,
                              child: IgnorePointer(
                                child: _buildFixedReflectionOverlay(),
                              ),
                            ),
                            // Starburst Glints (1 to 6)
                            _buildGlint(left: 190, top: 234, size: 28),
                            _buildGlint(left: 245, top: 138, size: 51),
                            _buildGlint(left: 352, top: 100, size: 39),
                            _buildGlint(left: 462, top: 107, size: 40),
                            _buildGlint(left: 565, top: 176, size: 42),
                            _buildGlint(left: 607, top: 247, size: 37),
                          ],
                        ),
                      ),
                    ),

                    // 3. Slot Opening (x: 289, y: 534, w: 502, h: 11)
                    Positioned(
                      left: 289,
                      top: 534,
                      width: 502,
                      height: 11,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(5.33),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xFF2A2C33),
                              Color(0xFF4A4D57),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.white.withOpacity(0.9),
                              offset: const Offset(0, 1.52),
                              blurRadius: 0,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Top Toolbar for Folder Picker & Playlist Drawer
          Positioned(
            top: 20,
            right: 24,
            child: Row(
              children: [
                _buildToolbarButton(
                  icon: Icons.folder_open_rounded,
                  label: 'پوشه آهنگ',
                  onTap: _pickFolderAndScan,
                ),
                const SizedBox(width: 10),
                _buildToolbarButton(
                  icon: Icons.queue_music_rounded,
                  label: 'لیست (${_playlist.length})',
                  onTap: _showPlaylistSheet,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbarButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white.withOpacity(0.85),
      borderRadius: BorderRadius.circular(20),
      elevation: 2,
      shadowColor: const Color(0xFF1B2440).withOpacity(0.15),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 18, color: const Color(0xFF16171B)),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF16171B),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerCard({
    required String titleText,
    required String subtitleText,
    required double progressRatio,
    required Duration remaining,
  }) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(120),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFFBFBFD),
            Color(0xFFECEEF3),
          ],
        ),
        border: Border.all(
          color: Colors.white.withOpacity(0.9),
          width: 1.52,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1B2440).withOpacity(0.14),
            blurRadius: 60.89,
            spreadRadius: -12.18,
            offset: const Offset(0, 30.44),
          ),
          BoxShadow(
            color: const Color(0xFF1B2440).withOpacity(0.06),
            blurRadius: 7.61,
            offset: const Offset(0, 3.04),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 61,
            top: 134,
            width: 457,
            height: 387,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Info section
                SizedBox(
                  width: 457,
                  height: 171,
                  child: Column(
                    children: [
                      // NOW SPINNING row
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildEqualizerBars(),
                          const SizedBox(width: 10.65),
                          Text(
                            'NOW SPINNING',
                            style: GoogleFonts.interTight(
                              fontSize: 15.22,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF8A8F9C),
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 26),
                      // Song Title
                      Text(
                        titleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 44,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF16171B),
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 9.13),
                      // Song Artist · Album · Year
                      Text(
                        subtitleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 18.27,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF8A8F9C),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 38),

                // Progress bar section (w: 426, h: 46)
                SizedBox(
                  width: 426,
                  height: 46,
                  child: Column(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragUpdate: (details) {
                          if (_duration.inMilliseconds <= 0) return;
                          final ratio =
                              (details.localPosition.dx / 426).clamp(0.0, 1.0);
                          final target = Duration(
                            milliseconds:
                                (_duration.inMilliseconds * ratio).round(),
                          );
                          _audioPlayer.seek(target);
                        },
                        onTapDown: (details) {
                          if (_duration.inMilliseconds <= 0) return;
                          final ratio =
                              (details.localPosition.dx / 426).clamp(0.0, 1.0);
                          final target = Duration(
                            milliseconds:
                                (_duration.inMilliseconds * ratio).round(),
                          );
                          _audioPlayer.seek(target);
                        },
                        child: SizedBox(
                          width: 426,
                          height: 23,
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            clipBehavior: Clip.none,
                            children: [
                              // Track
                              Container(
                                width: 426,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1B2440)
                                      .withOpacity(0.10),
                                  borderRadius: BorderRadius.circular(2.28),
                                ),
                              ),
                              // Played
                              Container(
                                width: 426 * progressRatio,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF16171B),
                                  borderRadius: BorderRadius.circular(2.28),
                                ),
                              ),
                              // Knob
                              Positioned(
                                left: (426 * progressRatio) - 11.5,
                                child: Container(
                                  width: 23,
                                  height: 23,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF16171B),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 2.28,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDuration(_position),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 16.74,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF16171B),
                            ),
                          ),
                          Text(
                            _formatDuration(remaining),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 16.74,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF8A8F9C),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 45),

                // Playback Controls (Previous, Play/Pause, Next)
                SizedBox(
                  width: 228,
                  height: 79,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Previous button
                      IconButton(
                        onPressed: _prevTrack,
                        iconSize: 28,
                        icon: const Icon(
                          Icons.skip_previous_rounded,
                          color: Color(0xFF16171B),
                        ),
                      ),

                      // Center Play/Pause Button (79x79)
                      GestureDetector(
                        onTap: _togglePlayPause,
                        child: Container(
                          width: 79,
                          height: 79,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF16171B),
                            gradient: _isPlaying
                                ? null
                                : const SweepGradient(
                                    colors: [
                                      Color(0xFFFFD36E),
                                      Color(0xFFFF8FB1),
                                      Color(0xFF9B8CFF),
                                      Color(0xFF6FD6FF),
                                      Color(0xFF8CFFB5),
                                      Color(0xFFFFE58A),
                                      Color(0xFFFFD36E),
                                    ],
                                  ),
                            boxShadow: [
                              BoxShadow(
                                color:
                                    const Color(0xFF16171B).withOpacity(0.25),
                                blurRadius: 18.27,
                                spreadRadius: -4.57,
                                offset: const Offset(0, 9.13),
                              ),
                            ],
                          ),
                          child: Center(
                            child: _isPlaying
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _buildPauseBar(),
                                      const SizedBox(width: 7),
                                      _buildPauseBar(),
                                    ],
                                  )
                                : const Icon(
                                    Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 42,
                                  ),
                          ),
                        ),
                      ),

                      // Next button
                      IconButton(
                        onPressed: _nextTrack,
                        iconSize: 28,
                        icon: const Icon(
                          Icons.skip_next_rounded,
                          color: Color(0xFF16171B),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPauseBar() {
    return Container(
      width: 7,
      height: 24,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(2.28),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF16171B).withOpacity(0.25),
            blurRadius: 20,
            spreadRadius: -4,
            offset: const Offset(0, 12),
          ),
        ],
      ),
    );
  }

  Widget _buildEqualizerBars() {
    const baseHeights = [8.0, 15.0, 11.0, 18.0, 6.0];
    return AnimatedBuilder(
      animation: _eqController,
      builder: (context, _) {
        return SizedBox(
          width: 27,
          height: 18,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(5, (i) {
              double h = baseHeights[i];
              if (_isPlaying) {
                final wave = math.sin(
                    (_eqController.value * math.pi * 2) + (i * 1.1));
                h = (baseHeights[i] + wave * 4).clamp(4.0, 18.0);
              }
              return Container(
                width: 3,
                height: h,
                decoration: BoxDecoration(
                  color: const Color(0xFF42BAEA),
                  borderRadius: BorderRadius.circular(1.52),
                ),
              );
            }),
          ),
        );
      },
    );
  }

  Widget _buildSpinningDisc(SongMetadata? song) {
    return Container(
      width: 457,
      height: 457,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withOpacity(0.75),
          width: 2.28,
        ),
        image: song?.artwork != null
            ? DecorationImage(
                image: MemoryImage(song!.artwork!),
                fit: BoxFit.cover,
              )
            : null,
        gradient: song?.artwork == null
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF232733),
                  Color(0xFF3E4456),
                  Color(0xFF1A1C24),
                ],
              )
            : null,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Angular Sheen
          Container(
            width: 457,
            height: 457,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(
                colors: [
                  Colors.white.withOpacity(0.0),
                  Colors.white.withOpacity(0.28),
                  Colors.white.withOpacity(0.0),
                  Colors.white.withOpacity(0.0),
                  Colors.white.withOpacity(0.20),
                  Colors.white.withOpacity(0.0),
                ],
                stops: const [0.0, 0.12, 0.25, 0.60, 0.72, 0.85],
              ),
            ),
          ),

          // Iridescent ring (167x167)
          Container(
            width: 167,
            height: 167,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withOpacity(0.8),
                width: 1.5,
              ),
              gradient: const SweepGradient(
                colors: [
                  Color(0xFFB9BCC6),
                  Color(0xFF7F9BE6),
                  Color(0xFF86D49A),
                  Color(0xFFE3D46A),
                  Color(0xFFEE9E74),
                  Color(0xFFB7AEB8),
                  Color(0xFFB9BCC6),
                  Color(0xFF7F9BE6),
                  Color(0xFF86D49A),
                  Color(0xFFE3D46A),
                  Color(0xFFEE9E74),
                  Color(0xFFB7AEB8),
                  Color(0xFFB9BCC6),
                ],
                stops: [
                  0.0,
                  0.06,
                  0.12,
                  0.17,
                  0.23,
                  0.30,
                  0.50,
                  0.56,
                  0.62,
                  0.67,
                  0.73,
                  0.80,
                  1.0,
                ],
              ),
            ),
          ),

          // Etch marks ring
          CustomPaint(
            size: const Size(457, 457),
            painter: _DiscEtchPainter(),
          ),

          // Hub (134x134)
          Container(
            width: 134,
            height: 134,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFFAFBFC),
                  Color(0xFFE1E4EA),
                ],
              ),
              border: Border.all(
                color: Colors.white,
                width: 1.52,
              ),
            ),
          ),

          // Hub ring (91x91)
          Container(
            width: 91,
            height: 91,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFFCDCFD6),
              border: Border.all(
                color: const Color(0xFFC9CDD6).withOpacity(0.8),
                width: 1.52,
              ),
            ),
          ),

          // Center hole (58x58)
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF7D7F88),
              border: Border.all(
                color: const Color(0xFF9EA3B0).withOpacity(0.7),
                width: 1.52,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFixedReflectionOverlay() {
    return Container(
      width: 457,
      height: 457,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withOpacity(0.75),
          width: 4,
        ),
        gradient: SweepGradient(
          colors: [
            Colors.white.withOpacity(0.0),
            Colors.white.withOpacity(0.65),
            Colors.white.withOpacity(0.25),
            Colors.white.withOpacity(0.0),
            Colors.white.withOpacity(0.0),
            Colors.white.withOpacity(0.50),
            Colors.white.withOpacity(0.0),
            Colors.white.withOpacity(0.0),
            Colors.white.withOpacity(0.30),
            Colors.white.withOpacity(0.0),
          ],
          stops: const [
            0.0,
            0.06,
            0.10,
            0.17,
            0.50,
            0.58,
            0.64,
            0.82,
            0.86,
            0.90,
          ],
        ),
      ),
    );
  }

  Widget _buildGlint({
    required double left,
    required double top,
    required double size,
  }) {
    return Positioned(
      left: left,
      top: top,
      width: size,
      height: size,
      child: IgnorePointer(
        child: CustomPaint(
          size: Size(size, size),
          painter: _GlintPainter(),
        ),
      ),
    );
  }
}

class _DiscEtchPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const radius = 76.0;
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.35)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 36; i++) {
      final angle = (i * 10) * math.pi / 180.0;
      final p1 = Offset(
        center.dx + (radius - 4) * math.cos(angle),
        center.dy + (radius - 4) * math.sin(angle),
      );
      final p2 = Offset(
        center.dx + (radius + 4) * math.cos(angle),
        center.dy + (radius + 4) * math.sin(angle),
      );
      canvas.drawLine(p1, p2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GlintPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final glowPaint = Paint()
      ..color = const Color(0xFFBFD9FF).withOpacity(0.6)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.drawCircle(center, size.width * 0.25, glowPaint);

    final mainRay = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(center.dx, 0),
      Offset(center.dx, size.height),
      mainRay,
    );
    canvas.drawLine(
      Offset(0, center.dy),
      Offset(size.width, center.dy),
      mainRay,
    );

    final diagRay = Paint()
      ..color = Colors.white.withOpacity(0.6)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    final d = size.width * 0.22;
    canvas.drawLine(
      Offset(center.dx - d, center.dy - d),
      Offset(center.dx + d, center.dy + d),
      diagRay,
    );
    canvas.drawLine(
      Offset(center.dx + d, center.dy - d),
      Offset(center.dx - d, center.dy + d),
      diagRay,
    );

    canvas.drawCircle(center, 3.0, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
