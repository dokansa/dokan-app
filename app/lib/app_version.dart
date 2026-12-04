/// Version of the app's own code. Raise it with every over-the-air patch or store release.
///
/// The store sends a minimum in its config (WordPress → إعدادات التطبيق → «أقل نسخة»
/// Android / iOS, entered as a whole number such as 8). Apps below it are asked to update
/// before they can continue. A value with dots, like the default 1.0.0, means "no minimum".
const int kAppCode = 10;

/// Play Store / App Store pages for the update button.
const String kPlayStoreId = 'com.dokansa.myDokansa';
const String kAppStoreUrl = String.fromEnvironment('APP_STORE_URL');
