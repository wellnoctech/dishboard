import 'package:dishboard_domain/dishboard_domain.dart';

import 'database.dart';

/// Restaurant-wide settings edited in the Back Office.
final class AppSettings {
  const AppSettings({
    this.restaurantName = 'My Restaurant',
    this.addressLines = const [],
    this.phone = '',
    this.gstin = '',
    this.taxMode = TaxMode.none,
    this.defaultTaxRateBp = 500,
    this.invoicePrefix = 'INV',
    this.serviceChargeBp = 0,
    this.roundToRupee = true,
    this.billFooter = 'Thank you, visit again',
    this.upiId = '',
    this.utcOffsetMinutes = 330,
    this.cutoverHour = 4,
    this.currencySymbol = '₹',
    this.billLanguage = 'en',
  });

  final String restaurantName;
  final List<String> addressLines;
  final String phone;
  final String gstin;
  final TaxMode taxMode;
  final int defaultTaxRateBp;
  final String invoicePrefix;
  final int serviceChargeBp;
  final bool roundToRupee;
  final String billFooter;
  final String upiId;
  final int utcOffsetMinutes;
  final int cutoverHour;
  final String currencySymbol;
  final String billLanguage;

  List<Charge> get charges => [
    if (serviceChargeBp > 0) Charge.percent('Service charge', serviceChargeBp),
  ];

  Map<String, String> toMap() => {
    'restaurantName': restaurantName,
    'addressLines': addressLines.join('\n'),
    'phone': phone,
    'gstin': gstin,
    'taxMode': taxMode.name,
    'defaultTaxRateBp': '$defaultTaxRateBp',
    'invoicePrefix': invoicePrefix,
    'serviceChargeBp': '$serviceChargeBp',
    'roundToRupee': '$roundToRupee',
    'billFooter': billFooter,
    'upiId': upiId,
    'utcOffsetMinutes': '$utcOffsetMinutes',
    'cutoverHour': '$cutoverHour',
    'currencySymbol': currencySymbol,
    'billLanguage': billLanguage,
  };

  factory AppSettings.fromMap(Map<String, String> m) {
    const d = AppSettings();
    int i(String k, int fallback) => int.tryParse(m[k] ?? '') ?? fallback;
    return AppSettings(
      restaurantName: m['restaurantName'] ?? d.restaurantName,
      addressLines: (m['addressLines'] ?? '')
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .toList(),
      phone: m['phone'] ?? d.phone,
      gstin: m['gstin'] ?? d.gstin,
      taxMode: TaxMode.values.firstWhere(
        (t) => t.name == m['taxMode'],
        orElse: () => d.taxMode,
      ),
      defaultTaxRateBp: i('defaultTaxRateBp', d.defaultTaxRateBp),
      invoicePrefix: m['invoicePrefix'] ?? d.invoicePrefix,
      serviceChargeBp: i('serviceChargeBp', d.serviceChargeBp),
      roundToRupee: (m['roundToRupee'] ?? 'true') == 'true',
      billFooter: m['billFooter'] ?? d.billFooter,
      upiId: m['upiId'] ?? d.upiId,
      utcOffsetMinutes: i('utcOffsetMinutes', d.utcOffsetMinutes),
      cutoverHour: i('cutoverHour', d.cutoverHour),
      currencySymbol: m['currencySymbol'] ?? d.currencySymbol,
      billLanguage: m['billLanguage'] ?? d.billLanguage,
    );
  }
}

class SettingsRepo {
  SettingsRepo(this._db);
  final HubDatabase _db;

  Future<AppSettings> load() async {
    final rows = await _db.select(_db.settings).get();
    return AppSettings.fromMap({for (final r in rows) r.key: r.value});
  }

  Future<void> save(AppSettings s, {String? actor}) {
    return _db.transaction(() async {
      for (final e in s.toMap().entries) {
        await _db
            .into(_db.settings)
            .insertOnConflictUpdate(
              SettingsCompanion.insert(key: e.key, value: e.value),
            );
      }
      await _db.track('settings', 'app', 'upsert', s.toMap());
      await _db.audit('settings.save', actor: actor);
    });
  }

  Future<String?> getRaw(String key) async {
    final row = await (_db.select(
      _db.settings,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setRaw(String key, String value) => _db
      .into(_db.settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}
