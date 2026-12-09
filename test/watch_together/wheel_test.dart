import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/watch_together/models/chat_message.dart';
import 'package:plezy/watch_together/models/sync_message.dart';
import 'package:plezy/watch_together/models/wheel.dart';
import 'package:plezy/watch_together/widgets/watch_together_wheel.dart';

SharedMedia _movie(String key, [String? title]) =>
    SharedMedia(ratingKey: key, serverId: 'server-1', title: title ?? 'Movie $key');

WheelEntry _entry(String key, String peer) => WheelEntry(media: _movie(key), addedByPeerId: peer, addedByName: peer);

void main() {
  group('WheelRules.canAdd', () {
    test('with democracy off a title holds one slot, whoever asks', () {
      final entries = [_entry('a', 'alice')];
      const settings = WheelSettings();

      expect(
        WheelRules.canAdd(entries: entries, settings: settings, peerId: 'bob', media: _movie('a')),
        WheelAddResult.alreadyOnWheel,
      );
      expect(
        WheelRules.canAdd(entries: entries, settings: settings, peerId: 'alice', media: _movie('a')),
        WheelAddResult.alreadyAddedByYou,
      );
      expect(
        WheelRules.canAdd(entries: entries, settings: settings, peerId: 'bob', media: _movie('b')),
        WheelAddResult.ok,
      );
    });

    test('with democracy on someone else may add the same title, but nobody twice', () {
      final entries = [_entry('a', 'alice')];
      const settings = WheelSettings(democracy: true);

      expect(
        WheelRules.canAdd(entries: entries, settings: settings, peerId: 'bob', media: _movie('a')),
        WheelAddResult.ok,
      );
      expect(
        WheelRules.canAdd(entries: entries, settings: settings, peerId: 'alice', media: _movie('a')),
        WheelAddResult.alreadyAddedByYou,
      );
    });

    test('the same rating key on another server is a different title', () {
      final entries = [_entry('a', 'alice')];
      const other = SharedMedia(ratingKey: 'a', serverId: 'server-2', title: 'Other');

      expect(
        WheelRules.canAdd(entries: entries, settings: const WheelSettings(), peerId: 'bob', media: other),
        WheelAddResult.ok,
      );
    });

    test('each member is held to the per-person limit', () {
      final entries = [_entry('a', 'alice'), _entry('b', 'alice')];
      const settings = WheelSettings(maxPerMember: 2);

      expect(
        WheelRules.canAdd(entries: entries, settings: settings, peerId: 'alice', media: _movie('c')),
        WheelAddResult.limitReached,
      );
      expect(
        WheelRules.canAdd(entries: entries, settings: settings, peerId: 'bob', media: _movie('c')),
        WheelAddResult.ok,
      );
    });

    test('a full wheel takes no more', () {
      final entries = [for (var i = 0; i < WheelRules.maxEntries; i++) _entry('m$i', 'peer$i')];

      expect(
        WheelRules.canAdd(entries: entries, settings: const WheelSettings(), peerId: 'new', media: _movie('x')),
        WheelAddResult.wheelFull,
      );
    });
  });

  test('turning democracy off keeps each title once; a win clears every slot of the title', () {
    final entries = [_entry('a', 'alice'), _entry('b', 'bob'), _entry('a', 'bob'), _entry('a', 'carol')];

    final unique = WheelRules.conforming(entries, const WheelSettings());
    expect(unique.map((e) => '${e.media.ratingKey}/${e.addedByPeerId}'), ['a/alice', 'b/bob']);

    final left = WheelRules.afterWin(entries, entries[2]);
    expect(left.map((e) => e.media.ratingKey), ['b']);
  });

  group('ballot stuffing', () {
    test('lets one person spend several picks on a title, up to their limit', () {
      const settings = WheelSettings(ballotStuffing: true, maxPerMember: 3);
      final entries = [_entry('a', 'alice'), _entry('a', 'alice')];

      expect(
        WheelRules.canAdd(entries: entries, settings: settings, peerId: 'alice', media: _movie('a')),
        WheelAddResult.ok,
      );
      expect(
        WheelRules.canAdd(
          entries: [...entries, _entry('a', 'alice')],
          settings: settings,
          peerId: 'alice',
          media: _movie('a'),
        ),
        WheelAddResult.limitReached,
      );
    });

    test('does not by itself let someone else add the same title', () {
      const settings = WheelSettings(ballotStuffing: true);
      final entries = [_entry('a', 'alice')];

      expect(
        WheelRules.canAdd(entries: entries, settings: settings, peerId: 'bob', media: _movie('a')),
        WheelAddResult.alreadyOnWheel,
      );
      expect(
        WheelRules.canAdd(
          entries: entries,
          settings: settings.copyWith(democracy: true),
          peerId: 'bob',
          media: _movie('a'),
        ),
        WheelAddResult.ok,
      );
    });

    test('tightening the rules drops only the repeats they no longer allow', () {
      final entries = [_entry('a', 'alice'), _entry('a', 'alice'), _entry('a', 'bob'), _entry('a', 'bob')];
      String shape(List<WheelEntry> list) => list.map((e) => e.addedByPeerId).join(',');

      const both = WheelSettings(democracy: true, ballotStuffing: true);
      expect(shape(WheelRules.conforming(entries, both)), 'alice,alice,bob,bob');
      expect(shape(WheelRules.conforming(entries, const WheelSettings(democracy: true))), 'alice,bob');
      expect(shape(WheelRules.conforming(entries, const WheelSettings(ballotStuffing: true))), 'alice,alice');
      expect(shape(WheelRules.conforming(entries, const WheelSettings())), 'alice');
    });

    test('survives the wire and is off for a peer that never heard of it', () {
      const settings = WheelSettings(ballotStuffing: true, maxPerMember: 2);
      expect(WheelSettings.fromMap(settings.toMap()), settings);
      expect(WheelSettings.fromMap({'d': false, 'x': 3}).ballotStuffing, isFalse);
      expect(const WheelSettings(ballotStuffing: true).isDefault, isFalse);
    });
  });

  test('settings clamp the per-person limit and survive the wire', () {
    expect(const WheelSettings().copyWith(maxPerMember: 99).maxPerMember, WheelSettings.maxPerMemberLimit);
    expect(const WheelSettings().copyWith(maxPerMember: 0).maxPerMember, WheelSettings.minPerMember);
    expect(WheelSettings.fromMap({'d': true, 'x': 500}).maxPerMember, WheelSettings.maxPerMemberLimit);
    expect(WheelSettings.fromMap({'d': 'yes', 'x': 'many'}), const WheelSettings());
    const settings = WheelSettings(democracy: true, maxPerMember: 5);
    expect(WheelSettings.fromMap(settings.toMap()), settings);
  });

  group('wire format', () {
    test('a result round-trips with its wheel, winner and credit', () {
      final message = SyncMessage.wheel(
        WheelPayload(
          action: WheelAction.result,
          entries: [_entry('a', 'alice'), _entry('b', 'bob')],
          settings: const WheelSettings(democracy: true),
          winnerIndex: 1,
          spinId: 4,
        ),
        peerId: 'host',
        displayName: 'Host',
      );

      final parsed = SyncMessage.fromJson(message.toJson());

      expect(parsed.type, SyncMessageType.wheel);
      expect(parsed.wheel!.action, WheelAction.result);
      expect(parsed.wheel!.entries.map((e) => e.media.ratingKey), ['a', 'b']);
      expect(parsed.wheel!.entries.last.addedByName, 'bob');
      expect(parsed.wheel!.winnerIndex, 1);
      expect(parsed.wheel!.spinId, 4);
      expect(parsed.wheel!.settings!.democracy, isTrue);
    });

    test('a result whose winner is not on the wheel it carries is dropped', () {
      expect(
        WheelPayload.fromMap({
          'a': 'result',
          'e': [_entry('a', 'alice').toMap()],
          'w': 3,
        }),
        isNull,
      );
      expect(WheelPayload.fromMap({'a': 'result', 'e': <Object>[], 'w': 0}), isNull);
    });

    test('unknown actions, title-less requests and junk entries are dropped', () {
      expect(WheelPayload.fromMap({'a': 'explode'}), isNull);
      expect(WheelPayload.fromMap({'a': 'add'}), isNull);
      final state = WheelPayload.fromMap({
        'a': 'state',
        'e': [
          'junk',
          {'m': <String, Object>{}, 'p': 'x', 'n': 'X'},
          _entry('a', 'alice').toMap(),
          {'m': _movie('b').toMap(), 'p': '', 'n': 'No id'},
        ],
      });
      expect(state!.entries.single.media.ratingKey, 'a');
    });

    test('a wheel never carries more than the cap, and names are cut', () {
      final state = WheelPayload.fromMap({
        'a': 'state',
        'e': [
          for (var i = 0; i < 200; i++) {'m': _movie('m$i').toMap(), 'p': 'p$i', 'n': 'N' * 300},
        ],
      });
      expect(state!.entries, hasLength(WheelRules.maxEntries));
      expect(state.entries.first.addedByName.length, WheelEntry.maxNameLength);
    });
  });

  group('the dial', () {
    test("repeat votes widen a title's slice instead of adding another", () {
      final entries = [_entry('a', 'alice'), _entry('b', 'bob'), _entry('a', 'bob'), _entry('a', 'alice')];

      final slices = WheelRules.slices(entries);

      expect(slices.map((s) => s.media.ratingKey), ['a', 'b']);
      expect(slices.map((s) => s.weight), [3, 1]);
      expect(slices.first.voters, 'alice ×2, bob');
      expect(slices.last.voters, 'bob');
    });

    test("every vote is an equal arc, and the wheel rests inside the winning title's slice", () {
      // a has 3 of the 4 votes, b has 1.
      final entries = [_entry('a', 'alice'), _entry('b', 'bob'), _entry('a', 'bob'), _entry('a', 'alice')];
      // Slice a spans [0, 0.75), slice b [0.75, 1).
      expect(WheelRules.restFraction(entries, 0), closeTo(0.125, 1e-9));
      expect(WheelRules.restFraction(entries, 2), closeTo(0.375, 1e-9));
      expect(WheelRules.restFraction(entries, 3), closeTo(0.625, 1e-9));
      expect(WheelRules.restFraction(entries, 1), closeTo(0.875, 1e-9));

      for (final count in [1, 2, 3, 7, 40]) {
        final plain = [for (var i = 0; i < count; i++) _entry('m$i', 'p$i')];
        for (var winner = 0; winner < count; winner++) {
          final angle = wheelRestAngleFor(plain, winner, turns: 6);
          // Turning by [angle] must bring the winner's middle back to the top.
          final landed = ((winner + 0.5) / count * 2 * math.pi + angle) % (2 * math.pi);
          expect(math.min(landed, 2 * math.pi - landed), closeTo(0, 1e-9), reason: '$winner of $count');
          expect(angle, greaterThanOrEqualTo(6 * 2 * math.pi));
        }
      }
    });

    test('no two neighbouring slots share a colour, round the join included', () {
      for (var count = 2; count <= WheelRules.maxEntries; count++) {
        for (var i = 0; i < count; i++) {
          expect(wheelColorAt(i, count), isNot(wheelColorAt((i + 1) % count, count)), reason: '$i of $count');
        }
      }
    });
  });
}
