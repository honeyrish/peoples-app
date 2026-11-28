import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../screens/add_conversation_screen.dart';
import '../screens/share_intake_screen.dart';
import '../widgets/quick_dialogs.dart';

/// Handles what opens the app from outside: text or chats shared from other
/// apps, the after-call notification and the "Quick note" tile (Android).
class Incoming {
  static const _channel = MethodChannel('peoples_app/intents');

  /// Call once the navigator exists. [navigator] gives the current one.
  static Future<void> init(NavigatorState? Function() navigator) async {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'intent') {
        await _handle(navigator, Map<Object?, Object?>.from(call.arguments as Map));
      }
    });
    try {
      final initial = await _channel.invokeMapMethod<Object?, Object?>('initial');
      if (initial != null) await _handle(navigator, initial);
    } on PlatformException {
      // Nothing shared.
    } on MissingPluginException {
      // Not available (tests).
    }
  }

  static Future<void> _handle(
      NavigatorState? Function() navigator, Map<Object?, Object?> data) async {
    final nav = navigator();
    if (nav == null) return;
    switch (data['type']) {
      case 'share_text':
      case 'share_file':
        final text = (data['text'] as String?) ?? '';
        if (text.trim().isEmpty) return;
        unawaited(nav.push(MaterialPageRoute(
          builder: (_) => ShareIntakeScreen(
            text: text,
            fileName: data['name'] as String?,
            subject: data['subject'] as String?,
          ),
        )));
      case 'share_unsupported':
        ScaffoldMessenger.maybeOf(nav.overlay?.context ?? nav.context)?.showSnackBar(const SnackBar(
            content: Text('Share text, a message or an exported chat ("Without media").')));
      case 'after_call':
        final id = (data['personId'] as num?)?.toInt();
        if (id == null) return;
        final person = await const PeopleRepository().get(id);
        if (person == null) return;
        unawaited(nav.push(MaterialPageRoute(
          builder: (_) =>
              AddConversationScreen(person: person, startVoice: data['voice'] != false),
        )));
      case 'quick_note':
        final person = await pickPerson(nav.overlay?.context ?? nav.context, title: 'Quick note: who is it about?');
        if (person == null) return;
        unawaited(nav.push(MaterialPageRoute(
          builder: (_) => AddConversationScreen(person: person, startVoice: true),
        )));
    }
  }
}

/// After-call notes: settings and permissions (the work is done natively by
/// CallEndReceiver).
class AfterCallNotes {
  static const _channel = MethodChannel('peoples_app/after_call');

  static bool get supported => Platform.isAndroid;

  static Future<bool> enabled() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('enabled') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Turns it on (asking for the phone and call-log permissions) or off.
  /// Returns whether the change took effect.
  static Future<bool> setEnabled(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('setEnabled', on) ?? false;
    } on PlatformException {
      return false;
    }
  }
}
