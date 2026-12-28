import 'dart:js_interop';

@JS('lifeos')
external _Browser get _browser;

extension type _Browser(JSObject _) implements JSObject {
  external JSPromise<JSString> pushStatus();
  external JSPromise<JSString> subscribe(String publicKey);
  external JSPromise<JSString> unsubscribe();
  external void onRoute(JSFunction callback);
  external String load(String key);
  external void store(String key, String value);
  external String timezone();
  external String device();
  external void openUrl(String url);
  external JSPromise<JSBoolean> share(String text);
  external void download(String name, String text, String type);
  external JSPromise<JSString> pickFile();
  external JSPromise<JSString> encrypt(String text, String password);
  external JSPromise<JSString> decrypt(String file, String password);
  external JSPromise<JSBoolean> diaryUnlock(String passphrase, String sample);
  external bool diaryOpen();
  external void diaryLock();
  external JSPromise<JSString> diaryEncrypt(String text);
  external JSPromise<JSString> diaryDecrypt(String box);
  external JSPromise<JSAny?> copy(String text);
  external void openGPay();
}

/// Browser features, implemented in web/lifeos.js.
abstract final class Platform {
  /// One of `unsupported`, `denied`, `off` or `on`.
  static Future<String> pushStatus() async => (await _browser.pushStatus().toDart).toDart;
  static Future<String> subscribe(String key) async => (await _browser.subscribe(key).toDart).toDart;
  static Future<String> unsubscribe() async => (await _browser.unsubscribe().toDart).toDart;
  static void onRoute(void Function(String) go) => _browser.onRoute(((JSString r) => go(r.toDart)).toJS);

  static String load(String key) => _browser.load(key);
  static void store(String key, String value) => _browser.store(key, value);
  static String get timezone => _browser.timezone();
  static String get device => _browser.device();
  static void openUrl(String url) => _browser.openUrl(url);

  /// False when the browser has no share sheet.
  static Future<bool> share(String text) async => (await _browser.share(text).toDart).toDart;
  static void download(String name, String text, String type) => _browser.download(name, text, type);

  /// The chosen file's text, or an empty string when cancelled.
  static Future<String> pickFile() async => (await _browser.pickFile().toDart).toDart;
  static Future<String> encrypt(String text, String password) async =>
      (await _browser.encrypt(text, password).toDart).toDart;
  static Future<String> decrypt(String file, String password) async =>
      (await _browser.decrypt(file, password).toDart).toDart;

  /// Opens the diary for this page. [sample] is any saved entry, or empty when starting a new diary.
  static Future<bool> diaryUnlock(String passphrase, String sample) async =>
      (await _browser.diaryUnlock(passphrase, sample).toDart).toDart;
  static bool get diaryOpen => _browser.diaryOpen();
  static void diaryLock() => _browser.diaryLock();
  static Future<String> diaryEncrypt(String text) async => (await _browser.diaryEncrypt(text).toDart).toDart;
  static Future<String> diaryDecrypt(String box) async => (await _browser.diaryDecrypt(box).toDart).toDart;

  static Future<void> copy(String text) async => await _browser.copy(text).toDart;
  static void openGPay() => _browser.openGPay();
}
