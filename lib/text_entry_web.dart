import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

final _mobileBrowser =
    RegExp(
      r'Android|iPhone|iPad|iPod',
    ).hasMatch(web.window.navigator.userAgent) ||
    (web.window.navigator.platform.startsWith('Mac') &&
        web.window.navigator.maxTouchPoints > 1);
final _editors = <web.HTMLElement>{};
final _focusedEditor = ValueNotifier<web.HTMLElement?>(null);

// Touch browsers can open their keyboard directly from a tap on an HTML editor.
Widget browserTextField(TextField field) =>
    _mobileBrowser ? _BrowserTextField(field) : field;

Widget keyboardViewport(Widget child) =>
    _mobileBrowser ? _KeyboardViewport(child: child) : child;

void blurBrowserEditor() => _focusedEditor.value?.blur();

class _BrowserTextField extends StatefulWidget {
  const _BrowserTextField(this.field);
  final TextField field;

  @override
  State<_BrowserTextField> createState() => _BrowserTextFieldState();
}

class _BrowserTextFieldState extends State<_BrowserTextField> {
  web.HTMLElement? _editor;
  double _height = 52;

  TextField get _field => widget.field;
  TextEditingController get _controller => _field.controller!;
  bool get _multiline => _field.maxLines != 1;
  bool get _passwordField =>
      _field.autofillHints?.any(
        (hint) =>
            hint == AutofillHints.password || hint == AutofillHints.newPassword,
      ) ??
      false;

  String get _value => _editor!.getProperty<JSString>('value'.toJS).toDart;

  set _value(String text) => _editor!.setProperty('value'.toJS, text.toJS);

  late final _inputListener = ((web.Event event) {
    final composing =
        event.type == 'input' && (event as web.InputEvent).isComposing;
    var text = _value;
    if (_field.maxLength case final maximum? when !composing) {
      if (text.characters.length > maximum) {
        text = text.characters.take(maximum).toString();
        _value = text;
      }
    }
    if (_controller.text != text) {
      final position = _editor!
          .getProperty<JSNumber?>('selectionEnd'.toJS)
          ?.toDartInt;
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(
          offset: (position ?? text.length).clamp(0, text.length),
        ),
      );
    }
    _resize();
  }).toJS;

  late final _focusListener = ((web.Event _) {
    _focusedEditor.value = _editor;
    _updateBorder();
  }).toJS;

  late final _blurListener = ((web.Event _) {
    if (_focusedEditor.value == _editor) _focusedEditor.value = null;
    _updateBorder();
  }).toJS;

  late final _keydownListener = ((web.KeyboardEvent event) {
    if (event.key != 'Enter' ||
        event.isComposing ||
        event.keyCode == 229 ||
        (_multiline && event.shiftKey) ||
        _field.readOnly) {
      return;
    }
    if (_field.textInputAction == TextInputAction.next) {
      final later = _editors.skipWhile((element) => element != _editor).skip(1);
      for (final element in later) {
        if (element.isConnected && !element.hasAttribute('readonly')) {
          event.preventDefault();
          event.stopPropagation();
          element.focus();
          return;
        }
      }
    }
    final submit = _field.onSubmitted;
    if (submit != null) {
      event.preventDefault();
      event.stopPropagation();
      submit(_controller.text);
    }
  }).toJS;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncText);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configureEditor();
  }

  @override
  void didUpdateWidget(covariant _BrowserTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller != oldWidget.field.controller) {
      oldWidget.field.controller?.removeListener(_syncText);
      _controller.addListener(_syncText);
      _syncText();
    }
    _configureEditor();
  }

  void _mountEditor(Object element) {
    final editor = element as web.HTMLElement;
    _editor = editor;
    _editors.add(editor);
    editor.addEventListener('input', _inputListener);
    editor.addEventListener('compositionend', _inputListener);
    editor.addEventListener('focus', _focusListener);
    editor.addEventListener('blur', _blurListener);
    editor.addEventListener('keydown', _keydownListener);
    _configureEditor();
    _value = _controller.text;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _resize();
    });
  }

  String _css(Color color) =>
      '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

  void _configureEditor() {
    final editor = _editor;
    if (editor == null) return;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = _field.decoration?.labelText ?? '';
    if (!_multiline) {
      final type = _field.obscureText ? 'password' : 'text';
      if (editor.getAttribute('type') != type) {
        editor.setAttribute('type', type);
      }
    } else {
      editor.setAttribute('rows', '1');
    }
    editor
      ..setAttribute('data-family-input', '')
      ..setAttribute('aria-label', label)
      ..setAttribute('placeholder', label)
      ..setAttribute('inputmode', 'text')
      ..setAttribute('autocapitalize', _field.textCapitalization.name)
      ..setAttribute('autocorrect', _field.autocorrect == false ? 'off' : 'on')
      ..setAttribute('spellcheck', '${_field.enableSuggestions}')
      ..setAttribute(
        'autocomplete',
        switch (_field.autofillHints?.firstOrNull) {
          AutofillHints.username => 'username',
          AutofillHints.password => 'current-password',
          AutofillHints.newPassword => 'new-password',
          _ => 'off',
        },
      )
      ..setAttribute('enterkeyhint', switch (_field.textInputAction) {
        TextInputAction.next => 'next',
        TextInputAction.send => 'send',
        _ => 'done',
      });
    if (_field.readOnly) {
      editor.setAttribute('readonly', '');
    } else {
      editor.removeAttribute('readonly');
    }
    final fontSize = math.max(16.0, MediaQuery.textScalerOf(context).scale(16));
    editor.style.cssText =
        '''
      display: block; box-sizing: border-box; width: 100%; height: 100%;
      min-width: 0; padding: 11px 14px; margin: 0;
      font: ${fontSize}px/1.4 system-ui, sans-serif;
      color: ${_css(colors.onSurface)};
      caret-color: ${_css(colors.primary)};
      background: ${_css(theme.inputDecorationTheme.fillColor ?? colors.surface)};
      border: 1px solid ${_css(colors.outlineVariant)}; border-radius: 15px;
      outline: none; appearance: none; resize: none; touch-action: manipulation;
      color-scheme: light;
    ''';
    _updateBorder();
  }

  void _updateBorder() {
    final editor = _editor;
    if (editor == null) return;
    final colors = Theme.of(context).colorScheme;
    final focused = _focusedEditor.value == editor;
    editor.style.borderColor = _css(
      focused ? colors.primary : colors.outlineVariant,
    );
    editor.style.boxShadow = focused
        ? 'inset 0 0 0 1px ${_css(colors.primary)}'
        : 'none';
  }

  void _syncText() {
    if (_editor == null || _value == _controller.text) return;
    _value = _controller.text;
    _resize();
  }

  void _resize() {
    final editor = _editor;
    if (!_multiline || !mounted || editor == null || !editor.isConnected) {
      return;
    }
    editor.style.height = '1px';
    final lineHeight =
        math.max(16.0, MediaQuery.textScalerOf(context).scale(16)) * 1.4;
    final height = (editor.scrollHeight + 2.0)
        .clamp(52.0, math.max(52.0, lineHeight * _field.maxLines! + 24))
        .toDouble();
    editor.style.height = '100%';
    if (height != _height) setState(() => _height = height);
  }

  @override
  void dispose() {
    final editor = _editor;
    if (editor != null) {
      _editors.remove(editor);
      editor.removeEventListener('input', _inputListener);
      editor.removeEventListener('compositionend', _inputListener);
      editor.removeEventListener('focus', _focusListener);
      editor.removeEventListener('blur', _blurListener);
      editor.removeEventListener('keydown', _keydownListener);
      if (_focusedEditor.value == editor) {
        editor.blur();
        // Disposal can occur during layout. Let the viewport update afterwards.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_focusedEditor.value == editor) _focusedEditor.value = null;
        });
      }
    }
    _controller.removeListener(_syncText);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = SizedBox(
      height: math.max(
        _height,
        MediaQuery.textScalerOf(context).scale(16) * 1.4 + 24,
      ),
      child: HtmlElementView.fromTagName(
        tagName: _multiline ? 'textarea' : 'input',
        onElementCreated: _mountEditor,
      ),
    );
    final suffix = _field.decoration?.suffixIcon;
    return suffix == null || !_passwordField
        ? editor
        : Row(
            children: [
              Expanded(child: editor),
              const SizedBox(width: 4),
              suffix,
            ],
          );
  }
}

class _KeyboardViewport extends StatefulWidget {
  const _KeyboardViewport({required this.child});
  final Widget child;

  @override
  State<_KeyboardViewport> createState() => _KeyboardViewportState();
}

class _KeyboardViewportState extends State<_KeyboardViewport> {
  final viewport = web.window.visualViewport;
  bool _frameScheduled = false;

  late final _viewportListener = ((web.Event _) => _scheduleLayout()).toJS;

  @override
  void initState() {
    super.initState();
    viewport?.addEventListener('resize', _viewportListener);
    viewport?.addEventListener('scroll', _viewportListener);
    _focusedEditor.addListener(_scheduleLayout);
  }

  void _scheduleLayout() {
    if (_frameScheduled || !mounted) return;
    _frameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _frameScheduled = false;
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _focusedEditor.removeListener(_scheduleLayout);
    viewport?.removeEventListener('resize', _viewportListener);
    viewport?.removeEventListener('scroll', _viewportListener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = viewport;
    final media = MediaQuery.of(context);
    // iOS can keep the Flutter view full height when an HTML editor opens the keyboard.
    final bottom =
        visible != null && _focusedEditor.value != null && visible.scale <= 1.01
        ? math.max(
            media.viewInsets.bottom,
            media.size.height - visible.height - visible.offsetTop,
          )
        : media.viewInsets.bottom;
    return MediaQuery(
      data: bottom > media.viewInsets.bottom
          ? media.copyWith(
              viewInsets: media.viewInsets.copyWith(bottom: bottom),
              padding: media.padding.copyWith(
                bottom: math.max(0, media.viewPadding.bottom - bottom),
              ),
            )
          : media,
      child: widget.child,
    );
  }
}
