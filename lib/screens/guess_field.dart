import 'package:flutter/material.dart';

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
      optionsBuilder: (value) {
        final q = value.text.trim().toLowerCase();
        if (q.isEmpty) return const Iterable<String>.empty();
        final starts = <String>[];
        final contains = <String>[];
        for (final o in widget.options) {
          final l = o.toLowerCase();
          if (l.startsWith(q)) {
            starts.add(o);
          } else if (l.contains(q)) {
            contains.add(o);
          }
        }
        return [...starts, ...contains].take(40);
      },
      onSelected: (v) {
        widget.onPick(v);
        _controller?.clear();
        _focus?.unfocus();
      },
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
        _controller = controller;
        _focus = focusNode;
        return TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: widget.enabled,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: Icon(widget.icon),
            labelText: widget.label,
            hintText: 'Start typing and pick from the list',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        );
      },
    );
  }
}
