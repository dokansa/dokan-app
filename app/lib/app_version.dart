import 'brand.dart';

/// Version of the app's own code. Raise it with every over-the-air patch or store release.
///
/// The store sends a minimum in its config (WordPress → إعدادات التطبيق → «أقل نسخة»
/// Android / iOS, entered as a whole number such as 8). Apps below it are asked to update
/// before they can continue. A value with dots, like the default 1.0.0, means "no minimum".
const int kAppCode = 10;

/// Play Store / App Store pages for the update button.
/// Package of the Play build this app was built as (set by the Play workflow).
/// The current Play app is sa.dokansa.shop; com.dokansa.myDokansa is the old one being retired.
const String kPlayPackage = String.fromEnvironment('PLAY_PACKAGE', defaultValue: Brand.playId);

/// Where the update button sends Android users: always the current Play app.
const String kPlayStoreId = Brand.playId;
const String kAppStoreUrl = String.fromEnvironment('APP_STORE_URL');
