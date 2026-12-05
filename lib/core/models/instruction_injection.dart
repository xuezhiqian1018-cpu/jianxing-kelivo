class InstructionInjection {
  final String id;
  final String title;
  final String prompt;
  final String group;
  /// 简星 v1.22：注入时机，「按顺序」=跟其他设定一起发，「放到对话末尾」=聊天记录最后发。
  /// 默认「按顺序」，旧数据无此字段时行为与之前完全一致。
  final String position;
  /// 简星 v1.22：说明，显示在卡片名称下方的一行灰色小字。
  final String note;

  static const String positionNormal = '按顺序';
  static const String positionEnd = '放到对话末尾';
  static const List<String> positionOptions = <String>[positionNormal, positionEnd];

  const InstructionInjection({
    required this.id,
    required this.title,
    required this.prompt,
    this.group = '',
    this.position = positionNormal,
    this.note = '',
  });

  InstructionInjection copyWith({
    String? id,
    String? title,
    String? prompt,
    String? group,
    String? position,
    String? note,
  }) {
    return InstructionInjection(
      id: id ?? this.id,
      title: title ?? this.title,
      prompt: prompt ?? this.prompt,
      group: group ?? this.group,
      position: position ?? this.position,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'prompt': prompt,
    'group': group,
    'position': position,
    'note': note,
  };

  static InstructionInjection fromJson(Map<String, dynamic> json) {
    final rawPosition = (json['position'] ?? '').toString();
    return InstructionInjection(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      prompt: (json['prompt'] as String?) ?? '',
      group: (json['group'] as String?) ?? '',
      position: positionOptions.contains(rawPosition) ? rawPosition : positionNormal,
      note: (json['note'] as String?) ?? '',
    );
  }
}
