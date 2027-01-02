import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Registers a configured Android device for a local Firebase Console check.
Future<void> prepareFirebaseMessagingCheck() async {
  const enabled = bool.fromEnvironment('FIREBASE_MESSAGING_CHECK');
  if (!enabled ||
      !kDebugMode ||
      kIsWeb ||
      defaultTargetPlatform != TargetPlatform.android) {
    return;
  }

  try {
    await Firebase.initializeApp();
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission();
    if (settings.authorizationStatus != AuthorizationStatus.authorized) {
      debugPrint('Firebase check: notification permission was not granted.');
      return;
    }

    // The Firebase Console test form takes an FCM registration token.
    // ignore: deprecated_member_use
    final token = await messaging.getToken();
    // Use a local debugger to inspect the token for the console check.
    debugPrint(token == null
        ? 'Firebase check: no registration token was returned.'
        : 'Firebase check: device registered for notifications.');
  } on FirebaseException catch (error) {
    debugPrint('Firebase check failed (${error.code}).');
  } on PlatformException catch (error) {
    debugPrint('Firebase check failed (${error.code}).');
  } catch (error) {
    debugPrint('Firebase check failed (${error.runtimeType}).');
  }
}
