/// A library title someone shared into the session chat. Carries just enough
/// to show a card and to open the title's page on a peer that shares the same
/// server.
class SharedMedia {
  static const int maxTitleLength = 200;

  final String ratingKey;
  final String serverId;
  final String title;
  final int? year;

  const SharedMedia({required this.ratingKey, required this.serverId, required this.title, this.year});

  Map<String, dynamic> toMap() => {'rk': ratingKey, 'sid': serverId, 'mt': title, 'yr': ?year};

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
    );
  }
}

/// The chat part of a sync message: typed text, a shared title, or both.
class ChatPayload {
  static const int maxTextLength = 500;

  final String text;
  final SharedMedia? media;

  const ChatPayload({this.text = '', this.media});

  bool get isEmpty => text.isEmpty && media == null;

  Map<String, dynamic> toMap() => {if (text.isNotEmpty) 'x': text, if (media != null) 'm': media!.toMap()};

  /// Tolerant of anything a peer sends: over-long text is cut, a malformed
  /// title is dropped.
  factory ChatPayload.fromMap(Map<String, dynamic> map) {
    final rawText = map['x'];
    final rawMedia = map['m'];
    var text = rawText is String ? rawText.trim() : '';
    if (text.length > maxTextLength) text = text.substring(0, maxTextLength);
    return ChatPayload(
      text: text,
      media: rawMedia is Map ? SharedMedia.fromMap(rawMedia.cast<String, dynamic>()) : null,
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
