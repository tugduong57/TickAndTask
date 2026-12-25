import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('tick_and_task/app');

/// SHA-1 of the key the installed APK is signed with (Android only), to
/// compare with the Android OAuth client in Google Cloud. Null elsewhere
/// or when it cannot be read.
Future<String?> appSigningSha1() async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<String>('signingSha1');
  } on Object {
    return null;
  }
}
