// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'text_entry_platform.dart'
    if (dart.library.js_interop) 'text_entry_web.dart'
    as platform;

class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.controller,
    required this.decoration,
    this.readOnly = false,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.autofillHints,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.onSubmitted,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final bool readOnly;
  final bool obscureText;
  final bool autocorrect;
  final bool enableSuggestions;
  final Iterable<String>? autofillHints;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final int? minLines;
  final int maxLines;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: controller,
      decoration: decoration,
      readOnly: readOnly,
      obscureText: obscureText,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      autofillHints: autofillHints,
      textCapitalization: textCapitalization,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      minLines: minLines,
      maxLines: maxLines,
      maxLength: maxLength,
      keyboardAppearance: Brightness.light,
    );
    return platform.browserTextField(field);
  }
}

Widget appKeyboardViewport(Widget child) => platform.keyboardViewport(child);

void dismissAppKeyboard(BuildContext context) {
  platform.blurBrowserEditor();
  FocusScope.of(context).unfocus();
}
