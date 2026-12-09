import 'dart:math';

import '../../media/ids.dart';
import '../../media/library_query.dart';
import '../../media/media_filter.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../providers/multi_server_provider.dart';
import '../../services/plex_client.dart';
import '../../utils/app_logger.dart';
import '../models/chat_message.dart';

/// Where "I'm feeling lucky" draws a random movie from.
abstract class WheelLuckySource {
  /// Genre names to offer, sorted. Empty when none could be listed (a pick
  /// without a genre still works).
  Future<List<String>> genres();

  /// Whether there is anywhere to pick from at all. Valid after [genres].
  bool get hasLibraries;

  /// A random movie in any of [genres] (any movie when empty) that [accept]
  /// takes, or null when there is none.
  Future<SharedMedia?> pick(Set<String> genres, {required bool Function(SharedMedia media) accept});
}

/// One movie library a lucky pick can draw from.
abstract class LuckyMovieLibrary {
  String get serverId;

  /// Genre name to this library's id for it. May throw.
  Future<Map<String, String>> genreIds();

  /// One movie at [offset] among those in [genreId] (all movies when null),
  /// with the total there are.
  Future<LibraryPage<MediaItem>> movieAt(int offset, {String? genreId});
}

class _ServerMovieLibrary implements LuckyMovieLibrary {
  _ServerMovieLibrary(this.client, this.serverId, this.library);

  final MediaServerClient client;
  @override
  final String serverId;
  final MediaLibrary library;

  @override
  Future<Map<String, String>> genreIds() async {
    final listing = await client.fetchLibraryFiltersWithValues(library.id, libraryKind: MediaKind.movie);
    var filter = listing.filters.where((f) => f.filter == MediaFilterField.genre).firstOrNull;
    var values = filter == null ? null : listing.cachedValues[filter.filter];
    final client_ = client;
    if (values == null && client_ is PlexClient) {
      // Plex lists a field's values on request; `type=1` is movies.
      filter ??= MediaFilter.genreFallback(title: MediaFilterField.genre);
      final key = client_.filterValuesKeyFor(filter, libraryId: library.id, typeId: 1);
      if (key != null && key.isNotEmpty) values = await client_.getFilterValues(key);
    }
    return {
      for (final value in values ?? const <MediaFilterValue>[])
        if (value.title.trim().isNotEmpty) value.title.trim(): libraryFilterValueId(value.key, MediaFilterField.genre),
    };
  }

  @override
  Future<LibraryPage<MediaItem>> movieAt(int offset, {String? genreId}) => client.fetchLibraryPagedContent(
    library.id,
    query: LibraryQuery(
      kind: MediaKind.movie,
      offset: offset,
      limit: 1,
      filters: [
        if (genreId != null) LibraryFilter(field: MediaFilterField.genre, values: [genreId]),
      ],
    ),
    libraryKind: MediaKind.movie,
  );
}

class _LoadedLibrary {
  _LoadedLibrary(this.library);

  final LuckyMovieLibrary library;

  /// Lower-cased genre name to this library's id for it.
  final Map<String, String> genreIds = {};
}

/// Picks from a set of movie libraries: by default, those of every server
/// this peer is connected to.
class LibraryWheelLuckySource implements WheelLuckySource {
  LibraryWheelLuckySource(this._listLibraries, {Random? random}) : _random = random ?? Random();

  /// The movie libraries of every online server of [multiServer].
  factory LibraryWheelLuckySource.forServers(MultiServerProvider multiServer, {Random? random}) =>
      LibraryWheelLuckySource(() async {
        final libraries = <LuckyMovieLibrary>[];
        for (final serverId in multiServer.onlineServerIds) {
          final client = multiServer.getClientForServer(ServerId(serverId));
          if (client == null) continue;
          try {
            for (final library in await client.fetchLibraries()) {
              if (library.kind != MediaKind.movie || library.hidden) continue;
              libraries.add(_ServerMovieLibrary(client, serverId, library));
            }
          } catch (error, stackTrace) {
            appLogger.w('Wheel: could not list libraries of a server', error: error, stackTrace: stackTrace);
          }
        }
        return libraries;
      }, random: random);

  final Future<List<LuckyMovieLibrary>> Function() _listLibraries;
  final Random _random;
  List<_LoadedLibrary>? _libraries;
  final Map<String, String> _genreNames = {};

  static const int _maxTries = 6;

  @override
  bool get hasLibraries => _libraries?.isNotEmpty ?? false;

  @override
  Future<List<String>> genres() async {
    await _load();
    return _genreNames.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Future<List<_LoadedLibrary>> _load() async {
    final loaded = _libraries;
    if (loaded != null) return loaded;
    final libraries = <_LoadedLibrary>[];
    for (final library in await _listLibraries()) {
      final entry = _LoadedLibrary(library);
      libraries.add(entry);
      try {
        for (final genre in (await library.genreIds()).entries) {
          entry.genreIds[genre.key.toLowerCase()] = genre.value;
          _genreNames.putIfAbsent(genre.key.toLowerCase(), () => genre.key);
        }
      } catch (error, stackTrace) {
        // The library still takes part in a pick without a genre.
        appLogger.w('Wheel: could not list the genres of a library', error: error, stackTrace: stackTrace);
      }
    }
    return _libraries = libraries;
  }

  @override
  Future<SharedMedia?> pick(Set<String> genres, {required bool Function(SharedMedia media) accept}) async {
    final libraries = await _load();
    // Every (library, genre) pair that could hold a match, sized by how many
    // movies it has, so each movie is about as likely as any other.
    final pools = <({LuckyMovieLibrary library, String? genreId, int size})>[];
    for (final library in libraries) {
      final genreIds = genres.isEmpty
          ? <String?>[null]
          : [for (final genre in genres) library.genreIds[genre.toLowerCase()]].nonNulls.toList();
      for (final genreId in genreIds) {
        try {
          final page = await library.library.movieAt(0, genreId: genreId);
          if (page.totalCount > 0) {
            pools.add((library: library.library, genreId: genreId, size: page.totalCount));
          }
        } catch (error, stackTrace) {
          appLogger.w('Wheel: could not count a library for a lucky pick', error: error, stackTrace: stackTrace);
        }
      }
    }
    final total = pools.fold<int>(0, (sum, pool) => sum + pool.size);
    if (total == 0) return null;

    for (var attempt = 0; attempt < _maxTries; attempt++) {
      var index = _random.nextInt(total);
      final pool = pools.firstWhere((pool) {
        if (index < pool.size) return true;
        index -= pool.size;
        return false;
      });
      try {
        final page = await pool.library.movieAt(index, genreId: pool.genreId);
        final item = page.items.firstOrNull;
        if (item == null || item.id.isEmpty) continue;
        final title = item.displayTitle;
        final media = SharedMedia(
          ratingKey: item.id,
          serverId: item.serverId ?? pool.library.serverId,
          title: title.length > SharedMedia.maxTitleLength ? title.substring(0, SharedMedia.maxTitleLength) : title,
          year: item.year,
          thumbPath: SharedMedia.sanitizeThumbPath(item.thumbPath),
        );
        if (accept(media)) return media;
      } catch (error, stackTrace) {
        appLogger.w('Wheel: a lucky pick failed to load', error: error, stackTrace: stackTrace);
      }
    }
    return null;
  }
}
