import '../../../core/models/native_compaction.dart';
import '../../../core/services/api/request_image_context.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../../core/database/chat_database_repository.dart';
import '../../../core/models/assistant.dart';
import '../../../core/models/chat_message.dart';
import '../../../core/models/conversation.dart';
import '../../../core/models/conversation_prompt_settings.dart';
import '../../../core/models/model_spec.dart';
import '../../../core/models/token_usage.dart';
import '../../../core/providers/assistant_provider.dart';
import '../../../core/providers/instruction_injection_provider.dart';
import '../../../core/providers/memory_provider_v2.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/world_book_provider.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../core/services/logging/flutter_logger.dart';
import '../../../core/services/memory/memory_prompts.dart';
import '../../../core/services/memory/memory_snapshot.dart';
import '../../../core/services/model_catalog/model_catalog_service.dart';
import '../../../core/services/model_spec/model_list_metadata_cache.dart';
import '../../../core/services/model_spec/model_spec_resolver.dart';
import '../utils/model_display_helper.dart';
import 'context_assembly.dart';
import 'context_usage_receipt.dart';
import 'draft_token_counter.dart';

enum ContextUsageState {
  none,
  computing,
  exact,
  estimated,
  stale,
  failed,
  opaque,
}

/// 决定「这一次请求算出来的 token 数还能不能代表现在」的全部输入。
/// 逐项写出来而不是塞进一个 Object，是为了能给存档算一个稳定的指纹
/// （见 [contextUsageFingerprint]）。
typedef ContextUsageSettings = (
  String providerKey,
  String modelId,
  String? assistantId,
  ProviderKind kind,
  ModelSpec spec,
  String budgetJson,
  String assistantJson,
  bool legacyMemoryMode,
  int memoryInjectionMaxItems,
  MemoryPromptLang memoryLang,
  String memoryRulesEn,
  String memoryRulesZh,
  String legacyMemoryEn,
  String legacyMemoryZh,
  String instructionsPrompt,
  String worldBooksJson,
);

typedef ContextUsageConfiguration = ({
  ContextUsageSettings settings,
  String? memorySnapshotHash,
});

/// 给「同一套请求配置」算一个字符串指纹，只用于跨启动比对存档是否还有效。
///
/// 不参与运行时判断（运行时仍然比对整个 configuration 记录），所以这里
/// 可以忽略模型规格对象本身（它随模型列表刷新会变，但不会改变实测总量）。
String contextUsageFingerprint(ContextUsageConfiguration configuration) {
  final s = configuration.settings;
  return jsonEncode([
    s.$1,
    s.$2,
    s.$3,
    s.$4.name,
    s.$6,
    s.$7,
    s.$8,
    s.$9,
    s.$10.name,
    s.$11,
    s.$12,
    s.$13,
    s.$14,
    s.$15,
    s.$16,
    configuration.memorySnapshotHash,
  ]);
}

Future<String?> readContextMemorySnapshotHash({
  required ChatDatabaseRepository? repository,
  required SettingsProvider settings,
  required Assistant? assistant,
}) async {
  if (repository == null ||
      settings.legacyMemoryMode ||
      assistant?.enableMemory != true) {
    return null;
  }
  final snapshot = await readMemorySnapshot(
    repository: repository,
    assistantId: assistant!.id,
    lang: settings.resolvedMemoryPromptLang,
    maxItems: settings.memoryInjectionMaxItems,
    fullInjectionTypes: assistant.memoryFullInjectionTypes,
  );
  return snapshot.isEmpty ? null : snapshot.hash;
}

/// Capture before assembling a request. Only matching request-time settings
/// can anchor the current context to that response's usage.
ContextUsageConfiguration contextUsageConfiguration({
  required SettingsProvider settings,
  required ProviderConfig config,
  required String providerKey,
  required String modelId,
  required Assistant? assistant,
  required InstructionInjectionProvider? instructions,
  required WorldBookProvider? worldBooks,
  Conversation? conversation,
  String? assistantId,
  String? memorySnapshotHash,
}) => (
  memorySnapshotHash: memorySnapshotHash,
  settings: (
    providerKey,
    modelId,
    assistant?.id ?? assistantId,
    ProviderConfig.classify(providerKey, explicitType: config.providerType),
    ModelSpecResolver.instance.spec(config, modelId),
    jsonEncode(config.requestBudgetForModel(modelId).toJson()),
    jsonEncode(assistant?.toJson()),
    settings.legacyMemoryMode,
    settings.memoryInjectionMaxItems,
    settings.resolvedMemoryPromptLang,
    settings.memoryRulesPromptEn,
    settings.memoryRulesPromptZh,
    settings.legacyMemoryPromptEn,
    settings.legacyMemoryPromptZh,
    instructions?.promptFor(
          assistant?.id ?? assistantId,
          instructionIds: assistant?.allowConversationPromptInjection == true
              ? ConversationPromptSettings.fromExtras(
                  conversation?.extras ?? const {},
                ).instructionIds
              : null,
        ) ??
        '',
    jsonEncode(
      worldBooks
              ?.activeBooksFor(
                assistant?.id ?? assistantId,
                bookIds: assistant?.allowConversationPromptInjection == true
                    ? ConversationPromptSettings.fromExtras(
                        conversation?.extras ?? const {},
                      ).worldBookIds
                    : null,
              )
              .map((book) => book.toJson())
              .toList() ??
          const [],
    ),
  ),
);

class ContextUsageBuckets {
  const ContextUsageBuckets({
    this.system = 0,
    this.injections = 0,
    this.history = 0,
    this.tools = 0,
    this.attachments = 0,
    this.draft = 0,
    this.memory = 0,
    this.worldBook = 0,
    this.skills = 0,
    this.workspace = 0,
    this.search = 0,
    this.mcpTools = 0,
  });

  final int system;
  final int injections;
  final int history;
  final int tools;
  final int attachments;
  final int draft;
  final int memory;
  final int worldBook;
  final int skills;
  final int workspace;
  final int search;
  final int mcpTools;

  int get nonDraftTotal =>
      system +
      injections +
      history +
      tools +
      attachments +
      memory +
      worldBook +
      skills +
      workspace +
      search +
      mcpTools;

  int get total => nonDraftTotal + draft;

  /// 存档用的固定顺序，与 [ContextUsageReceipt.valueKeys] 一一对应。
  List<int> get storedValues => [
    system,
    injections,
    history,
    tools,
    attachments,
    memory,
    worldBook,
    skills,
    workspace,
    search,
    mcpTools,
  ];

  factory ContextUsageBuckets.fromStoredValues(
    List<int> values, {
    int draft = 0,
  }) => ContextUsageBuckets(
    system: values[0],
    injections: values[1],
    history: values[2],
    tools: values[3],
    attachments: values[4],
    draft: draft,
    memory: values[5],
    worldBook: values[6],
    skills: values[7],
    workspace: values[8],
    search: values[9],
    mcpTools: values[10],
  );

  ContextUsageBuckets copyWith({
    int? system,
    int? injections,
    int? history,
    int? tools,
    int? attachments,
    int? draft,
    int? memory,
    int? worldBook,
    int? skills,
    int? workspace,
    int? search,
    int? mcpTools,
  }) {
    return ContextUsageBuckets(
      system: system ?? this.system,
      injections: injections ?? this.injections,
      history: history ?? this.history,
      tools: tools ?? this.tools,
      attachments: attachments ?? this.attachments,
      draft: draft ?? this.draft,
      memory: memory ?? this.memory,
      worldBook: worldBook ?? this.worldBook,
      skills: skills ?? this.skills,
      workspace: workspace ?? this.workspace,
      search: search ?? this.search,
      mcpTools: mcpTools ?? this.mcpTools,
    );
  }
}

/// Scales non-draft buckets so they sum to [anchorTotal], keeping proportions.
/// Returns null when there is nothing to scale (single "used" presentation).
ContextUsageBuckets? calibrateContextUsageBuckets({
  required ContextUsageBuckets estimated,
  required int anchorTotal,
}) {
  final values = <int>[
    estimated.system,
    estimated.injections,
    estimated.history,
    estimated.tools,
    estimated.attachments,
    estimated.memory,
    estimated.worldBook,
    estimated.skills,
    estimated.workspace,
    estimated.search,
    estimated.mcpTools,
  ];
  final estimatedNonDraft = values.fold<int>(0, (sum, value) => sum + value);
  if (estimatedNonDraft <= 0) return null;
  final scaled = [
    for (final value in values)
      (value * anchorTotal / estimatedNonDraft).round(),
  ];
  var residual = anchorTotal - scaled.fold<int>(0, (sum, value) => sum + value);
  while (residual != 0) {
    var largest = 0;
    for (var i = 1; i < scaled.length; i++) {
      if (scaled[i] > scaled[largest]) largest = i;
    }
    // With many small categories, rounding can exceed the anchor by more than
    // a single bucket. Distribute that correction without negative counts.
    final correction = residual < -scaled[largest]
        ? -scaled[largest]
        : residual;
    scaled[largest] += correction;
    residual -= correction;
  }
  return ContextUsageBuckets(
    system: scaled[0],
    injections: scaled[1],
    history: scaled[2],
    tools: scaled[3],
    attachments: scaled[4],
    draft: estimated.draft,
    memory: scaled[5],
    worldBook: scaled[6],
    skills: scaled[7],
    workspace: scaled[8],
    search: scaled[9],
    mcpTools: scaled[10],
  );
}

class ContextUsageSnapshot {
  const ContextUsageSnapshot({
    required this.state,
    required this.buckets,
    required this.usedTokens,
    required this.contextWindow,
    required this.conversationId,
    required this.revision,
    required this.providerKey,
    required this.modelId,
    required this.assistantId,
    required this.computedAt,
    this.calibrated = false,
    this.hasUnknownNativeTokens = false,
    this.lastRequestInputTokens,
  });

  final ContextUsageState state;
  final ContextUsageBuckets buckets;
  final int usedTokens;
  final int? contextWindow;
  final String conversationId;
  final int revision;
  final String providerKey;
  final String modelId;
  final String? assistantId;

  /// Last successful count; null while no usable result has been computed.
  final DateTime? computedAt;
  final bool calibrated;

  /// The buckets cover readable content, excluding opaque native state.
  final bool hasUnknownNativeTokens;

  /// Input usage from the last matching request, not the current window total.
  final int? lastRequestInputTokens;

  bool get hasUsage => state != ContextUsageState.none && computedAt != null;

  double? get ratio {
    final window = contextWindow;
    if (!hasUsage || hasUnknownNativeTokens || window == null || window <= 0) {
      return null;
    }
    return usedTokens / window;
  }

  ContextUsageSnapshot copyWith({
    ContextUsageState? state,
    ContextUsageBuckets? buckets,
    int? usedTokens,
    int? contextWindow,
    String? conversationId,
    int? revision,
    String? providerKey,
    String? modelId,
    String? assistantId,
    DateTime? computedAt,
    bool? calibrated,
    bool? hasUnknownNativeTokens,
    int? lastRequestInputTokens,
  }) {
    return ContextUsageSnapshot(
      state: state ?? this.state,
      buckets: buckets ?? this.buckets,
      usedTokens: usedTokens ?? this.usedTokens,
      contextWindow: contextWindow ?? this.contextWindow,
      conversationId: conversationId ?? this.conversationId,
      revision: revision ?? this.revision,
      providerKey: providerKey ?? this.providerKey,
      modelId: modelId ?? this.modelId,
      assistantId: assistantId ?? this.assistantId,
      computedAt: computedAt ?? this.computedAt,
      calibrated: calibrated ?? this.calibrated,
      hasUnknownNativeTokens:
          hasUnknownNativeTokens ?? this.hasUnknownNativeTokens,
      lastRequestInputTokens:
          lastRequestInputTokens ?? this.lastRequestInputTokens,
    );
  }
}

class ContextUsageService extends ChangeNotifier {
  ContextUsageService({
    required this._chatService,
    required this._settings,
    required this._assistants,
    required this._instructions,
    required this._worldBooks,
    this._memories,
    this._assemble,
    this._staleRefreshDelay = const Duration(milliseconds: 800),
    ContextUsageReceiptStore? receipts,
    Future<T> Function<T>(T Function() computation)? runEstimate,
  }) : _receipts = receipts ?? ContextUsageReceiptStore(),
       _runEstimate = runEstimate ?? Isolate.run {
    _settings.addListener(_onSettingsOrAssistantChanged);
    _assistants.addListener(_onSettingsOrAssistantChanged);
    _instructions.addListener(_onSettingsOrAssistantChanged);
    _worldBooks.addListener(_onSettingsOrAssistantChanged);
    _memories?.addListener(_onMemoryChanged);
    ModelCatalogService.instance.addListener(_onSettingsOrAssistantChanged);
    ModelListMetadataCache.instance.addListener(_onSettingsOrAssistantChanged);
  }

  final ChatService _chatService;
  final SettingsProvider _settings;
  final AssistantProvider _assistants;
  final InstructionInjectionProvider _instructions;
  final WorldBookProvider _worldBooks;
  final MemoryProviderV2? _memories;
  ContextAssemblyPreviewFn? _assemble;
  final Duration _staleRefreshDelay;
  final Future<T> Function<T>(T Function() computation) _runEstimate;

  final Map<String, ContextUsageSnapshot> _snapshots =
      <String, ContextUsageSnapshot>{};
  final Map<String, int> _inFlight = <String, int>{};
  final Map<String, int> _memoryChecks = <String, int>{};
  final Map<String, Timer> _debounce = <String, Timer>{};
  final Map<String, _ExactAnchor> _anchors = <String, _ExactAnchor>{};
  final Map<String, Object?> _snapshotConfigurations = <String, Object?>{};
  final Map<String, String?> _memorySnapshotHashes = {};
  final Map<String, DraftTokenCounter> _draftCounters = {};

  /// 跨启动保存的实测回执（不碰聊天数据库，只走 SharedPreferences）。
  final ContextUsageReceiptStore _receipts;
  Future<void>? _receiptsReady;

  String? _activeConversationId;
  VoidCallback? _revisionListener;
  ValueListenable<int>? _revisionListenable;
  bool _disposed = false;

  String? get activeConversationId => _activeConversationId;

  ContextUsageSnapshot? get current {
    final id = _activeConversationId;
    if (id == null) return null;
    return _snapshots[id];
  }

  ContextUsageSnapshot? snapshot(String conversationId) =>
      _snapshots[conversationId];

  Future<RequestImageContext?> imageContextPreview(
    String conversationId,
  ) async {
    final resolved = _resolvedIdentity(conversationId);
    final assemble = _assemble;
    if (resolved == null || assemble == null) return null;
    return (await assemble(
      conversationId: conversationId,
      providerKey: resolved.providerKey,
      modelId: resolved.modelId,
      assistantId: resolved.assistantId,
    )).imageContext;
  }

  void bindAssembler(ContextAssemblyPreviewFn assemble) {
    _assemble = assemble;
  }

  /// Queues only the composer contribution; counting runs off the UI thread.
  void updateDraft(String conversationId, String text) {
    if (_disposed) return;
    _draftCounters
        .putIfAbsent(
          conversationId,
          () => DraftTokenCounter(
            onCountChanged: (_) {
              final snapshot = _snapshots[conversationId];
              if (snapshot != null) _foldDraft(conversationId, snapshot);
            },
          ),
        )
        .update(text);
  }

  void setActiveConversation(String? conversationId) {
    if (_activeConversationId == conversationId) {
      _syncResolvedIdentity();
      notifyListeners();
      return;
    }
    _unlistenRevision();
    _activeConversationId = conversationId;
    if (conversationId != null) {
      _listenRevision(conversationId);
      final snap = _snapshots[conversationId];
      final revision = _chatService.contextRevision(conversationId);
      if (snap != null &&
          snap.revision != revision &&
          snap.state != ContextUsageState.none) {
        _clearExactAnchor(conversationId);
        _snapshots[conversationId] = snap.copyWith(
          state: ContextUsageState.stale,
        );
        _scheduleRefresh(conversationId);
      }
      _syncResolvedIdentity();
      // 冷启动/切回对话时先把上次的实测值接上，这一步只读一份小存档，不算 token。
      if (_snapshots[conversationId] == null) {
        unawaited(_restoreReceiptFor(conversationId));
      }
    }
    notifyListeners();
  }

  Future<void> _restoreReceiptFor(String conversationId) async {
    final initial = _resolvedIdentity(conversationId);
    if (initial == null) return;
    final revision = _chatService.contextRevision(conversationId);
    final memoryHash = await _readMemoryHash(initial);
    if (_disposed) return;
    _memorySnapshotHashes[conversationId] = memoryHash;
    if (_chatService.contextRevision(conversationId) != revision) return;
    final resolved = _resolvedIdentity(conversationId);
    if (resolved == null) return;
    await _restoreReceipt(conversationId, revision, resolved);
  }

  /// Callers do not await this, so a failure falls back to an estimate
  /// instead of escaping as an uncaught error.
  Future<void> recordUsage({
    required String conversationId,
    required String providerKey,
    required String modelId,
    required String? assistantId,
    required TokenUsage usage,
    required ChatMessage assistantMessage,
    Object? requestConfiguration,
    int? requestRevision,
  }) async {
    try {
      await _recordUsage(
        conversationId: conversationId,
        providerKey: providerKey,
        modelId: modelId,
        usage: usage,
        assistantMessage: assistantMessage,
        requestConfiguration: requestConfiguration,
        requestRevision: requestRevision,
      );
    } catch (_) {
      if (!_disposed) {
        _clearExactAnchor(conversationId);
        unawaited(refresh(conversationId, force: true));
      }
    }
  }

  Future<void> _recordUsage({
    required String conversationId,
    required String providerKey,
    required String modelId,
    required TokenUsage usage,
    required ChatMessage assistantMessage,
    required Object? requestConfiguration,
    required int? requestRevision,
  }) async {
    if (_disposed || usage.promptTokens <= 0) return;
    // Pin the revision before the memory read so a change made meanwhile
    // invalidates the anchor instead of adopting it.
    final revision = _chatService.contextRevision(conversationId);
    final before = _resolvedIdentity(conversationId);
    if (before == null) return;
    // Auto-compaction can change the revision during a request. Its input
    // usage remains a historical measurement even when it cannot calibrate
    // the current window. Record it before awaiting so a later response wins.
    if (before.providerKey == providerKey && before.modelId == modelId) {
      final previous = _snapshots[conversationId];
      final snapshot =
          previous?.providerKey == providerKey && previous?.modelId == modelId
          ? previous!
          : ContextUsageSnapshot(
              state: ContextUsageState.none,
              buckets: const ContextUsageBuckets(),
              usedTokens: 0,
              contextWindow: before.contextWindow,
              conversationId: conversationId,
              revision: revision,
              providerKey: providerKey,
              modelId: modelId,
              assistantId: before.assistantId,
              computedAt: null,
            );
      _snapshots[conversationId] = snapshot.copyWith(
        lastRequestInputTokens: usage.promptTokens,
      );
    }
    final memoryHash = await _readMemoryHash(before);
    if (_disposed) return;
    _memorySnapshotHashes[conversationId] = memoryHash;
    final resolved = _resolvedIdentity(conversationId);
    if (requestRevision != revision ||
        _chatService.contextRevision(conversationId) != revision ||
        requestConfiguration == null ||
        requestConfiguration is! ContextUsageConfiguration ||
        resolved == null ||
        resolved.providerKey != providerKey ||
        resolved.modelId != modelId ||
        resolved.configuration != requestConfiguration) {
      _clearExactAnchor(conversationId);
      unawaited(refresh(conversationId, force: true));
      return;
    }
    final spec = resolved.spec;
    final used = contextTokensAfterTurn(
      usage: usage,
      assistantMessage: assistantMessage,
      replay: spec.reasoning.replay,
      toolEvents: _chatService.getToolEventsForMessage(assistantMessage),
    );
    final window = spec.contextWindow;
    final previous = _snapshots[conversationId];
    final draft = _draftCounters[conversationId]?.tokens ?? 0;
    final computedAt = DateTime.now();
    final storedAssistantId = resolved.assistantId;
    final configuration = requestConfiguration;
    _snapshotConfigurations[conversationId] = configuration;
    _anchors[conversationId] = _ExactAnchor(
      total: used,
      revision: revision,
      computedAt: computedAt,
      providerKey: providerKey,
      modelId: modelId,
      assistantId: storedAssistantId,
      configuration: configuration,
    );
    final buckets = (previous?.buckets ?? const ContextUsageBuckets()).copyWith(
      draft: draft,
    );
    final hasUnknownNativeTokens = previous?.hasUnknownNativeTokens ?? false;
    _snapshots[conversationId] = ContextUsageSnapshot(
      state: hasUnknownNativeTokens
          ? ContextUsageState.opaque
          : ContextUsageState.exact,
      buckets: buckets,
      usedTokens: hasUnknownNativeTokens ? buckets.total : used + draft,
      contextWindow: window,
      conversationId: conversationId,
      revision: revision,
      providerKey: providerKey,
      modelId: modelId,
      assistantId: storedAssistantId,
      computedAt: computedAt,
      hasUnknownNativeTokens: hasUnknownNativeTokens,
      lastRequestInputTokens: previous?.lastRequestInputTokens,
    );
    notifyListeners();
    unawaited(refresh(conversationId, force: true));
  }

  /// Omitted [draftText] preserves the latest input; an explicit empty string
  /// clears it. Background refreshes never own the input field's state.
  Future<void> refresh(
    String conversationId, {
    String? draftText,
    bool force = false,
  }) async {
    if (_disposed) return;
    // Capture edits before any await so overlapping background work sees them.
    if (draftText != null) {
      updateDraft(conversationId, draftText);
    }
    final initial = _resolvedIdentity(conversationId);
    if (initial == null) return;
    final revision = _chatService.contextRevision(conversationId);
    final check = (_memoryChecks[conversationId] ?? 0) + 1;
    _memoryChecks[conversationId] = check;
    int? generation;
    try {
      await _draftCounters[conversationId]?.flush();
      if (_disposed || _memoryChecks[conversationId] != check) return;
      final memoryHash = await _readMemoryHash(initial);
      if (_disposed || _memoryChecks[conversationId] != check) return;
      if (_chatService.contextRevision(conversationId) != revision ||
          _resolvedIdentity(conversationId)?.configuration !=
              initial.configuration) {
        _scheduleRefresh(conversationId);
        return;
      }
      _memorySnapshotHashes[conversationId] = memoryHash;
      final resolved = _resolvedIdentity(conversationId)!;
      // 重启后先接回上回的实测值，面板不用先退回估算再慢慢变准。
      await _restoreReceipt(conversationId, revision, resolved);
      if (_disposed || _memoryChecks[conversationId] != check) return;
      final existing = _snapshots[conversationId];
      if (!force &&
          existing != null &&
          _isFresh(existing, conversationId, resolved)) {
        _foldDraft(conversationId, existing);
        return;
      }

      // A cache hit must not cancel an already-running forced recalibration.
      generation = (_inFlight[conversationId] ?? 0) + 1;
      _inFlight[conversationId] = generation;
      final keepExact = _anchorMatches(conversationId, revision, resolved);
      _snapshotConfigurations[conversationId] = resolved.configuration;
      if (!keepExact) {
        _snapshots[conversationId] = ContextUsageSnapshot(
          state: ContextUsageState.computing,
          buckets: existing?.buckets ?? const ContextUsageBuckets(),
          usedTokens: existing?.usedTokens ?? 0,
          contextWindow: resolved.contextWindow,
          conversationId: conversationId,
          revision: revision,
          providerKey: resolved.providerKey,
          modelId: resolved.modelId,
          assistantId: resolved.assistantId,
          computedAt: existing?.computedAt,
          hasUnknownNativeTokens: existing?.hasUnknownNativeTokens ?? false,
          lastRequestInputTokens:
              existing?.providerKey == resolved.providerKey &&
                  existing?.modelId == resolved.modelId
              ? existing?.lastRequestInputTokens
              : null,
        );
        notifyListeners();
      }

      final assemble = _assemble;
      final preview = assemble == null
          ? const ContextAssemblyPreview(
              systemText: '',
              injectionsText: '',
              historyText: '',
              tools: [],
              images: [],
            )
          : await assemble(
              conversationId: conversationId,
              providerKey: resolved.providerKey,
              modelId: resolved.modelId,
              assistantId: resolved.assistantId,
            );
      if (_disposed || _inFlight[conversationId] != generation) return;
      final job = ContextEstimateJob(preview: preview, kind: resolved.kind);
      final estimated = await _runEstimate(job.call);
      if (_disposed || _inFlight[conversationId] != generation) return;
      final latestMemoryHash = await _readMemoryHash(resolved);
      if (_disposed || _inFlight[conversationId] != generation) return;
      if (_chatService.contextRevision(conversationId) != revision) return;
      if (_resolvedIdentity(conversationId)?.configuration !=
          resolved.configuration) {
        return;
      }
      if (latestMemoryHash != memoryHash) {
        _memorySnapshotHashes[conversationId] = latestMemoryHash;
        _clearExactAnchor(conversationId);
        final snapshot = _snapshots[conversationId];
        if (snapshot != null) {
          _snapshots[conversationId] = snapshot.copyWith(
            state: ContextUsageState.stale,
          );
          notifyListeners();
        }
        _scheduleRefresh(conversationId);
        return;
      }
      final buckets = ContextUsageBuckets(
        system: estimated.system,
        injections: estimated.injections,
        history: estimated.history,
        tools: estimated.tools,
        attachments: estimated.attachments,
        draft: _draftCounters[conversationId]?.tokens ?? 0,
        memory: estimated.memory,
        worldBook: estimated.worldBook,
        skills: estimated.skills,
        workspace: estimated.workspace,
        search: estimated.search,
        mcpTools: estimated.mcpTools,
      );
      final snapshot = _snapshotFromEstimate(
        conversationId: conversationId,
        revision: revision,
        resolved: resolved,
        buckets: buckets,
        opaque: preview.apiMessages.any(
          (m) => m[nativeCompactionMessageKey] is Map,
        ),
      );
      _snapshots[conversationId] = snapshot;
      _saveReceipt(conversationId, revision, resolved, snapshot);
      notifyListeners();
    } catch (error, stack) {
      if (_disposed ||
          (generation == null
              ? _memoryChecks[conversationId] != check
              : _inFlight[conversationId] != generation)) {
        return;
      }
      FlutterLogger.log(
        'Context usage refresh failed for $conversationId: $error\n$stack',
        tag: 'ContextUsage',
      );
      final fallback = _snapshots[conversationId];
      _clearExactAnchor(conversationId);
      _snapshots[conversationId] =
          fallback?.copyWith(state: ContextUsageState.failed) ??
          ContextUsageSnapshot(
            state: ContextUsageState.failed,
            buckets: const ContextUsageBuckets(),
            usedTokens: 0,
            contextWindow: initial.contextWindow,
            conversationId: conversationId,
            revision: revision,
            providerKey: initial.providerKey,
            modelId: initial.modelId,
            assistantId: initial.assistantId,
            computedAt: null,
          );
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _settings.removeListener(_onSettingsOrAssistantChanged);
    _assistants.removeListener(_onSettingsOrAssistantChanged);
    _instructions.removeListener(_onSettingsOrAssistantChanged);
    _worldBooks.removeListener(_onSettingsOrAssistantChanged);
    _memories?.removeListener(_onMemoryChanged);
    ModelCatalogService.instance.removeListener(_onSettingsOrAssistantChanged);
    ModelListMetadataCache.instance.removeListener(
      _onSettingsOrAssistantChanged,
    );
    _unlistenRevision();
    for (final timer in _debounce.values) {
      timer.cancel();
    }
    _debounce.clear();
    for (final counter in _draftCounters.values) {
      counter.dispose();
    }
    _draftCounters.clear();
    super.dispose();
  }

  ContextUsageSnapshot _snapshotFromEstimate({
    required String conversationId,
    required int revision,
    required _ResolvedIdentity resolved,
    required ContextUsageBuckets buckets,
    bool opaque = false,
  }) {
    final anchor = _anchors[conversationId];
    final previous = _snapshots[conversationId];
    final lastRequestInputTokens =
        previous?.providerKey == resolved.providerKey &&
            previous?.modelId == resolved.modelId
        ? previous?.lastRequestInputTokens
        : null;
    if (opaque) {
      return ContextUsageSnapshot(
        state: ContextUsageState.opaque,
        buckets: buckets,
        usedTokens: buckets.total,
        contextWindow: resolved.contextWindow,
        conversationId: conversationId,
        revision: revision,
        providerKey: resolved.providerKey,
        modelId: resolved.modelId,
        assistantId: resolved.assistantId,
        computedAt: DateTime.now(),
        hasUnknownNativeTokens: true,
        lastRequestInputTokens: lastRequestInputTokens,
      );
    }
    if (anchor != null && _anchorMatches(conversationId, revision, resolved)) {
      final calibrated = calibrateContextUsageBuckets(
        estimated: buckets,
        anchorTotal: anchor.total,
      );
      if (calibrated != null) {
        return ContextUsageSnapshot(
          state: ContextUsageState.exact,
          buckets: calibrated,
          usedTokens: anchor.total + calibrated.draft,
          contextWindow: resolved.contextWindow,
          conversationId: conversationId,
          revision: revision,
          providerKey: resolved.providerKey,
          modelId: resolved.modelId,
          assistantId: resolved.assistantId,
          computedAt: anchor.computedAt,
          calibrated: true,
          lastRequestInputTokens: lastRequestInputTokens,
        );
      }
      return ContextUsageSnapshot(
        state: ContextUsageState.exact,
        buckets: ContextUsageBuckets(draft: buckets.draft),
        usedTokens: anchor.total + buckets.draft,
        contextWindow: resolved.contextWindow,
        conversationId: conversationId,
        revision: revision,
        providerKey: resolved.providerKey,
        modelId: resolved.modelId,
        assistantId: resolved.assistantId,
        computedAt: anchor.computedAt,
        lastRequestInputTokens: lastRequestInputTokens,
      );
    }
    _clearExactAnchor(conversationId);
    return ContextUsageSnapshot(
      state: ContextUsageState.estimated,
      buckets: buckets,
      usedTokens: buckets.total,
      contextWindow: resolved.contextWindow,
      conversationId: conversationId,
      revision: revision,
      providerKey: resolved.providerKey,
      modelId: resolved.modelId,
      assistantId: resolved.assistantId,
      computedAt: DateTime.now(),
      lastRequestInputTokens: lastRequestInputTokens,
    );
  }

  /// 冷启动后把上次的实测值接回来：模型、助手、配置指纹、上下文版本号
  /// 全都对得上才用，否则当作没有存档。
  Future<void> _restoreReceipt(
    String conversationId,
    int revision,
    _ResolvedIdentity resolved,
  ) async {
    if (_anchors[conversationId] != null) return;
    try {
      await (_receiptsReady ??= _receipts.ensureLoaded());
      if (_disposed) return;
      final receipt = _receipts.read(conversationId);
      if (receipt == null) return;
      if (receipt.providerKey != resolved.providerKey ||
          receipt.modelId != resolved.modelId ||
          receipt.assistantId != resolved.assistantId ||
          receipt.revision != revision ||
          receipt.fingerprint !=
              contextUsageFingerprint(resolved.configuration)) {
        return;
      }
      if (_chatService.contextRevision(conversationId) != revision) return;
      final computedAt = receipt.computedAt.toLocal();
      _anchors[conversationId] = _ExactAnchor(
        total: receipt.total,
        revision: revision,
        computedAt: computedAt,
        providerKey: receipt.providerKey,
        modelId: receipt.modelId,
        assistantId: receipt.assistantId,
        configuration: resolved.configuration,
      );
      final storedBuckets = receipt.buckets;
      // 没有分段数值时只接回锚点，让随后的估算按这个实测总量做校准。
      if (storedBuckets == null) return;
      final draft = _draftCounters[conversationId]?.tokens ?? 0;
      _snapshotConfigurations[conversationId] = resolved.configuration;
      _snapshots[conversationId] = ContextUsageSnapshot(
        state: ContextUsageState.exact,
        buckets: ContextUsageBuckets.fromStoredValues(
          storedBuckets,
          draft: draft,
        ),
        usedTokens: receipt.total + draft,
        contextWindow: resolved.contextWindow,
        conversationId: conversationId,
        revision: revision,
        providerKey: resolved.providerKey,
        modelId: resolved.modelId,
        assistantId: resolved.assistantId,
        computedAt: computedAt,
        calibrated: true,
        lastRequestInputTokens: receipt.inputTokens,
      );
      notifyListeners();
    } catch (error) {
      FlutterLogger.log('上下文用量回执读取失败：$error', tag: 'ContextUsage');
    }
  }

  /// 只在拿到了「已校准」的结果时落盘，估算值不写，免得下次启动拿估算冒充实测。
  void _saveReceipt(
    String conversationId,
    int revision,
    _ResolvedIdentity resolved,
    ContextUsageSnapshot snapshot,
  ) {
    if (snapshot.state != ContextUsageState.exact) return;
    if (snapshot.hasUnknownNativeTokens) return;
    final buckets = snapshot.buckets;
    final total = snapshot.usedTokens - buckets.draft;
    if (total <= 0) return;
    unawaited(
      _receipts.write(
        conversationId,
        ContextUsageReceipt(
          providerKey: resolved.providerKey,
          modelId: resolved.modelId,
          assistantId: resolved.assistantId,
          fingerprint: contextUsageFingerprint(resolved.configuration),
          revision: revision,
          total: total,
          inputTokens: snapshot.lastRequestInputTokens,
          computedAt: snapshot.computedAt ?? DateTime.now(),
          buckets: buckets.nonDraftTotal == total
              ? buckets.storedValues
              : null,
        ),
      ),
    );
  }

  bool _anchorMatches(
    String conversationId,
    int revision,
    _ResolvedIdentity resolved,
  ) {
    final anchor = _anchors[conversationId];
    return anchor != null &&
        anchor.revision == revision &&
        anchor.providerKey == resolved.providerKey &&
        anchor.modelId == resolved.modelId &&
        anchor.assistantId == resolved.assistantId &&
        anchor.configuration == resolved.configuration;
  }

  void _clearExactAnchor(String conversationId) {
    _anchors.remove(conversationId);
  }

  void _foldDraft(String conversationId, ContextUsageSnapshot existing) {
    final draftTokens = _draftCounters[conversationId]?.tokens ?? 0;
    if (existing.buckets.draft == draftTokens) return;
    final usedWithoutDraft = existing.usedTokens - existing.buckets.draft;
    _snapshots[conversationId] = existing.copyWith(
      buckets: existing.buckets.copyWith(draft: draftTokens),
      usedTokens: usedWithoutDraft + draftTokens,
    );
    notifyListeners();
  }

  bool _isFresh(
    ContextUsageSnapshot snapshot,
    String conversationId,
    _ResolvedIdentity resolved,
  ) {
    if (snapshot.state != ContextUsageState.exact &&
        snapshot.state != ContextUsageState.estimated &&
        snapshot.state != ContextUsageState.opaque) {
      return false;
    }
    return snapshot.revision == _chatService.contextRevision(conversationId) &&
        snapshot.providerKey == resolved.providerKey &&
        snapshot.modelId == resolved.modelId &&
        snapshot.assistantId == resolved.assistantId &&
        _snapshotConfigurations[conversationId] == resolved.configuration;
  }

  void _listenRevision(String conversationId) {
    final listenable = _chatService.contextRevisionListenable(conversationId);
    void listener() => _onActiveRevisionChanged(conversationId);
    listenable.addListener(listener);
    _revisionListenable = listenable;
    _revisionListener = listener;
  }

  void _unlistenRevision() {
    final listenable = _revisionListenable;
    final listener = _revisionListener;
    if (listenable != null && listener != null) {
      listenable.removeListener(listener);
    }
    _revisionListenable = null;
    _revisionListener = null;
  }

  void _onActiveRevisionChanged(String conversationId) {
    if (_activeConversationId != conversationId) return;
    final snap = _snapshots[conversationId];
    final revision = _chatService.contextRevision(conversationId);
    if (snap != null &&
        snap.revision != revision &&
        snap.state != ContextUsageState.none) {
      _clearExactAnchor(conversationId);
      _snapshots[conversationId] = snap.copyWith(
        state: ContextUsageState.stale,
      );
      notifyListeners();
    }
    _scheduleRefresh(conversationId);
  }

  void _onSettingsOrAssistantChanged() {
    final id = _activeConversationId;
    if (id == null) return;
    _syncResolvedIdentity();
  }

  void _onMemoryChanged() {
    final id = _activeConversationId;
    if (id != null) unawaited(refresh(id));
  }

  Future<String?> _readMemoryHash(_ResolvedIdentity identity) =>
      readContextMemorySnapshotHash(
        repository: _chatService.chatRepositoryOrNull,
        settings: _settings,
        assistant: identity.assistant,
      );

  void _syncResolvedIdentity() {
    final id = _activeConversationId;
    if (id == null) return;
    final resolved = _resolvedIdentity(id);
    final snap = _snapshots[id];
    if (resolved == null || snap == null) return;
    if (snap.providerKey == resolved.providerKey &&
        snap.modelId == resolved.modelId &&
        snap.assistantId == resolved.assistantId &&
        _snapshotConfigurations[id] == resolved.configuration) {
      return;
    }
    _clearExactAnchor(id);
    _inFlight[id] = (_inFlight[id] ?? 0) + 1;
    _snapshots[id] = snap.copyWith(state: ContextUsageState.stale);
    notifyListeners();
    _scheduleRefresh(id);
  }

  void _scheduleRefresh(String conversationId) {
    if (_activeConversationId != conversationId) return;
    _debounce[conversationId]?.cancel();
    _debounce[conversationId] = Timer(_staleRefreshDelay, () {
      _debounce.remove(conversationId);
      if (_activeConversationId != conversationId) return;
      unawaited(refresh(conversationId));
    });
  }

  _ResolvedIdentity? _resolvedIdentity(String conversationId) {
    final conversation = _chatService.getConversation(conversationId);
    if (conversation == null) return null;
    final assistantId = conversation.assistantId;
    final assistant = _assistants.resolveConversationAssistant(assistantId);
    final model = resolveChatModel(
      _settings,
      conversation: conversation,
      assistant: assistant,
    );
    final providerKey = model.providerKey;
    final modelId = model.modelId;
    if (providerKey == null || modelId == null) return null;
    final cfg = _settings.getProviderConfig(providerKey);
    final spec = ModelSpecResolver.instance.spec(cfg, modelId);
    return _ResolvedIdentity(
      providerKey: providerKey,
      modelId: modelId,
      assistantId: assistant?.id ?? assistantId,
      kind: ProviderConfig.classify(
        providerKey,
        explicitType: cfg.providerType,
      ),
      spec: spec,
      assistant: assistant,
      configuration: contextUsageConfiguration(
        settings: _settings,
        config: cfg,
        providerKey: providerKey,
        modelId: modelId,
        assistant: assistant,
        assistantId: assistantId,
        instructions: _instructions,
        worldBooks: _worldBooks,
        conversation: conversation,
        memorySnapshotHash: _memorySnapshotHashes[conversationId],
      ),
    );
  }
}

class _ExactAnchor {
  const _ExactAnchor({
    required this.total,
    required this.revision,
    required this.computedAt,
    required this.providerKey,
    required this.modelId,
    required this.assistantId,
    required this.configuration,
  });

  final int total;
  final int revision;
  final DateTime computedAt;
  final String providerKey;
  final String modelId;
  final String? assistantId;
  final ContextUsageConfiguration configuration;
}

class _ResolvedIdentity {
  const _ResolvedIdentity({
    required this.providerKey,
    required this.modelId,
    required this.assistantId,
    required this.kind,
    required this.spec,
    required this.assistant,
    required this.configuration,
  });

  final String providerKey;
  final String modelId;
  final String? assistantId;
  final ProviderKind kind;
  final ModelSpec spec;
  final Assistant? assistant;
  final ContextUsageConfiguration configuration;

  int? get contextWindow => spec.contextWindow;
}
