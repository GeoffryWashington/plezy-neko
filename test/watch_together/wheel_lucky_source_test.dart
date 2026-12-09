import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/watch_together/services/wheel_lucky_source.dart';

import '../test_helpers/media_items.dart';

class _Library implements LuckyMovieLibrary {
  _Library(this.serverId, this.genres, this.movies, {this.genresFail = false});

  @override
  final String serverId;

  /// Genre name to id.
  final Map<String, String> genres;

  /// Movie title to the genre ids it has.
  final Map<String, Set<String>> movies;
  final bool genresFail;
  final List<String?> asked = [];

  @override
  Future<Map<String, String>> genreIds() async => genresFail ? throw StateError('no listing') : genres;

  @override
  Future<LibraryPage<MediaItem>> movieAt(int offset, {String? genreId}) async {
    asked.add(genreId);
    final matching = [
      for (final movie in movies.entries)
        if (genreId == null || movie.value.contains(genreId)) movie.key,
    ];
    return LibraryPage(
      items: [
        if (offset < matching.length) testMediaItem(id: 'id-${matching[offset]}', title: matching[offset], year: 1990),
      ],
      totalCount: matching.length,
      offset: offset,
    );
  }
}

void main() {
  _Library home() => _Library(
    'home',
    {'Horror': '11', 'Comedy': '12'},
    {
      'Alien': {'11'},
      'The Thing': {'11'},
      'Airplane!': {'12'},
    },
  );
  _Library away() => _Library(
    'away',
    {'horror': 'h', 'Western': 'w'},
    {
      'Halloween': {'h'},
      'Unforgiven': {'w'},
    },
  );

  LibraryWheelLuckySource source(List<_Library> libraries, {int seed = 1}) =>
      LibraryWheelLuckySource(() async => libraries, random: Random(seed));

  test('genres from every library are offered once, sorted', () async {
    final lucky = source([home(), away()]);

    expect(await lucky.genres(), ['Comedy', 'Horror', 'Western']);
    expect(lucky.hasLibraries, isTrue);
  });

  test('with no genre chosen any movie of any library can come up', () async {
    final seen = <String>{};
    for (var seed = 0; seed < 60; seed++) {
      final media = await source([home(), away()], seed: seed).pick({}, accept: (_) => true);
      seen.add(media!.title);
    }

    expect(seen, {'Alien', 'The Thing', 'Airplane!', 'Halloween', 'Unforgiven'});
  });

  test('a chosen genre is matched by name in each library, whatever its id there', () async {
    final seen = <String>{};
    final servers = <String>{};
    for (var seed = 0; seed < 60; seed++) {
      final media = await source([home(), away()], seed: seed).pick({'Horror'}, accept: (_) => true);
      seen.add(media!.title);
      servers.add(media.serverId);
    }

    expect(seen, {'Alien', 'The Thing', 'Halloween'});
    expect(servers, {'home', 'away'});
  });

  test('several genres widen the pick', () async {
    final seen = <String>{};
    for (var seed = 0; seed < 60; seed++) {
      seen.add((await source([home(), away()], seed: seed).pick({'Comedy', 'Western'}, accept: (_) => true))!.title);
    }

    expect(seen, {'Airplane!', 'Unforgiven'});
  });

  test('the pick carries what the wheel needs to show and open it', () async {
    final media = await source([
      _Library('home', const {}, {'Alien': {}}),
    ]).pick({}, accept: (_) => true);

    expect(media!.ratingKey, 'id-Alien');
    expect(media.serverId, 'home');
    expect(media.title, 'Alien');
    expect(media.year, 1990);
  });

  test('a movie the wheel will not take is passed over for one it will', () async {
    for (var seed = 0; seed < 20; seed++) {
      final media = await source([home()], seed: seed).pick({'Horror'}, accept: (media) => media.title != 'Alien');
      // Six tries at one-in-two: missing every time is possible but rare, and
      // must then come back empty rather than with the refused title.
      expect(media?.title, anyOf(isNull, 'The Thing'));
    }
  });

  test('nothing matching, nothing acceptable, or no library at all gives no pick', () async {
    expect(await source([home()]).pick({'Western'}, accept: (_) => true), isNull);
    expect(await source([home()]).pick({}, accept: (_) => false), isNull);

    final empty = source([]);
    expect(await empty.genres(), isEmpty);
    expect(empty.hasLibraries, isFalse);
    expect(await empty.pick({}, accept: (_) => true), isNull);
  });

  test('a library whose genres cannot be listed still takes part in an unfiltered pick', () async {
    final broken = _Library('home', const {}, {'Alien': {}}, genresFail: true);
    final lucky = source([broken]);

    expect(await lucky.genres(), isEmpty);
    expect(lucky.hasLibraries, isTrue);
    expect((await lucky.pick({}, accept: (_) => true))!.title, 'Alien');
  });
}
