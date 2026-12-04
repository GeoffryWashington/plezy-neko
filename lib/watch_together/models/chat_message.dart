/// A library title someone shared into the session chat. Carries just enough
/// to show a card and to open the title's page on a peer that shares the same
/// server.
class SharedMedia {
  static const int maxTitleLength = 200;
  static const int maxThumbPathLength = 500;

  final String ratingKey;
  final String serverId;
  final String title;
  final int? year;

  /// Server-relative poster path. Each peer loads it through its own
  /// connection to [serverId], so only a relative path is ever carried.
  final String? thumbPath;

  const SharedMedia({required this.ratingKey, required this.serverId, required this.title, this.year, this.thumbPath});

  /// A poster path is only usable (and only safe to hand to this peer's
  /// authenticated image loader) when it is relative to the server: a peer
  /// must not be able to point the loader at a host of its choosing.
  static String? sanitizeThumbPath(Object? value) {
    if (value is! String || value.length > maxThumbPathLength) return null;
    if (!value.startsWith('/') || value.startsWith('//') || value.contains('://') || value.contains('\\')) {
      return null;
    }
    return value;
  }

  Map<String, dynamic> toMap() => {'rk': ratingKey, 'sid': serverId, 'mt': title, 'yr': ?year, 'th': ?thumbPath};

  /// Null when the map does not name a title a peer could open.
  static SharedMedia? fromMap(Map<String, dynamic> map) {
    final ratingKey = map['rk'];
    final serverId = map['sid'];
    final title = map['mt'];
    final year = map['yr'];
    if (ratingKey is! String || ratingKey.isEmpty || serverId is! String || serverId.isEmpty || title is! String) {
      return null;
    }
    return SharedMedia(
      ratingKey: ratingKey,
      serverId: serverId,
      title: title.length > maxTitleLength ? title.substring(0, maxTitleLength) : title,
      year: year is int ? year : null,
      thumbPath: sanitizeThumbPath(map['th']),
    );
  }
}

/// One earlier chat line, replayed by the host to someone who just joined.
class ChatHistoryEntry {
  static const int maxNameLength = 64;

  final String senderName;
  final int sentAtMs;
  final String text;
  final SharedMedia? media;

  const ChatHistoryEntry({required this.senderName, required this.sentAtMs, this.text = '', this.media});

  Map<String, dynamic> toMap() => {
    'n': senderName,
    'ts': sentAtMs,
    if (text.isNotEmpty) 'x': text,
    if (media != null) 'm': media!.toMap(),
  };

  /// Null when the entry carries nothing to show.
  static ChatHistoryEntry? fromMap(Map<String, dynamic> map) {
    final line = ChatPayload.fromMap(map);
    if (line.text.isEmpty && line.media == null) return null;
    final rawName = map['n'];
    final rawTime = map['ts'];
    var name = rawName is String ? rawName.trim() : '';
    if (name.isEmpty) name = '?';
    if (name.length > maxNameLength) name = name.substring(0, maxNameLength);
    return ChatHistoryEntry(
      senderName: name,
      sentAtMs: rawTime is int ? rawTime : 0,
      text: line.text,
      media: line.media,
    );
  }
}

/// The chat part of a sync message: typed text, a shared title, or both —
/// or, from the host to a new arrival, the lines said so far.
class ChatPayload {
  static const int maxTextLength = 500;
  static const int maxHistoryEntries = 50;

  final String text;
  final SharedMedia? media;
  final List<ChatHistoryEntry> history;

  const ChatPayload({this.text = '', this.media, this.history = const []});

  bool get isEmpty => text.isEmpty && media == null && history.isEmpty;

  Map<String, dynamic> toMap() => {
    if (text.isNotEmpty) 'x': text,
    if (media != null) 'm': media!.toMap(),
    if (history.isNotEmpty) 'h': [for (final entry in history) entry.toMap()],
  };

  /// Tolerant of anything a peer sends: over-long text is cut, a malformed
  /// title is dropped.
  factory ChatPayload.fromMap(Map<String, dynamic> map) {
    final rawText = map['x'];
    final rawMedia = map['m'];
    var text = rawText is String ? rawText.trim() : '';
    if (text.length > maxTextLength) text = text.substring(0, maxTextLength);
    final rawHistory = map['h'];
    final history = <ChatHistoryEntry>[];
    if (rawHistory is List) {
      for (final raw in rawHistory.take(maxHistoryEntries)) {
        if (raw is! Map) continue;
        final entry = ChatHistoryEntry.fromMap(raw.cast<String, dynamic>());
        if (entry != null) history.add(entry);
      }
    }
    return ChatPayload(
      text: text,
      media: rawMedia is Map ? SharedMedia.fromMap(rawMedia.cast<String, dynamic>()) : null,
      history: history,
    );
  }
}

/// One line in the session chat as this peer saw it.
class ChatMessage {
  final String senderName;
  final bool isMine;
  final DateTime sentAt;
  final String text;
  final SharedMedia? media;

  const ChatMessage({required this.senderName, required this.isMine, required this.sentAt, this.text = '', this.media});
}
