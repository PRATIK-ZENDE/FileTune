import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import '../models/track_info.dart';
import '../services/track_storage_service.dart';
import '../services/audio_player_service.dart';
import 'player_screen.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';

enum SearchFilter { all, artist, title, recent }

enum SortBy { name, dateAdded, duration }

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late TrackStorageService _storageService;
  bool _storageInitialized = false;
  List<TrackInfo> _allTracks = [];
  List<TrackInfo> _searchResults = [];
  List<String> _recentSearches = [];
  bool _isLoading = true;
  final _audioPlayer = AudioPlayerService().player;
  String? _currentlyPlaying;
  bool _isPlaying = false;
  StreamSubscription<SequenceState?>? _sequenceSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  final TextEditingController _searchController = TextEditingController();
  SearchFilter _activeFilter = SearchFilter.all;
  SortBy _currentSort = SortBy.name;
  Timer? _debounceTimer;
  static const String _recentSearchesKey = 'recent_searches';

  @override
  void initState() {
    super.initState();
    _initializeStorageService();
    _setupAudioPlayer();
    _searchController.addListener(_onSearchChanged);
    _loadRecentSearches();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _debounceTimer?.cancel();
    _sequenceSubscription?.cancel();
    _playerStateSubscription?.cancel();
    if (_storageInitialized) {
      _storageService.dispose();
    }
    super.dispose();
  }

  Future<void> _loadRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _recentSearches = prefs.getStringList(_recentSearchesKey) ?? [];
    });
  }

  Future<void> _saveRecentSearch(String query) async {
    if (query.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final searches = prefs.getStringList(_recentSearchesKey) ?? [];

    // Remove if exists and add to front
    searches.remove(query);
    searches.insert(0, query);

    // Keep only last 10 searches
    if (searches.length > 10) {
      searches.removeLast();
    }

    await prefs.setStringList(_recentSearchesKey, searches);
    setState(() {
      _recentSearches = searches;
    });
  }

  Future<void> _clearRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_recentSearchesKey);
    setState(() {
      _recentSearches = [];
    });
  }

  Future<void> _removeRecentSearch(String query) async {
    final prefs = await SharedPreferences.getInstance();
    final searches = prefs.getStringList(_recentSearchesKey) ?? [];

    searches.remove(query);

    await prefs.setStringList(_recentSearchesKey, searches);
    setState(() {
      _recentSearches = searches;
    });
  }

  Future<void> _initializeStorageService() async {
    final prefs = await SharedPreferences.getInstance();
    _storageService = TrackStorageService(prefs);
    _storageInitialized = true;
    _loadTracks();
  }

  void _setupAudioPlayer() {
    _sequenceSubscription = _audioPlayer.sequenceStateStream.listen((state) {
      if (state == null) return;
      if (!mounted) return;
      final media = state.currentSource?.tag as MediaItem?;
      setState(() {
        _currentlyPlaying = media?.id;
      });
    });

    _playerStateSubscription = _audioPlayer.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state.playing;
      });
    });
  }

  void _loadTracks() {
    setState(() {
      _isLoading = true;
    });

    _allTracks = _storageService.loadTracks();
    _searchResults = [];

    setState(() {
      _isLoading = false;
    });
  }

  void _onSearchChanged() {
    // Debounce search to avoid too many updates
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      final query = _searchController.text.toLowerCase();
      if (query.isEmpty) {
        setState(() {
          _searchResults = [];
        });
        return;
      }

      setState(() {
        switch (_activeFilter) {
          case SearchFilter.all:
            _searchResults = _allTracks.where((track) {
              final nameMatch = track.name.toLowerCase().contains(query);
              final artistMatch =
                  track.artist?.toLowerCase().contains(query) ?? false;
              return nameMatch || artistMatch;
            }).toList();
          case SearchFilter.artist:
            _searchResults = _allTracks
                .where((track) =>
                    track.artist?.toLowerCase().contains(query) ?? false)
                .toList();
          case SearchFilter.title:
            _searchResults = _allTracks
                .where((track) => track.name.toLowerCase().contains(query))
                .toList();
          case SearchFilter.recent:
            _searchResults = _allTracks.where((track) {
              final nameMatch = track.name.toLowerCase().contains(query);
              final artistMatch =
                  track.artist?.toLowerCase().contains(query) ?? false;
              return (nameMatch || artistMatch) &&
                  track.lastModified.isAfter(
                      DateTime.now().subtract(const Duration(days: 7)));
            }).toList();
        }

        // Sort results
        switch (_currentSort) {
          case SortBy.name:
            _searchResults.sort((a, b) => a.name.compareTo(b.name));
          case SortBy.dateAdded:
            _searchResults
                .sort((a, b) => b.lastModified.compareTo(a.lastModified));
          case SortBy.duration:
            _searchResults.sort((a, b) {
              if (a.duration == null) return 1;
              if (b.duration == null) return -1;
              return a.duration!.compareTo(b.duration!);
            });
        }
      });

      // Save search to history
      if (query.length > 2) {
        _saveRecentSearch(query);
      }
    });
  }

  void _applyFilter(SearchFilter filter) {
    setState(() {
      _activeFilter = filter;
    });
    _onSearchChanged(); // Re-run search with new filter
  }

  void _applySorting(SortBy sort) {
    setState(() {
      _currentSort = sort;
    });
    _onSearchChanged(); // Re-run search with new sorting
  }

  Future<void> _playTrack(int index) async {
    if (_currentlyPlaying == _searchResults[index].path) {
      if (_isPlaying) {
        await _audioPlayer.pause();
      } else {
        await _audioPlayer.play();
      }
      return;
    }

    final playlist = ConcatenatingAudioSource(
      children: _searchResults.map((track) {
        final item = MediaItem(
          id: track.path,
          title: track.displayName,
          artist: track.artist ?? 'Unknown Artist',
          duration: track.duration,
          artUri:
              track.albumArtPath != null ? Uri.file(track.albumArtPath!) : null,
        );
        return AudioSource.uri(track.mediaUri, tag: item);
      }).toList(),
    );

    try {
      await _audioPlayer.stop();
      await _audioPlayer.setAudioSource(
        playlist,
        initialIndex: index,
        initialPosition: Duration.zero,
      );
      await _audioPlayer.seek(Duration.zero, index: index);
      await _audioPlayer.play();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error playing track: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        actions: [
          IconButton(
            tooltip: 'Clear all',
            icon: Icon(Icons.delete_sweep,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.8)),
            onPressed: () async {
              _searchController.clear();
              if (mounted) {
                setState(() => _searchResults = []);
              }
              await _clearRecentSearches();
            },
          ),
        ],
        title: TextField(
          controller: _searchController,
          style: TextStyle(color: theme.colorScheme.onSurface),
          decoration: InputDecoration(
            hintText: 'Search tracks...',
            hintStyle: TextStyle(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
            border: InputBorder.none,
            prefixIcon: Icon(Icons.search,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7)),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.clear,
                        color:
                            theme.colorScheme.onSurface.withValues(alpha: 0.7)),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchResults = []);
                    },
                  )
                : null,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                ...SearchFilter.values.map((filter) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(_getFilterLabel(filter)),
                        selected: _activeFilter == filter,
                        onSelected: (selected) {
                          if (selected) _applyFilter(filter);
                        },
                        selectedColor:
                            theme.colorScheme.primary.withValues(alpha: 0.2),
                        checkmarkColor: theme.colorScheme.primary,
                      ),
                    )),
                const SizedBox(width: 8),
                PopupMenuButton<SortBy>(
                  icon: Icon(Icons.sort, color: theme.colorScheme.onSurface),
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: SortBy.name,
                      child: Text('Sort by name'),
                    ),
                    const PopupMenuItem(
                      value: SortBy.dateAdded,
                      child: Text('Sort by date'),
                    ),
                    const PopupMenuItem(
                      value: SortBy.duration,
                      child: Text('Sort by duration'),
                    ),
                  ],
                  onSelected: _applySorting,
                ),
              ],
            ),
          ),
        ),
      ),
      body: _buildBody(),
    );
  }

  String _getFilterLabel(SearchFilter filter) {
    switch (filter) {
      case SearchFilter.all:
        return 'All';
      case SearchFilter.artist:
        return 'Artists';
      case SearchFilter.title:
        return 'Titles';
      case SearchFilter.recent:
        return 'Recent';
    }
  }

  Widget _buildBody() {
    final theme = Theme.of(context);

    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(theme.colorScheme.primary),
        ),
      );
    }

    if (_searchResults.isEmpty) {
      if (_searchController.text.isEmpty && _recentSearches.isNotEmpty) {
        return ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Recent Searches',
                    style: TextStyle(
                      color: theme.colorScheme.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextButton(
                    onPressed: _clearRecentSearches,
                    child: Text(
                      'Clear',
                      style: TextStyle(color: theme.colorScheme.primary),
                    ),
                  ),
                ],
              ),
            ),
            ...List.generate(
              _recentSearches.length,
              (index) => ListTile(
                leading: Icon(Icons.history,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                title: Text(
                  _recentSearches[index],
                  style: TextStyle(color: theme.colorScheme.onSurface),
                ),
                trailing: IconButton(
                  icon: Icon(Icons.close,
                      color:
                          theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                  onPressed: () => _removeRecentSearch(_recentSearches[index]),
                  tooltip: 'Remove from history',
                ),
                onTap: () {
                  _searchController.text = _recentSearches[index];
                  _onSearchChanged();
                },
              ),
            ),
          ],
        );
      }

      if (_searchController.text.isEmpty) {
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.search,
                size: 64,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 16),
              Text(
                'Start typing to search',
                style: TextStyle(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  fontSize: 16,
                ),
              ),
            ],
          ),
        );
      } else {
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.music_off,
                size: 64,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 16),
              Text(
                'No tracks found',
                style: TextStyle(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  fontSize: 16,
                ),
              ),
            ],
          ),
        );
      }
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _searchResults.length,
      itemBuilder: (context, index) {
        final track = _searchResults[index];
        final isPlaying = _currentlyPlaying == track.path && _isPlaying;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: isPlaying
                ? theme.colorScheme.primary.withValues(alpha: 0.15)
                : theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              if (isPlaying)
                BoxShadow(
                  color: theme.colorScheme.primary.withValues(alpha: 0.1),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
            ],
          ),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.2),
              child: Icon(
                isPlaying ? Icons.music_note : Icons.audiotrack,
                color: isPlaying
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
              ),
            ),
            title: Text(
              track.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.colorScheme.onSurface,
                fontWeight: isPlaying ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (track.artist != null)
                  Text(
                    track.artist!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                if (track.duration != null)
                  Text(
                    _formatDuration(track.duration!),
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
            trailing: IconButton(
              icon: Icon(
                isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
                color: isPlaying
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
                size: 32,
              ),
              onPressed: () => _playTrack(index),
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PlayerScreen(
                  tracks: _searchResults,
                  initialIndex: index,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    return '$minutes:$seconds';
  }
}
