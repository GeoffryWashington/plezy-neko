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

  /// How many titles one member may have on the wheel at a time.
  final int maxPerMember;

  const WheelSettings({this.democracy = false, this.maxPerMember = defaultPerMember});

  bool get isDefault => !democracy && maxPerMember == defaultPerMember;

  WheelSettings copyWith({bool? democracy, int? maxPerMember}) => WheelSettings(
    democracy: democracy ?? this.democracy,
    maxPerMember: (maxPerMember ?? this.maxPerMember).clamp(minPerMember, maxPerMemberLimit),
  );

  Map<String, dynamic> toMap() => {'d': democracy, 'x': maxPerMember};

  factory WheelSettings.fromMap(Map<String, dynamic> map) {
    final democracy = map['d'];
    final max = map['x'];
    return WheelSettings(
      democracy: democracy is bool && democracy,
      maxPerMember: max is int ? max.clamp(minPerMember, maxPerMemberLimit) : defaultPerMember,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WheelSettings && other.democracy == democracy && other.maxPerMember == maxPerMember;

  @override
  int get hashCode => Object.hash(democracy, maxPerMember);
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
    final key = '${media.serverId}:${media.ratingKey}';
    final sameTitle = entries.where((entry) => entry.mediaKey == key);
    if (sameTitle.any((entry) => entry.addedByPeerId == peerId)) return WheelAddResult.alreadyAddedByYou;
    if (sameTitle.isNotEmpty && !settings.democracy) return WheelAddResult.alreadyOnWheel;
    final mine = entries.where((entry) => entry.addedByPeerId == peerId).length;
    if (mine >= settings.maxPerMember) return WheelAddResult.limitReached;
    if (entries.length >= maxEntries) return WheelAddResult.wheelFull;
    return WheelAddResult.ok;
  }

  /// With democracy off a title holds one slot: keep each title's first.
  static List<WheelEntry> withoutRepeats(List<WheelEntry> entries) {
    final seen = <String>{};
    return [
      for (final entry in entries)
        if (seen.add(entry.mediaKey)) entry,
    ];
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
