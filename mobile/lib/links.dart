/// Handing off to another app: the mail app, the Play Store, the share sheet.
///
/// Through the channel MainActivity already has rather than a plugin. TrueBurn does not
/// request the internet permission, and the privacy page says so — every plugin added
/// is one more manifest merged into ours, and this needs three Intents.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show MethodChannel;

import 'domain/help.dart';

const _channel = MethodChannel('trueburn/settings');

/// Each returns whether something actually opened, so the caller can say what to do
/// instead when nothing did — a phone with no mail app, or one without Play.
class Links {
  static Future<bool> sendFeedback() async {
    var info = <String, String>{};
    try {
      info = await _channel.invokeMapMethod<String, String>('appInfo') ?? info;
    } catch (e) {
      // The details are a convenience. Feedback without them is still feedback.
      debugPrint('appInfo failed: $e');
    }
    final draft = feedbackDraft(
      version: info['version'] ?? '',
      device: info['device'] ?? '',
      os: info['os'] ?? '',
    );
    return _open('sendEmail', {
      'to': feedbackEmail,
      'subject': draft.subject,
      'body': draft.body,
    });
  }

  static Future<bool> openStore() => _open('openStore', {'web': storeUrl});

  static Future<bool> share() => _open('shareText', {'text': shareText});

  static Future<bool> _open(String method, Map<String, String> args) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } catch (e) {
      debugPrint('$method failed: $e');
      return false;
    }
  }

  /// Only Android has the other end of the channel.
  static bool get available => Platform.isAndroid;
}
