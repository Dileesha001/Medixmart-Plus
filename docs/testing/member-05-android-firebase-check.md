# Member 05 Android Firebase Messaging experiment

## Android console check

1. Place the Android configuration for Firebase project `medixmart-plus` and application ID `lk.medixmart.plus` in `medixmart_app/android/app/src/debug/google-services.json`. Git ignores this local file.
2. From `medixmart_app`, launch a debug build on an Android device with Google Play services using `flutter run --debug --dart-define=FIREBASE_MESSAGING_CHECK=true`. Allow notifications on the test device.
3. With a local debugger, inspect `token` just after `getToken()` in `prepareFirebaseMessagingCheck`. Use it in the Firebase Console test message form.
4. Put the app in the background without force-stopping it. Send a test notification with fictional content from the console and confirm it appears on the device.

The opt-in enables Google Services processing for the debug variant. Regular Android builds leave that processing disabled.

## Release verification before review

- Build Android debug with the opt-in and the debug configuration, and with the opt-in disabled and the configuration absent.
- Build the Android release with the existing packaging script. Verify that the final APK contains no Firebase project configuration from the debug build.
- Build the Windows release and verify that it starts. Flutter can register Firebase Core on Windows because it is a dependency of this experiment.
- Decide with the team where customer devices will register for notifications. The pharmacy staff app and the customer delivery flow have separate audiences. The Flutter dependencies can add native components to regular builds while the experiment is on this branch.
