import '../../../core/services/tools/view_image_tool.dart';
import '../../../core/services/tools/generate_image_tool.dart';
import '../../../core/models/native_compaction.dart';
import '../../../core/models/compression_config.dart';
import '../../../core/models/carried_original.dart';
import '../../../core/services/api/native_compaction_context.dart';
import '../../../core/services/api/providers/zhipu_layout_parsing.dart';
import '../../../core/models/context_operation.dart';
import '../../../core/models/image_context.dart';
import '../../../core/services/api/request_image_context.dart';
import '../../intelligent_ui/host/ui_context_submission.dart';

import 'package:Kelivo/core/providers/external_mounts_provider.dart';

import 'dart:async';
import 'dart:convert';

import '../../../core/models/quote_ref.dart';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/models/assistant.dart';
import '../../../core/models/chat_input_data.dart';
import '../../../core/models/chat_message.dart';
import '../../../core/models/message_part.dart';
import '../../../core/models/conversation.dart';
import '../../../core/models/conversation_prompt_settings.dart';
import '../../../core/models/model_spec.dart';
import '../../../core/models/reasoning_request.dart';
import '../../../core/models/skills_binding.dart';
import '../../../core/providers/assistant_provider.dart';
import '../../../core/providers/instruction_injection_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/world_book_provider.dart';
import '../../../core/services/api/builtin_tools.dart';
import '../../../core/services/api/chat_api_service.dart';
import '../../../core/services/api/response_speed.dart';
import '../../../core/services/api/providers/openai/responses_history.dart';
import '../../../core/services/api/reasoning/reasoning_dialects.dart';
import '../../../core/services/model_spec/model_spec_resolver.dart';
import '../../../core/providers/workspace_provider.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../core/services/chat/bracket_instruction_parser.dart';
import '../../../core/services/chat/document_text_extractor.dart';
import '../../../l10n/app_localizations.dart';
import '../../../core/services/logging/context_logger.dart';
import '../../../core/services/logging/context_log_models.dart';
import '../../../core/services/memory/memory_block_builder.dart';
import '../../../core/services/skills/skills_service.dart';
import '../../../core/services/workspace/workspace_runtime.dart';
import '../../../core/services/mcp/mcp_tool_service.dart';
import '../../../core/services/workspace/workspace_tools_service.dart';
import '../../../core/utils/multimodal_input_utils.dart';
import '../../../utils/sandbox_path_resolver.dart';
import '../../../utils/kelivo_file_uri.dart';
import '../../../utils/assistant_regex.dart';
import '../../../core/models/assistant_regex.dart';
import '../controllers/stream_controller.dart' as stream_ctrl;
import '../controllers/generation_controller.dart';
import 'ask_user_interaction_service.dart';
import 'context_assembly.dart';
import 'context_usage_service.dart';
import 'message_builder_service.dart';
import 'tool_approval_service.dart';
import '../utils/model_display_helper.dart';

/// Callback types for UI updates from MessageGenerationService
typedef OnMessagesChanged = void Function();
typedef OnConversationLoadingChanged =
    void Function(String conversationId, bool loading);
typedef OnScrollToBottom = void Function();
typedef OnShowError = void Function(String message);
typedef OnShowWarning = void Function(String message);

const String conversationIdHeaderName = 'X-Conversation-Id';
const String _conversationIdHeaderNameLower = 'x-conversation-id';

Map<String, String>? buildConversationRequestHeaders({
  required String conversationId,
  Map<String, String>? customHeaders,
}) {
  final headers = <String, String>{
    if (customHeaders != null)
      for (final entry in customHeaders.entries)
        if (entry.key.toLowerCase() != _conversationIdHeaderNameLower)
          entry.key: entry.value,
  };
  final normalizedConversationId = conversationId.trim();
  if (normalizedConversationId.isNotEmpty) {
    headers[conversationIdHeaderName] = normalizedConversationId;
  }
  return headers.isEmpty ? null : headers;
}

/// Result of preparing a message generation
class UnprocessedRequestContext {
  UnprocessedRequestContext({
    required this.apiMessages,
    required this.toolDefs,
    required this.hasBuiltInSearch,
    required this.workspaceContext,
    required this.mcpRouteSnapshot,
    required this.workspaceAttachments,
    required this.cfg,
  });

  final List<Map<String, dynamic>> apiMessages;
  final List<Map<String, dynamic>> toolDefs;
  final bool hasBuiltInSearch;
  final WorkspaceToolContext? workspaceContext;
  final McpToolRouteSnapshot? mcpRouteSnapshot;
  final List<AttachmentInfo> workspaceAttachments;
  final ProviderConfig cfg;
}

class PreparedGeneration {
  final List<Map<String, dynamic>> apiMessages;
  final List<Map<String, dynamic>> toolDefs;
  final ToolCallHandler? onToolCall;
  final bool hasBuiltInSearch;
  final List<String> lastUserImagePaths;
  final Object? contextUsageConfiguration;
  final int? contextUsageRevision;
  final RequestImageContext? imageContext;

  /// 简星 v1.8.0：本轮真正发给模型的上下文按来源归因后的 JSON 快照。
  /// 供消息下方的 Token 用量分析面板读取，随消息落库。
  final String? breakdownJson;

  PreparedGeneration({
    required this.apiMessages,
    required this.toolDefs,
    this.onToolCall,
    required this.hasBuiltInSearch,
    required this.lastUserImagePaths,
    this.contextUsageConfiguration,
    this.contextUsageRevision,
    this.imageContext,
    this.breakdownJson,
  });
}

/// 简星 v1.10.0：把最终发给模型的消息按来源归因成 JSON 快照。
/// 分类严格按注入时打下的段标签（ContextSegmentTags.meta.jxKind）走，
/// v1.9 曾靠字符串找「破甲词结尾句」切分，把世界书切进破甲词、预设切进历史对话，
/// v1.10 彻底删掉那套字符串猜，改为来源标签精确归类。
String buildContextBreakdownJson(List<Map<String, dynamic>> apiMessages) {
  // v1.10.2：结构对齐参考面板（大圆环+独立卡片+展开子项），
  // 分类名沿用简星自己的叫法，不照搬糯叽机专名，避免改名字。
  // 表情包/永久记忆/episode/SOUL 这些简星没有，坚决不编造。
  const labels = <String, String>{
    'systemPrompt': '系统提示词',
    'preset': '预设正文',
    'worldBook': '世界书',
    'instruction': '指令',
    'userSetting': '用户设定',
    'windowMemory': '窗口记忆档案',
    'chatHistory': '历史对话',
    'toolCall': '工具调用',
    'toolResult': '工具结果',
  };
  const order = <String, int>{
    'systemPrompt': 0,
    'preset': 1,
    'worldBook': 2,
    'instruction': 3,
    'userSetting': 4,
    'windowMemory': 5,
    'chatHistory': 6,
    'toolCall': 7,
    'toolResult': 8,
  };
  // 把细分来源合并成参考面板的几个大类。
  // 破甲词/排版代码/执行规则本来就写在系统提示词里，归到「系统提示词」并显示，
  // 不单列、也不隐藏：它们随系统提示词一起发给模型，token 计入总量、内容可见。
  // 各类本轮设定、指令、窗口记忆任务统一并入「对话设置·指令」。
  const group = <String, String>{
    'jailbreak': 'systemPrompt',
    'formattingGuide': 'systemPrompt',
    'execRule': 'systemPrompt',
    'preset': 'preset',
    'worldBook': 'worldBook',
    'userSetting': 'userSetting',
    'windowMemory': 'windowMemory',
    'windowMemoryTask': 'instruction',
    'activeSetting': 'instruction',
    'historyInstruction': 'instruction',
    'activeInstruction': 'instruction',
    'instructionInjection': 'instruction',
    'memoryRules': 'instruction',
    'searchPrompt': 'instruction',
    'memorySnapshot': 'instruction',
    'chatHistory': 'chatHistory',
    'toolCall': 'toolCall',
    'toolResult': 'toolResult',
  };
  // 展开后子项的中文名：破甲词/排版代码/执行规则落在「系统提示词」下。
  const childLabels = <String, String>{
    'systemPrompt': '系统提示词正文',
    'memoryRules': '记忆规则',
    'searchPrompt': '搜索提示词',
    'instructionInjection': '指令注入',
    'memorySnapshot': '记忆快照',
    'windowMemoryTask': '窗口记忆任务',
    'toolCall': '工具调用',
    'toolResult': '工具结果',
    'jailbreak': '破甲词',
    'formattingGuide': '排版代码',
    'execRule': '执行规则',
    'preset': '预设正文',
    'worldBook': '世界书',
    'userSetting': '用户设定',
    'windowMemory': '窗口记忆',
    'activeSetting': '本轮设定',
    'historyInstruction': '历史指令',
    'activeInstruction': '本轮指令',
    'chatHistory': '历史对话',
  };
  final buckets = <String, Map<String, dynamic>>{};
  int estimate(String text) => (text.length / 3.2).round(); // 中文约 3.2 字/token
  void add(
    String key,
    String role,
    String text,
    int tokens, {
    String? childLabel,
    List<dynamic>? entries,
  }) {
    if (text.trim().isEmpty) return;
    final bucket = buckets.putIfAbsent(
      key,
      () => <String, dynamic>{
        'source': key,
        'label': labels[key] ?? key,
        'role': role,
        'tokens': 0,
        'texts': <String>[],
        'children': <Map<String, dynamic>>[],
      },
    );
    bucket['tokens'] = (bucket['tokens'] as int) + tokens;
    (bucket['texts'] as List<String>).add(text);
    final children = bucket['children'] as List<Map<String, dynamic>>;

    // 简星 v1.17.5：预设/世界书在注入时带上了每条的名字与长度，
    // 这里按条目名逐条生成子项，同名合并并显示条数，token 按长度比例分配。
    // 对齐参考图：预设逐条列名字；世界书「▶书名·N条」。
    if (entries != null && entries.isNotEmpty) {
      final grouped = <String, ({int length, int count})>{};
      var totalLength = 0;
      for (final raw in entries) {
        if (raw is! Map) continue;
        final name = (raw['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final length = (raw['length'] as num?)?.toInt() ?? 0;
        final prev = grouped[name];
        grouped[name] = (
          length: (prev?.length ?? 0) + length,
          count: (prev?.count ?? 0) + 1,
        );
        totalLength += length;
      }
      if (grouped.isNotEmpty) {
        for (final entry in grouped.entries) {
          final share = totalLength > 0
              ? (tokens * entry.value.length / totalLength).round()
              : 0;
          final suffix = key == 'worldBook' ? '·${entry.value.count}条' : '';
          final name = '${entry.key}$suffix';
          final short = name.length > 30 ? '${name.substring(0, 30)}…' : name;
          children.add(<String, dynamic>{
            'label': short,
            'role': role,
            'tokens': share < 1 ? 1 : share,
          });
        }
        return;
      }
    }

    // 子项：参考面板展开后每行带 role 徽章 + 名称 + token 数。
    final label = (childLabel ?? text.trim().split('\n').first).replaceAll(
      '\n',
      ' ',
    );
    final short = label.length > 24 ? '${label.substring(0, 24)}…' : label;
    children.add(<String, dynamic>{
      'label': short,
      'role': role,
      'tokens': tokens,
    });
  }

  for (final message in apiMessages) {
    final role = (message['role'] ?? '').toString();
    for (final seg in segmentsFromTaggedMessage(
      message,
      estimateTokenCounts: true,
    )) {
      final meta = seg.meta;
      final jxKind = meta == null ? null : meta['jxKind']?.toString();
      final fineKey = (jxKind != null && jxKind.isNotEmpty)
          ? jxKind
          : seg.source.wireName;
      final key = group[fineKey] ?? fineKey;
      add(
        key,
        role,
        seg.text,
        seg.tokens,
        childLabel: childLabels[fineKey] ?? fineKey,
        entries: meta == null ? null : meta['jxEntries'] as List<dynamic>?,
      );
    }
  }
  final items = buckets.values.toList()
    ..sort((a, b) {
      final oa = order[a['source']] ?? 99;
      final ob = order[b['source']] ?? 99;
      if (oa != ob) return oa.compareTo(ob);
      return (b['tokens'] as int).compareTo(a['tokens'] as int);
    });
  for (final item in items) {
    item['text'] = (item['texts'] as List<String>).join('\n\n');
    item.remove('texts');
    item['children'] = (item['children'] as List<Map<String, dynamic>>)
      ..sort((a, b) => (b['tokens'] as int).compareTo(a['tokens'] as int));
  }
  final total = items.fold<int>(0, (sum, i) => sum + (i['tokens'] as int));
  return jsonEncode(<String, dynamic>{'total': total, 'items': items});
}

/// Service for handling message generation orchestration.
///
/// This service coordinates:
/// - Message creation (user + assistant placeholder)
/// - API message preparation with all injections
/// - Stream execution and management
/// - Reasoning state initialization
///
/// UI updates are communicated through callbacks to maintain separation.
class MessageGenerationService {
  MessageGenerationService({
    required this.chatService,
    required this.messageBuilderService,
    required this.generationController,
    required this.streamController,
    required this.contextProvider,
  });

  final ChatService chatService;
  final MessageBuilderService messageBuilderService;
  final GenerationController generationController;
  final stream_ctrl.StreamController streamController;
  final BuildContext contextProvider;

  // Callbacks for UI updates (set by home_page)
  OnMessagesChanged? onMessagesChanged;
  OnConversationLoadingChanged? onConversationLoadingChanged;
  OnScrollToBottom? onScrollToBottom;
  OnShowError? onShowError;
  OnShowWarning? onShowWarning;

  /// Called when file processing starts for the assistant message [messageId].
  void Function(String messageId)? onFileProcessingStarted;

  /// Called when file processing finishes. A null [messageId] clears whichever
  /// message currently owns the indicator (error/cancel cleanup paths).
  void Function(String? messageId)? onFileProcessingFinished;

  /// Check if reasoning is enabled for given budget
  bool isReasoningEnabled(ReasoningRequest r) {
    return r.level != ReasoningLevel.off;
  }

  /// Packs system prompt, injections, history, and tool definitions without
  /// OCR, document extraction, or inline-image encoding.
  /// Disable [applyMessageLimit] when compression already selected its range.
  Future<UnprocessedRequestContext> assembleUnprocessedRequestContext({
    bool? fixedContextStart,
    DateTime? promptTime,
    bool forceResponses = false,
    bool applyMessageLimit = true,
    required List<ChatMessage> messages,
    required Map<String, int> versionSelections,
    required Conversation? currentConversation,
    required SettingsProvider settings,
    required Assistant? assistant,
    required String? assistantId,
    required String providerKey,
    required String modelId,
    Set<String> imageFilteredRevisions = const {},
    String? requiredAttachmentMessageId,
    bool syncWorkspaceAttachments = true,
    bool discoverWorkspaceTools = false,
    bool persistWorldBookActivation = true,
    void Function(int before, int after)? onWorldBookActivationPersisted,
  }) async {
    WorkspaceProvider? workspaceProvider;
    WorkspaceRuntimeProvider? runtimeProvider;
    ExternalMountsProvider? externalMounts;
    try {
      workspaceProvider = contextProvider.read<WorkspaceProvider>();
      runtimeProvider = contextProvider.read<WorkspaceRuntimeProvider>();
      externalMounts = contextProvider.read<ExternalMountsProvider?>();
    } catch (_) {}

    var cfg = settings.getProviderConfig(providerKey).forModelProtocol(modelId);
    final compression = currentConversation == null
        ? settings.compressionDefaults
        : await chatService.compressionConfig(
            currentConversation.id,
            settings.compressionDefaults,
          );
    if (forceResponses ||
        (compression.nativeEnabled &&
            compression.mode == AutoCompressionMode.auto) ||
        messages.any((m) => NativeCompactionPayload.forMessage(m) != null)) {
      cfg = nativeResponsesConfig(cfg);
    }
    final kind = ProviderConfig.classify(
      providerKey,
      explicitType: cfg.providerType,
    );
    final includeToolMessages = switch (kind) {
      ProviderKind.openai || ProviderKind.claude || ProviderKind.google => true,
    };
    final usesClaudeHistory =
        kind == ProviderKind.claude ||
        (kind == ProviderKind.google &&
            cfg.vertexAI == true &&
            modelId.toLowerCase().startsWith('claude-'));

    final apiMessages = messageBuilderService.buildApiMessages(
      messages: messages,
      imageFilteredRevisions: imageFilteredRevisions,
      versionSelections: versionSelections,
      currentConversation: currentConversation,
      includeToolMessages: includeToolMessages,
      // Claude replays its rounds from the native turn artifact instead.
      preserveToolTurns: !usesClaudeHistory,
      googleProviderId: kind == ProviderKind.google ? providerKey : null,
      claudeSource: usesClaudeHistory
          ? (providerId: providerKey, modelId: modelId)
          : null,
      responsesScope: kind == ProviderKind.openai && cfg.useResponseApi == true
          ? responsesReplayScope(cfg, modelId)
          : null,
    );

    if (assistant != null && assistant.regexRules.isNotEmpty) {
      for (int i = 0; i < apiMessages.length; i++) {
        final role = (apiMessages[i]['role'] ?? '').toString();
        if (role != 'assistant' ||
            isCarriedMessageId(
              apiMessages[i][imageContextOwnerKey]?.toString() ?? '',
            )) {
          continue;
        }
        final raw = (apiMessages[i]['content'] ?? '').toString();
        if (raw.isEmpty) continue;
        apiMessages[i]['content'] = applyAssistantRegexes(
          raw,
          assistant: assistant,
          scope: AssistantRegexScope.assistant,
          target: AssistantRegexTransformTarget.send,
        );
      }
    }

    final promptConversation = currentConversation == null
        ? null
        : chatService.getConversation(currentConversation.id) ??
              currentConversation;

    // Select real history before prompt injections can add synthetic user
    // turns. World-book scanning and placement then see the selected context.
    final hasFixedStart =
        fixedContextStart ??
        (currentConversation != null &&
            ContextHistory.fixedStart(
                  chatService.contextOperationsFor(currentConversation.id),
                ) !=
                null);
    if (applyMessageLimit && !hasFixedStart) {
      messageBuilderService.applyContextLimit(apiMessages, assistant);
    }

    messageBuilderService.injectSystemPrompt(
      apiMessages,
      assistant,
      modelId,
      conversation: promptConversation,
      promptTime: promptTime,
      formattingGuide: settings.formattingGuide,
    );
    await messageBuilderService.injectMemoryAndRecentChats(
      apiMessages,
      assistant,
      settings: settings,
      currentConversationId: currentConversation?.id,
    );

    final hasBuiltInSearch = messageBuilderService.hasBuiltInSearch(
      settings,
      providerKey,
      modelId,
    );
    messageBuilderService.injectSearchPrompt(
      apiMessages,
      settings,
      assistant,
      hasBuiltInSearch,
    );
    await messageBuilderService.injectInstructionPrompts(
      apiMessages,
      assistantId,
      conversation: promptConversation,
      conversationScoped: assistant?.allowConversationPromptInjection ?? false,
    );
    var afterWorldBook = '';
    await messageBuilderService.injectWorldBookPrompts(
      apiMessages,
      assistantId,
      conversation: promptConversation,
      conversationScoped: assistant?.allowConversationPromptInjection ?? false,
      persistActivation: persistWorldBookActivation,
      deferAfterSystemPrompt: (content) => afterWorldBook = content,
      onActivationPersisted: onWorldBookActivationPersisted,
      sourceMessages: messageBuilderService.collapseVersions(
        messages,
        versionSelections,
      ),
    );

    WorkspaceToolContext? workspaceContext;
    var addedWorkspace = false;
    var workspaceAttachments = const <AttachmentInfo>[];
    try {
      if (workspaceProvider != null && runtimeProvider != null) {
        workspaceContext = await WorkspaceToolsService.resolve(
          externalMounts: externalMounts,
          conversationId: currentConversation?.id,
          workspaceProvider: workspaceProvider,
          runtimeProvider: runtimeProvider,
          chatService: chatService,
        );
      }
      workspaceContext ??= await _skillsOnlyContext(
        assistant: assistant,
        conversation: currentConversation,
      );
      if (syncWorkspaceAttachments &&
          workspaceContext != null &&
          !workspaceContext.skillsOnly) {
        workspaceAttachments = await syncAttachments(
          workspaceContext,
          messages,
          requiredMessageId: requiredAttachmentMessageId,
        );
      }
      if (workspaceContext != null) {
        addedWorkspace = await messageBuilderService.injectWorkspacePrompt(
          apiMessages,
          assistant,
          conversationId: currentConversation?.id,
          workspaceContext: workspaceContext,
        );
      }
    } catch (e) {
      if (workspaceContext != null && !workspaceContext.skillsOnly) {
        rethrow;
      }
      debugPrint('Workspace prompt/attachments failed: $e');
    }
    final addedSkills = await messageBuilderService.injectSkillsPrompt(
      apiMessages,
      assistant,
      conversationId: currentConversation?.id,
      workspaceContext: workspaceContext,
    );

    messageBuilderService.appendWorldBookAfterPrompt(
      apiMessages,
      afterWorldBook,
      afterNewSection: addedWorkspace || addedSkills,
    );

    final mcpRouteSnapshot = await generationController.captureMcpToolRoutes(
      assistant,
      conversationId: currentConversation?.id,
      discoverWorkspaceTools:
          discoverWorkspaceTools &&
          ModelSpecResolver.instance.spec(cfg, modelId).supportsTool,
    );
    final toolDefs = generationController.buildToolDefinitions(
      settings,
      assistant,
      providerKey,
      modelId,
      hasBuiltInSearch,
      mcpRouteSnapshot: mcpRouteSnapshot,
      workspaceContext: workspaceContext,
      conversationId: currentConversation?.id,
    );
    return UnprocessedRequestContext(
      apiMessages: apiMessages,
      toolDefs: toolDefs,
      hasBuiltInSearch: hasBuiltInSearch,
      workspaceContext: workspaceContext,
      mcpRouteSnapshot: mcpRouteSnapshot,
      workspaceAttachments: workspaceAttachments,
      cfg: cfg,
    );
  }

  /// References for a historical summary must not assemble a new chat request:
  /// that would refresh memory and world-book state from beyond its range.
  Future<String> compressionReferenceText({
    required String conversationId,
    required String modelId,
    required String? assistantId,
    required List<ChatMessage> messages,
    required DateTime promptTime,
    required bool includeInstructionInjections,
  }) async {
    final assistant = assistantId == null
        ? null
        : contextProvider.read<AssistantProvider>().getById(assistantId);
    final conversation = chatService.getConversation(conversationId);
    final apiMessages = messageBuilderService.buildApiMessages(
      messages: messages,
      versionSelections: chatService.getVersionSelections(conversationId),
      currentConversation: conversation?.copyWith(truncateIndex: -1),
      includeToolMessages: false,
    );
    messageBuilderService.injectSystemPrompt(
      apiMessages,
      assistant,
      modelId,
      conversation: conversation,
      promptTime: promptTime,
    );
    if (includeInstructionInjections) {
      await messageBuilderService.injectInstructionPrompts(
        apiMessages,
        assistantId,
        conversation: conversation,
        conversationScoped:
            assistant?.allowConversationPromptInjection ?? false,
      );
    }
    await messageBuilderService.injectWorldBookPrompts(
      apiMessages,
      assistantId,
      conversation: conversation,
      conversationScoped: assistant?.allowConversationPromptInjection ?? false,
      sourceMessages: messages,
      restrictToSourceMessages: true,
      persistActivation: false,
    );
    // Use the last frozen snapshot in this range, without refreshing it from
    // live memory or repeating superseded snapshots in a long conversation.
    final prompts = await chatService.chatRepositoryOrNull?.getMessagePrompts(
      messages.where((m) => m.role == 'user').map((m) => m.id),
    );
    for (final message in messages.reversed) {
      final frozen = prompts?[message.id];
      if (frozen == null || !frozen.carriesMemorySnapshot) continue;
      final split = MemoryBlockBuilder.splitInjectedPrefix(frozen.payload);
      if (split == null) continue;
      final reference = <String, dynamic>{
        'role': 'system',
        'content': split.prefix,
      };
      ContextSegmentTags.replaceWithSingle(
        reference,
        source: ContextSource.memorySnapshot,
        length: split.prefix.length,
        meta: {'messageId': message.id},
      );
      apiMessages.add(reference);
      break;
    }
    return ContextAssemblyPreview.fromApiMessages(
      apiMessages: apiMessages,
      tools: const [],
      mcpToolNames: const {},
      images: const [],
    ).referenceText;
  }

  Future<ContextAssemblyPreview> previewContextAssembly({
    bool? fixedContextStart,
    DateTime? promptTime,
    bool forceResponses = false,
    bool applyMessageLimit = true,
    required String conversationId,
    required String providerKey,
    required String modelId,
    required String? assistantId,
    List<ChatMessage>? messagesOverride,
  }) => _contextAssembly(
    fixedContextStart: fixedContextStart,
    promptTime: promptTime,
    forceResponses: forceResponses,
    applyMessageLimit: applyMessageLimit,
    conversationId: conversationId,
    providerKey: providerKey,
    modelId: modelId,
    assistantId: assistantId,
    messagesOverride: messagesOverride,
    persistWorldBookActivation: false,
  );

  Future<ContextAssemblyPreview> prepareCompressedContext({
    bool? fixedContextStart,
    required String conversationId,
    required String providerKey,
    required String modelId,
    required String? assistantId,
    List<ChatMessage>? messagesOverride,
  }) => _contextAssembly(
    fixedContextStart: fixedContextStart,
    conversationId: conversationId,
    providerKey: providerKey,
    modelId: modelId,
    assistantId: assistantId,
    messagesOverride: messagesOverride,
    persistWorldBookActivation: true,
  );

  Future<ContextAssemblyPreview> _contextAssembly({
    bool? fixedContextStart,
    DateTime? promptTime,
    bool forceResponses = false,
    bool applyMessageLimit = true,
    required String conversationId,
    required String providerKey,
    required String modelId,
    required String? assistantId,
    List<ChatMessage>? messagesOverride,
    required bool persistWorldBookActivation,
  }) async {
    final settings = contextProvider.read<SettingsProvider>();
    Assistant? assistant;
    try {
      final assistants = contextProvider.read<AssistantProvider>();
      assistant = assistantId == null ? null : assistants.getById(assistantId);
    } catch (_) {}
    final conversation = chatService.getConversation(conversationId);
    final messages =
        messagesOverride ??
        await chatService.loadSelectedContextMessages(
          conversationId,
          limit: applyMessageLimit && assistant?.limitContextMessages == true
              ? assistant!.contextMessageSize
              : 0x7fffffff,
        );
    final imageSettings = await chatService.imageContextSettings(
      conversationId,
    );
    final excludedAttachments = RequestImageContext.withoutExcludedAttachments(
      messages,
      imageSettings.excluded,
    );
    final requestMessages = excludedAttachments.messages;
    final packed = await assembleUnprocessedRequestContext(
      fixedContextStart: fixedContextStart,
      promptTime: promptTime,
      forceResponses: forceResponses,
      applyMessageLimit: applyMessageLimit,
      messages: requestMessages,
      imageFilteredRevisions: excludedAttachments.affectedRevisions,
      versionSelections: chatService.getVersionSelections(conversationId),
      currentConversation: conversation?.copyWith(truncateIndex: -1),
      settings: settings,
      assistant: assistant,
      assistantId: assistantId,
      providerKey: providerKey,
      modelId: modelId,
      syncWorkspaceAttachments: false,
      persistWorldBookActivation: persistWorldBookActivation,
    );
    // Reuse the send path to include the live memory snapshot and frozen user
    // prompts. Previewing must never freeze a draft, run OCR, or write extras.
    await messageBuilderService.processUserMessagesForApi(
      packed.apiMessages,
      settings,
      assistant,
      conversation: conversation,
      sourceMessages: requestMessages,
      imageFilteredRevisions: excludedAttachments.affectedRevisions,
      previewOnly: true,
      nativePdfInput: ModelSpecResolver.instance
          .spec(packed.cfg, modelId)
          .supportsPdfInput,
    );
    await RequestImageContext.omitExcludedMarkdownImages(
      packed.apiMessages,
      messages,
      imageSettings.excluded,
    );
    final imageContext = shouldUseZhipuLayoutParsing(packed.cfg, modelId)
        ? null
        : await _imageContext(
            conversationId,
            messages,
            packed,
            settings,
            modelId,
            imageSettings: imageSettings,
          );
    if (imageContext != null) {
      await imageContext.prepareMessages(
        packed.apiMessages,
        const [],
        parseMarkdownImages: settings.sendMarkdownImageLinksAsImages,
        allowRemoteImages: imageContext.allowsRemoteUserImages,
        includeGeneratedReferences: packed.toolDefs.any(
          GenerateImageTool.acceptsReferences,
        ),
      );
    }
    final imagePreview = await imageContext?.preview();
    return ContextAssemblyPreview.fromApiMessages(
      imageContext: imageContext,
      apiMessages: packed.apiMessages,
      mcpToolNames: {
        for (final tool in packed.toolDefs)
          if (tool['function'] case {'name': final String name})
            if (packed.mcpRouteSnapshot?.containsExposedName(name) ?? false)
              name,
      },
      tools: packed.toolDefs,
      images: imagePreview == null
          ? imageRefsFromApiMessages(
              packed.apiMessages,
              sourceMessages: requestMessages,
            )
          : [
              for (final image in imagePreview)
                if (image.included) const ContextImageRef(),
            ],
    );
  }

  Future<RequestImageContext> _imageContext(
    String conversationId,
    List<ChatMessage> messages,
    UnprocessedRequestContext packed,
    SettingsProvider settings,
    String modelId, {
    required ImageContextSettings imageSettings,
    bool omitImages = false,
  }) async {
    final cfg = packed.cfg;
    final kind = ProviderConfig.classify(
      cfg.id,
      explicitType: cfg.providerType,
    );
    final original = await chatService.imageContextHistory(
      conversationId,
      throughMessageId: messages
          .where(
            (m) => !ContextOperation.isSummary(m) && !isCarriedMessageId(m.id),
          )
          .lastOrNull
          ?.id,
    );
    final history =
        chatService.chatRepositoryOrNull == null &&
            !chatService.isTemporaryConversation(conversationId)
        ? messages
        : original;
    final spec = ModelSpecResolver.instance.spec(cfg, modelId);
    final remoteImages =
        (kind == ProviderKind.openai && spec.remoteImageUrls) ||
        (kind == ProviderKind.google &&
            cfg.vertexAI == true &&
            modelId.toLowerCase().startsWith('claude-'));
    return RequestImageContext(
      settings: imageSettings,
      ownsCreationImage: (uri) async =>
          await chatService.chatRepositoryOrNull?.mediaRepository.ownsImage(
            uri,
          ) ==
          true,
      images: await RequestImageContext.collectHistory(
        history,
        parseMarkdownImages: settings.sendMarkdownImageLinksAsImages,
        allowRemoteImages: remoteImages,
        excluded: imageSettings.excluded,
      ),
      userTurns: RequestImageContext.userTurnsFor(history),
      inlineRemoteUsers: kind == ProviderKind.google,
      allowsRemoteUserImages: remoteImages,
      omitUserImages: settings.ocrActive,
      omitImages: omitImages,
      latestUserId: history
          .where((m) => m.role == 'user' && !ContextOperation.isSummary(m))
          .lastOrNull
          ?.id,
      budget: cfg.requestBudgetForModel(modelId),
      historyBudget: cfg.defaultRequestBudget,
      canImageInput: spec.supportsImageInput,
      canRecall: packed.toolDefs.any(ViewImageTool.supportsHistory),
      viewImageUris: packed.toolDefs.any(ViewImageTool.supportsFiles)
          ? {for (final file in packed.workspaceAttachments) file.sourceUri}
          : {},
    );
  }

  /// Prepare API messages with all injections applied.
  /// [requiredAttachmentMessageId] identifies a new submission; retries and
  /// historical context can legitimately reference attachments since removed.
  Future<PreparedGeneration> prepareApiMessagesWithInjections({
    required List<ChatMessage> messages,
    required Map<String, int> versionSelections,
    required Conversation? currentConversation,
    required SettingsProvider settings,
    required Assistant? assistant,
    required String? assistantId,
    required String providerKey,
    required String modelId,
    bool omitImages = false,
    ToolApprovalService? approvalService,
    AskUserInteractionService? askUserService,
    String? processingMessageId,
    String? requiredAttachmentMessageId,
  }) async {
    var requestRevision = currentConversation == null
        ? null
        : chatService.contextRevision(currentConversation.id);
    final instructions = contextProvider.read<InstructionInjectionProvider?>();
    final worldBooks = contextProvider.read<WorldBookProvider?>();
    await instructions?.initialize();
    await worldBooks?.initialize();
    final configuration = contextUsageConfiguration(
      settings: settings,
      config: settings.getProviderConfig(providerKey),
      providerKey: providerKey,
      modelId: modelId,
      assistant: assistant,
      assistantId: assistantId,
      instructions: instructions,
      worldBooks: worldBooks,
      conversation: currentConversation == null
          ? null
          : chatService.getConversation(currentConversation.id) ??
                currentConversation,
    );
    final requestConfiguration = (
      settings: configuration.settings,
      memorySnapshotHash: await readContextMemorySnapshotHash(
        repository: chatService.chatRepositoryOrNull,
        settings: settings,
        assistant: assistant,
      ),
    );
    final imageSettings = currentConversation == null
        ? const ImageContextSettings()
        : await chatService.imageContextSettings(currentConversation.id);
    final excludedAttachments = RequestImageContext.withoutExcludedAttachments(
      messages,
      imageSettings.excluded,
    );
    final requestMessages = excludedAttachments.messages;
    final packed = await assembleUnprocessedRequestContext(
      messages: requestMessages,
      discoverWorkspaceTools: true,
      imageFilteredRevisions: excludedAttachments.affectedRevisions,
      versionSelections: versionSelections,
      currentConversation: currentConversation,
      settings: settings,
      assistant: assistant,
      assistantId: assistantId,
      providerKey: providerKey,
      modelId: modelId,
      requiredAttachmentMessageId: requiredAttachmentMessageId,
      onWorldBookActivationPersisted: (before, after) {
        // Accept only this preparation's own write. A history edit before or
        // during persistence invalidates provenance and must not be rebased.
        requestRevision = requestRevision == before && after == before + 1
            ? after
            : null;
      },
    );
    final cfg = packed.cfg;
    final apiMessages = packed.apiMessages;
    final toolDefs = packed.toolDefs;
    final hasBuiltInSearch = packed.hasBuiltInSearch;
    final workspaceContext = packed.workspaceContext;
    final mcpRouteSnapshot = packed.mcpRouteSnapshot;
    final workspaceAttachments = packed.workspaceAttachments;
    final nativePdfInput = ModelSpecResolver.instance
        .spec(cfg, modelId)
        .supportsPdfInput;
    final sandboxDataFiles = BuiltInToolsHelper.sendsDataFilesToSandbox(
      cfg: cfg,
      modelId: modelId,
      clientTools: toolDefs,
    );
    final resolvedWorkspace = workspaceContext;
    final hasWorkspaceFileTools =
        resolvedWorkspace != null &&
        !resolvedWorkspace.skillsOnly &&
        toolDefs.any((tool) {
          final name = (tool['function'] as Map?)?['name'];
          return (name == 'read_file' || name == 'shell') &&
              resolvedWorkspace.workspace.isToolEnabled(name as String);
        });
    final localAttachments = <String, AttachmentInfo>{
      for (final file in workspaceAttachments) file.sourceUri: file,
    };
    final indicatorMessageId =
        processingMessageId != null &&
            messageBuilderService.hasPendingAttachmentWork(
              apiMessages,
              settings,
              conversation: currentConversation,
              sourceMessages: requestMessages,
              sandboxDataFiles: sandboxDataFiles,
              nativePdfInput: nativePdfInput,
              workspaceAttachments: localAttachments,
              useWorkspaceForDocuments: hasWorkspaceFileTools,
            )
        ? processingMessageId
        : null;
    List<String> lastUserImagePaths;
    if (indicatorMessageId != null) {
      onFileProcessingStarted?.call(indicatorMessageId);
    }
    try {
      lastUserImagePaths = await messageBuilderService
          .processUserMessagesForApi(
            apiMessages,
            settings,
            assistant,
            conversation: currentConversation,
            sourceMessages: requestMessages,
            imageFilteredRevisions: excludedAttachments.affectedRevisions,
            sandboxDataFiles: sandboxDataFiles,
            nativePdfInput: nativePdfInput,
            workspaceAttachments: localAttachments,
            useWorkspaceForDocuments: hasWorkspaceFileTools,
          );
    } on AttachmentReadError catch (e) {
      if (resolvedWorkspace != null &&
          !resolvedWorkspace.skillsOnly &&
          !hasWorkspaceFileTools &&
          e.problem != AttachmentProblem.missing) {
        throw AttachmentReadError(AttachmentProblem.workspace, e.name);
      }
      rethrow;
    } finally {
      if (indicatorMessageId != null) {
        onFileProcessingFinished?.call(indicatorMessageId);
      }
    }

    await RequestImageContext.omitExcludedMarkdownImages(
      apiMessages,
      messages,
      imageSettings.excluded,
    );
    RequestImageContext? imageContext;
    if (currentConversation != null &&
        (omitImages || !shouldUseZhipuLayoutParsing(cfg, modelId))) {
      imageContext = await _imageContext(
        currentConversation.id,
        messages,
        packed,
        settings,
        modelId,
        imageSettings: imageSettings,
        omitImages: omitImages,
      );
      lastUserImagePaths = await imageContext.prepareMessages(
        apiMessages,
        lastUserImagePaths,
        parseMarkdownImages: settings.sendMarkdownImageLinksAsImages,
        allowRemoteImages: imageContext.allowsRemoteUserImages,
        includeGeneratedReferences: packed.toolDefs.any(
          GenerateImageTool.acceptsReferences,
        ),
      );
    } else {
      await messageBuilderService.inlineLocalImages(apiMessages);
    }

    if (ContextLogger.enabled) {
      final providerName = cfg.name.trim();
      ContextLogger.logPrepared(
        apiMessages: apiMessages,
        conversationId: currentConversation?.id ?? '',
        assistantName: assistant?.name ?? '',
        provider: providerName.isNotEmpty ? providerName : providerKey,
        model: modelId,
      );
    }
    // 简星 v1.17：分类快照必须在剥掉内部标签之前生成。
    // 旧实现先 stripInternalRevisionIds(_kelivo_ctx_segments)，
    // 导致世界书/预设/指令全被 role 推断塞进「系统提示词」，面板只剩两项。
    final breakdownJson = buildContextBreakdownJson(apiMessages);

    // 简星 v1.24：预设级正则（仅本预设生效）。从当前窗口 extras 的 presetJson
    // 读出 regexRules[]，按酒馆 applyOnPrompt + role 作用于最终发送内容。
    // 放在所有注入（系统/世界书/指令/尾部板块）完成之后，确保注入文本也被正则处理。
    final presetRaw =
        currentConversation?.extras[ConversationPromptSettings.presetJsonKey];
    if (presetRaw is String && presetRaw.isNotEmpty) {
      try {
        final presetMap = jsonDecode(presetRaw) as Map<String, dynamic>;
        final presetRules = presetMap['regexRules'];
        if (presetRules is List && presetRules.isNotEmpty) {
          for (int i = 0; i < apiMessages.length; i++) {
            final role = (apiMessages[i]['role'] ?? '').toString();
            if (role != 'user' && role != 'assistant') continue;
            if (isCarriedMessageId(
              apiMessages[i][imageContextOwnerKey]?.toString() ?? '',
            )) {
              continue;
            }
            final raw = (apiMessages[i]['content'] ?? '').toString();
            if (raw.isEmpty) continue;
            apiMessages[i]['content'] = applyPresetRegexes(
              raw,
              rules: presetRules,
              role: role,
            );
          }
        }
      } catch (_) {
        // 预设 JSON 异常时跳过正则，绝不让正则故障阻断发送。
      }
    }

    messageBuilderService.stripInternalRevisionIds(apiMessages);

    final onToolCall = toolDefs.isNotEmpty
        ? generationController.buildToolCallHandler(
            settings,
            assistant,
            approvalService: approvalService,
            askUserService: askUserService,
            conversationId: currentConversation?.id,
            mcpRouteSnapshot: mcpRouteSnapshot,
            workspaceContext: workspaceContext,
          )
        : null;

    final currentImageIds = imageContext?.currentGenerationReferenceIds;
    return PreparedGeneration(
      apiMessages: apiMessages,
      breakdownJson: breakdownJson,
      toolDefs: currentImageIds == null || currentImageIds.isEmpty
          ? toolDefs
          : [
              for (final tool in toolDefs)
                GenerateImageTool.withCurrentAttachments(tool, currentImageIds),
            ],
      onToolCall: onToolCall,
      hasBuiltInSearch: hasBuiltInSearch,
      lastUserImagePaths: lastUserImagePaths,
      contextUsageConfiguration: omitImages ? null : requestConfiguration,
      contextUsageRevision: requestRevision,
      imageContext: imageContext,
    );
  }

  UiContextSubmission? _uiContext(ChatInputData input) {
    final attachment = input.uiContext;
    return attachment == null
        ? null
        : UiContextSubmission(
            attachment,
            omittedText: AppLocalizations.of(contextProvider)!.genuiChipOmitted,
          );
  }

  /// Estimate the same frozen payload that sending would persist. The final
  /// write still revalidates its source atomically; previews never save a draft
  /// or substitute newer values from an interactive surface.
  Future<List<MessagePart>> buildUserMessagePreviewParts(
    ChatInputData input, {
    required Assistant? assistant,
  }) async {
    final quoteMarker = input.quotes.isEmpty
        ? null
        : AppLocalizations.of(contextProvider)!.selectionQuoteMarker;
    final uiContext = _uiContext(input);
    final body = await buildPersistedUserMessageParts(
      input,
      assistant: assistant,
    );
    if (input.quotes.isNotEmpty && body.first is TextPart) {
      body[0] = TextPart(
        formatQuotedMessage(
          (body.first as TextPart).text,
          input.quotes,
          quoteMarker: quoteMarker!,
        ),
      );
    }
    if (uiContext == null) return body;
    final source = uiContext.attachment.source;
    final current =
        source != null && await chatService.isUiContextCurrent(source);
    return uiContext.resolve(body, sourceIsCurrent: current);
  }

  /// Create user message from input data.
  Future<ChatMessage> createUserMessage({
    required String conversationId,
    required ChatInputData input,
    required Assistant? assistant,
  }) async {
    final uiContext = _uiContext(input);
    final parts = await MessageGenerationService.buildPersistedUserMessageParts(
      input,
      assistant: assistant,
    );
    return chatService.addMessage(
      conversationId: conversationId,
      role: 'user',
      parts: parts,
      quotes: input.quotes,
      uiContext: uiContext,
    );
  }

  Future<
    ({ChatMessage userMessage, ChatMessage assistantMessage, String? runId})
  >
  beginSendGeneration({
    required String conversationId,
    required ChatInputData input,
    required Assistant? assistant,
    required String modelId,
    required String providerKey,
  }) async {
    // 简星：第一条消息（开场设定）整段原样发，不抠括号；之后才走括号解析。
    final msgCountBefore = await chatService.resolveTimelineGroupCount(
      conversationId,
    );
    final isFirstMessage = msgCountBefore <= 0;
    final bracketParsed = BracketInstructionParser.parse(
      input.text.trim(),
      enabled: !isFirstMessage,
    );
    try {
      await chatService.updateConversationExtras(conversationId, (extras) {
        final settings = ConversationPromptSettings.fromExtras(extras);
        // 简星 v1.6.0：本地设定整理，100% 当场生效、零花费。
        // mergeUserSetting 先累加新【】设定，normalizeUserSettingLocal 再逐行字段化+去重，
        // 保留全部原意，不新增不删减。彻底移除靠模型吐标记重吐整份档案的机制。
        final mergedRaw = BracketInstructionParser.mergeUserSetting(
          settings.userSetting,
          bracketParsed.userSetting,
        );
        final mergedSetting =
            ConversationPromptSettings.normalizeUserSettingLocal(mergedRaw);
        final next = Map<String, dynamic>.from(extras);
        if (mergedSetting.isNotEmpty) {
          next[ConversationPromptSettings.userSettingKey] = mergedSetting;
        }
        // 每轮先重置一次性标志，避免上一轮失败残留误触发。
        next.remove(ConversationPromptSettings.settingRewritePendingKey);
        next.remove(ConversationPromptSettings.windowMemoryPendingKey);
        next.remove(ConversationPromptSettings.activeSettingKey);
        // 本轮新写的【】设定：剥掉情绪外壳后，额外作为"本轮必须遵守指令"注入，用完即清。
        final cleanActive = ConversationPromptSettings.cleanEmotionalSetting(
          bracketParsed.userSetting,
        );
        if (cleanActive.isNotEmpty) {
          next[ConversationPromptSettings.activeSettingKey] = cleanActive;
        }
        // 距上次窗口记忆刷新已满6轮 → 捎带刷新（独立，不依赖是否写设定）。
        final lastMemRaw =
            extras[ConversationPromptSettings.windowMemoryLastCountKey];
        var lastMemCount = lastMemRaw is int
            ? lastMemRaw
            : (lastMemRaw is String ? int.tryParse(lastMemRaw) ?? 0 : 0);
        // v1.28.1：老会话的水位是按「版本行数」记的，比折叠条数大得多，
        // 直接相减会得到负数，导致窗口记忆永远触发不了。发现水位比当前条数
        // 还大，就判定是旧口径，清零重来（本轮立刻补一次）。
        if (lastMemCount > msgCountBefore) {
          lastMemCount = 0;
          next[ConversationPromptSettings.windowMemoryLastCountKey] = 0;
        }
        // 简星：两段式 —— 上一轮已有待确认档案草稿时本轮只确认写入，
        // 不再重复下发「更新档案」任务（否则草稿永远被覆盖、记忆写不进去）。
        final hasPendingDraft =
            extras[ConversationPromptSettings.windowMemoryDraftKey] != null;
        if (msgCountBefore - lastMemCount >= 6 && !hasPendingDraft) {
          next[ConversationPromptSettings.windowMemoryPendingKey] = true;
        }
        // 简星：括号指令分成两份。
        // 1) 历史累积：把本轮指令按行去重append，只用于让模型看到用户提过什么。
        final mergedHistory = mergeBracketHistory(
          settings.bracketInstruction,
          bracketParsed.instruction,
        );
        if (mergedHistory.isNotEmpty) {
          next[ConversationPromptSettings.bracketInstructionKey] =
              mergedHistory;
        }
        // 2) 本轮生效指令：只认本轮写的；本轮没写就清空，不沿用上一轮。
        final effective = bracketParsed.instruction;
        if (effective.isNotEmpty) {
          next[ConversationPromptSettings.activeInstructionKey] = effective;
        } else {
          next.remove(ConversationPromptSettings.activeInstructionKey);
        }
        return next;
      });
    } catch (_) {}
    final uiContext = _uiContext(input);
    final userParts = await buildPersistedUserMessageParts(
      input,
      assistant: assistant,
      bracketEnabled: !isFirstMessage,
    );
    if (chatService.isTemporaryConversation(conversationId)) {
      final userMessage = await chatService.addMessage(
        conversationId: conversationId,
        role: 'user',
        parts: userParts,
        quotes: input.quotes,
        uiContext: uiContext,
      );
      final assistantMessage = await createAssistantPlaceholder(
        conversationId: conversationId,
        modelId: modelId,
        providerKey: providerKey,
      );
      return (
        userMessage: userMessage,
        assistantMessage: assistantMessage,
        runId: null,
      );
    }
    final result = await chatService.beginSendGeneration(
      conversationId: conversationId,
      userParts: userParts,
      quotes: input.quotes,
      modelId: modelId,
      providerId: providerKey,
      draftSubmission: input.draftSubmission,
      uiContext: uiContext,
    );
    return (
      userMessage: result.userMessage!,
      assistantMessage: result.assistantMessage,
      runId: result.run.id,
    );
  }

  Future<({ChatMessage assistantMessage, String? runId})> beginRegeneration({
    required String conversationId,
    required String modelId,
    required String providerKey,
    required String groupId,
    required int version,
    required bool truncateFuture,
    String? expectedContextState,
  }) async {
    if (chatService.isTemporaryConversation(conversationId)) {
      final assistantMessage = await createAssistantPlaceholder(
        conversationId: conversationId,
        modelId: modelId,
        providerKey: providerKey,
        groupId: groupId,
        version: version,
      );
      return (assistantMessage: assistantMessage, runId: null);
    }
    final result = await chatService.beginRegeneration(
      expectedContextState: expectedContextState,
      conversationId: conversationId,
      modelId: modelId,
      providerId: providerKey,
      groupId: groupId,
      version: version,
      truncateFuture: truncateFuture,
    );
    return (assistantMessage: result.assistantMessage, runId: result.run.id);
  }

  Future<({ChatMessage assistantMessage, String? runId})>
  beginAssistantGeneration({
    required String conversationId,
    required String modelId,
    required String providerKey,
    required String anchorGroupId,
    required bool truncateFuture,
    String? expectedContextState,
  }) async {
    if (chatService.isTemporaryConversation(conversationId)) {
      final assistantMessage = await createAssistantPlaceholder(
        conversationId: conversationId,
        modelId: modelId,
        providerKey: providerKey,
        temporaryAfterGroupId: anchorGroupId,
      );
      return (assistantMessage: assistantMessage, runId: null);
    }
    final result = await chatService.beginAssistantGeneration(
      expectedContextState: expectedContextState,
      conversationId: conversationId,
      modelId: modelId,
      providerId: providerKey,
      anchorGroupId: anchorGroupId,
      truncateFuture: truncateFuture,
    );
    return (assistantMessage: result.assistantMessage, runId: result.run.id);
  }

  /// Build structured parts for a persisted user message.
  ///
  /// Text is always present (possibly empty). Attachments follow in the
  /// user's selection order. No legacy attachment markers are produced.
  static Future<List<MessagePart>> buildPersistedUserMessageParts(
    ChatInputData input, {
    required Assistant? assistant,
    // 简星：false=整段原样（会话第一条设定）；true=抠括号。默认 true 保持其它调用不变。
    bool bracketEnabled = true,
  }) async {
    String transform(String text) => applyAssistantRegexes(
      text,
      assistant: assistant,
      scope: AssistantRegexScope.user,
      target: AssistantRegexTransformTarget.persist,
    );
    final rawText = input.text.trim();
    final bracketParsed = BracketInstructionParser.parse(
      rawText,
      enabled: bracketEnabled,
    );
    final textToProcess = bracketParsed.visibleText;
    final processedUserText = input.quotes.isEmpty
        ? transform(textToProcess)
        : textToProcess
              .split(quotePlaceholder)
              .map(transform)
              .join(quotePlaceholder);

    final parts = <MessagePart>[TextPart(processedUserText)];
    for (final path in input.imagePaths) {
      final uri = SandboxPathResolver.canonicalize(path);
      parts.add(
        ImagePart(
          uri: uri,
          generationItemId: KelivoFileUri.generationImageItemId(uri),
          mime: await inferAttachmentMime(uri: path),
        ),
      );
    }
    for (final document in input.documents) {
      parts.add(
        FilePart(
          uri: SandboxPathResolver.canonicalize(document.path),
          name: document.fileName,
          mime: await inferAttachmentMime(
            uri: document.path,
            explicitMime: document.mime,
            fileName: document.fileName,
          ),
        ),
      );
    }
    // 简星：把用户原始输入（含括号指令）另存一份隐藏 part，编辑时可还原完整原文。
    // UnknownPart 不进正文、不显示、不发给模型，仅用于「编辑用户发言」时回填。
    if (bracketEnabled && rawText != textToProcess) {
      parts.add(UnknownPart(rawKind: originalInputPartKind, payload: rawText));
    }
    return parts;
  }

  /// 隐藏 part 的 kind：存用户原始输入，供编辑时还原。
  static const String originalInputPartKind = 'jianxing_original_input';

  /// 从消息里读取用户原始输入（含括号指令）。没有则返回 null。
  static String? readOriginalInput(List<MessagePart> parts) {
    for (final part in parts) {
      if (part is UnknownPart && part.rawKind == originalInputPartKind) {
        return part.payload;
      }
    }
    return null;
  }

  /// 简星：把本轮解析出的括号指令按行去重叠加到历史里（旧的在前，新的在后）。
  /// 历史只用于让模型看到「用户提过什么」，不作为本轮必须遵守的指令。
  static String mergeBracketHistory(String existing, String addition) {
    final result = <String>[];
    final seen = <String>{};
    for (final source in [existing, addition]) {
      for (final raw in source.split('\n')) {
        final line = raw.trim();
        if (line.isEmpty) continue;
        if (seen.add(line)) result.add(line);
      }
    }
    return result.join('\n');
  }

  /// Derived text body for callers that still need a plain string.
  static Future<String> buildPersistedUserMessageContent(
    ChatInputData input, {
    required Assistant? assistant,
  }) async {
    final parts = await buildPersistedUserMessageParts(
      input,
      assistant: assistant,
    );
    return parts.whereType<TextPart>().map((part) => part.text).join();
  }

  /// Create assistant message placeholder.
  Future<ChatMessage> createAssistantPlaceholder({
    required String conversationId,
    required String modelId,
    required String providerKey,
    String? groupId,
    int version = 0,
    String? temporaryAfterGroupId,
  }) async {
    return chatService.addMessage(
      conversationId: conversationId,
      role: 'assistant',
      content: '',
      modelId: modelId,
      providerId: providerKey,
      isStreaming: true,
      groupId: groupId,
      version: version,
      selectVersion: groupId != null,
      temporaryAfterGroupId: temporaryAfterGroupId,
    );
  }

  /// Initialize reasoning state for a message if reasoning is enabled.
  Future<void> initializeReasoningState({
    required String messageId,
    required bool enableReasoning,
  }) async {
    if (enableReasoning) {
      final rd = stream_ctrl.ReasoningData();
      streamController.reasoning[messageId] = rd;
      await chatService.updateMessage(
        messageId,
        reasoningStartAt: DateTime.now(),
      );
    }
  }

  /// Build GenerationContext for streaming.
  stream_ctrl.GenerationContext buildGenerationContext({
    required ChatMessage assistantMessage,
    required PreparedGeneration prepared,
    required List<String> userImagePaths,
    required String providerKey,
    required String modelId,
    required Assistant? assistant,
    required SettingsProvider settings,
    required bool supportsReasoning,
    required bool enableReasoning,
    required bool generateTitleOnFinish,
    String? generationRunId,
    bool isContinuation = false,
    bool scheduled = false,
    bool scheduledNotify = true,
    bool scheduledPreview = true,
  }) {
    final bool ocrActive = settings.ocrActive;

    // 简星 v8：会话级对话设置覆盖助手值（每个窗口独立生效）
    final _conv = chatService.getConversation(assistantMessage.conversationId);
    final _sess = ConversationPromptSettings.fromExtras(
      _conv?.extras ?? const <String, dynamic>{},
    );
    Assistant? _effectiveAssistant = assistant;
    if (assistant != null) {
      _effectiveAssistant = assistant.copyWith(
        temperature: _sess.temperature,
        topP: _sess.topP,
        maxTokens: _sess.maxTokens,
        streamOutput: _sess.streamOutput,
      );
    }

    // 简星 v9：会话级酒馆采样参数（Top K / 三种惩罚）合并进请求体透传。
    Map<String, dynamic>? _extraBody;
    final _assistantBody = generationController.buildCustomBody(assistant);
    final _samplerRaw =
        _conv?.extras[ConversationPromptSettings.samplerBodyKey];
    Map<String, dynamic>? _samplerBody;
    if (_samplerRaw is String && _samplerRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(_samplerRaw);
        if (decoded is Map) {
          _samplerBody = decoded.map(
            (k, v) => MapEntry<String, dynamic>(k.toString(), v),
          );
        }
      } catch (_) {}
    }
    if (_assistantBody != null || _samplerBody != null) {
      _extraBody = <String, dynamic>{...?_assistantBody, ...?_samplerBody};
    }

    return stream_ctrl.GenerationContext(
      assistantMessage: assistantMessage,
      imageContext: prepared.imageContext
        ?..targetMessageId = assistantMessage.id,
      apiMessages: prepared.apiMessages,
      contextUsageConfiguration: prepared.contextUsageConfiguration,
      contextUsageRevision: prepared.contextUsageRevision,
      userImagePaths:
          prepared.imageContext?.preparePaths(
            userImagePaths,
            allowRemoteImages: prepared.imageContext!.allowsRemoteUserImages,
          ) ??
          userImagePaths,
      providerKey: providerKey,
      modelId: modelId,
      assistant: _effectiveAssistant,
      settings: settings,
      config: settings.getProviderConfig(providerKey),
      toolDefs: prepared.toolDefs,
      onToolCall: prepared.onToolCall,
      extraHeaders: buildConversationRequestHeaders(
        conversationId: assistantMessage.conversationId,
        customHeaders: generationController.buildCustomHeaders(assistant),
      ),
      extraBody: _extraBody,
      serviceTier: ConversationResponseSpeed.requestTier(
        chatService.getConversation(assistantMessage.conversationId),
        settings.getProviderConfig(providerKey),
        modelId,
      ),
      supportsReasoning: supportsReasoning,
      enableReasoning: enableReasoning,
      streamOutput: _effectiveAssistant?.streamOutput ?? true,
      ocrActive: ocrActive,
      generateTitleOnFinish: generateTitleOnFinish,
      generationRunId: generationRunId,
      isContinuation: isContinuation,
      scheduled: scheduled,
      scheduledNotify: scheduledNotify,
      scheduledPreview: scheduledPreview,
    );
  }

  /// Get the model this conversation sends with: the conversation's own
  /// override, else the assistant's model, else the global default.
  ({String? providerKey, String? modelId}) getModelConfig(
    SettingsProvider settings,
    Assistant? assistant, {
    Conversation? conversation,
  }) => resolveChatModel(
    settings,
    conversation: conversation,
    assistant: assistant,
  );

  /// Calculate version info for regeneration.
  ({String? targetGroupId, int nextVersion, int lastKeep})
  calculateRegenerationVersioning({
    required ChatMessage message,
    required List<ChatMessage> messages,
    required bool assistantAsNewReply,
  }) {
    final idx = messages.indexWhere((m) => m.id == message.id);
    if (idx < 0) {
      return (targetGroupId: null, nextVersion: 0, lastKeep: -1);
    }

    String? targetGroupId;
    int nextVersion = 0;
    int lastKeep;

    if (message.role == 'assistant') {
      lastKeep = idx;
      if (assistantAsNewReply) {
        targetGroupId = null;
        nextVersion = 0;
      } else {
        targetGroupId = message.groupId ?? message.id;
        int maxVer = -1;
        for (final m in messages) {
          final gid = (m.groupId ?? m.id);
          if (gid == targetGroupId) {
            if (m.version > maxVer) maxVer = m.version;
          }
        }
        nextVersion = maxVer + 1;
      }
    } else {
      // User message
      final userGroupId = message.groupId ?? message.id;
      int userFirst = -1;
      for (int i = 0; i < messages.length; i++) {
        final gid0 = (messages[i].groupId ?? messages[i].id);
        if (gid0 == userGroupId) {
          userFirst = i;
          break;
        }
      }
      if (userFirst < 0) userFirst = idx;

      int aid = -1;
      for (int i = userFirst + 1; i < messages.length; i++) {
        final candidateGroupId = messages[i].groupId ?? messages[i].id;
        if (candidateGroupId == userGroupId) continue;
        if (messages[i].role == 'assistant') {
          aid = i;
        }
        break;
      }

      if (aid >= 0) {
        lastKeep = aid;
        targetGroupId = messages[aid].groupId ?? messages[aid].id;
        int maxVer = -1;
        for (final m in messages) {
          final gid = (m.groupId ?? m.id);
          if (gid == targetGroupId) {
            if (m.version > maxVer) maxVer = m.version;
          }
        }
        nextVersion = maxVer + 1;
      } else {
        lastKeep = userFirst;
        targetGroupId = null;
        nextVersion = 0;
      }
    }

    return (
      targetGroupId: targetGroupId,
      nextVersion: nextVersion,
      lastKeep: lastKeep,
    );
  }

  /// Remove trailing messages after regeneration cut point.
  @visibleForTesting
  static List<String> collectTrailingMessageIdsForRemoval({
    required List<ChatMessage> messages,
    required int lastKeep,
    required String? targetGroupId,
  }) {
    if (lastKeep >= messages.length - 1) {
      return const [];
    }

    final keepGroups = <String>{};
    for (int i = 0; i <= lastKeep && i < messages.length; i++) {
      keepGroups.add(messages[i].groupId ?? messages[i].id);
    }
    if (targetGroupId != null) keepGroups.add(targetGroupId);

    final removeIds = <String>[];
    for (final message in messages.sublist(lastKeep + 1)) {
      final groupId = message.groupId ?? message.id;
      if (!keepGroups.contains(groupId)) {
        removeIds.add(message.id);
      }
    }
    return removeIds;
  }

  /// Remove trailing messages after regeneration cut point.
  Future<List<String>> removeTrailingMessages({
    required List<ChatMessage> messages,
    required int lastKeep,
    required String? targetGroupId,
  }) async {
    final removeIds = collectTrailingMessageIdsForRemoval(
      messages: messages,
      lastKeep: lastKeep,
      targetGroupId: targetGroupId,
    );

    var deletedIds = removeIds;
    if (removeIds.isNotEmpty && messages.isNotEmpty) {
      final removeIdSet = removeIds.toSet();
      final conversationId = messages.first.conversationId;
      final selectionChanges = <String, int?>{};
      for (final message in messages) {
        if (removeIdSet.contains(message.id)) {
          selectionChanges[message.groupId ?? message.id] = null;
        }
      }
      deletedIds = (await chatService.deleteMessages(
        conversationId: conversationId,
        messageIds: removeIdSet,
        versionSelectionChanges: selectionChanges,
      )).toList(growable: false);
    }
    for (final id in deletedIds) {
      streamController.reasoning.remove(id);
      streamController.toolParts.remove(id);
      streamController.reasoningSegments.remove(id);
    }

    return deletedIds;
  }

  String _effectiveAttachmentMime(DocumentAttachment attachment) {
    return resolveDocumentAttachmentMime(attachment);
  }

  /// Image / audio / video the [spec] can read. Documents are never included.
  @visibleForTesting
  static List<String> filterMediaPathsForProvider(
    List<String> paths, {
    required ModelSpec spec,
  }) {
    return [
      for (final path in paths)
        if (_specAcceptsGatedMediaPath(path, spec)) path,
    ];
  }

  static bool _specAcceptsGatedMediaPath(String path, ModelSpec spec) {
    final mime = inferMediaMimeFromSource(path, fallbackMime: 'image/png');
    if (isAudioMime(mime)) return spec.supportsAudioInput;
    if (isVideoMime(mime)) return spec.supportsVideoInput;
    if (isImageMime(mime)) return spec.supportsImageInput;
    return false;
  }

  /// Build user image paths considering OCR mode.
  List<String> buildUserImagePaths({
    required ChatInputData? input,
    required List<String> lastUserImagePaths,
    required SettingsProvider settings,
    required String providerKey,
    required String modelId,
  }) {
    final bool ocrActive = settings.ocrActive;
    final spec = ModelSpecResolver.instance.spec(
      settings.getProviderConfig(providerKey),
      modelId,
    );

    if (input != null) {
      final currentMediaPaths = <String>[];
      for (final d in input.documents) {
        final effectiveMime = _effectiveAttachmentMime(d);
        if (isVideoMime(effectiveMime) || isAudioMime(effectiveMime)) {
          currentMediaPaths.add(d.path);
        }
      }
      return filterMediaPathsForProvider(<String>[
        if (!ocrActive) ...input.imagePaths,
        ...currentMediaPaths,
      ], spec: spec);
    }

    return filterMediaPathsForProvider(
      lastUserImagePaths
          .where((path) {
            if (!ocrActive) return true;
            return !isImageMime(
              inferMediaMimeFromSource(path, fallbackMime: 'image/png'),
            );
          })
          .toList(growable: false),
      spec: spec,
    );
  }

  Future<WorkspaceToolContext?> _skillsOnlyContext({
    required Assistant? assistant,
    required Conversation? conversation,
  }) async {
    try {
      final skillsService = contextProvider.read<SkillsService>();
      await skillsService.loaded;
      final override = conversation == null
          ? null
          : SkillsBinding.fromExtras(conversation.extras).skillIds;
      final skills = skillsService.resolveForAssistant(
        assistant,
        conversationOverride: override,
      );
      if (skills.isEmpty) return null;
      return WorkspaceToolContext.skillsOnly(
        skillsHostDir: skillsService.skillsDirectory.path,
        conversationId: conversation?.id,
        assistantId: conversation?.assistantId,
      );
    } catch (_) {
      return null;
    }
  }
}
