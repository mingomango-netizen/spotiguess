import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../text_fold.dart';

/// A search box that only accepts answers from the list, so you can't lose a
/// point to a typo. Once answered correctly it locks and shows the answer.
class GuessField extends StatefulWidget {
  final String label;
  final IconData icon;
  final List<String> options;
  final bool done;
  final String? doneText;

  /// Whether the locked answer was right (a wrong year guess locks too).
  final bool correct;
  final bool enabled;
  final ValueChanged<String> onPick;

  /// When set, this question can't be asked for this song (no info): the box
  /// is grayed out with this text and doesn't count towards the score.
  final String? unavailableText;

  const GuessField({
    super.key,
    required this.label,
    required this.icon,
    required this.options,
    required this.done,
    required this.onPick,
    this.doneText,
    this.correct = true,
    this.enabled = true,
    this.unavailableText,
  });

  @override
  State<GuessField> createState() => _GuessFieldState();
}

class _GuessFieldState extends State<GuessField> {
  TextEditingController? _controller;
  FocusNode? _focus;

  /// The options as people type them: no accents or fancy quotes.
  late List<String> _folded = widget.options.map(foldText).toList();

  /// Whether a suggestion was chosen with the arrow keys.
  bool _arrowUsed = false;

  @override
  void didUpdateWidget(GuessField old) {
    super.didUpdateWidget(old);
    if (!identical(old.options, widget.options)) _folded = widget.options.map(foldText).toList();
  }

  List<String> _matches(String text) {
    final q = foldText(text.trim());
    if (q.isEmpty) return const [];
    final starts = <String>[];
    final contains = <String>[];
    for (var i = 0; i < _folded.length; i++) {
      if (_folded[i].startsWith(q)) {
        starts.add(widget.options[i]);
      } else if (_folded[i].contains(q)) {
        contains.add(widget.options[i]);
      }
    }
    return [...starts, ...contains].take(40).toList();
  }

  void _pick(String v) {
    widget.onPick(v);
    _controller?.clear();
    _focus?.unfocus();
  }

  /// Enter picks a suggestion only when it's clear which one is meant, so it
  /// can't cost a guess by accident.
  void _submit(String text, VoidCallback pickHighlighted) {
    final m = _matches(text);
    if (m.isEmpty) return;
    if (_arrowUsed) return pickHighlighted();
    final exact = m.where((o) => foldText(o) == foldText(text.trim())).toList();
    if (exact.length == 1) {
      _pick(exact.single);
    } else if (m.length == 1) {
      _pick(m.single);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (widget.unavailableText != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          border: Border.all(color: cs.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          Icon(widget.icon, size: 20, color: cs.outline),
          const SizedBox(width: 12),
          Expanded(child: Text(widget.unavailableText!, style: TextStyle(color: cs.outline))),
        ]),
      );
    }
    if (widget.done) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: cs.primaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          Icon(widget.icon, size: 20, color: cs.onPrimaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(widget.doneText ?? '',
                style: TextStyle(color: cs.onPrimaryContainer, fontWeight: FontWeight.w600)),
          ),
          Icon(widget.correct ? Icons.check_circle : Icons.cancel, color: cs.onPrimaryContainer),
        ]),
      );
    }
    return Autocomplete<String>(
      optionsBuilder: (value) => _matches(value.text),
      onSelected: _pick,
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
        _controller = controller;
        _focus = focusNode;
        return Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (_, e) {
            if (e.logicalKey == LogicalKeyboardKey.arrowDown || e.logicalKey == LogicalKeyboardKey.arrowUp) {
              _arrowUsed = true;
            }
            return KeyEventResult.ignored;
          },
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            enabled: widget.enabled,
            onChanged: (_) => _arrowUsed = false,
            // Keep the keyboard and suggestions open when Enter picks nothing.
            onEditingComplete: () {},
            onSubmitted: (text) => _submit(text, onSubmitted),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: Icon(widget.icon),
              labelText: widget.label,
              hintText: 'Start typing and pick from the list',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        );
      },
    );
  }
}
