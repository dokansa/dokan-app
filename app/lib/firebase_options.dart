import 'package:firebase_core/firebase_core.dart';

import 'brand.dart';

/// Firebase project "Dokansa" (dokansa-99b5b). These are public client identifiers
/// (they ship inside every app), not secrets.
class FirebaseConfig {
  /// Live app: com.dokansa.shop. Test builds pass the com.dokansa.shop.test app id.
  static const String appId = String.fromEnvironment(
    'FIREBASE_APP_ID',
    defaultValue: '1:917838520906:android:37e425e664dba2a433fcb3',
  );

  static const String iosAppId = String.fromEnvironment(
    'FIREBASE_IOS_APP_ID',
    defaultValue: '1:917838520906:ios:c61b0e3a5637dd9833fcb3',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBKmtVLfgBJotR2ffg5WH-gwVepuogSyr4',
    appId: appId,
    messagingSenderId: '917838520906',
    projectId: 'dokansa-99b5b',
    storageBucket: 'dokansa-99b5b.firebasestorage.app',
  );

  /// iPhone app sa.dokansa.shop.
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyCFn76ImQJ4h6_Db2I1k_7Cjf4avX96Ax4',
    appId: iosAppId,
    messagingSenderId: '917838520906',
    projectId: 'dokansa-99b5b',
    storageBucket: 'dokansa-99b5b.firebasestorage.app',
    iosBundleId: Brand.iosBundle,
  );
}
