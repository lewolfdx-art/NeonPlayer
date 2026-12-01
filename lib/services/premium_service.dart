import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'json_store.dart';
import 'premium_secret.dart';

/// The product to create in Play Console (one-time, non-consumable).
const premiumProductId = 'neonplayer_premium';

/// Free users get this many automatic DJ mixes per day.
const freeDjMixesPerDay = 3;

/// Test builds for our own phones (--dart-define=NEON_UNLOCKED=true) have
/// everything unlocked, like the builds shared before Premium existed.
const unlockedBuild = bool.fromEnvironment('NEON_UNLOCKED');

enum CodeResult { ok, invalid, used, network, notConfigured }

const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no look-alikes (O/0, I/1)

/// Premium unlock: a friend code, or a purchase on Google Play.
class PremiumService extends ChangeNotifier {
  PremiumService(this.store);
  final JsonStore store;

  bool isPremium = false;
  String? _code;
  bool _purchased = false;

  /// The owner's master code: unlocks offline, on any phone, as many times as needed.
  bool master = false;

  /// Free Premium trial: when it started (ms since epoch), or null if never used.
  int? _trialStart;
  Timer? _trialTimer;

  // Daily allowance of automatic DJ mixes on the free version.
  String _mixDay = '';
  int _mixCount = 0;

  // Google Play.
  StreamSubscription<List<PurchaseDetails>>? _sub;
  ProductDetails? product;
  bool storeAvailable = false;
  String? storeError;

  String get storePrice => product?.price ?? 'S/ 9.90';

  Future<void> load() async {
    final j = await store.read('premium');
    if (j is Map) {
      _code = j['code'] as String?;
      _purchased = j['bought'] as bool? ?? false;
      _mixDay = j['day'] as String? ?? '';
      _mixCount = j['mixes'] as int? ?? 0;
      master = j['master'] as bool? ?? false;
      _trialStart = j['trial'] as int?;
    }
    _refresh();
    if (Platform.isAndroid) unawaited(_initStore());
  }

  /// Works out Premium from every source. Codes are checked again on every
  /// start, so editing the saved file won't help.
  void _refresh() {
    isPremium = unlockedBuild ||
        _purchased ||
        master ||
        trialActive ||
        (_code != null && validCode(_code!) && !isMasterCode(_code!));
    // Lock again by itself the moment the trial ends.
    _trialTimer?.cancel();
    final left = trialLeft;
    if (left > Duration.zero) _trialTimer = Timer(left, _refresh);
    notifyListeners();
  }

  Future<void> _save() => store.write('premium', {
        'code': _code,
        'bought': _purchased,
        'day': _mixDay,
        'mixes': _mixCount,
        'master': master,
        'trial': _trialStart,
      });

  // ---------------- free trial ----------------

  static const trialLength = Duration(days: 2);

  bool get trialUsed => _trialStart != null;

  Duration get trialLeft {
    final start = _trialStart;
    if (start == null) return Duration.zero;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now < start) return Duration.zero; // clock moved back: the trial is over
    final left = trialLength - Duration(milliseconds: now - start);
    return left.isNegative ? Duration.zero : left;
  }

  bool get trialActive => trialLeft > Duration.zero;

  /// True when Premium comes only from the trial (to show the time left).
  bool get onTrial => trialActive && !_purchased && !master && !unlockedBuild && _code == null;

  /// Starts the 2-day trial. Only once per installation.
  Future<bool> startTrial() async {
    if (trialUsed) return false;
    _trialStart = DateTime.now().millisecondsSinceEpoch;
    await _save();
    _refresh();
    return true;
  }

  // ---------------- master code ----------------

  /// Its letters come from the private secret, so the public code can't reveal it.
  static String get masterCode {
    const body = 'MAESTROX';
    final s = _signature(body);
    return 'NEON-MAES-TROX-${s.substring(0, 4)}-${s.substring(4)}';
  }

  static bool isMasterCode(String input) => normalize(input) == normalize(masterCode);

  /// Lets the owner see the free version without losing the master code.
  Future<void> setMaster(bool on) async {
    master = on;
    await _save();
    _refresh();
  }

  // ---------------- friend codes ----------------

  static String normalize(String input) => input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// Codes look like NEON-ABCD-EFGH-JKLM-NPQR: 8 random letters + 8 of signature.
  static bool validCode(String input) {
    var c = normalize(input);
    if (c.startsWith('NEON')) c = c.substring(4);
    if (c.length != 16) return false;
    return _signature(c.substring(0, 8)) == c.substring(8);
  }

  static String _signature(String body) {
    final digest = Hmac(sha256, utf8.encode(premiumSecret)).convert(utf8.encode(body)).bytes;
    return String.fromCharCodes([for (var i = 0; i < 8; i++) _alphabet.codeUnitAt(digest[i] % _alphabet.length)]);
  }

  /// Identifies this installation to the redeem sheet, so the same phone can
  /// activate again but a different one can't reuse the code.
  Future<String> _installId() async {
    final j = await store.read('install');
    if (j is String && j.isNotEmpty) return j;
    final r = Random.secure();
    final id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await store.write('install', id);
    return id;
  }

  /// Checks the code's signature here, then claims it on the redeem sheet.
  Future<CodeResult> activateCode(String input) async {
    if (isMasterCode(input)) {
      await setMaster(true);
      return CodeResult.ok;
    }
    if (!validCode(input)) return CodeResult.invalid;
    if (premiumRedeemUrl.isEmpty) return CodeResult.notConfigured;
    final code = normalize(input);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final url = Uri.parse(premiumRedeemUrl).replace(queryParameters: {'code': code, 'device': await _installId()});
      final req = await client.getUrl(url);
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      if (body['ok'] != true) return body['reason'] == 'used' ? CodeResult.used : CodeResult.invalid;
    } catch (_) {
      return CodeResult.network;
    } finally {
      client.close();
    }
    _code = code;
    isPremium = true;
    notifyListeners();
    await _save();
    return CodeResult.ok;
  }

  // ---------------- automatic DJ mixes (free version) ----------------

  String get _today {
    final n = DateTime.now();
    return '${n.year}-${n.month}-${n.day}';
  }

  int get djMixesLeft => _mixDay == _today ? (freeDjMixesPerDay - _mixCount).clamp(0, freeDjMixesPerDay) : freeDjMixesPerDay;

  bool get canDjMix => isPremium || djMixesLeft > 0;

  void recordDjMix() {
    if (isPremium) return;
    if (_mixDay != _today) {
      _mixDay = _today;
      _mixCount = 0;
    }
    _mixCount++;
    notifyListeners();
    unawaited(_save());
  }

  // ---------------- Google Play ----------------

  Future<void> _initStore() async {
    try {
      final iap = InAppPurchase.instance;
      storeAvailable = await iap.isAvailable();
      if (!storeAvailable) return;
      _sub = iap.purchaseStream.listen(_onPurchases, onError: (Object e) => storeError = '$e');
      final res = await iap.queryProductDetails({premiumProductId});
      if (res.productDetails.isNotEmpty) product = res.productDetails.first;
      // Brings back a purchase after reinstalling or on a new phone.
      await iap.restorePurchases();
      notifyListeners();
    } catch (e) {
      storeAvailable = false;
      storeError = '$e';
    }
  }

  Future<void> buy() async {
    final p = product;
    if (p == null) return;
    await InAppPurchase.instance.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: p));
  }

  Future<void> restore() => InAppPurchase.instance.restorePurchases();

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final d in list) {
      if (d.productID == premiumProductId && (d.status == PurchaseStatus.purchased || d.status == PurchaseStatus.restored)) {
        _purchased = true;
        isPremium = true;
        await _save();
        notifyListeners();
      }
      if (d.pendingCompletePurchase) await InAppPurchase.instance.completePurchase(d);
    }
  }

  @override
  void dispose() {
    _trialTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
