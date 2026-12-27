// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';

/// Base asset directory where optional bundled demo product images live.
const String kDemoProductAssetDir = 'assets/demo_products';

/// Synthetic shop identity used exclusively for opt-in demo/showcase builds.
abstract final class DemoShopIdentity {
  static const String shopName = 'Annapurna Kirana Store';
  static const String phone = '9800000100';
  static const String address = 'Sector 12 Market, Main Road';
  static const String upiId = 'annapurna.demo@upi';
  static const String ownerPin = '1234';
  static const String managerPin = '2222';
  static const String cashierPin = '3333';
}

/// Immutable seed definition for a trademark-free Indian kirana product.
class DemoProductSeed {
  const DemoProductSeed({
    required this.key,
    required this.name,
    required this.localName,
    required this.unit,
    required this.pricePaise,
    required this.costPaise,
    required this.stockQty,
    required this.lowStockQty,
    required this.assetFileName,
    this.barcode,
    this.active = true,
    this.aliases = const <String>[],
  });

  final String key;
  final String name;
  final String localName;
  final ProductUnit unit;
  final int pricePaise;
  final int costPaise;
  final int stockQty;
  final int lowStockQty;
  final String assetFileName;
  final String? barcode;
  final bool active;
  final List<String> aliases;

  String get assetPath => '$kDemoProductAssetDir/$assetFileName';
}

/// Immutable seed definition for a fictional Khata customer (zero real PII).
class DemoCustomerSeed {
  const DemoCustomerSeed({
    required this.key,
    required this.name,
    this.phone,
    this.creditLimitPaise,
    this.isPinned = false,
  });

  final String key;
  final String name;
  final String? phone;
  final int? creditLimitPaise;
  final bool isPinned;
}

/// Immutable seed definition for a wholesale supplier.
class DemoSupplierSeed {
  const DemoSupplierSeed({
    required this.key,
    required this.name,
    required this.phone,
    required this.notes,
  });

  final String key;
  final String name;
  final String phone;
  final String notes;
}

/// 16 generic, trademark-free Indian kirana items covering loose weighed goods,
/// packed EAN items, low-stock cues, expiry alerts, and inactive catalog tab.
const List<DemoProductSeed> kDemoProducts = <DemoProductSeed>[
  DemoProductSeed(
    key: 'basmati',
    name: 'Classic Basmati Rice',
    localName: 'बासमती चावल',
    unit: ProductUnit.kg,
    pricePaise: 11200,
    costPaise: 9400,
    stockQty: 6000,
    lowStockQty: 10000,
    assetFileName: 'basmati_rice.jpg',
    aliases: <String>['basmati', 'chawal', 'biryani chawal'],
  ),
  DemoProductSeed(
    key: 'kolam',
    name: 'Daily Kolam Rice',
    localName: 'कोलम चावल',
    unit: ProductUnit.kg,
    pricePaise: 7200,
    costPaise: 6000,
    stockQty: 28000,
    lowStockQty: 8000,
    assetFileName: 'kolam_rice.jpg',
    aliases: <String>['kolam', 'chawal', 'rice'],
  ),
  DemoProductSeed(
    key: 'atta',
    name: 'Whole Wheat Atta',
    localName: 'गेहूँ आटा',
    unit: ProductUnit.kg,
    pricePaise: 4400,
    costPaise: 3700,
    stockQty: 55000,
    lowStockQty: 15000,
    assetFileName: 'wheat_atta.jpg',
    aliases: <String>['atta', 'aata', 'gehun'],
  ),
  DemoProductSeed(
    key: 'toor_dal',
    name: 'Unpolished Toor Dal',
    localName: 'अरहर दाल',
    unit: ProductUnit.kg,
    pricePaise: 14800,
    costPaise: 12600,
    stockQty: 3200,
    lowStockQty: 5000,
    assetFileName: 'toor_dal.jpg',
    aliases: <String>['dal', 'toor', 'arhar'],
  ),
  DemoProductSeed(
    key: 'sugar',
    name: 'Refined Crystal Sugar',
    localName: 'चीनी',
    unit: ProductUnit.kg,
    pricePaise: 4400,
    costPaise: 3800,
    stockQty: 42000,
    lowStockQty: 10000,
    assetFileName: 'loose_sugar.jpg',
    aliases: <String>['cheeni', 'chini', 'shakkar', 'sugar'],
  ),
  DemoProductSeed(
    key: 'mustard_oil',
    name: 'Cold-Pressed Mustard Oil',
    localName: 'सरसों तेल',
    unit: ProductUnit.litre,
    pricePaise: 16800,
    costPaise: 14200,
    stockQty: 18000,
    lowStockQty: 5000,
    assetFileName: 'mustard_oil.jpg',
    aliases: <String>['tel', 'sarso', 'oil'],
  ),
  DemoProductSeed(
    key: 'milk',
    name: 'Fresh Toned Milk',
    localName: 'दूध',
    unit: ProductUnit.litre,
    pricePaise: 5800,
    costPaise: 5100,
    stockQty: 12000,
    lowStockQty: 4000,
    assetFileName: 'toned_milk.jpg',
    aliases: <String>['doodh', 'milk'],
  ),
  DemoProductSeed(
    key: 'ghee',
    name: 'Desi Cow Ghee 500ml',
    localName: 'देसी घी',
    unit: ProductUnit.piece,
    pricePaise: 34500,
    costPaise: 29800,
    barcode: '8909900001001',
    stockQty: 11,
    lowStockQty: 4,
    assetFileName: 'pure_ghee.jpg',
    aliases: <String>['ghee', 'desi ghee'],
  ),
  DemoProductSeed(
    key: 'tea',
    name: 'Assam Leaf Tea 250g',
    localName: 'चाय पत्ती',
    unit: ProductUnit.piece,
    pricePaise: 12500,
    costPaise: 10200,
    barcode: '8909900001002',
    stockQty: 16,
    lowStockQty: 5,
    assetFileName: 'assam_tea.jpg',
    aliases: <String>['chai', 'tea', 'patti'],
  ),
  DemoProductSeed(
    key: 'salt',
    name: 'Iodized Table Salt 1kg',
    localName: 'नमक',
    unit: ProductUnit.piece,
    pricePaise: 2800,
    costPaise: 2200,
    barcode: '8909900001003',
    stockQty: 32,
    lowStockQty: 8,
    assetFileName: 'iodized_salt.jpg',
    aliases: <String>['namak', 'salt'],
  ),
  DemoProductSeed(
    key: 'soap',
    name: 'Herbal Neem Soap',
    localName: 'नीम साबुन',
    unit: ProductUnit.piece,
    pricePaise: 3600,
    costPaise: 2800,
    barcode: '8909900001004',
    stockQty: 4,
    lowStockQty: 10,
    assetFileName: 'neem_soap.jpg',
    aliases: <String>['sabun', 'neem', 'soap'],
  ),
  DemoProductSeed(
    key: 'biscuits',
    name: 'Classic Glucose Biscuits',
    localName: 'बिस्कुट',
    unit: ProductUnit.piece,
    pricePaise: 1000,
    costPaise: 800,
    barcode: '8909900001005',
    stockQty: 46,
    lowStockQty: 12,
    assetFileName: 'glucose_biscuits.jpg',
    aliases: <String>['biscuit', 'biskit'],
  ),
  DemoProductSeed(
    key: 'noodles',
    name: 'Instant Masala Noodles',
    localName: 'नूडल्स',
    unit: ProductUnit.piece,
    pricePaise: 1500,
    costPaise: 1200,
    barcode: '8909900001006',
    stockQty: 28,
    lowStockQty: 8,
    assetFileName: 'masala_noodles.jpg',
    aliases: <String>['noodles', 'masala noodles'],
  ),
  DemoProductSeed(
    key: 'turmeric',
    name: 'Haldi Powder 200g',
    localName: 'हल्दी पाउडर',
    unit: ProductUnit.piece,
    pricePaise: 6200,
    costPaise: 4900,
    barcode: '8909900001007',
    stockQty: 19,
    lowStockQty: 5,
    assetFileName: 'turmeric_powder.jpg',
    aliases: <String>['haldi', 'turmeric'],
  ),
  DemoProductSeed(
    key: 'detergent',
    name: 'Detergent Powder 1kg',
    localName: 'डिटर्जेंट',
    unit: ProductUnit.piece,
    pricePaise: 11800,
    costPaise: 9600,
    barcode: '8909900001008',
    stockQty: 14,
    lowStockQty: 4,
    assetFileName: 'laundry_detergent.jpg',
    aliases: <String>['detergent', 'surf', 'washing powder'],
  ),
  DemoProductSeed(
    key: 'chana',
    name: 'Salted Roasted Chana',
    localName: 'भुना चना',
    unit: ProductUnit.kg,
    pricePaise: 16000,
    costPaise: 13000,
    stockQty: 2000,
    lowStockQty: 3000,
    active: false,
    assetFileName: 'roasted_chana.jpg',
    aliases: <String>['chana', 'roasted chana'],
  ),
];

const List<DemoSupplierSeed> kDemoSuppliers = <DemoSupplierSeed>[
  DemoSupplierSeed(
    key: 'grain_hub',
    name: 'Kisan Grain Wholesale',
    phone: '9800000201',
    notes: 'Weekly Tuesday grain & oil delivery',
  ),
  DemoSupplierSeed(
    key: 'fresh_dairy',
    name: 'MorningFresh Dairy Supply',
    phone: '9800000202',
    notes: 'Daily morning milk & ghee stock',
  ),
  DemoSupplierSeed(
    key: 'home_essentials',
    name: 'City Staples Distributors',
    phone: '9800000203',
    notes: 'Packaged snacks, tea & cleaning goods',
  ),
];

const List<DemoCustomerSeed> kDemoCustomers = <DemoCustomerSeed>[
  DemoCustomerSeed(
    key: 'ramesh',
    name: 'Ramesh Kumar',
    phone: '9800000301',
    creditLimitPaise: 250000,
    isPinned: true,
  ),
  DemoCustomerSeed(
    key: 'sunita',
    name: 'Sunita Devi',
    phone: '9800000302',
    creditLimitPaise: 200000,
    isPinned: true,
  ),
  DemoCustomerSeed(
    key: 'mohan',
    name: 'Mohan Lal',
    phone: '9800000303',
    creditLimitPaise: 150000,
  ),
  DemoCustomerSeed(
    key: 'kiran',
    name: 'Kiran Patel',
    phone: '9800000304',
    creditLimitPaise: 100000,
  ),
  DemoCustomerSeed(
    key: 'deepak',
    name: 'Deepak Joshi',
    creditLimitPaise: 80000,
  ),
];
