/// 简星 v1.22：世界书优先级档位（最高/高/中/低）。
/// 底层仍用 int priority 存储，兼容旧的数字档位；这里只做展示值与数值的双向映射。
class WorldBookPriority {
  static const int highest = 100;
  static const int high = 10;
  static const int medium = 0;
  static const int low = -10;

  static const List<int> tiers = <int>[highest, high, medium, low];
  static const List<String> labels = <String>['最高', '高', '中', '低'];

  /// 数字 → 档位下标。旧数字按最接近的档位就近归档，保证导入的旧世界书显示不乱跳。
  static int indexOf(int value) {
    var best = 0;
    var bestGap = (value - tiers[0]).abs();
    for (var i = 1; i < tiers.length; i++) {
      final gap = (value - tiers[i]).abs();
      if (gap < bestGap) {
        bestGap = gap;
        best = i;
      }
    }
    return best;
  }

  static String label(int value) => labels[indexOf(value)];
  static int valueOfIndex(int index) =>
      tiers[index.clamp(0, tiers.length - 1)];
}

enum WorldBookInjectionPosition {
  beforeSystemPrompt,
  afterSystemPrompt,
  topOfChat,
  bottomOfChat,
  atDepth,
}

extension WorldBookInjectionPositionJson on WorldBookInjectionPosition {
  static WorldBookInjectionPosition fromJson(dynamic value) {
    final v = (value ?? '').toString().trim().toUpperCase();
    switch (v) {
      case 'BEFORE_SYSTEM_PROMPT':
        return WorldBookInjectionPosition.beforeSystemPrompt;
      case 'TOP_OF_CHAT':
        return WorldBookInjectionPosition.topOfChat;
      case 'BOTTOM_OF_CHAT':
        return WorldBookInjectionPosition.bottomOfChat;
      case 'AT_DEPTH':
        return WorldBookInjectionPosition.atDepth;
      case 'AFTER_SYSTEM_PROMPT':
      default:
        return WorldBookInjectionPosition.afterSystemPrompt;
    }
  }

  String toJson() {
    return switch (this) {
      WorldBookInjectionPosition.beforeSystemPrompt => 'BEFORE_SYSTEM_PROMPT',
      WorldBookInjectionPosition.afterSystemPrompt => 'AFTER_SYSTEM_PROMPT',
      WorldBookInjectionPosition.topOfChat => 'TOP_OF_CHAT',
      WorldBookInjectionPosition.bottomOfChat => 'BOTTOM_OF_CHAT',
      WorldBookInjectionPosition.atDepth => 'AT_DEPTH',
    };
  }
}

enum WorldBookInjectionRole { user, assistant }

extension WorldBookInjectionRoleJson on WorldBookInjectionRole {
  static WorldBookInjectionRole fromJson(dynamic value) {
    final v = (value ?? '').toString().trim().toUpperCase();
    switch (v) {
      case 'ASSISTANT':
        return WorldBookInjectionRole.assistant;
      case 'USER':
      default:
        return WorldBookInjectionRole.user;
    }
  }

  String toJson() {
    return switch (this) {
      WorldBookInjectionRole.user => 'USER',
      WorldBookInjectionRole.assistant => 'ASSISTANT',
    };
  }
}

class WorldBookEntry {
  final String id;
  final String name;
  final bool enabled;
  final int priority;
  final WorldBookInjectionPosition position;
  final String content;
  final int injectDepth;
  final WorldBookInjectionRole role;
  final List<String> keywords;
  final bool useRegex;
  final bool caseSensitive;
  final int scanDepth;
  final bool constantActive;
  final int sticky;
  final int cooldown;
  final int delay;

  const WorldBookEntry({
    required this.id,
    this.name = '',
    this.enabled = true,
    this.priority = 0,
    this.position = WorldBookInjectionPosition.afterSystemPrompt,
    this.content = '',
    this.injectDepth = 4,
    this.role = WorldBookInjectionRole.user,
    this.keywords = const <String>[],
    this.useRegex = false,
    this.caseSensitive = false,
    this.scanDepth = 4,
    this.constantActive = false,
    this.sticky = 0,
    this.cooldown = 0,
    this.delay = 0,
  });

  WorldBookEntry copyWith({
    String? id,
    String? name,
    bool? enabled,
    int? priority,
    WorldBookInjectionPosition? position,
    String? content,
    int? injectDepth,
    WorldBookInjectionRole? role,
    List<String>? keywords,
    bool? useRegex,
    bool? caseSensitive,
    int? scanDepth,
    bool? constantActive,
    int? sticky,
    int? cooldown,
    int? delay,
  }) {
    return WorldBookEntry(
      id: id ?? this.id,
      name: name ?? this.name,
      enabled: enabled ?? this.enabled,
      priority: priority ?? this.priority,
      position: position ?? this.position,
      content: content ?? this.content,
      injectDepth: injectDepth ?? this.injectDepth,
      role: role ?? this.role,
      keywords: keywords ?? this.keywords,
      useRegex: useRegex ?? this.useRegex,
      caseSensitive: caseSensitive ?? this.caseSensitive,
      scanDepth: scanDepth ?? this.scanDepth,
      constantActive: constantActive ?? this.constantActive,
      sticky: sticky ?? this.sticky,
      cooldown: cooldown ?? this.cooldown,
      delay: delay ?? this.delay,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'enabled': enabled,
    'priority': priority,
    'position': position.toJson(),
    'content': content,
    'injectDepth': injectDepth,
    'role': role.toJson(),
    'keywords': keywords,
    'useRegex': useRegex,
    'caseSensitive': caseSensitive,
    'scanDepth': scanDepth,
    'constantActive': constantActive,
    'sticky': sticky,
    'cooldown': cooldown,
    'delay': delay,
  };

  static WorldBookEntry fromJson(Map<String, dynamic> json) {
    final rawKeywords = json['keywords'];
    final keywords = (rawKeywords is List)
        ? rawKeywords
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList(growable: false)
        : const <String>[];
    return WorldBookEntry(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      enabled: (json['enabled'] as bool?) ?? true,
      priority: (json['priority'] as int?) ?? 0,
      position: WorldBookInjectionPositionJson.fromJson(json['position']),
      content: (json['content'] as String?) ?? '',
      injectDepth: (json['injectDepth'] as int?) ?? 4,
      role: WorldBookInjectionRoleJson.fromJson(json['role']),
      keywords: keywords,
      useRegex: (json['useRegex'] as bool?) ?? false,
      caseSensitive: (json['caseSensitive'] as bool?) ?? false,
      scanDepth: (json['scanDepth'] as int?) ?? 4,
      constantActive: (json['constantActive'] as bool?) ?? false,
      sticky: ((json['sticky'] as int?) ?? 0).clamp(0, 10000),
      cooldown: ((json['cooldown'] as int?) ?? 0).clamp(0, 10000),
      delay: ((json['delay'] as int?) ?? 0).clamp(0, 10000),
    );
  }
}

class WorldBook {
  final String id;
  final String name;
  final String description;
  final bool enabled;
  final List<WorldBookEntry> entries;

  int get enabledEntryCount => entries.where((entry) => entry.enabled).length;

  const WorldBook({
    required this.id,
    this.name = '',
    this.description = '',
    this.enabled = true,
    this.entries = const <WorldBookEntry>[],
  });

  WorldBook copyWith({
    String? id,
    String? name,
    String? description,
    bool? enabled,
    List<WorldBookEntry>? entries,
  }) {
    return WorldBook(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      enabled: enabled ?? this.enabled,
      entries: entries ?? this.entries,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'enabled': enabled,
    'entries': entries.map((e) => e.toJson()).toList(growable: false),
  };

  static WorldBook fromJson(Map<String, dynamic> json) {
    final rawEntries = json['entries'];
    final entries = (rawEntries is List)
        ? rawEntries
              .whereType<Map>()
              .map((e) => WorldBookEntry.fromJson(e.cast<String, dynamic>()))
              .toList(growable: false)
        : const <WorldBookEntry>[];
    return WorldBook(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      enabled: (json['enabled'] as bool?) ?? true,
      entries: entries,
    );
  }
}

/// 批量修改世界书条目的注入位置 / 注入角色 / 优先级。
/// 只改传入的非空字段；未选中的条目原样返回；无任何改动时返回同一个对象。
WorldBook applyWorldBookBatchAttributes(
  WorldBook book,
  Set<String> entryIds, {
  WorldBookInjectionPosition? position,
  WorldBookInjectionRole? role,
  int? priority,
}) {
  if (book.entries.isEmpty || entryIds.isEmpty) return book;
  if (position == null && role == null && priority == null) return book;
  var changed = false;
  final nextEntries = <WorldBookEntry>[];
  for (final entry in book.entries) {
    if (!entryIds.contains(entry.id)) {
      nextEntries.add(entry);
      continue;
    }
    final nextPosition = position ?? entry.position;
    final nextRole = role ?? entry.role;
    final nextPriority = priority ?? entry.priority;
    if (nextPosition == entry.position &&
        nextRole == entry.role &&
        nextPriority == entry.priority) {
      nextEntries.add(entry);
      continue;
    }
    changed = true;
    nextEntries.add(entry.copyWith(
      position: nextPosition,
      role: nextRole,
      priority: nextPriority,
    ));
  }
  if (!changed) return book;
  return book.copyWith(entries: nextEntries);
}
