import 'dart:io' show Platform;

/// dart:io platforms. The Android emulator reaches the host as 10.0.2.2; iOS
/// simulator and desktop share the host network so localhost works.
String platformBaseUrl() =>
    Platform.isAndroid ? 'http://10.0.2.2:4000' : 'http://localhost:4000';
