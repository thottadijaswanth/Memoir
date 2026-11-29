/// Optional daily reflection prompts. Sections can be skipped, collapsed, edited, or removed.
class ReflectionPrompt {
  const ReflectionPrompt({
    required this.id,
    required this.heading,
    required this.placeholder,
  });

  final String id;
  final String heading;
  final String placeholder;
}

abstract final class ReflectionTemplates {
  static const String dailyTemplateId = 'daily_reflection_v1';

  static const List<ReflectionPrompt> dailyPrompts = [
    ReflectionPrompt(
      id: 'how_was_day',
      heading: 'How was my day?',
      placeholder: 'Let the day settle into words…',
    ),
    ReflectionPrompt(
      id: 'feeling',
      heading: 'What am I feeling?',
      placeholder: 'Name what is present without judging it…',
    ),
    ReflectionPrompt(
      id: 'on_my_mind',
      heading: 'What is on my mind?',
      placeholder: 'Thoughts you want to set down…',
    ),
    ReflectionPrompt(
      id: 'learned',
      heading: 'What did I learn today?',
      placeholder: 'A quiet observation or insight…',
    ),
    ReflectionPrompt(
      id: 'grateful',
      heading: 'What am I grateful for?',
      placeholder: 'Even something small…',
    ),
    ReflectionPrompt(
      id: 'remember',
      heading: 'What do I want to remember?',
      placeholder: 'A moment worth keeping…',
    ),
    ReflectionPrompt(
      id: 'tomorrow',
      heading: 'Tomorrow',
      placeholder: 'How you hope to meet tomorrow…',
    ),
  ];

  /// Builds a gentle Quill Delta document with heading prompts that the user can freely edit or remove.
  static List<Map<String, dynamic>> buildDeltaForPrompts(
    List<ReflectionPrompt> prompts,
  ) {
    final ops = <Map<String, dynamic>>[];
    for (final prompt in prompts) {
      ops.add({'insert': prompt.heading});
      ops.add({
        'insert': '\n',
        'attributes': {'header': 3},
      });
      ops.add({'insert': '\n'});
    }
    if (ops.isEmpty) {
      ops.add({'insert': '\n'});
    }
    return ops;
  }
}
