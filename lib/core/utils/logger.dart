import 'package:flutter/foundation.dart';

// Centralised logger. Strips all output in release builds.
class Log {
  static void d(String tag, String message) {
    if (kDebugMode) {
      // ignore: avoid_print
      print('[$tag] $message');
    }
  }
}
