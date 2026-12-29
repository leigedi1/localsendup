import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/gen/strings.g.dart';

class EditableDeviceName extends StatefulWidget {
  final String name;
  final Future<void> Function(String) save;
  const EditableDeviceName({required this.name, required this.save});

  @override
  State<EditableDeviceName> createState() => _EditableDeviceNameState();
}

class _EditableDeviceNameState extends State<EditableDeviceName> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _editing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing) unawaited(_submit());
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_editing || _saving) return;
    final name = _controller.text.trim();
    setState(() => _editing = false);
    if (name.isEmpty || name == widget.name) return;
    setState(() => _saving = true);
    try {
      await widget.save(name);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.7);
    if (_editing) {
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => setState(() => _editing = false),
        },
        child: TextField(
          controller: _controller,
          focusNode: _focus,
          autofocus: true,
          textAlign: TextAlign.center,
          maxLength: 48,
          style: style,
          onSubmitted: (_) => _submit(),
          onTapOutside: (_) => _focus.unfocus(),
          decoration: InputDecoration(
            counterText: '',
            suffixIcon: IconButton(onPressed: _submit, icon: const Icon(Icons.check_rounded)),
          ),
        ),
      );
    }
    return Tooltip(
      message: t.up.rename,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _saving
            ? null
            : () {
                _controller.text = widget.name;
                _controller.selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);
                setState(() => _editing = true);
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.name, style: style),
                const SizedBox(width: 10),
                Icon(Icons.edit_outlined, size: 18, color: colors.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
