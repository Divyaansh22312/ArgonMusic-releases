import 'package:flutter/foundation.dart';

/// Available action types that the AI Assistant can propose or execute
enum AssistantActionType {
  search,
  play,
  queue,
  playlist,
  mix,
  sleepTimer,
  explain,
  preference,
  playbackControl,
  unknown,
}

/// A structured, verifiable action proposed by the AI Assistant
@immutable
class AssistantAction {
  final AssistantActionType type;
  final String label;
  final String description;
  final Map<String, dynamic> parameters;
  final bool isDestructive;
  final bool requiresConfirmation;

  const AssistantAction({
    required this.type,
    required this.label,
    required this.description,
    this.parameters = const {},
    this.isDestructive = false,
    this.requiresConfirmation = false,
  });

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'label': label,
    'description': description,
    'parameters': parameters,
    'isDestructive': isDestructive,
    'requiresConfirmation': requiresConfirmation,
  };

  factory AssistantAction.fromJson(Map<String, dynamic> json) {
    return AssistantAction(
      type: AssistantActionType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => AssistantActionType.unknown,
      ),
      label: json['label'] as String? ?? '',
      description: json['description'] as String? ?? '',
      parameters: (json['parameters'] as Map<String, dynamic>?) ?? const {},
      isDestructive: json['isDestructive'] as bool? ?? false,
      requiresConfirmation: json['requiresConfirmation'] as bool? ?? false,
    );
  }
}

/// A message in the AI Assistant chat thread
@immutable
class AssistantMessage {
  final String id;
  final String role; // 'user' or 'assistant'
  final String content;
  final AssistantAction? proposedAction;
  final bool actionExecuted;
  final DateTime timestamp;
  final String sourceEngine; // 'local_rule_engine' or 'gemini_llm'

  const AssistantMessage({
    required this.id,
    required this.role,
    required this.content,
    this.proposedAction,
    this.actionExecuted = false,
    required this.timestamp,
    this.sourceEngine = 'local_rule_engine',
  });

  bool get isUser => role == 'user';
  bool get isAssistant => role == 'assistant';

  AssistantMessage copyWith({
    String? id,
    String? role,
    String? content,
    AssistantAction? proposedAction,
    bool? actionExecuted,
    DateTime? timestamp,
    String? sourceEngine,
  }) {
    return AssistantMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      proposedAction: proposedAction ?? this.proposedAction,
      actionExecuted: actionExecuted ?? this.actionExecuted,
      timestamp: timestamp ?? this.timestamp,
      sourceEngine: sourceEngine ?? this.sourceEngine,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'role': role,
    'content': content,
    'proposedAction': proposedAction?.toJson(),
    'actionExecuted': actionExecuted,
    'timestamp': timestamp.toIso8601String(),
    'sourceEngine': sourceEngine,
  };

  factory AssistantMessage.fromJson(Map<String, dynamic> json) {
    return AssistantMessage(
      id: json['id'] as String,
      role: json['role'] as String,
      content: json['content'] as String,
      proposedAction: json['proposedAction'] != null
          ? AssistantAction.fromJson(json['proposedAction'] as Map<String, dynamic>)
          : null,
      actionExecuted: json['actionExecuted'] as bool? ?? false,
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ?? DateTime.now(),
      sourceEngine: json['sourceEngine'] as String? ?? 'local_rule_engine',
    );
  }
}

/// A local, user-manageable AI preference
@immutable
class UserAiPreference {
  final String id;
  final String key;
  final String label;
  final dynamic value;
  final DateTime createdAt;

  const UserAiPreference({
    required this.id,
    required this.key,
    required this.label,
    required this.value,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'key': key,
    'label': label,
    'value': value,
    'createdAt': createdAt.toIso8601String(),
  };

  factory UserAiPreference.fromJson(Map<String, dynamic> json) {
    return UserAiPreference(
      id: json['id'] as String,
      key: json['key'] as String,
      label: json['label'] as String,
      value: json['value'],
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
