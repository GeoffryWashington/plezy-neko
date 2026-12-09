import 'chat_message.dart';

/// One slot on the session's roulette wheel: a title and who put it there.
class WheelEntry {
  static const int maxNameLength = 64;

  final SharedMedia media;
  final String addedByPeerId;
  final String addedByName;

  const WheelEntry({required this.media, required this.addedByPeerId, required this.addedByName});

  /// Two entries are the same title when this matches.
  String get mediaKey => '${media.serverId}:${media.ratingKey}';

  Map<String, dynamic> toMap() => {'m': media.toMap(), 'p': addedByPeerId, 'n': addedByName};

  static WheelEntry? fromMap(Map<String, dynamic> map) {
    final rawMedia = map['m'];
    final peerId = map['p'];
    final rawName = map['n'];
    if (rawMedia is! Map || peerId is! String || peerId.isEmpty) return null;
    final media = SharedMedia.fromMap(rawMedia.cast<String, dynamic>());
    if (media == null) return null;
    var name = rawName is String ? rawName.trim() : '';
    if (name.isEmpty) name = '?';
    if (name.length > maxNameLength) name = name.substring(0, maxNameLength);
    return WheelEntry(media: media, addedByPeerId: peerId, addedByName: name);
  }
}

/// The host's rules for the wheel.
class WheelSettings {
  static const int minPerMember = 1;
  static const int maxPerMemberLimit = 10;
  static const int defaultPerMember = 3;

  /// When on, the same title may be added by different people; each extra
  /// entry is another slot, so the title is more likely to win.
  final bool democracy;

  /// When on, one member may spend several of their slots on the same title.
  final bool ballotStuffing;

  /// How many slots one member may hold on the wheel at a time.
  final int maxPerMember;

  const WheelSettings({this.democracy = false, this.ballotStuffing = false, this.maxPerMember = defaultPerMember});

  bool get isDefault => !democracy && !ballotStuffing && maxPerMember == defaultPerMember;

  WheelSettings copyWith({bool? democracy, bool? ballotStuffing, int? maxPerMember}) => WheelSettings(
    democracy: democracy ?? this.democracy,
    ballotStuffing: ballotStuffing ?? this.ballotStuffing,
    maxPerMember: (maxPerMember ?? this.maxPerMember).clamp(minPerMember, maxPerMemberLimit),
  );

  Map<String, dynamic> toMap() => {'d': democracy, if (ballotStuffing) 'b': true, 'x': maxPerMember};

  factory WheelSettings.fromMap(Map<String, dynamic> map) {
    final democracy = map['d'];
    final stuffing = map['b'];
    final max = map['x'];
    return WheelSettings(
      democracy: democracy is bool && democracy,
      ballotStuffing: stuffing is bool && stuffing,
      maxPerMember: max is int ? max.clamp(minPerMember, maxPerMemberLimit) : defaultPerMember,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WheelSettings &&
      other.democracy == democracy &&
      other.ballotStuffing == ballotStuffing &&
      other.maxPerMember == maxPerMember;

  @override
  int get hashCode => Object.hash(democracy, ballotStuffing, maxPerMember);
}

/// One slice of the wheel: a title and every vote for it. A title with more
/// votes gets a proportionally wider slice.
class WheelSlice {
  WheelSlice(this.media) : votes = [];

  final SharedMedia media;

  /// The entries for this title, in the order they were added.
  final List<WheelEntry> votes;

  int get weight => votes.length;

  /// Who voted for it, in order, each name once with its count: "Ann ×2, Bob".
  String get voters {
    final counts = <String, int>{};
    final names = <String, String>{};
    for (final vote in votes) {
      counts[vote.addedByPeerId] = (counts[vote.addedByPeerId] ?? 0) + 1;
      names.putIfAbsent(vote.addedByPeerId, () => vote.addedByName);
    }
    return [
      for (final peer in counts.keys) counts[peer]! > 1 ? '${names[peer]} ×${counts[peer]}' : names[peer]!,
    ].join(', ');
  }
}

/// Why a title can or cannot go on the wheel.
enum WheelAddResult { ok, alreadyOnWheel, alreadyAddedByYou, limitReached, wheelFull }

/// The wheel's rules, shared by the member asking and the host deciding.
abstract final class WheelRules {
  /// Hard cap on slots, whatever the per-member setting: keeps the wheel
  /// readable and its state well inside one relay frame.
  static const int maxEntries = 40;

  static WheelAddResult canAdd({
    required List<WheelEntry> entries,
    required WheelSettings settings,
    required String peerId,
    required SharedMedia media,
  }) {
    final repeat = _repeatRefusal(entries, settings, peerId, '${media.serverId}:${media.ratingKey}');
    if (repeat != null) return repeat;
    final mine = entries.where((entry) => entry.addedByPeerId == peerId).length;
    if (mine >= settings.maxPerMember) return WheelAddResult.limitReached;
    if (entries.length >= maxEntries) return WheelAddResult.wheelFull;
    return WheelAddResult.ok;
  }

  /// Why [peerId] may not add another slot of the title [mediaKey], if so:
  /// one's own repeat needs ballot stuffing, someone else's title democracy.
  static WheelAddResult? _repeatRefusal(
    List<WheelEntry> entries,
    WheelSettings settings,
    String peerId,
    String mediaKey,
  ) {
    var mine = false;
    var others = false;
    for (final entry in entries) {
      if (entry.mediaKey != mediaKey) continue;
      if (entry.addedByPeerId == peerId) {
        mine = true;
      } else {
        others = true;
      }
    }
    if (others && !settings.democracy) return WheelAddResult.alreadyOnWheel;
    if (mine && !settings.ballotStuffing) return WheelAddResult.alreadyAddedByYou;
    return null;
  }

  /// [entries] with the repeats [settings] no longer allows taken out,
  /// earliest kept: what the wheel becomes when the host tightens the rules.
  static List<WheelEntry> conforming(List<WheelEntry> entries, WheelSettings settings) {
    final kept = <WheelEntry>[];
    for (final entry in entries) {
      if (_repeatRefusal(kept, settings, entry.addedByPeerId, entry.mediaKey) == null) kept.add(entry);
    }
    return kept;
  }

  /// [entries] as the wheel shows them: one slice per title, in the order the
  /// titles first went on, each as wide as its share of the votes.
  static List<WheelSlice> slices(List<WheelEntry> entries) {
    final byTitle = <String, WheelSlice>{};
    for (final entry in entries) {
      byTitle.putIfAbsent(entry.mediaKey, () => WheelSlice(entry.media)).votes.add(entry);
    }
    return byTitle.values.toList();
  }

  /// Where the pointer comes to rest when entry [winnerIndex] is drawn, as a
  /// fraction of the way round the wheel from the first slice's leading edge:
  /// the middle of that vote's own share of its title's slice. Every vote is
  /// an equal arc, so a uniform draw over entries is a fair spin of the
  /// weighted wheel.
  static double restFraction(List<WheelEntry> entries, int winnerIndex) {
    final winner = entries[winnerIndex];
    var before = 0;
    for (final slice in slices(entries)) {
      if (slice.media.serverId == winner.media.serverId && slice.media.ratingKey == winner.media.ratingKey) {
        return (before + slice.votes.indexOf(winner) + 0.5) / entries.length;
      }
      before += slice.weight;
    }
    return 0.5 / entries.length;
  }

  /// The wheel after [winner] has been drawn: every slot of that title goes.
  static List<WheelEntry> afterWin(List<WheelEntry> entries, WheelEntry winner) => [
    for (final entry in entries)
      if (entry.mediaKey != winner.mediaKey) entry,
  ];
}

/// One spin, as everyone sees it: the wheel as it stood and where it stops.
class WheelSpin {
  final int id;
  final List<WheelEntry> entries;
  final int winnerIndex;

  const WheelSpin({required this.id, required this.entries, required this.winnerIndex});

  WheelEntry get winner => entries[winnerIndex];
}

enum WheelAction {
  /// Host → everyone: the wheel's entries and settings.
  state,

  /// Host → everyone: a spin happened; [WheelPayload.entries] is the wheel
  /// as spun and [WheelPayload.winnerIndex] where it stops.
  result,

  /// Member → host: put [WheelPayload.media] on the wheel.
  add,

  /// Member → host: take [WheelPayload.media] off (own slot; the host may
  /// name any slot through [WheelPayload.targetPeerId]).
  remove,

  /// Member → host: spin it.
  spin,
}

/// The wheel part of a sync message.
class WheelPayload {
  final WheelAction action;
  final List<WheelEntry> entries;
  final WheelSettings? settings;
  final SharedMedia? media;
  final String? targetPeerId;
  final int? winnerIndex;
  final int? spinId;

  const WheelPayload({
    required this.action,
    this.entries = const [],
    this.settings,
    this.media,
    this.targetPeerId,
    this.winnerIndex,
    this.spinId,
  });

  Map<String, dynamic> toMap() => {
    'a': action.name,
    if (entries.isNotEmpty) 'e': [for (final entry in entries) entry.toMap()],
    if (settings != null) 's': settings!.toMap(),
    if (media != null) 'm': media!.toMap(),
    'tp': ?targetPeerId,
    'w': ?winnerIndex,
    'id': ?spinId,
  };

  /// Null when the map is not a wheel action this build knows, or a result
  /// whose winner is not on the wheel it carries.
  static WheelPayload? fromMap(Map<String, dynamic> map) {
    final action = WheelAction.values.asNameMap()[map['a']];
    if (action == null) return null;
    final entries = <WheelEntry>[];
    final rawEntries = map['e'];
    if (rawEntries is List) {
      for (final raw in rawEntries.take(WheelRules.maxEntries)) {
        if (raw is! Map) continue;
        final entry = WheelEntry.fromMap(raw.cast<String, dynamic>());
        if (entry != null) entries.add(entry);
      }
    }
    final rawSettings = map['s'];
    final rawMedia = map['m'];
    final rawTarget = map['tp'];
    final rawWinner = map['w'];
    final rawId = map['id'];
    final winner = rawWinner is int ? rawWinner : null;
    if (action == WheelAction.result && (winner == null || winner < 0 || winner >= entries.length)) return null;
    final media = rawMedia is Map ? SharedMedia.fromMap(rawMedia.cast<String, dynamic>()) : null;
    if ((action == WheelAction.add || action == WheelAction.remove) && media == null) return null;
    return WheelPayload(
      action: action,
      entries: entries,
      settings: rawSettings is Map ? WheelSettings.fromMap(rawSettings.cast<String, dynamic>()) : null,
      media: media,
      targetPeerId: rawTarget is String ? rawTarget : null,
      winnerIndex: winner,
      spinId: rawId is int ? rawId : null,
    );
  }
}
