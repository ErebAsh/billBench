// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $ShopsTable extends Shops with TableInfo<$ShopsTable, ShopRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ShopsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _phoneMeta = const VerificationMeta('phone');
  @override
  late final GeneratedColumn<String> phone = GeneratedColumn<String>(
    'phone',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addressMeta = const VerificationMeta(
    'address',
  );
  @override
  late final GeneratedColumn<String> address = GeneratedColumn<String>(
    'address',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _upiIdMeta = const VerificationMeta('upiId');
  @override
  late final GeneratedColumn<String> upiId = GeneratedColumn<String>(
    'upi_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _languageMeta = const VerificationMeta(
    'language',
  );
  @override
  late final GeneratedColumn<String> language = GeneratedColumn<String>(
    'language',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('en'),
  );
  static const VerificationMeta _pinHashMeta = const VerificationMeta(
    'pinHash',
  );
  @override
  late final GeneratedColumn<String> pinHash = GeneratedColumn<String>(
    'pin_hash',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    phone,
    address,
    upiId,
    language,
    pinHash,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'shop';
  @override
  VerificationContext validateIntegrity(
    Insertable<ShopRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('phone')) {
      context.handle(
        _phoneMeta,
        phone.isAcceptableOrUnknown(data['phone']!, _phoneMeta),
      );
    }
    if (data.containsKey('address')) {
      context.handle(
        _addressMeta,
        address.isAcceptableOrUnknown(data['address']!, _addressMeta),
      );
    }
    if (data.containsKey('upi_id')) {
      context.handle(
        _upiIdMeta,
        upiId.isAcceptableOrUnknown(data['upi_id']!, _upiIdMeta),
      );
    }
    if (data.containsKey('language')) {
      context.handle(
        _languageMeta,
        language.isAcceptableOrUnknown(data['language']!, _languageMeta),
      );
    }
    if (data.containsKey('pin_hash')) {
      context.handle(
        _pinHashMeta,
        pinHash.isAcceptableOrUnknown(data['pin_hash']!, _pinHashMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ShopRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ShopRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      phone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone'],
      ),
      address: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}address'],
      ),
      upiId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}upi_id'],
      ),
      language: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}language'],
      )!,
      pinHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pin_hash'],
      ),
    );
  }

  @override
  $ShopsTable createAlias(String alias) {
    return $ShopsTable(attachedDatabase, alias);
  }
}

class ShopRow extends DataClass implements Insertable<ShopRow> {
  final int id;
  final String name;
  final String? phone;
  final String? address;
  final String? upiId;
  final String language;
  final String? pinHash;
  const ShopRow({
    required this.id,
    required this.name,
    this.phone,
    this.address,
    this.upiId,
    required this.language,
    this.pinHash,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || phone != null) {
      map['phone'] = Variable<String>(phone);
    }
    if (!nullToAbsent || address != null) {
      map['address'] = Variable<String>(address);
    }
    if (!nullToAbsent || upiId != null) {
      map['upi_id'] = Variable<String>(upiId);
    }
    map['language'] = Variable<String>(language);
    if (!nullToAbsent || pinHash != null) {
      map['pin_hash'] = Variable<String>(pinHash);
    }
    return map;
  }

  ShopsCompanion toCompanion(bool nullToAbsent) {
    return ShopsCompanion(
      id: Value(id),
      name: Value(name),
      phone: phone == null && nullToAbsent
          ? const Value.absent()
          : Value(phone),
      address: address == null && nullToAbsent
          ? const Value.absent()
          : Value(address),
      upiId: upiId == null && nullToAbsent
          ? const Value.absent()
          : Value(upiId),
      language: Value(language),
      pinHash: pinHash == null && nullToAbsent
          ? const Value.absent()
          : Value(pinHash),
    );
  }

  factory ShopRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ShopRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      phone: serializer.fromJson<String?>(json['phone']),
      address: serializer.fromJson<String?>(json['address']),
      upiId: serializer.fromJson<String?>(json['upiId']),
      language: serializer.fromJson<String>(json['language']),
      pinHash: serializer.fromJson<String?>(json['pinHash']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'phone': serializer.toJson<String?>(phone),
      'address': serializer.toJson<String?>(address),
      'upiId': serializer.toJson<String?>(upiId),
      'language': serializer.toJson<String>(language),
      'pinHash': serializer.toJson<String?>(pinHash),
    };
  }

  ShopRow copyWith({
    int? id,
    String? name,
    Value<String?> phone = const Value.absent(),
    Value<String?> address = const Value.absent(),
    Value<String?> upiId = const Value.absent(),
    String? language,
    Value<String?> pinHash = const Value.absent(),
  }) => ShopRow(
    id: id ?? this.id,
    name: name ?? this.name,
    phone: phone.present ? phone.value : this.phone,
    address: address.present ? address.value : this.address,
    upiId: upiId.present ? upiId.value : this.upiId,
    language: language ?? this.language,
    pinHash: pinHash.present ? pinHash.value : this.pinHash,
  );
  ShopRow copyWithCompanion(ShopsCompanion data) {
    return ShopRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      phone: data.phone.present ? data.phone.value : this.phone,
      address: data.address.present ? data.address.value : this.address,
      upiId: data.upiId.present ? data.upiId.value : this.upiId,
      language: data.language.present ? data.language.value : this.language,
      pinHash: data.pinHash.present ? data.pinHash.value : this.pinHash,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ShopRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('address: $address, ')
          ..write('upiId: $upiId, ')
          ..write('language: $language, ')
          ..write('pinHash: $pinHash')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, phone, address, upiId, language, pinHash);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ShopRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.phone == this.phone &&
          other.address == this.address &&
          other.upiId == this.upiId &&
          other.language == this.language &&
          other.pinHash == this.pinHash);
}

class ShopsCompanion extends UpdateCompanion<ShopRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<String?> phone;
  final Value<String?> address;
  final Value<String?> upiId;
  final Value<String> language;
  final Value<String?> pinHash;
  const ShopsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.phone = const Value.absent(),
    this.address = const Value.absent(),
    this.upiId = const Value.absent(),
    this.language = const Value.absent(),
    this.pinHash = const Value.absent(),
  });
  ShopsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.phone = const Value.absent(),
    this.address = const Value.absent(),
    this.upiId = const Value.absent(),
    this.language = const Value.absent(),
    this.pinHash = const Value.absent(),
  }) : name = Value(name);
  static Insertable<ShopRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? phone,
    Expression<String>? address,
    Expression<String>? upiId,
    Expression<String>? language,
    Expression<String>? pinHash,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (phone != null) 'phone': phone,
      if (address != null) 'address': address,
      if (upiId != null) 'upi_id': upiId,
      if (language != null) 'language': language,
      if (pinHash != null) 'pin_hash': pinHash,
    });
  }

  ShopsCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String?>? phone,
    Value<String?>? address,
    Value<String?>? upiId,
    Value<String>? language,
    Value<String?>? pinHash,
  }) {
    return ShopsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      upiId: upiId ?? this.upiId,
      language: language ?? this.language,
      pinHash: pinHash ?? this.pinHash,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (phone.present) {
      map['phone'] = Variable<String>(phone.value);
    }
    if (address.present) {
      map['address'] = Variable<String>(address.value);
    }
    if (upiId.present) {
      map['upi_id'] = Variable<String>(upiId.value);
    }
    if (language.present) {
      map['language'] = Variable<String>(language.value);
    }
    if (pinHash.present) {
      map['pin_hash'] = Variable<String>(pinHash.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ShopsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('address: $address, ')
          ..write('upiId: $upiId, ')
          ..write('language: $language, ')
          ..write('pinHash: $pinHash')
          ..write(')'))
        .toString();
  }
}

class $ProductsTable extends Products
    with TableInfo<$ProductsTable, ProductRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProductsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localNameMeta = const VerificationMeta(
    'localName',
  );
  @override
  late final GeneratedColumn<String> localName = GeneratedColumn<String>(
    'local_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _unitMeta = const VerificationMeta('unit');
  @override
  late final GeneratedColumn<String> unit = GeneratedColumn<String>(
    'unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pricePaiseMeta = const VerificationMeta(
    'pricePaise',
  );
  @override
  late final GeneratedColumn<int> pricePaise = GeneratedColumn<int>(
    'price_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _costPaiseMeta = const VerificationMeta(
    'costPaise',
  );
  @override
  late final GeneratedColumn<int> costPaise = GeneratedColumn<int>(
    'cost_paise',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _barcodeMeta = const VerificationMeta(
    'barcode',
  );
  @override
  late final GeneratedColumn<String> barcode = GeneratedColumn<String>(
    'barcode',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _stockQtyMeta = const VerificationMeta(
    'stockQty',
  );
  @override
  late final GeneratedColumn<int> stockQty = GeneratedColumn<int>(
    'stock_qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lowStockQtyMeta = const VerificationMeta(
    'lowStockQty',
  );
  @override
  late final GeneratedColumn<int> lowStockQty = GeneratedColumn<int>(
    'low_stock_qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _imagePathMeta = const VerificationMeta(
    'imagePath',
  );
  @override
  late final GeneratedColumn<String> imagePath = GeneratedColumn<String>(
    'image_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _activeMeta = const VerificationMeta('active');
  @override
  late final GeneratedColumn<bool> active = GeneratedColumn<bool>(
    'active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    localName,
    unit,
    pricePaise,
    costPaise,
    barcode,
    stockQty,
    lowStockQty,
    imagePath,
    active,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'products';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProductRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('local_name')) {
      context.handle(
        _localNameMeta,
        localName.isAcceptableOrUnknown(data['local_name']!, _localNameMeta),
      );
    }
    if (data.containsKey('unit')) {
      context.handle(
        _unitMeta,
        unit.isAcceptableOrUnknown(data['unit']!, _unitMeta),
      );
    } else if (isInserting) {
      context.missing(_unitMeta);
    }
    if (data.containsKey('price_paise')) {
      context.handle(
        _pricePaiseMeta,
        pricePaise.isAcceptableOrUnknown(data['price_paise']!, _pricePaiseMeta),
      );
    } else if (isInserting) {
      context.missing(_pricePaiseMeta);
    }
    if (data.containsKey('cost_paise')) {
      context.handle(
        _costPaiseMeta,
        costPaise.isAcceptableOrUnknown(data['cost_paise']!, _costPaiseMeta),
      );
    }
    if (data.containsKey('barcode')) {
      context.handle(
        _barcodeMeta,
        barcode.isAcceptableOrUnknown(data['barcode']!, _barcodeMeta),
      );
    }
    if (data.containsKey('stock_qty')) {
      context.handle(
        _stockQtyMeta,
        stockQty.isAcceptableOrUnknown(data['stock_qty']!, _stockQtyMeta),
      );
    }
    if (data.containsKey('low_stock_qty')) {
      context.handle(
        _lowStockQtyMeta,
        lowStockQty.isAcceptableOrUnknown(
          data['low_stock_qty']!,
          _lowStockQtyMeta,
        ),
      );
    }
    if (data.containsKey('image_path')) {
      context.handle(
        _imagePathMeta,
        imagePath.isAcceptableOrUnknown(data['image_path']!, _imagePathMeta),
      );
    }
    if (data.containsKey('active')) {
      context.handle(
        _activeMeta,
        active.isAcceptableOrUnknown(data['active']!, _activeMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ProductRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProductRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      localName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_name'],
      ),
      unit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}unit'],
      )!,
      pricePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}price_paise'],
      )!,
      costPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cost_paise'],
      ),
      barcode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}barcode'],
      ),
      stockQty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}stock_qty'],
      )!,
      lowStockQty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}low_stock_qty'],
      )!,
      imagePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}image_path'],
      ),
      active: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}active'],
      )!,
    );
  }

  @override
  $ProductsTable createAlias(String alias) {
    return $ProductsTable(attachedDatabase, alias);
  }
}

class ProductRow extends DataClass implements Insertable<ProductRow> {
  final int id;
  final String name;
  final String? localName;
  final String unit;
  final int pricePaise;
  final int? costPaise;
  final String? barcode;
  final int stockQty;
  final int lowStockQty;
  final String? imagePath;
  final bool active;
  const ProductRow({
    required this.id,
    required this.name,
    this.localName,
    required this.unit,
    required this.pricePaise,
    this.costPaise,
    this.barcode,
    required this.stockQty,
    required this.lowStockQty,
    this.imagePath,
    required this.active,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || localName != null) {
      map['local_name'] = Variable<String>(localName);
    }
    map['unit'] = Variable<String>(unit);
    map['price_paise'] = Variable<int>(pricePaise);
    if (!nullToAbsent || costPaise != null) {
      map['cost_paise'] = Variable<int>(costPaise);
    }
    if (!nullToAbsent || barcode != null) {
      map['barcode'] = Variable<String>(barcode);
    }
    map['stock_qty'] = Variable<int>(stockQty);
    map['low_stock_qty'] = Variable<int>(lowStockQty);
    if (!nullToAbsent || imagePath != null) {
      map['image_path'] = Variable<String>(imagePath);
    }
    map['active'] = Variable<bool>(active);
    return map;
  }

  ProductsCompanion toCompanion(bool nullToAbsent) {
    return ProductsCompanion(
      id: Value(id),
      name: Value(name),
      localName: localName == null && nullToAbsent
          ? const Value.absent()
          : Value(localName),
      unit: Value(unit),
      pricePaise: Value(pricePaise),
      costPaise: costPaise == null && nullToAbsent
          ? const Value.absent()
          : Value(costPaise),
      barcode: barcode == null && nullToAbsent
          ? const Value.absent()
          : Value(barcode),
      stockQty: Value(stockQty),
      lowStockQty: Value(lowStockQty),
      imagePath: imagePath == null && nullToAbsent
          ? const Value.absent()
          : Value(imagePath),
      active: Value(active),
    );
  }

  factory ProductRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProductRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      localName: serializer.fromJson<String?>(json['localName']),
      unit: serializer.fromJson<String>(json['unit']),
      pricePaise: serializer.fromJson<int>(json['pricePaise']),
      costPaise: serializer.fromJson<int?>(json['costPaise']),
      barcode: serializer.fromJson<String?>(json['barcode']),
      stockQty: serializer.fromJson<int>(json['stockQty']),
      lowStockQty: serializer.fromJson<int>(json['lowStockQty']),
      imagePath: serializer.fromJson<String?>(json['imagePath']),
      active: serializer.fromJson<bool>(json['active']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'localName': serializer.toJson<String?>(localName),
      'unit': serializer.toJson<String>(unit),
      'pricePaise': serializer.toJson<int>(pricePaise),
      'costPaise': serializer.toJson<int?>(costPaise),
      'barcode': serializer.toJson<String?>(barcode),
      'stockQty': serializer.toJson<int>(stockQty),
      'lowStockQty': serializer.toJson<int>(lowStockQty),
      'imagePath': serializer.toJson<String?>(imagePath),
      'active': serializer.toJson<bool>(active),
    };
  }

  ProductRow copyWith({
    int? id,
    String? name,
    Value<String?> localName = const Value.absent(),
    String? unit,
    int? pricePaise,
    Value<int?> costPaise = const Value.absent(),
    Value<String?> barcode = const Value.absent(),
    int? stockQty,
    int? lowStockQty,
    Value<String?> imagePath = const Value.absent(),
    bool? active,
  }) => ProductRow(
    id: id ?? this.id,
    name: name ?? this.name,
    localName: localName.present ? localName.value : this.localName,
    unit: unit ?? this.unit,
    pricePaise: pricePaise ?? this.pricePaise,
    costPaise: costPaise.present ? costPaise.value : this.costPaise,
    barcode: barcode.present ? barcode.value : this.barcode,
    stockQty: stockQty ?? this.stockQty,
    lowStockQty: lowStockQty ?? this.lowStockQty,
    imagePath: imagePath.present ? imagePath.value : this.imagePath,
    active: active ?? this.active,
  );
  ProductRow copyWithCompanion(ProductsCompanion data) {
    return ProductRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      localName: data.localName.present ? data.localName.value : this.localName,
      unit: data.unit.present ? data.unit.value : this.unit,
      pricePaise: data.pricePaise.present
          ? data.pricePaise.value
          : this.pricePaise,
      costPaise: data.costPaise.present ? data.costPaise.value : this.costPaise,
      barcode: data.barcode.present ? data.barcode.value : this.barcode,
      stockQty: data.stockQty.present ? data.stockQty.value : this.stockQty,
      lowStockQty: data.lowStockQty.present
          ? data.lowStockQty.value
          : this.lowStockQty,
      imagePath: data.imagePath.present ? data.imagePath.value : this.imagePath,
      active: data.active.present ? data.active.value : this.active,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProductRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('localName: $localName, ')
          ..write('unit: $unit, ')
          ..write('pricePaise: $pricePaise, ')
          ..write('costPaise: $costPaise, ')
          ..write('barcode: $barcode, ')
          ..write('stockQty: $stockQty, ')
          ..write('lowStockQty: $lowStockQty, ')
          ..write('imagePath: $imagePath, ')
          ..write('active: $active')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    localName,
    unit,
    pricePaise,
    costPaise,
    barcode,
    stockQty,
    lowStockQty,
    imagePath,
    active,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProductRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.localName == this.localName &&
          other.unit == this.unit &&
          other.pricePaise == this.pricePaise &&
          other.costPaise == this.costPaise &&
          other.barcode == this.barcode &&
          other.stockQty == this.stockQty &&
          other.lowStockQty == this.lowStockQty &&
          other.imagePath == this.imagePath &&
          other.active == this.active);
}

class ProductsCompanion extends UpdateCompanion<ProductRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<String?> localName;
  final Value<String> unit;
  final Value<int> pricePaise;
  final Value<int?> costPaise;
  final Value<String?> barcode;
  final Value<int> stockQty;
  final Value<int> lowStockQty;
  final Value<String?> imagePath;
  final Value<bool> active;
  const ProductsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.localName = const Value.absent(),
    this.unit = const Value.absent(),
    this.pricePaise = const Value.absent(),
    this.costPaise = const Value.absent(),
    this.barcode = const Value.absent(),
    this.stockQty = const Value.absent(),
    this.lowStockQty = const Value.absent(),
    this.imagePath = const Value.absent(),
    this.active = const Value.absent(),
  });
  ProductsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.localName = const Value.absent(),
    required String unit,
    required int pricePaise,
    this.costPaise = const Value.absent(),
    this.barcode = const Value.absent(),
    this.stockQty = const Value.absent(),
    this.lowStockQty = const Value.absent(),
    this.imagePath = const Value.absent(),
    this.active = const Value.absent(),
  }) : name = Value(name),
       unit = Value(unit),
       pricePaise = Value(pricePaise);
  static Insertable<ProductRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? localName,
    Expression<String>? unit,
    Expression<int>? pricePaise,
    Expression<int>? costPaise,
    Expression<String>? barcode,
    Expression<int>? stockQty,
    Expression<int>? lowStockQty,
    Expression<String>? imagePath,
    Expression<bool>? active,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (localName != null) 'local_name': localName,
      if (unit != null) 'unit': unit,
      if (pricePaise != null) 'price_paise': pricePaise,
      if (costPaise != null) 'cost_paise': costPaise,
      if (barcode != null) 'barcode': barcode,
      if (stockQty != null) 'stock_qty': stockQty,
      if (lowStockQty != null) 'low_stock_qty': lowStockQty,
      if (imagePath != null) 'image_path': imagePath,
      if (active != null) 'active': active,
    });
  }

  ProductsCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String?>? localName,
    Value<String>? unit,
    Value<int>? pricePaise,
    Value<int?>? costPaise,
    Value<String?>? barcode,
    Value<int>? stockQty,
    Value<int>? lowStockQty,
    Value<String?>? imagePath,
    Value<bool>? active,
  }) {
    return ProductsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      localName: localName ?? this.localName,
      unit: unit ?? this.unit,
      pricePaise: pricePaise ?? this.pricePaise,
      costPaise: costPaise ?? this.costPaise,
      barcode: barcode ?? this.barcode,
      stockQty: stockQty ?? this.stockQty,
      lowStockQty: lowStockQty ?? this.lowStockQty,
      imagePath: imagePath ?? this.imagePath,
      active: active ?? this.active,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (localName.present) {
      map['local_name'] = Variable<String>(localName.value);
    }
    if (unit.present) {
      map['unit'] = Variable<String>(unit.value);
    }
    if (pricePaise.present) {
      map['price_paise'] = Variable<int>(pricePaise.value);
    }
    if (costPaise.present) {
      map['cost_paise'] = Variable<int>(costPaise.value);
    }
    if (barcode.present) {
      map['barcode'] = Variable<String>(barcode.value);
    }
    if (stockQty.present) {
      map['stock_qty'] = Variable<int>(stockQty.value);
    }
    if (lowStockQty.present) {
      map['low_stock_qty'] = Variable<int>(lowStockQty.value);
    }
    if (imagePath.present) {
      map['image_path'] = Variable<String>(imagePath.value);
    }
    if (active.present) {
      map['active'] = Variable<bool>(active.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProductsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('localName: $localName, ')
          ..write('unit: $unit, ')
          ..write('pricePaise: $pricePaise, ')
          ..write('costPaise: $costPaise, ')
          ..write('barcode: $barcode, ')
          ..write('stockQty: $stockQty, ')
          ..write('lowStockQty: $lowStockQty, ')
          ..write('imagePath: $imagePath, ')
          ..write('active: $active')
          ..write(')'))
        .toString();
  }
}

class $ProductAliasesTable extends ProductAliases
    with TableInfo<$ProductAliasesTable, ProductAliasRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProductAliasesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _aliasMeta = const VerificationMeta('alias');
  @override
  late final GeneratedColumn<String> alias = GeneratedColumn<String>(
    'alias',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _languageMeta = const VerificationMeta(
    'language',
  );
  @override
  late final GeneratedColumn<String> language = GeneratedColumn<String>(
    'language',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, productId, alias, language];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'product_aliases';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProductAliasRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('alias')) {
      context.handle(
        _aliasMeta,
        alias.isAcceptableOrUnknown(data['alias']!, _aliasMeta),
      );
    } else if (isInserting) {
      context.missing(_aliasMeta);
    }
    if (data.containsKey('language')) {
      context.handle(
        _languageMeta,
        language.isAcceptableOrUnknown(data['language']!, _languageMeta),
      );
    } else if (isInserting) {
      context.missing(_languageMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {productId, alias},
  ];
  @override
  ProductAliasRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProductAliasRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      alias: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}alias'],
      )!,
      language: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}language'],
      )!,
    );
  }

  @override
  $ProductAliasesTable createAlias(String alias) {
    return $ProductAliasesTable(attachedDatabase, alias);
  }
}

class ProductAliasRow extends DataClass implements Insertable<ProductAliasRow> {
  final int id;
  final int productId;
  final String alias;
  final String language;
  const ProductAliasRow({
    required this.id,
    required this.productId,
    required this.alias,
    required this.language,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['product_id'] = Variable<int>(productId);
    map['alias'] = Variable<String>(alias);
    map['language'] = Variable<String>(language);
    return map;
  }

  ProductAliasesCompanion toCompanion(bool nullToAbsent) {
    return ProductAliasesCompanion(
      id: Value(id),
      productId: Value(productId),
      alias: Value(alias),
      language: Value(language),
    );
  }

  factory ProductAliasRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProductAliasRow(
      id: serializer.fromJson<int>(json['id']),
      productId: serializer.fromJson<int>(json['productId']),
      alias: serializer.fromJson<String>(json['alias']),
      language: serializer.fromJson<String>(json['language']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'productId': serializer.toJson<int>(productId),
      'alias': serializer.toJson<String>(alias),
      'language': serializer.toJson<String>(language),
    };
  }

  ProductAliasRow copyWith({
    int? id,
    int? productId,
    String? alias,
    String? language,
  }) => ProductAliasRow(
    id: id ?? this.id,
    productId: productId ?? this.productId,
    alias: alias ?? this.alias,
    language: language ?? this.language,
  );
  ProductAliasRow copyWithCompanion(ProductAliasesCompanion data) {
    return ProductAliasRow(
      id: data.id.present ? data.id.value : this.id,
      productId: data.productId.present ? data.productId.value : this.productId,
      alias: data.alias.present ? data.alias.value : this.alias,
      language: data.language.present ? data.language.value : this.language,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProductAliasRow(')
          ..write('id: $id, ')
          ..write('productId: $productId, ')
          ..write('alias: $alias, ')
          ..write('language: $language')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, productId, alias, language);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProductAliasRow &&
          other.id == this.id &&
          other.productId == this.productId &&
          other.alias == this.alias &&
          other.language == this.language);
}

class ProductAliasesCompanion extends UpdateCompanion<ProductAliasRow> {
  final Value<int> id;
  final Value<int> productId;
  final Value<String> alias;
  final Value<String> language;
  const ProductAliasesCompanion({
    this.id = const Value.absent(),
    this.productId = const Value.absent(),
    this.alias = const Value.absent(),
    this.language = const Value.absent(),
  });
  ProductAliasesCompanion.insert({
    this.id = const Value.absent(),
    required int productId,
    required String alias,
    required String language,
  }) : productId = Value(productId),
       alias = Value(alias),
       language = Value(language);
  static Insertable<ProductAliasRow> custom({
    Expression<int>? id,
    Expression<int>? productId,
    Expression<String>? alias,
    Expression<String>? language,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (productId != null) 'product_id': productId,
      if (alias != null) 'alias': alias,
      if (language != null) 'language': language,
    });
  }

  ProductAliasesCompanion copyWith({
    Value<int>? id,
    Value<int>? productId,
    Value<String>? alias,
    Value<String>? language,
  }) {
    return ProductAliasesCompanion(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      alias: alias ?? this.alias,
      language: language ?? this.language,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (alias.present) {
      map['alias'] = Variable<String>(alias.value);
    }
    if (language.present) {
      map['language'] = Variable<String>(language.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProductAliasesCompanion(')
          ..write('id: $id, ')
          ..write('productId: $productId, ')
          ..write('alias: $alias, ')
          ..write('language: $language')
          ..write(')'))
        .toString();
  }
}

class $CustomersTable extends Customers
    with TableInfo<$CustomersTable, CustomerRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CustomersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _phoneMeta = const VerificationMeta('phone');
  @override
  late final GeneratedColumn<String> phone = GeneratedColumn<String>(
    'phone',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _creditLimitPaiseMeta = const VerificationMeta(
    'creditLimitPaise',
  );
  @override
  late final GeneratedColumn<int> creditLimitPaise = GeneratedColumn<int>(
    'credit_limit_paise',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isPinnedMeta = const VerificationMeta(
    'isPinned',
  );
  @override
  late final GeneratedColumn<bool> isPinned = GeneratedColumn<bool>(
    'is_pinned',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_pinned" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    phone,
    creditLimitPaise,
    isPinned,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'customers';
  @override
  VerificationContext validateIntegrity(
    Insertable<CustomerRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('phone')) {
      context.handle(
        _phoneMeta,
        phone.isAcceptableOrUnknown(data['phone']!, _phoneMeta),
      );
    }
    if (data.containsKey('credit_limit_paise')) {
      context.handle(
        _creditLimitPaiseMeta,
        creditLimitPaise.isAcceptableOrUnknown(
          data['credit_limit_paise']!,
          _creditLimitPaiseMeta,
        ),
      );
    }
    if (data.containsKey('is_pinned')) {
      context.handle(
        _isPinnedMeta,
        isPinned.isAcceptableOrUnknown(data['is_pinned']!, _isPinnedMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CustomerRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CustomerRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      phone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone'],
      ),
      creditLimitPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}credit_limit_paise'],
      ),
      isPinned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_pinned'],
      )!,
    );
  }

  @override
  $CustomersTable createAlias(String alias) {
    return $CustomersTable(attachedDatabase, alias);
  }
}

class CustomerRow extends DataClass implements Insertable<CustomerRow> {
  final int id;
  final String name;
  final String? phone;
  final int? creditLimitPaise;
  final bool isPinned;
  const CustomerRow({
    required this.id,
    required this.name,
    this.phone,
    this.creditLimitPaise,
    required this.isPinned,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || phone != null) {
      map['phone'] = Variable<String>(phone);
    }
    if (!nullToAbsent || creditLimitPaise != null) {
      map['credit_limit_paise'] = Variable<int>(creditLimitPaise);
    }
    map['is_pinned'] = Variable<bool>(isPinned);
    return map;
  }

  CustomersCompanion toCompanion(bool nullToAbsent) {
    return CustomersCompanion(
      id: Value(id),
      name: Value(name),
      phone: phone == null && nullToAbsent
          ? const Value.absent()
          : Value(phone),
      creditLimitPaise: creditLimitPaise == null && nullToAbsent
          ? const Value.absent()
          : Value(creditLimitPaise),
      isPinned: Value(isPinned),
    );
  }

  factory CustomerRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CustomerRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      phone: serializer.fromJson<String?>(json['phone']),
      creditLimitPaise: serializer.fromJson<int?>(json['creditLimitPaise']),
      isPinned: serializer.fromJson<bool>(json['isPinned']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'phone': serializer.toJson<String?>(phone),
      'creditLimitPaise': serializer.toJson<int?>(creditLimitPaise),
      'isPinned': serializer.toJson<bool>(isPinned),
    };
  }

  CustomerRow copyWith({
    int? id,
    String? name,
    Value<String?> phone = const Value.absent(),
    Value<int?> creditLimitPaise = const Value.absent(),
    bool? isPinned,
  }) => CustomerRow(
    id: id ?? this.id,
    name: name ?? this.name,
    phone: phone.present ? phone.value : this.phone,
    creditLimitPaise: creditLimitPaise.present
        ? creditLimitPaise.value
        : this.creditLimitPaise,
    isPinned: isPinned ?? this.isPinned,
  );
  CustomerRow copyWithCompanion(CustomersCompanion data) {
    return CustomerRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      phone: data.phone.present ? data.phone.value : this.phone,
      creditLimitPaise: data.creditLimitPaise.present
          ? data.creditLimitPaise.value
          : this.creditLimitPaise,
      isPinned: data.isPinned.present ? data.isPinned.value : this.isPinned,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CustomerRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('creditLimitPaise: $creditLimitPaise, ')
          ..write('isPinned: $isPinned')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, phone, creditLimitPaise, isPinned);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomerRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.phone == this.phone &&
          other.creditLimitPaise == this.creditLimitPaise &&
          other.isPinned == this.isPinned);
}

class CustomersCompanion extends UpdateCompanion<CustomerRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<String?> phone;
  final Value<int?> creditLimitPaise;
  final Value<bool> isPinned;
  const CustomersCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.phone = const Value.absent(),
    this.creditLimitPaise = const Value.absent(),
    this.isPinned = const Value.absent(),
  });
  CustomersCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.phone = const Value.absent(),
    this.creditLimitPaise = const Value.absent(),
    this.isPinned = const Value.absent(),
  }) : name = Value(name);
  static Insertable<CustomerRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? phone,
    Expression<int>? creditLimitPaise,
    Expression<bool>? isPinned,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (phone != null) 'phone': phone,
      if (creditLimitPaise != null) 'credit_limit_paise': creditLimitPaise,
      if (isPinned != null) 'is_pinned': isPinned,
    });
  }

  CustomersCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String?>? phone,
    Value<int?>? creditLimitPaise,
    Value<bool>? isPinned,
  }) {
    return CustomersCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      creditLimitPaise: creditLimitPaise ?? this.creditLimitPaise,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (phone.present) {
      map['phone'] = Variable<String>(phone.value);
    }
    if (creditLimitPaise.present) {
      map['credit_limit_paise'] = Variable<int>(creditLimitPaise.value);
    }
    if (isPinned.present) {
      map['is_pinned'] = Variable<bool>(isPinned.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CustomersCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('creditLimitPaise: $creditLimitPaise, ')
          ..write('isPinned: $isPinned')
          ..write(')'))
        .toString();
  }
}

class $BillsTable extends Bills with TableInfo<$BillsTable, BillRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BillsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _billNoMeta = const VerificationMeta('billNo');
  @override
  late final GeneratedColumn<String> billNo = GeneratedColumn<String>(
    'bill_no',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _customerIdMeta = const VerificationMeta(
    'customerId',
  );
  @override
  late final GeneratedColumn<int> customerId = GeneratedColumn<int>(
    'customer_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES customers (id)',
    ),
  );
  static const VerificationMeta _subtotalPaiseMeta = const VerificationMeta(
    'subtotalPaise',
  );
  @override
  late final GeneratedColumn<int> subtotalPaise = GeneratedColumn<int>(
    'subtotal_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _discountPaiseMeta = const VerificationMeta(
    'discountPaise',
  );
  @override
  late final GeneratedColumn<int> discountPaise = GeneratedColumn<int>(
    'discount_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _miscChargesPaiseMeta = const VerificationMeta(
    'miscChargesPaise',
  );
  @override
  late final GeneratedColumn<int> miscChargesPaise = GeneratedColumn<int>(
    'misc_charges_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _miscChargeLabelMeta = const VerificationMeta(
    'miscChargeLabel',
  );
  @override
  late final GeneratedColumn<String> miscChargeLabel = GeneratedColumn<String>(
    'misc_charge_label',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _roundOffPaiseMeta = const VerificationMeta(
    'roundOffPaise',
  );
  @override
  late final GeneratedColumn<int> roundOffPaise = GeneratedColumn<int>(
    'round_off_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _totalPaiseMeta = const VerificationMeta(
    'totalPaise',
  );
  @override
  late final GeneratedColumn<int> totalPaise = GeneratedColumn<int>(
    'total_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('final'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    billNo,
    createdAt,
    customerId,
    subtotalPaise,
    discountPaise,
    miscChargesPaise,
    miscChargeLabel,
    roundOffPaise,
    totalPaise,
    status,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'bills';
  @override
  VerificationContext validateIntegrity(
    Insertable<BillRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('bill_no')) {
      context.handle(
        _billNoMeta,
        billNo.isAcceptableOrUnknown(data['bill_no']!, _billNoMeta),
      );
    } else if (isInserting) {
      context.missing(_billNoMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('customer_id')) {
      context.handle(
        _customerIdMeta,
        customerId.isAcceptableOrUnknown(data['customer_id']!, _customerIdMeta),
      );
    }
    if (data.containsKey('subtotal_paise')) {
      context.handle(
        _subtotalPaiseMeta,
        subtotalPaise.isAcceptableOrUnknown(
          data['subtotal_paise']!,
          _subtotalPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_subtotalPaiseMeta);
    }
    if (data.containsKey('discount_paise')) {
      context.handle(
        _discountPaiseMeta,
        discountPaise.isAcceptableOrUnknown(
          data['discount_paise']!,
          _discountPaiseMeta,
        ),
      );
    }
    if (data.containsKey('misc_charges_paise')) {
      context.handle(
        _miscChargesPaiseMeta,
        miscChargesPaise.isAcceptableOrUnknown(
          data['misc_charges_paise']!,
          _miscChargesPaiseMeta,
        ),
      );
    }
    if (data.containsKey('misc_charge_label')) {
      context.handle(
        _miscChargeLabelMeta,
        miscChargeLabel.isAcceptableOrUnknown(
          data['misc_charge_label']!,
          _miscChargeLabelMeta,
        ),
      );
    }
    if (data.containsKey('round_off_paise')) {
      context.handle(
        _roundOffPaiseMeta,
        roundOffPaise.isAcceptableOrUnknown(
          data['round_off_paise']!,
          _roundOffPaiseMeta,
        ),
      );
    }
    if (data.containsKey('total_paise')) {
      context.handle(
        _totalPaiseMeta,
        totalPaise.isAcceptableOrUnknown(data['total_paise']!, _totalPaiseMeta),
      );
    } else if (isInserting) {
      context.missing(_totalPaiseMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  BillRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BillRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      billNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bill_no'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
      customerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}customer_id'],
      ),
      subtotalPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}subtotal_paise'],
      )!,
      discountPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}discount_paise'],
      )!,
      miscChargesPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}misc_charges_paise'],
      )!,
      miscChargeLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}misc_charge_label'],
      ),
      roundOffPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}round_off_paise'],
      )!,
      totalPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_paise'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
    );
  }

  @override
  $BillsTable createAlias(String alias) {
    return $BillsTable(attachedDatabase, alias);
  }
}

class BillRow extends DataClass implements Insertable<BillRow> {
  final int id;
  final String billNo;
  final String createdAt;
  final int? customerId;
  final int subtotalPaise;
  final int discountPaise;
  final int miscChargesPaise;
  final String? miscChargeLabel;
  final int roundOffPaise;
  final int totalPaise;
  final String status;
  const BillRow({
    required this.id,
    required this.billNo,
    required this.createdAt,
    this.customerId,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.miscChargesPaise,
    this.miscChargeLabel,
    required this.roundOffPaise,
    required this.totalPaise,
    required this.status,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['bill_no'] = Variable<String>(billNo);
    map['created_at'] = Variable<String>(createdAt);
    if (!nullToAbsent || customerId != null) {
      map['customer_id'] = Variable<int>(customerId);
    }
    map['subtotal_paise'] = Variable<int>(subtotalPaise);
    map['discount_paise'] = Variable<int>(discountPaise);
    map['misc_charges_paise'] = Variable<int>(miscChargesPaise);
    if (!nullToAbsent || miscChargeLabel != null) {
      map['misc_charge_label'] = Variable<String>(miscChargeLabel);
    }
    map['round_off_paise'] = Variable<int>(roundOffPaise);
    map['total_paise'] = Variable<int>(totalPaise);
    map['status'] = Variable<String>(status);
    return map;
  }

  BillsCompanion toCompanion(bool nullToAbsent) {
    return BillsCompanion(
      id: Value(id),
      billNo: Value(billNo),
      createdAt: Value(createdAt),
      customerId: customerId == null && nullToAbsent
          ? const Value.absent()
          : Value(customerId),
      subtotalPaise: Value(subtotalPaise),
      discountPaise: Value(discountPaise),
      miscChargesPaise: Value(miscChargesPaise),
      miscChargeLabel: miscChargeLabel == null && nullToAbsent
          ? const Value.absent()
          : Value(miscChargeLabel),
      roundOffPaise: Value(roundOffPaise),
      totalPaise: Value(totalPaise),
      status: Value(status),
    );
  }

  factory BillRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BillRow(
      id: serializer.fromJson<int>(json['id']),
      billNo: serializer.fromJson<String>(json['billNo']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
      customerId: serializer.fromJson<int?>(json['customerId']),
      subtotalPaise: serializer.fromJson<int>(json['subtotalPaise']),
      discountPaise: serializer.fromJson<int>(json['discountPaise']),
      miscChargesPaise: serializer.fromJson<int>(json['miscChargesPaise']),
      miscChargeLabel: serializer.fromJson<String?>(json['miscChargeLabel']),
      roundOffPaise: serializer.fromJson<int>(json['roundOffPaise']),
      totalPaise: serializer.fromJson<int>(json['totalPaise']),
      status: serializer.fromJson<String>(json['status']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'billNo': serializer.toJson<String>(billNo),
      'createdAt': serializer.toJson<String>(createdAt),
      'customerId': serializer.toJson<int?>(customerId),
      'subtotalPaise': serializer.toJson<int>(subtotalPaise),
      'discountPaise': serializer.toJson<int>(discountPaise),
      'miscChargesPaise': serializer.toJson<int>(miscChargesPaise),
      'miscChargeLabel': serializer.toJson<String?>(miscChargeLabel),
      'roundOffPaise': serializer.toJson<int>(roundOffPaise),
      'totalPaise': serializer.toJson<int>(totalPaise),
      'status': serializer.toJson<String>(status),
    };
  }

  BillRow copyWith({
    int? id,
    String? billNo,
    String? createdAt,
    Value<int?> customerId = const Value.absent(),
    int? subtotalPaise,
    int? discountPaise,
    int? miscChargesPaise,
    Value<String?> miscChargeLabel = const Value.absent(),
    int? roundOffPaise,
    int? totalPaise,
    String? status,
  }) => BillRow(
    id: id ?? this.id,
    billNo: billNo ?? this.billNo,
    createdAt: createdAt ?? this.createdAt,
    customerId: customerId.present ? customerId.value : this.customerId,
    subtotalPaise: subtotalPaise ?? this.subtotalPaise,
    discountPaise: discountPaise ?? this.discountPaise,
    miscChargesPaise: miscChargesPaise ?? this.miscChargesPaise,
    miscChargeLabel: miscChargeLabel.present
        ? miscChargeLabel.value
        : this.miscChargeLabel,
    roundOffPaise: roundOffPaise ?? this.roundOffPaise,
    totalPaise: totalPaise ?? this.totalPaise,
    status: status ?? this.status,
  );
  BillRow copyWithCompanion(BillsCompanion data) {
    return BillRow(
      id: data.id.present ? data.id.value : this.id,
      billNo: data.billNo.present ? data.billNo.value : this.billNo,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      customerId: data.customerId.present
          ? data.customerId.value
          : this.customerId,
      subtotalPaise: data.subtotalPaise.present
          ? data.subtotalPaise.value
          : this.subtotalPaise,
      discountPaise: data.discountPaise.present
          ? data.discountPaise.value
          : this.discountPaise,
      miscChargesPaise: data.miscChargesPaise.present
          ? data.miscChargesPaise.value
          : this.miscChargesPaise,
      miscChargeLabel: data.miscChargeLabel.present
          ? data.miscChargeLabel.value
          : this.miscChargeLabel,
      roundOffPaise: data.roundOffPaise.present
          ? data.roundOffPaise.value
          : this.roundOffPaise,
      totalPaise: data.totalPaise.present
          ? data.totalPaise.value
          : this.totalPaise,
      status: data.status.present ? data.status.value : this.status,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BillRow(')
          ..write('id: $id, ')
          ..write('billNo: $billNo, ')
          ..write('createdAt: $createdAt, ')
          ..write('customerId: $customerId, ')
          ..write('subtotalPaise: $subtotalPaise, ')
          ..write('discountPaise: $discountPaise, ')
          ..write('miscChargesPaise: $miscChargesPaise, ')
          ..write('miscChargeLabel: $miscChargeLabel, ')
          ..write('roundOffPaise: $roundOffPaise, ')
          ..write('totalPaise: $totalPaise, ')
          ..write('status: $status')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    billNo,
    createdAt,
    customerId,
    subtotalPaise,
    discountPaise,
    miscChargesPaise,
    miscChargeLabel,
    roundOffPaise,
    totalPaise,
    status,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BillRow &&
          other.id == this.id &&
          other.billNo == this.billNo &&
          other.createdAt == this.createdAt &&
          other.customerId == this.customerId &&
          other.subtotalPaise == this.subtotalPaise &&
          other.discountPaise == this.discountPaise &&
          other.miscChargesPaise == this.miscChargesPaise &&
          other.miscChargeLabel == this.miscChargeLabel &&
          other.roundOffPaise == this.roundOffPaise &&
          other.totalPaise == this.totalPaise &&
          other.status == this.status);
}

class BillsCompanion extends UpdateCompanion<BillRow> {
  final Value<int> id;
  final Value<String> billNo;
  final Value<String> createdAt;
  final Value<int?> customerId;
  final Value<int> subtotalPaise;
  final Value<int> discountPaise;
  final Value<int> miscChargesPaise;
  final Value<String?> miscChargeLabel;
  final Value<int> roundOffPaise;
  final Value<int> totalPaise;
  final Value<String> status;
  const BillsCompanion({
    this.id = const Value.absent(),
    this.billNo = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.customerId = const Value.absent(),
    this.subtotalPaise = const Value.absent(),
    this.discountPaise = const Value.absent(),
    this.miscChargesPaise = const Value.absent(),
    this.miscChargeLabel = const Value.absent(),
    this.roundOffPaise = const Value.absent(),
    this.totalPaise = const Value.absent(),
    this.status = const Value.absent(),
  });
  BillsCompanion.insert({
    this.id = const Value.absent(),
    required String billNo,
    required String createdAt,
    this.customerId = const Value.absent(),
    required int subtotalPaise,
    this.discountPaise = const Value.absent(),
    this.miscChargesPaise = const Value.absent(),
    this.miscChargeLabel = const Value.absent(),
    this.roundOffPaise = const Value.absent(),
    required int totalPaise,
    this.status = const Value.absent(),
  }) : billNo = Value(billNo),
       createdAt = Value(createdAt),
       subtotalPaise = Value(subtotalPaise),
       totalPaise = Value(totalPaise);
  static Insertable<BillRow> custom({
    Expression<int>? id,
    Expression<String>? billNo,
    Expression<String>? createdAt,
    Expression<int>? customerId,
    Expression<int>? subtotalPaise,
    Expression<int>? discountPaise,
    Expression<int>? miscChargesPaise,
    Expression<String>? miscChargeLabel,
    Expression<int>? roundOffPaise,
    Expression<int>? totalPaise,
    Expression<String>? status,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (billNo != null) 'bill_no': billNo,
      if (createdAt != null) 'created_at': createdAt,
      if (customerId != null) 'customer_id': customerId,
      if (subtotalPaise != null) 'subtotal_paise': subtotalPaise,
      if (discountPaise != null) 'discount_paise': discountPaise,
      if (miscChargesPaise != null) 'misc_charges_paise': miscChargesPaise,
      if (miscChargeLabel != null) 'misc_charge_label': miscChargeLabel,
      if (roundOffPaise != null) 'round_off_paise': roundOffPaise,
      if (totalPaise != null) 'total_paise': totalPaise,
      if (status != null) 'status': status,
    });
  }

  BillsCompanion copyWith({
    Value<int>? id,
    Value<String>? billNo,
    Value<String>? createdAt,
    Value<int?>? customerId,
    Value<int>? subtotalPaise,
    Value<int>? discountPaise,
    Value<int>? miscChargesPaise,
    Value<String?>? miscChargeLabel,
    Value<int>? roundOffPaise,
    Value<int>? totalPaise,
    Value<String>? status,
  }) {
    return BillsCompanion(
      id: id ?? this.id,
      billNo: billNo ?? this.billNo,
      createdAt: createdAt ?? this.createdAt,
      customerId: customerId ?? this.customerId,
      subtotalPaise: subtotalPaise ?? this.subtotalPaise,
      discountPaise: discountPaise ?? this.discountPaise,
      miscChargesPaise: miscChargesPaise ?? this.miscChargesPaise,
      miscChargeLabel: miscChargeLabel ?? this.miscChargeLabel,
      roundOffPaise: roundOffPaise ?? this.roundOffPaise,
      totalPaise: totalPaise ?? this.totalPaise,
      status: status ?? this.status,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (billNo.present) {
      map['bill_no'] = Variable<String>(billNo.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    if (customerId.present) {
      map['customer_id'] = Variable<int>(customerId.value);
    }
    if (subtotalPaise.present) {
      map['subtotal_paise'] = Variable<int>(subtotalPaise.value);
    }
    if (discountPaise.present) {
      map['discount_paise'] = Variable<int>(discountPaise.value);
    }
    if (miscChargesPaise.present) {
      map['misc_charges_paise'] = Variable<int>(miscChargesPaise.value);
    }
    if (miscChargeLabel.present) {
      map['misc_charge_label'] = Variable<String>(miscChargeLabel.value);
    }
    if (roundOffPaise.present) {
      map['round_off_paise'] = Variable<int>(roundOffPaise.value);
    }
    if (totalPaise.present) {
      map['total_paise'] = Variable<int>(totalPaise.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BillsCompanion(')
          ..write('id: $id, ')
          ..write('billNo: $billNo, ')
          ..write('createdAt: $createdAt, ')
          ..write('customerId: $customerId, ')
          ..write('subtotalPaise: $subtotalPaise, ')
          ..write('discountPaise: $discountPaise, ')
          ..write('miscChargesPaise: $miscChargesPaise, ')
          ..write('miscChargeLabel: $miscChargeLabel, ')
          ..write('roundOffPaise: $roundOffPaise, ')
          ..write('totalPaise: $totalPaise, ')
          ..write('status: $status')
          ..write(')'))
        .toString();
  }
}

class $LabelsTable extends Labels with TableInfo<$LabelsTable, LabelRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LabelsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _qtyMeta = const VerificationMeta('qty');
  @override
  late final GeneratedColumn<int> qty = GeneratedColumn<int>(
    'qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pricePaiseMeta = const VerificationMeta(
    'pricePaise',
  );
  @override
  late final GeneratedColumn<int> pricePaise = GeneratedColumn<int>(
    'price_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _soldBillIdMeta = const VerificationMeta(
    'soldBillId',
  );
  @override
  late final GeneratedColumn<int> soldBillId = GeneratedColumn<int>(
    'sold_bill_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES bills (id)',
    ),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    code,
    productId,
    qty,
    pricePaise,
    createdAt,
    soldBillId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'labels';
  @override
  VerificationContext validateIntegrity(
    Insertable<LabelRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('qty')) {
      context.handle(
        _qtyMeta,
        qty.isAcceptableOrUnknown(data['qty']!, _qtyMeta),
      );
    } else if (isInserting) {
      context.missing(_qtyMeta);
    }
    if (data.containsKey('price_paise')) {
      context.handle(
        _pricePaiseMeta,
        pricePaise.isAcceptableOrUnknown(data['price_paise']!, _pricePaiseMeta),
      );
    } else if (isInserting) {
      context.missing(_pricePaiseMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('sold_bill_id')) {
      context.handle(
        _soldBillIdMeta,
        soldBillId.isAcceptableOrUnknown(
          data['sold_bill_id']!,
          _soldBillIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LabelRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LabelRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      qty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}qty'],
      )!,
      pricePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}price_paise'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
      soldBillId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sold_bill_id'],
      ),
    );
  }

  @override
  $LabelsTable createAlias(String alias) {
    return $LabelsTable(attachedDatabase, alias);
  }
}

class LabelRow extends DataClass implements Insertable<LabelRow> {
  final int id;
  final String code;
  final int productId;
  final int qty;
  final int pricePaise;
  final String createdAt;
  final int? soldBillId;
  const LabelRow({
    required this.id,
    required this.code,
    required this.productId,
    required this.qty,
    required this.pricePaise,
    required this.createdAt,
    this.soldBillId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['code'] = Variable<String>(code);
    map['product_id'] = Variable<int>(productId);
    map['qty'] = Variable<int>(qty);
    map['price_paise'] = Variable<int>(pricePaise);
    map['created_at'] = Variable<String>(createdAt);
    if (!nullToAbsent || soldBillId != null) {
      map['sold_bill_id'] = Variable<int>(soldBillId);
    }
    return map;
  }

  LabelsCompanion toCompanion(bool nullToAbsent) {
    return LabelsCompanion(
      id: Value(id),
      code: Value(code),
      productId: Value(productId),
      qty: Value(qty),
      pricePaise: Value(pricePaise),
      createdAt: Value(createdAt),
      soldBillId: soldBillId == null && nullToAbsent
          ? const Value.absent()
          : Value(soldBillId),
    );
  }

  factory LabelRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LabelRow(
      id: serializer.fromJson<int>(json['id']),
      code: serializer.fromJson<String>(json['code']),
      productId: serializer.fromJson<int>(json['productId']),
      qty: serializer.fromJson<int>(json['qty']),
      pricePaise: serializer.fromJson<int>(json['pricePaise']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
      soldBillId: serializer.fromJson<int?>(json['soldBillId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'code': serializer.toJson<String>(code),
      'productId': serializer.toJson<int>(productId),
      'qty': serializer.toJson<int>(qty),
      'pricePaise': serializer.toJson<int>(pricePaise),
      'createdAt': serializer.toJson<String>(createdAt),
      'soldBillId': serializer.toJson<int?>(soldBillId),
    };
  }

  LabelRow copyWith({
    int? id,
    String? code,
    int? productId,
    int? qty,
    int? pricePaise,
    String? createdAt,
    Value<int?> soldBillId = const Value.absent(),
  }) => LabelRow(
    id: id ?? this.id,
    code: code ?? this.code,
    productId: productId ?? this.productId,
    qty: qty ?? this.qty,
    pricePaise: pricePaise ?? this.pricePaise,
    createdAt: createdAt ?? this.createdAt,
    soldBillId: soldBillId.present ? soldBillId.value : this.soldBillId,
  );
  LabelRow copyWithCompanion(LabelsCompanion data) {
    return LabelRow(
      id: data.id.present ? data.id.value : this.id,
      code: data.code.present ? data.code.value : this.code,
      productId: data.productId.present ? data.productId.value : this.productId,
      qty: data.qty.present ? data.qty.value : this.qty,
      pricePaise: data.pricePaise.present
          ? data.pricePaise.value
          : this.pricePaise,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      soldBillId: data.soldBillId.present
          ? data.soldBillId.value
          : this.soldBillId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LabelRow(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('productId: $productId, ')
          ..write('qty: $qty, ')
          ..write('pricePaise: $pricePaise, ')
          ..write('createdAt: $createdAt, ')
          ..write('soldBillId: $soldBillId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, code, productId, qty, pricePaise, createdAt, soldBillId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LabelRow &&
          other.id == this.id &&
          other.code == this.code &&
          other.productId == this.productId &&
          other.qty == this.qty &&
          other.pricePaise == this.pricePaise &&
          other.createdAt == this.createdAt &&
          other.soldBillId == this.soldBillId);
}

class LabelsCompanion extends UpdateCompanion<LabelRow> {
  final Value<int> id;
  final Value<String> code;
  final Value<int> productId;
  final Value<int> qty;
  final Value<int> pricePaise;
  final Value<String> createdAt;
  final Value<int?> soldBillId;
  const LabelsCompanion({
    this.id = const Value.absent(),
    this.code = const Value.absent(),
    this.productId = const Value.absent(),
    this.qty = const Value.absent(),
    this.pricePaise = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.soldBillId = const Value.absent(),
  });
  LabelsCompanion.insert({
    this.id = const Value.absent(),
    required String code,
    required int productId,
    required int qty,
    required int pricePaise,
    required String createdAt,
    this.soldBillId = const Value.absent(),
  }) : code = Value(code),
       productId = Value(productId),
       qty = Value(qty),
       pricePaise = Value(pricePaise),
       createdAt = Value(createdAt);
  static Insertable<LabelRow> custom({
    Expression<int>? id,
    Expression<String>? code,
    Expression<int>? productId,
    Expression<int>? qty,
    Expression<int>? pricePaise,
    Expression<String>? createdAt,
    Expression<int>? soldBillId,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (code != null) 'code': code,
      if (productId != null) 'product_id': productId,
      if (qty != null) 'qty': qty,
      if (pricePaise != null) 'price_paise': pricePaise,
      if (createdAt != null) 'created_at': createdAt,
      if (soldBillId != null) 'sold_bill_id': soldBillId,
    });
  }

  LabelsCompanion copyWith({
    Value<int>? id,
    Value<String>? code,
    Value<int>? productId,
    Value<int>? qty,
    Value<int>? pricePaise,
    Value<String>? createdAt,
    Value<int?>? soldBillId,
  }) {
    return LabelsCompanion(
      id: id ?? this.id,
      code: code ?? this.code,
      productId: productId ?? this.productId,
      qty: qty ?? this.qty,
      pricePaise: pricePaise ?? this.pricePaise,
      createdAt: createdAt ?? this.createdAt,
      soldBillId: soldBillId ?? this.soldBillId,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (qty.present) {
      map['qty'] = Variable<int>(qty.value);
    }
    if (pricePaise.present) {
      map['price_paise'] = Variable<int>(pricePaise.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    if (soldBillId.present) {
      map['sold_bill_id'] = Variable<int>(soldBillId.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LabelsCompanion(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('productId: $productId, ')
          ..write('qty: $qty, ')
          ..write('pricePaise: $pricePaise, ')
          ..write('createdAt: $createdAt, ')
          ..write('soldBillId: $soldBillId')
          ..write(')'))
        .toString();
  }
}

class $BillItemsTable extends BillItems
    with TableInfo<$BillItemsTable, BillItemRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BillItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _billIdMeta = const VerificationMeta('billId');
  @override
  late final GeneratedColumn<int> billId = GeneratedColumn<int>(
    'bill_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES bills (id)',
    ),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _labelIdMeta = const VerificationMeta(
    'labelId',
  );
  @override
  late final GeneratedColumn<int> labelId = GeneratedColumn<int>(
    'label_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES labels (id)',
    ),
  );
  static const VerificationMeta _nameSnapshotMeta = const VerificationMeta(
    'nameSnapshot',
  );
  @override
  late final GeneratedColumn<String> nameSnapshot = GeneratedColumn<String>(
    'name_snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _qtyMeta = const VerificationMeta('qty');
  @override
  late final GeneratedColumn<int> qty = GeneratedColumn<int>(
    'qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _unitPricePaiseMeta = const VerificationMeta(
    'unitPricePaise',
  );
  @override
  late final GeneratedColumn<int> unitPricePaise = GeneratedColumn<int>(
    'unit_price_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lineTotalPaiseMeta = const VerificationMeta(
    'lineTotalPaise',
  );
  @override
  late final GeneratedColumn<int> lineTotalPaise = GeneratedColumn<int>(
    'line_total_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    billId,
    productId,
    labelId,
    nameSnapshot,
    qty,
    unitPricePaise,
    lineTotalPaise,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'bill_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<BillItemRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('bill_id')) {
      context.handle(
        _billIdMeta,
        billId.isAcceptableOrUnknown(data['bill_id']!, _billIdMeta),
      );
    } else if (isInserting) {
      context.missing(_billIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('label_id')) {
      context.handle(
        _labelIdMeta,
        labelId.isAcceptableOrUnknown(data['label_id']!, _labelIdMeta),
      );
    }
    if (data.containsKey('name_snapshot')) {
      context.handle(
        _nameSnapshotMeta,
        nameSnapshot.isAcceptableOrUnknown(
          data['name_snapshot']!,
          _nameSnapshotMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_nameSnapshotMeta);
    }
    if (data.containsKey('qty')) {
      context.handle(
        _qtyMeta,
        qty.isAcceptableOrUnknown(data['qty']!, _qtyMeta),
      );
    } else if (isInserting) {
      context.missing(_qtyMeta);
    }
    if (data.containsKey('unit_price_paise')) {
      context.handle(
        _unitPricePaiseMeta,
        unitPricePaise.isAcceptableOrUnknown(
          data['unit_price_paise']!,
          _unitPricePaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_unitPricePaiseMeta);
    }
    if (data.containsKey('line_total_paise')) {
      context.handle(
        _lineTotalPaiseMeta,
        lineTotalPaise.isAcceptableOrUnknown(
          data['line_total_paise']!,
          _lineTotalPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lineTotalPaiseMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  BillItemRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BillItemRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      billId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bill_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      labelId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}label_id'],
      ),
      nameSnapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_snapshot'],
      )!,
      qty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}qty'],
      )!,
      unitPricePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unit_price_paise'],
      )!,
      lineTotalPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}line_total_paise'],
      )!,
    );
  }

  @override
  $BillItemsTable createAlias(String alias) {
    return $BillItemsTable(attachedDatabase, alias);
  }
}

class BillItemRow extends DataClass implements Insertable<BillItemRow> {
  final int id;
  final int billId;
  final int productId;
  final int? labelId;
  final String nameSnapshot;
  final int qty;
  final int unitPricePaise;
  final int lineTotalPaise;
  const BillItemRow({
    required this.id,
    required this.billId,
    required this.productId,
    this.labelId,
    required this.nameSnapshot,
    required this.qty,
    required this.unitPricePaise,
    required this.lineTotalPaise,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['bill_id'] = Variable<int>(billId);
    map['product_id'] = Variable<int>(productId);
    if (!nullToAbsent || labelId != null) {
      map['label_id'] = Variable<int>(labelId);
    }
    map['name_snapshot'] = Variable<String>(nameSnapshot);
    map['qty'] = Variable<int>(qty);
    map['unit_price_paise'] = Variable<int>(unitPricePaise);
    map['line_total_paise'] = Variable<int>(lineTotalPaise);
    return map;
  }

  BillItemsCompanion toCompanion(bool nullToAbsent) {
    return BillItemsCompanion(
      id: Value(id),
      billId: Value(billId),
      productId: Value(productId),
      labelId: labelId == null && nullToAbsent
          ? const Value.absent()
          : Value(labelId),
      nameSnapshot: Value(nameSnapshot),
      qty: Value(qty),
      unitPricePaise: Value(unitPricePaise),
      lineTotalPaise: Value(lineTotalPaise),
    );
  }

  factory BillItemRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BillItemRow(
      id: serializer.fromJson<int>(json['id']),
      billId: serializer.fromJson<int>(json['billId']),
      productId: serializer.fromJson<int>(json['productId']),
      labelId: serializer.fromJson<int?>(json['labelId']),
      nameSnapshot: serializer.fromJson<String>(json['nameSnapshot']),
      qty: serializer.fromJson<int>(json['qty']),
      unitPricePaise: serializer.fromJson<int>(json['unitPricePaise']),
      lineTotalPaise: serializer.fromJson<int>(json['lineTotalPaise']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'billId': serializer.toJson<int>(billId),
      'productId': serializer.toJson<int>(productId),
      'labelId': serializer.toJson<int?>(labelId),
      'nameSnapshot': serializer.toJson<String>(nameSnapshot),
      'qty': serializer.toJson<int>(qty),
      'unitPricePaise': serializer.toJson<int>(unitPricePaise),
      'lineTotalPaise': serializer.toJson<int>(lineTotalPaise),
    };
  }

  BillItemRow copyWith({
    int? id,
    int? billId,
    int? productId,
    Value<int?> labelId = const Value.absent(),
    String? nameSnapshot,
    int? qty,
    int? unitPricePaise,
    int? lineTotalPaise,
  }) => BillItemRow(
    id: id ?? this.id,
    billId: billId ?? this.billId,
    productId: productId ?? this.productId,
    labelId: labelId.present ? labelId.value : this.labelId,
    nameSnapshot: nameSnapshot ?? this.nameSnapshot,
    qty: qty ?? this.qty,
    unitPricePaise: unitPricePaise ?? this.unitPricePaise,
    lineTotalPaise: lineTotalPaise ?? this.lineTotalPaise,
  );
  BillItemRow copyWithCompanion(BillItemsCompanion data) {
    return BillItemRow(
      id: data.id.present ? data.id.value : this.id,
      billId: data.billId.present ? data.billId.value : this.billId,
      productId: data.productId.present ? data.productId.value : this.productId,
      labelId: data.labelId.present ? data.labelId.value : this.labelId,
      nameSnapshot: data.nameSnapshot.present
          ? data.nameSnapshot.value
          : this.nameSnapshot,
      qty: data.qty.present ? data.qty.value : this.qty,
      unitPricePaise: data.unitPricePaise.present
          ? data.unitPricePaise.value
          : this.unitPricePaise,
      lineTotalPaise: data.lineTotalPaise.present
          ? data.lineTotalPaise.value
          : this.lineTotalPaise,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BillItemRow(')
          ..write('id: $id, ')
          ..write('billId: $billId, ')
          ..write('productId: $productId, ')
          ..write('labelId: $labelId, ')
          ..write('nameSnapshot: $nameSnapshot, ')
          ..write('qty: $qty, ')
          ..write('unitPricePaise: $unitPricePaise, ')
          ..write('lineTotalPaise: $lineTotalPaise')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    billId,
    productId,
    labelId,
    nameSnapshot,
    qty,
    unitPricePaise,
    lineTotalPaise,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BillItemRow &&
          other.id == this.id &&
          other.billId == this.billId &&
          other.productId == this.productId &&
          other.labelId == this.labelId &&
          other.nameSnapshot == this.nameSnapshot &&
          other.qty == this.qty &&
          other.unitPricePaise == this.unitPricePaise &&
          other.lineTotalPaise == this.lineTotalPaise);
}

class BillItemsCompanion extends UpdateCompanion<BillItemRow> {
  final Value<int> id;
  final Value<int> billId;
  final Value<int> productId;
  final Value<int?> labelId;
  final Value<String> nameSnapshot;
  final Value<int> qty;
  final Value<int> unitPricePaise;
  final Value<int> lineTotalPaise;
  const BillItemsCompanion({
    this.id = const Value.absent(),
    this.billId = const Value.absent(),
    this.productId = const Value.absent(),
    this.labelId = const Value.absent(),
    this.nameSnapshot = const Value.absent(),
    this.qty = const Value.absent(),
    this.unitPricePaise = const Value.absent(),
    this.lineTotalPaise = const Value.absent(),
  });
  BillItemsCompanion.insert({
    this.id = const Value.absent(),
    required int billId,
    required int productId,
    this.labelId = const Value.absent(),
    required String nameSnapshot,
    required int qty,
    required int unitPricePaise,
    required int lineTotalPaise,
  }) : billId = Value(billId),
       productId = Value(productId),
       nameSnapshot = Value(nameSnapshot),
       qty = Value(qty),
       unitPricePaise = Value(unitPricePaise),
       lineTotalPaise = Value(lineTotalPaise);
  static Insertable<BillItemRow> custom({
    Expression<int>? id,
    Expression<int>? billId,
    Expression<int>? productId,
    Expression<int>? labelId,
    Expression<String>? nameSnapshot,
    Expression<int>? qty,
    Expression<int>? unitPricePaise,
    Expression<int>? lineTotalPaise,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (billId != null) 'bill_id': billId,
      if (productId != null) 'product_id': productId,
      if (labelId != null) 'label_id': labelId,
      if (nameSnapshot != null) 'name_snapshot': nameSnapshot,
      if (qty != null) 'qty': qty,
      if (unitPricePaise != null) 'unit_price_paise': unitPricePaise,
      if (lineTotalPaise != null) 'line_total_paise': lineTotalPaise,
    });
  }

  BillItemsCompanion copyWith({
    Value<int>? id,
    Value<int>? billId,
    Value<int>? productId,
    Value<int?>? labelId,
    Value<String>? nameSnapshot,
    Value<int>? qty,
    Value<int>? unitPricePaise,
    Value<int>? lineTotalPaise,
  }) {
    return BillItemsCompanion(
      id: id ?? this.id,
      billId: billId ?? this.billId,
      productId: productId ?? this.productId,
      labelId: labelId ?? this.labelId,
      nameSnapshot: nameSnapshot ?? this.nameSnapshot,
      qty: qty ?? this.qty,
      unitPricePaise: unitPricePaise ?? this.unitPricePaise,
      lineTotalPaise: lineTotalPaise ?? this.lineTotalPaise,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (billId.present) {
      map['bill_id'] = Variable<int>(billId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (labelId.present) {
      map['label_id'] = Variable<int>(labelId.value);
    }
    if (nameSnapshot.present) {
      map['name_snapshot'] = Variable<String>(nameSnapshot.value);
    }
    if (qty.present) {
      map['qty'] = Variable<int>(qty.value);
    }
    if (unitPricePaise.present) {
      map['unit_price_paise'] = Variable<int>(unitPricePaise.value);
    }
    if (lineTotalPaise.present) {
      map['line_total_paise'] = Variable<int>(lineTotalPaise.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BillItemsCompanion(')
          ..write('id: $id, ')
          ..write('billId: $billId, ')
          ..write('productId: $productId, ')
          ..write('labelId: $labelId, ')
          ..write('nameSnapshot: $nameSnapshot, ')
          ..write('qty: $qty, ')
          ..write('unitPricePaise: $unitPricePaise, ')
          ..write('lineTotalPaise: $lineTotalPaise')
          ..write(')'))
        .toString();
  }
}

class $PaymentsTable extends Payments
    with TableInfo<$PaymentsTable, PaymentRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PaymentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _billIdMeta = const VerificationMeta('billId');
  @override
  late final GeneratedColumn<int> billId = GeneratedColumn<int>(
    'bill_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES bills (id)',
    ),
  );
  static const VerificationMeta _customerIdMeta = const VerificationMeta(
    'customerId',
  );
  @override
  late final GeneratedColumn<int> customerId = GeneratedColumn<int>(
    'customer_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES customers (id)',
    ),
  );
  static const VerificationMeta _methodMeta = const VerificationMeta('method');
  @override
  late final GeneratedColumn<String> method = GeneratedColumn<String>(
    'method',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _amountPaiseMeta = const VerificationMeta(
    'amountPaise',
  );
  @override
  late final GeneratedColumn<int> amountPaise = GeneratedColumn<int>(
    'amount_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _paidAtMeta = const VerificationMeta('paidAt');
  @override
  late final GeneratedColumn<String> paidAt = GeneratedColumn<String>(
    'paid_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    billId,
    customerId,
    method,
    amountPaise,
    paidAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'payments';
  @override
  VerificationContext validateIntegrity(
    Insertable<PaymentRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('bill_id')) {
      context.handle(
        _billIdMeta,
        billId.isAcceptableOrUnknown(data['bill_id']!, _billIdMeta),
      );
    }
    if (data.containsKey('customer_id')) {
      context.handle(
        _customerIdMeta,
        customerId.isAcceptableOrUnknown(data['customer_id']!, _customerIdMeta),
      );
    }
    if (data.containsKey('method')) {
      context.handle(
        _methodMeta,
        method.isAcceptableOrUnknown(data['method']!, _methodMeta),
      );
    } else if (isInserting) {
      context.missing(_methodMeta);
    }
    if (data.containsKey('amount_paise')) {
      context.handle(
        _amountPaiseMeta,
        amountPaise.isAcceptableOrUnknown(
          data['amount_paise']!,
          _amountPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_amountPaiseMeta);
    }
    if (data.containsKey('paid_at')) {
      context.handle(
        _paidAtMeta,
        paidAt.isAcceptableOrUnknown(data['paid_at']!, _paidAtMeta),
      );
    } else if (isInserting) {
      context.missing(_paidAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PaymentRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PaymentRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      billId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bill_id'],
      ),
      customerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}customer_id'],
      ),
      method: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}method'],
      )!,
      amountPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount_paise'],
      )!,
      paidAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}paid_at'],
      )!,
    );
  }

  @override
  $PaymentsTable createAlias(String alias) {
    return $PaymentsTable(attachedDatabase, alias);
  }
}

class PaymentRow extends DataClass implements Insertable<PaymentRow> {
  final int id;
  final int? billId;
  final int? customerId;
  final String method;
  final int amountPaise;
  final String paidAt;
  const PaymentRow({
    required this.id,
    this.billId,
    this.customerId,
    required this.method,
    required this.amountPaise,
    required this.paidAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || billId != null) {
      map['bill_id'] = Variable<int>(billId);
    }
    if (!nullToAbsent || customerId != null) {
      map['customer_id'] = Variable<int>(customerId);
    }
    map['method'] = Variable<String>(method);
    map['amount_paise'] = Variable<int>(amountPaise);
    map['paid_at'] = Variable<String>(paidAt);
    return map;
  }

  PaymentsCompanion toCompanion(bool nullToAbsent) {
    return PaymentsCompanion(
      id: Value(id),
      billId: billId == null && nullToAbsent
          ? const Value.absent()
          : Value(billId),
      customerId: customerId == null && nullToAbsent
          ? const Value.absent()
          : Value(customerId),
      method: Value(method),
      amountPaise: Value(amountPaise),
      paidAt: Value(paidAt),
    );
  }

  factory PaymentRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PaymentRow(
      id: serializer.fromJson<int>(json['id']),
      billId: serializer.fromJson<int?>(json['billId']),
      customerId: serializer.fromJson<int?>(json['customerId']),
      method: serializer.fromJson<String>(json['method']),
      amountPaise: serializer.fromJson<int>(json['amountPaise']),
      paidAt: serializer.fromJson<String>(json['paidAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'billId': serializer.toJson<int?>(billId),
      'customerId': serializer.toJson<int?>(customerId),
      'method': serializer.toJson<String>(method),
      'amountPaise': serializer.toJson<int>(amountPaise),
      'paidAt': serializer.toJson<String>(paidAt),
    };
  }

  PaymentRow copyWith({
    int? id,
    Value<int?> billId = const Value.absent(),
    Value<int?> customerId = const Value.absent(),
    String? method,
    int? amountPaise,
    String? paidAt,
  }) => PaymentRow(
    id: id ?? this.id,
    billId: billId.present ? billId.value : this.billId,
    customerId: customerId.present ? customerId.value : this.customerId,
    method: method ?? this.method,
    amountPaise: amountPaise ?? this.amountPaise,
    paidAt: paidAt ?? this.paidAt,
  );
  PaymentRow copyWithCompanion(PaymentsCompanion data) {
    return PaymentRow(
      id: data.id.present ? data.id.value : this.id,
      billId: data.billId.present ? data.billId.value : this.billId,
      customerId: data.customerId.present
          ? data.customerId.value
          : this.customerId,
      method: data.method.present ? data.method.value : this.method,
      amountPaise: data.amountPaise.present
          ? data.amountPaise.value
          : this.amountPaise,
      paidAt: data.paidAt.present ? data.paidAt.value : this.paidAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PaymentRow(')
          ..write('id: $id, ')
          ..write('billId: $billId, ')
          ..write('customerId: $customerId, ')
          ..write('method: $method, ')
          ..write('amountPaise: $amountPaise, ')
          ..write('paidAt: $paidAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, billId, customerId, method, amountPaise, paidAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PaymentRow &&
          other.id == this.id &&
          other.billId == this.billId &&
          other.customerId == this.customerId &&
          other.method == this.method &&
          other.amountPaise == this.amountPaise &&
          other.paidAt == this.paidAt);
}

class PaymentsCompanion extends UpdateCompanion<PaymentRow> {
  final Value<int> id;
  final Value<int?> billId;
  final Value<int?> customerId;
  final Value<String> method;
  final Value<int> amountPaise;
  final Value<String> paidAt;
  const PaymentsCompanion({
    this.id = const Value.absent(),
    this.billId = const Value.absent(),
    this.customerId = const Value.absent(),
    this.method = const Value.absent(),
    this.amountPaise = const Value.absent(),
    this.paidAt = const Value.absent(),
  });
  PaymentsCompanion.insert({
    this.id = const Value.absent(),
    this.billId = const Value.absent(),
    this.customerId = const Value.absent(),
    required String method,
    required int amountPaise,
    required String paidAt,
  }) : method = Value(method),
       amountPaise = Value(amountPaise),
       paidAt = Value(paidAt);
  static Insertable<PaymentRow> custom({
    Expression<int>? id,
    Expression<int>? billId,
    Expression<int>? customerId,
    Expression<String>? method,
    Expression<int>? amountPaise,
    Expression<String>? paidAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (billId != null) 'bill_id': billId,
      if (customerId != null) 'customer_id': customerId,
      if (method != null) 'method': method,
      if (amountPaise != null) 'amount_paise': amountPaise,
      if (paidAt != null) 'paid_at': paidAt,
    });
  }

  PaymentsCompanion copyWith({
    Value<int>? id,
    Value<int?>? billId,
    Value<int?>? customerId,
    Value<String>? method,
    Value<int>? amountPaise,
    Value<String>? paidAt,
  }) {
    return PaymentsCompanion(
      id: id ?? this.id,
      billId: billId ?? this.billId,
      customerId: customerId ?? this.customerId,
      method: method ?? this.method,
      amountPaise: amountPaise ?? this.amountPaise,
      paidAt: paidAt ?? this.paidAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (billId.present) {
      map['bill_id'] = Variable<int>(billId.value);
    }
    if (customerId.present) {
      map['customer_id'] = Variable<int>(customerId.value);
    }
    if (method.present) {
      map['method'] = Variable<String>(method.value);
    }
    if (amountPaise.present) {
      map['amount_paise'] = Variable<int>(amountPaise.value);
    }
    if (paidAt.present) {
      map['paid_at'] = Variable<String>(paidAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PaymentsCompanion(')
          ..write('id: $id, ')
          ..write('billId: $billId, ')
          ..write('customerId: $customerId, ')
          ..write('method: $method, ')
          ..write('amountPaise: $amountPaise, ')
          ..write('paidAt: $paidAt')
          ..write(')'))
        .toString();
  }
}

class $KhataEntriesTable extends KhataEntries
    with TableInfo<$KhataEntriesTable, KhataEntryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $KhataEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _customerIdMeta = const VerificationMeta(
    'customerId',
  );
  @override
  late final GeneratedColumn<int> customerId = GeneratedColumn<int>(
    'customer_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES customers (id)',
    ),
  );
  static const VerificationMeta _billIdMeta = const VerificationMeta('billId');
  @override
  late final GeneratedColumn<int> billId = GeneratedColumn<int>(
    'bill_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES bills (id)',
    ),
  );
  static const VerificationMeta _paymentIdMeta = const VerificationMeta(
    'paymentId',
  );
  @override
  late final GeneratedColumn<int> paymentId = GeneratedColumn<int>(
    'payment_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES payments (id)',
    ),
  );
  static const VerificationMeta _amountPaiseMeta = const VerificationMeta(
    'amountPaise',
  );
  @override
  late final GeneratedColumn<int> amountPaise = GeneratedColumn<int>(
    'amount_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    customerId,
    billId,
    paymentId,
    amountPaise,
    createdAt,
    note,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'khata_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<KhataEntryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('customer_id')) {
      context.handle(
        _customerIdMeta,
        customerId.isAcceptableOrUnknown(data['customer_id']!, _customerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_customerIdMeta);
    }
    if (data.containsKey('bill_id')) {
      context.handle(
        _billIdMeta,
        billId.isAcceptableOrUnknown(data['bill_id']!, _billIdMeta),
      );
    }
    if (data.containsKey('payment_id')) {
      context.handle(
        _paymentIdMeta,
        paymentId.isAcceptableOrUnknown(data['payment_id']!, _paymentIdMeta),
      );
    }
    if (data.containsKey('amount_paise')) {
      context.handle(
        _amountPaiseMeta,
        amountPaise.isAcceptableOrUnknown(
          data['amount_paise']!,
          _amountPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_amountPaiseMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  KhataEntryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return KhataEntryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      customerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}customer_id'],
      )!,
      billId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bill_id'],
      ),
      paymentId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}payment_id'],
      ),
      amountPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount_paise'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
    );
  }

  @override
  $KhataEntriesTable createAlias(String alias) {
    return $KhataEntriesTable(attachedDatabase, alias);
  }
}

class KhataEntryRow extends DataClass implements Insertable<KhataEntryRow> {
  final int id;
  final int customerId;
  final int? billId;
  final int? paymentId;
  final int amountPaise;
  final String createdAt;
  final String? note;
  const KhataEntryRow({
    required this.id,
    required this.customerId,
    this.billId,
    this.paymentId,
    required this.amountPaise,
    required this.createdAt,
    this.note,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['customer_id'] = Variable<int>(customerId);
    if (!nullToAbsent || billId != null) {
      map['bill_id'] = Variable<int>(billId);
    }
    if (!nullToAbsent || paymentId != null) {
      map['payment_id'] = Variable<int>(paymentId);
    }
    map['amount_paise'] = Variable<int>(amountPaise);
    map['created_at'] = Variable<String>(createdAt);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    return map;
  }

  KhataEntriesCompanion toCompanion(bool nullToAbsent) {
    return KhataEntriesCompanion(
      id: Value(id),
      customerId: Value(customerId),
      billId: billId == null && nullToAbsent
          ? const Value.absent()
          : Value(billId),
      paymentId: paymentId == null && nullToAbsent
          ? const Value.absent()
          : Value(paymentId),
      amountPaise: Value(amountPaise),
      createdAt: Value(createdAt),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
    );
  }

  factory KhataEntryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return KhataEntryRow(
      id: serializer.fromJson<int>(json['id']),
      customerId: serializer.fromJson<int>(json['customerId']),
      billId: serializer.fromJson<int?>(json['billId']),
      paymentId: serializer.fromJson<int?>(json['paymentId']),
      amountPaise: serializer.fromJson<int>(json['amountPaise']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
      note: serializer.fromJson<String?>(json['note']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'customerId': serializer.toJson<int>(customerId),
      'billId': serializer.toJson<int?>(billId),
      'paymentId': serializer.toJson<int?>(paymentId),
      'amountPaise': serializer.toJson<int>(amountPaise),
      'createdAt': serializer.toJson<String>(createdAt),
      'note': serializer.toJson<String?>(note),
    };
  }

  KhataEntryRow copyWith({
    int? id,
    int? customerId,
    Value<int?> billId = const Value.absent(),
    Value<int?> paymentId = const Value.absent(),
    int? amountPaise,
    String? createdAt,
    Value<String?> note = const Value.absent(),
  }) => KhataEntryRow(
    id: id ?? this.id,
    customerId: customerId ?? this.customerId,
    billId: billId.present ? billId.value : this.billId,
    paymentId: paymentId.present ? paymentId.value : this.paymentId,
    amountPaise: amountPaise ?? this.amountPaise,
    createdAt: createdAt ?? this.createdAt,
    note: note.present ? note.value : this.note,
  );
  KhataEntryRow copyWithCompanion(KhataEntriesCompanion data) {
    return KhataEntryRow(
      id: data.id.present ? data.id.value : this.id,
      customerId: data.customerId.present
          ? data.customerId.value
          : this.customerId,
      billId: data.billId.present ? data.billId.value : this.billId,
      paymentId: data.paymentId.present ? data.paymentId.value : this.paymentId,
      amountPaise: data.amountPaise.present
          ? data.amountPaise.value
          : this.amountPaise,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      note: data.note.present ? data.note.value : this.note,
    );
  }

  @override
  String toString() {
    return (StringBuffer('KhataEntryRow(')
          ..write('id: $id, ')
          ..write('customerId: $customerId, ')
          ..write('billId: $billId, ')
          ..write('paymentId: $paymentId, ')
          ..write('amountPaise: $amountPaise, ')
          ..write('createdAt: $createdAt, ')
          ..write('note: $note')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    customerId,
    billId,
    paymentId,
    amountPaise,
    createdAt,
    note,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is KhataEntryRow &&
          other.id == this.id &&
          other.customerId == this.customerId &&
          other.billId == this.billId &&
          other.paymentId == this.paymentId &&
          other.amountPaise == this.amountPaise &&
          other.createdAt == this.createdAt &&
          other.note == this.note);
}

class KhataEntriesCompanion extends UpdateCompanion<KhataEntryRow> {
  final Value<int> id;
  final Value<int> customerId;
  final Value<int?> billId;
  final Value<int?> paymentId;
  final Value<int> amountPaise;
  final Value<String> createdAt;
  final Value<String?> note;
  const KhataEntriesCompanion({
    this.id = const Value.absent(),
    this.customerId = const Value.absent(),
    this.billId = const Value.absent(),
    this.paymentId = const Value.absent(),
    this.amountPaise = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.note = const Value.absent(),
  });
  KhataEntriesCompanion.insert({
    this.id = const Value.absent(),
    required int customerId,
    this.billId = const Value.absent(),
    this.paymentId = const Value.absent(),
    required int amountPaise,
    required String createdAt,
    this.note = const Value.absent(),
  }) : customerId = Value(customerId),
       amountPaise = Value(amountPaise),
       createdAt = Value(createdAt);
  static Insertable<KhataEntryRow> custom({
    Expression<int>? id,
    Expression<int>? customerId,
    Expression<int>? billId,
    Expression<int>? paymentId,
    Expression<int>? amountPaise,
    Expression<String>? createdAt,
    Expression<String>? note,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (customerId != null) 'customer_id': customerId,
      if (billId != null) 'bill_id': billId,
      if (paymentId != null) 'payment_id': paymentId,
      if (amountPaise != null) 'amount_paise': amountPaise,
      if (createdAt != null) 'created_at': createdAt,
      if (note != null) 'note': note,
    });
  }

  KhataEntriesCompanion copyWith({
    Value<int>? id,
    Value<int>? customerId,
    Value<int?>? billId,
    Value<int?>? paymentId,
    Value<int>? amountPaise,
    Value<String>? createdAt,
    Value<String?>? note,
  }) {
    return KhataEntriesCompanion(
      id: id ?? this.id,
      customerId: customerId ?? this.customerId,
      billId: billId ?? this.billId,
      paymentId: paymentId ?? this.paymentId,
      amountPaise: amountPaise ?? this.amountPaise,
      createdAt: createdAt ?? this.createdAt,
      note: note ?? this.note,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (customerId.present) {
      map['customer_id'] = Variable<int>(customerId.value);
    }
    if (billId.present) {
      map['bill_id'] = Variable<int>(billId.value);
    }
    if (paymentId.present) {
      map['payment_id'] = Variable<int>(paymentId.value);
    }
    if (amountPaise.present) {
      map['amount_paise'] = Variable<int>(amountPaise.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('KhataEntriesCompanion(')
          ..write('id: $id, ')
          ..write('customerId: $customerId, ')
          ..write('billId: $billId, ')
          ..write('paymentId: $paymentId, ')
          ..write('amountPaise: $amountPaise, ')
          ..write('createdAt: $createdAt, ')
          ..write('note: $note')
          ..write(')'))
        .toString();
  }
}

class $StockMovementsTable extends StockMovements
    with TableInfo<$StockMovementsTable, StockMovementRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StockMovementsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _qtyChangeMeta = const VerificationMeta(
    'qtyChange',
  );
  @override
  late final GeneratedColumn<int> qtyChange = GeneratedColumn<int>(
    'qty_change',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reasonMeta = const VerificationMeta('reason');
  @override
  late final GeneratedColumn<String> reason = GeneratedColumn<String>(
    'reason',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _billIdMeta = const VerificationMeta('billId');
  @override
  late final GeneratedColumn<int> billId = GeneratedColumn<int>(
    'bill_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES bills (id)',
    ),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    productId,
    qtyChange,
    reason,
    billId,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stock_movements';
  @override
  VerificationContext validateIntegrity(
    Insertable<StockMovementRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('qty_change')) {
      context.handle(
        _qtyChangeMeta,
        qtyChange.isAcceptableOrUnknown(data['qty_change']!, _qtyChangeMeta),
      );
    } else if (isInserting) {
      context.missing(_qtyChangeMeta);
    }
    if (data.containsKey('reason')) {
      context.handle(
        _reasonMeta,
        reason.isAcceptableOrUnknown(data['reason']!, _reasonMeta),
      );
    } else if (isInserting) {
      context.missing(_reasonMeta);
    }
    if (data.containsKey('bill_id')) {
      context.handle(
        _billIdMeta,
        billId.isAcceptableOrUnknown(data['bill_id']!, _billIdMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StockMovementRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StockMovementRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      qtyChange: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}qty_change'],
      )!,
      reason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason'],
      )!,
      billId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bill_id'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $StockMovementsTable createAlias(String alias) {
    return $StockMovementsTable(attachedDatabase, alias);
  }
}

class StockMovementRow extends DataClass
    implements Insertable<StockMovementRow> {
  final int id;
  final int productId;
  final int qtyChange;
  final String reason;
  final int? billId;
  final String createdAt;
  const StockMovementRow({
    required this.id,
    required this.productId,
    required this.qtyChange,
    required this.reason,
    this.billId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['product_id'] = Variable<int>(productId);
    map['qty_change'] = Variable<int>(qtyChange);
    map['reason'] = Variable<String>(reason);
    if (!nullToAbsent || billId != null) {
      map['bill_id'] = Variable<int>(billId);
    }
    map['created_at'] = Variable<String>(createdAt);
    return map;
  }

  StockMovementsCompanion toCompanion(bool nullToAbsent) {
    return StockMovementsCompanion(
      id: Value(id),
      productId: Value(productId),
      qtyChange: Value(qtyChange),
      reason: Value(reason),
      billId: billId == null && nullToAbsent
          ? const Value.absent()
          : Value(billId),
      createdAt: Value(createdAt),
    );
  }

  factory StockMovementRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StockMovementRow(
      id: serializer.fromJson<int>(json['id']),
      productId: serializer.fromJson<int>(json['productId']),
      qtyChange: serializer.fromJson<int>(json['qtyChange']),
      reason: serializer.fromJson<String>(json['reason']),
      billId: serializer.fromJson<int?>(json['billId']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'productId': serializer.toJson<int>(productId),
      'qtyChange': serializer.toJson<int>(qtyChange),
      'reason': serializer.toJson<String>(reason),
      'billId': serializer.toJson<int?>(billId),
      'createdAt': serializer.toJson<String>(createdAt),
    };
  }

  StockMovementRow copyWith({
    int? id,
    int? productId,
    int? qtyChange,
    String? reason,
    Value<int?> billId = const Value.absent(),
    String? createdAt,
  }) => StockMovementRow(
    id: id ?? this.id,
    productId: productId ?? this.productId,
    qtyChange: qtyChange ?? this.qtyChange,
    reason: reason ?? this.reason,
    billId: billId.present ? billId.value : this.billId,
    createdAt: createdAt ?? this.createdAt,
  );
  StockMovementRow copyWithCompanion(StockMovementsCompanion data) {
    return StockMovementRow(
      id: data.id.present ? data.id.value : this.id,
      productId: data.productId.present ? data.productId.value : this.productId,
      qtyChange: data.qtyChange.present ? data.qtyChange.value : this.qtyChange,
      reason: data.reason.present ? data.reason.value : this.reason,
      billId: data.billId.present ? data.billId.value : this.billId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StockMovementRow(')
          ..write('id: $id, ')
          ..write('productId: $productId, ')
          ..write('qtyChange: $qtyChange, ')
          ..write('reason: $reason, ')
          ..write('billId: $billId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, productId, qtyChange, reason, billId, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StockMovementRow &&
          other.id == this.id &&
          other.productId == this.productId &&
          other.qtyChange == this.qtyChange &&
          other.reason == this.reason &&
          other.billId == this.billId &&
          other.createdAt == this.createdAt);
}

class StockMovementsCompanion extends UpdateCompanion<StockMovementRow> {
  final Value<int> id;
  final Value<int> productId;
  final Value<int> qtyChange;
  final Value<String> reason;
  final Value<int?> billId;
  final Value<String> createdAt;
  const StockMovementsCompanion({
    this.id = const Value.absent(),
    this.productId = const Value.absent(),
    this.qtyChange = const Value.absent(),
    this.reason = const Value.absent(),
    this.billId = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  StockMovementsCompanion.insert({
    this.id = const Value.absent(),
    required int productId,
    required int qtyChange,
    required String reason,
    this.billId = const Value.absent(),
    required String createdAt,
  }) : productId = Value(productId),
       qtyChange = Value(qtyChange),
       reason = Value(reason),
       createdAt = Value(createdAt);
  static Insertable<StockMovementRow> custom({
    Expression<int>? id,
    Expression<int>? productId,
    Expression<int>? qtyChange,
    Expression<String>? reason,
    Expression<int>? billId,
    Expression<String>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (productId != null) 'product_id': productId,
      if (qtyChange != null) 'qty_change': qtyChange,
      if (reason != null) 'reason': reason,
      if (billId != null) 'bill_id': billId,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  StockMovementsCompanion copyWith({
    Value<int>? id,
    Value<int>? productId,
    Value<int>? qtyChange,
    Value<String>? reason,
    Value<int?>? billId,
    Value<String>? createdAt,
  }) {
    return StockMovementsCompanion(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      qtyChange: qtyChange ?? this.qtyChange,
      reason: reason ?? this.reason,
      billId: billId ?? this.billId,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (qtyChange.present) {
      map['qty_change'] = Variable<int>(qtyChange.value);
    }
    if (reason.present) {
      map['reason'] = Variable<String>(reason.value);
    }
    if (billId.present) {
      map['bill_id'] = Variable<int>(billId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StockMovementsCompanion(')
          ..write('id: $id, ')
          ..write('productId: $productId, ')
          ..write('qtyChange: $qtyChange, ')
          ..write('reason: $reason, ')
          ..write('billId: $billId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $DayClosingsTable extends DayClosings
    with TableInfo<$DayClosingsTable, DayClosingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DayClosingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _businessDateMeta = const VerificationMeta(
    'businessDate',
  );
  @override
  late final GeneratedColumn<String> businessDate = GeneratedColumn<String>(
    'business_date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _openingCashPaiseMeta = const VerificationMeta(
    'openingCashPaise',
  );
  @override
  late final GeneratedColumn<int> openingCashPaise = GeneratedColumn<int>(
    'opening_cash_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _cashOutPaiseMeta = const VerificationMeta(
    'cashOutPaise',
  );
  @override
  late final GeneratedColumn<int> cashOutPaise = GeneratedColumn<int>(
    'cash_out_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _expectedCashPaiseMeta = const VerificationMeta(
    'expectedCashPaise',
  );
  @override
  late final GeneratedColumn<int> expectedCashPaise = GeneratedColumn<int>(
    'expected_cash_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _countedCashPaiseMeta = const VerificationMeta(
    'countedCashPaise',
  );
  @override
  late final GeneratedColumn<int> countedCashPaise = GeneratedColumn<int>(
    'counted_cash_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    businessDate,
    openingCashPaise,
    cashOutPaise,
    expectedCashPaise,
    countedCashPaise,
    note,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'day_closings';
  @override
  VerificationContext validateIntegrity(
    Insertable<DayClosingRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('business_date')) {
      context.handle(
        _businessDateMeta,
        businessDate.isAcceptableOrUnknown(
          data['business_date']!,
          _businessDateMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_businessDateMeta);
    }
    if (data.containsKey('opening_cash_paise')) {
      context.handle(
        _openingCashPaiseMeta,
        openingCashPaise.isAcceptableOrUnknown(
          data['opening_cash_paise']!,
          _openingCashPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_openingCashPaiseMeta);
    }
    if (data.containsKey('cash_out_paise')) {
      context.handle(
        _cashOutPaiseMeta,
        cashOutPaise.isAcceptableOrUnknown(
          data['cash_out_paise']!,
          _cashOutPaiseMeta,
        ),
      );
    }
    if (data.containsKey('expected_cash_paise')) {
      context.handle(
        _expectedCashPaiseMeta,
        expectedCashPaise.isAcceptableOrUnknown(
          data['expected_cash_paise']!,
          _expectedCashPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_expectedCashPaiseMeta);
    }
    if (data.containsKey('counted_cash_paise')) {
      context.handle(
        _countedCashPaiseMeta,
        countedCashPaise.isAcceptableOrUnknown(
          data['counted_cash_paise']!,
          _countedCashPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_countedCashPaiseMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DayClosingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DayClosingRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      businessDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}business_date'],
      )!,
      openingCashPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}opening_cash_paise'],
      )!,
      cashOutPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cash_out_paise'],
      )!,
      expectedCashPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}expected_cash_paise'],
      )!,
      countedCashPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}counted_cash_paise'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
    );
  }

  @override
  $DayClosingsTable createAlias(String alias) {
    return $DayClosingsTable(attachedDatabase, alias);
  }
}

class DayClosingRow extends DataClass implements Insertable<DayClosingRow> {
  final int id;
  final String businessDate;
  final int openingCashPaise;
  final int cashOutPaise;
  final int expectedCashPaise;
  final int countedCashPaise;
  final String? note;
  const DayClosingRow({
    required this.id,
    required this.businessDate,
    required this.openingCashPaise,
    required this.cashOutPaise,
    required this.expectedCashPaise,
    required this.countedCashPaise,
    this.note,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['business_date'] = Variable<String>(businessDate);
    map['opening_cash_paise'] = Variable<int>(openingCashPaise);
    map['cash_out_paise'] = Variable<int>(cashOutPaise);
    map['expected_cash_paise'] = Variable<int>(expectedCashPaise);
    map['counted_cash_paise'] = Variable<int>(countedCashPaise);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    return map;
  }

  DayClosingsCompanion toCompanion(bool nullToAbsent) {
    return DayClosingsCompanion(
      id: Value(id),
      businessDate: Value(businessDate),
      openingCashPaise: Value(openingCashPaise),
      cashOutPaise: Value(cashOutPaise),
      expectedCashPaise: Value(expectedCashPaise),
      countedCashPaise: Value(countedCashPaise),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
    );
  }

  factory DayClosingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DayClosingRow(
      id: serializer.fromJson<int>(json['id']),
      businessDate: serializer.fromJson<String>(json['businessDate']),
      openingCashPaise: serializer.fromJson<int>(json['openingCashPaise']),
      cashOutPaise: serializer.fromJson<int>(json['cashOutPaise']),
      expectedCashPaise: serializer.fromJson<int>(json['expectedCashPaise']),
      countedCashPaise: serializer.fromJson<int>(json['countedCashPaise']),
      note: serializer.fromJson<String?>(json['note']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'businessDate': serializer.toJson<String>(businessDate),
      'openingCashPaise': serializer.toJson<int>(openingCashPaise),
      'cashOutPaise': serializer.toJson<int>(cashOutPaise),
      'expectedCashPaise': serializer.toJson<int>(expectedCashPaise),
      'countedCashPaise': serializer.toJson<int>(countedCashPaise),
      'note': serializer.toJson<String?>(note),
    };
  }

  DayClosingRow copyWith({
    int? id,
    String? businessDate,
    int? openingCashPaise,
    int? cashOutPaise,
    int? expectedCashPaise,
    int? countedCashPaise,
    Value<String?> note = const Value.absent(),
  }) => DayClosingRow(
    id: id ?? this.id,
    businessDate: businessDate ?? this.businessDate,
    openingCashPaise: openingCashPaise ?? this.openingCashPaise,
    cashOutPaise: cashOutPaise ?? this.cashOutPaise,
    expectedCashPaise: expectedCashPaise ?? this.expectedCashPaise,
    countedCashPaise: countedCashPaise ?? this.countedCashPaise,
    note: note.present ? note.value : this.note,
  );
  DayClosingRow copyWithCompanion(DayClosingsCompanion data) {
    return DayClosingRow(
      id: data.id.present ? data.id.value : this.id,
      businessDate: data.businessDate.present
          ? data.businessDate.value
          : this.businessDate,
      openingCashPaise: data.openingCashPaise.present
          ? data.openingCashPaise.value
          : this.openingCashPaise,
      cashOutPaise: data.cashOutPaise.present
          ? data.cashOutPaise.value
          : this.cashOutPaise,
      expectedCashPaise: data.expectedCashPaise.present
          ? data.expectedCashPaise.value
          : this.expectedCashPaise,
      countedCashPaise: data.countedCashPaise.present
          ? data.countedCashPaise.value
          : this.countedCashPaise,
      note: data.note.present ? data.note.value : this.note,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DayClosingRow(')
          ..write('id: $id, ')
          ..write('businessDate: $businessDate, ')
          ..write('openingCashPaise: $openingCashPaise, ')
          ..write('cashOutPaise: $cashOutPaise, ')
          ..write('expectedCashPaise: $expectedCashPaise, ')
          ..write('countedCashPaise: $countedCashPaise, ')
          ..write('note: $note')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    businessDate,
    openingCashPaise,
    cashOutPaise,
    expectedCashPaise,
    countedCashPaise,
    note,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DayClosingRow &&
          other.id == this.id &&
          other.businessDate == this.businessDate &&
          other.openingCashPaise == this.openingCashPaise &&
          other.cashOutPaise == this.cashOutPaise &&
          other.expectedCashPaise == this.expectedCashPaise &&
          other.countedCashPaise == this.countedCashPaise &&
          other.note == this.note);
}

class DayClosingsCompanion extends UpdateCompanion<DayClosingRow> {
  final Value<int> id;
  final Value<String> businessDate;
  final Value<int> openingCashPaise;
  final Value<int> cashOutPaise;
  final Value<int> expectedCashPaise;
  final Value<int> countedCashPaise;
  final Value<String?> note;
  const DayClosingsCompanion({
    this.id = const Value.absent(),
    this.businessDate = const Value.absent(),
    this.openingCashPaise = const Value.absent(),
    this.cashOutPaise = const Value.absent(),
    this.expectedCashPaise = const Value.absent(),
    this.countedCashPaise = const Value.absent(),
    this.note = const Value.absent(),
  });
  DayClosingsCompanion.insert({
    this.id = const Value.absent(),
    required String businessDate,
    required int openingCashPaise,
    this.cashOutPaise = const Value.absent(),
    required int expectedCashPaise,
    required int countedCashPaise,
    this.note = const Value.absent(),
  }) : businessDate = Value(businessDate),
       openingCashPaise = Value(openingCashPaise),
       expectedCashPaise = Value(expectedCashPaise),
       countedCashPaise = Value(countedCashPaise);
  static Insertable<DayClosingRow> custom({
    Expression<int>? id,
    Expression<String>? businessDate,
    Expression<int>? openingCashPaise,
    Expression<int>? cashOutPaise,
    Expression<int>? expectedCashPaise,
    Expression<int>? countedCashPaise,
    Expression<String>? note,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (businessDate != null) 'business_date': businessDate,
      if (openingCashPaise != null) 'opening_cash_paise': openingCashPaise,
      if (cashOutPaise != null) 'cash_out_paise': cashOutPaise,
      if (expectedCashPaise != null) 'expected_cash_paise': expectedCashPaise,
      if (countedCashPaise != null) 'counted_cash_paise': countedCashPaise,
      if (note != null) 'note': note,
    });
  }

  DayClosingsCompanion copyWith({
    Value<int>? id,
    Value<String>? businessDate,
    Value<int>? openingCashPaise,
    Value<int>? cashOutPaise,
    Value<int>? expectedCashPaise,
    Value<int>? countedCashPaise,
    Value<String?>? note,
  }) {
    return DayClosingsCompanion(
      id: id ?? this.id,
      businessDate: businessDate ?? this.businessDate,
      openingCashPaise: openingCashPaise ?? this.openingCashPaise,
      cashOutPaise: cashOutPaise ?? this.cashOutPaise,
      expectedCashPaise: expectedCashPaise ?? this.expectedCashPaise,
      countedCashPaise: countedCashPaise ?? this.countedCashPaise,
      note: note ?? this.note,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (businessDate.present) {
      map['business_date'] = Variable<String>(businessDate.value);
    }
    if (openingCashPaise.present) {
      map['opening_cash_paise'] = Variable<int>(openingCashPaise.value);
    }
    if (cashOutPaise.present) {
      map['cash_out_paise'] = Variable<int>(cashOutPaise.value);
    }
    if (expectedCashPaise.present) {
      map['expected_cash_paise'] = Variable<int>(expectedCashPaise.value);
    }
    if (countedCashPaise.present) {
      map['counted_cash_paise'] = Variable<int>(countedCashPaise.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DayClosingsCompanion(')
          ..write('id: $id, ')
          ..write('businessDate: $businessDate, ')
          ..write('openingCashPaise: $openingCashPaise, ')
          ..write('cashOutPaise: $cashOutPaise, ')
          ..write('expectedCashPaise: $expectedCashPaise, ')
          ..write('countedCashPaise: $countedCashPaise, ')
          ..write('note: $note')
          ..write(')'))
        .toString();
  }
}

class $SuppliersTable extends Suppliers
    with TableInfo<$SuppliersTable, SupplierRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SuppliersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _phoneMeta = const VerificationMeta('phone');
  @override
  late final GeneratedColumn<String> phone = GeneratedColumn<String>(
    'phone',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, phone, notes];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'suppliers';
  @override
  VerificationContext validateIntegrity(
    Insertable<SupplierRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('phone')) {
      context.handle(
        _phoneMeta,
        phone.isAcceptableOrUnknown(data['phone']!, _phoneMeta),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SupplierRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SupplierRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      phone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone'],
      ),
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
    );
  }

  @override
  $SuppliersTable createAlias(String alias) {
    return $SuppliersTable(attachedDatabase, alias);
  }
}

class SupplierRow extends DataClass implements Insertable<SupplierRow> {
  final int id;
  final String name;
  final String? phone;
  final String? notes;
  const SupplierRow({
    required this.id,
    required this.name,
    this.phone,
    this.notes,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || phone != null) {
      map['phone'] = Variable<String>(phone);
    }
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    return map;
  }

  SuppliersCompanion toCompanion(bool nullToAbsent) {
    return SuppliersCompanion(
      id: Value(id),
      name: Value(name),
      phone: phone == null && nullToAbsent
          ? const Value.absent()
          : Value(phone),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
    );
  }

  factory SupplierRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SupplierRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      phone: serializer.fromJson<String?>(json['phone']),
      notes: serializer.fromJson<String?>(json['notes']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'phone': serializer.toJson<String?>(phone),
      'notes': serializer.toJson<String?>(notes),
    };
  }

  SupplierRow copyWith({
    int? id,
    String? name,
    Value<String?> phone = const Value.absent(),
    Value<String?> notes = const Value.absent(),
  }) => SupplierRow(
    id: id ?? this.id,
    name: name ?? this.name,
    phone: phone.present ? phone.value : this.phone,
    notes: notes.present ? notes.value : this.notes,
  );
  SupplierRow copyWithCompanion(SuppliersCompanion data) {
    return SupplierRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      phone: data.phone.present ? data.phone.value : this.phone,
      notes: data.notes.present ? data.notes.value : this.notes,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SupplierRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('notes: $notes')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, phone, notes);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SupplierRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.phone == this.phone &&
          other.notes == this.notes);
}

class SuppliersCompanion extends UpdateCompanion<SupplierRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<String?> phone;
  final Value<String?> notes;
  const SuppliersCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.phone = const Value.absent(),
    this.notes = const Value.absent(),
  });
  SuppliersCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.phone = const Value.absent(),
    this.notes = const Value.absent(),
  }) : name = Value(name);
  static Insertable<SupplierRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? phone,
    Expression<String>? notes,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (phone != null) 'phone': phone,
      if (notes != null) 'notes': notes,
    });
  }

  SuppliersCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String?>? phone,
    Value<String?>? notes,
  }) {
    return SuppliersCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      notes: notes ?? this.notes,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (phone.present) {
      map['phone'] = Variable<String>(phone.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SuppliersCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('notes: $notes')
          ..write(')'))
        .toString();
  }
}

class $PurchaseEntriesTable extends PurchaseEntries
    with TableInfo<$PurchaseEntriesTable, PurchaseEntryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PurchaseEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _supplierIdMeta = const VerificationMeta(
    'supplierId',
  );
  @override
  late final GeneratedColumn<int> supplierId = GeneratedColumn<int>(
    'supplier_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES suppliers (id)',
    ),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _qtyMeta = const VerificationMeta('qty');
  @override
  late final GeneratedColumn<int> qty = GeneratedColumn<int>(
    'qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _costPaiseMeta = const VerificationMeta(
    'costPaise',
  );
  @override
  late final GeneratedColumn<int> costPaise = GeneratedColumn<int>(
    'cost_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _expiryDateMeta = const VerificationMeta(
    'expiryDate',
  );
  @override
  late final GeneratedColumn<String> expiryDate = GeneratedColumn<String>(
    'expiry_date',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    supplierId,
    productId,
    qty,
    costPaise,
    expiryDate,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'purchase_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<PurchaseEntryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('supplier_id')) {
      context.handle(
        _supplierIdMeta,
        supplierId.isAcceptableOrUnknown(data['supplier_id']!, _supplierIdMeta),
      );
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('qty')) {
      context.handle(
        _qtyMeta,
        qty.isAcceptableOrUnknown(data['qty']!, _qtyMeta),
      );
    } else if (isInserting) {
      context.missing(_qtyMeta);
    }
    if (data.containsKey('cost_paise')) {
      context.handle(
        _costPaiseMeta,
        costPaise.isAcceptableOrUnknown(data['cost_paise']!, _costPaiseMeta),
      );
    } else if (isInserting) {
      context.missing(_costPaiseMeta);
    }
    if (data.containsKey('expiry_date')) {
      context.handle(
        _expiryDateMeta,
        expiryDate.isAcceptableOrUnknown(data['expiry_date']!, _expiryDateMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PurchaseEntryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PurchaseEntryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      supplierId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}supplier_id'],
      ),
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      qty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}qty'],
      )!,
      costPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cost_paise'],
      )!,
      expiryDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}expiry_date'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $PurchaseEntriesTable createAlias(String alias) {
    return $PurchaseEntriesTable(attachedDatabase, alias);
  }
}

class PurchaseEntryRow extends DataClass
    implements Insertable<PurchaseEntryRow> {
  final int id;
  final int? supplierId;
  final int productId;
  final int qty;
  final int costPaise;
  final String? expiryDate;
  final String createdAt;
  const PurchaseEntryRow({
    required this.id,
    this.supplierId,
    required this.productId,
    required this.qty,
    required this.costPaise,
    this.expiryDate,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || supplierId != null) {
      map['supplier_id'] = Variable<int>(supplierId);
    }
    map['product_id'] = Variable<int>(productId);
    map['qty'] = Variable<int>(qty);
    map['cost_paise'] = Variable<int>(costPaise);
    if (!nullToAbsent || expiryDate != null) {
      map['expiry_date'] = Variable<String>(expiryDate);
    }
    map['created_at'] = Variable<String>(createdAt);
    return map;
  }

  PurchaseEntriesCompanion toCompanion(bool nullToAbsent) {
    return PurchaseEntriesCompanion(
      id: Value(id),
      supplierId: supplierId == null && nullToAbsent
          ? const Value.absent()
          : Value(supplierId),
      productId: Value(productId),
      qty: Value(qty),
      costPaise: Value(costPaise),
      expiryDate: expiryDate == null && nullToAbsent
          ? const Value.absent()
          : Value(expiryDate),
      createdAt: Value(createdAt),
    );
  }

  factory PurchaseEntryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PurchaseEntryRow(
      id: serializer.fromJson<int>(json['id']),
      supplierId: serializer.fromJson<int?>(json['supplierId']),
      productId: serializer.fromJson<int>(json['productId']),
      qty: serializer.fromJson<int>(json['qty']),
      costPaise: serializer.fromJson<int>(json['costPaise']),
      expiryDate: serializer.fromJson<String?>(json['expiryDate']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'supplierId': serializer.toJson<int?>(supplierId),
      'productId': serializer.toJson<int>(productId),
      'qty': serializer.toJson<int>(qty),
      'costPaise': serializer.toJson<int>(costPaise),
      'expiryDate': serializer.toJson<String?>(expiryDate),
      'createdAt': serializer.toJson<String>(createdAt),
    };
  }

  PurchaseEntryRow copyWith({
    int? id,
    Value<int?> supplierId = const Value.absent(),
    int? productId,
    int? qty,
    int? costPaise,
    Value<String?> expiryDate = const Value.absent(),
    String? createdAt,
  }) => PurchaseEntryRow(
    id: id ?? this.id,
    supplierId: supplierId.present ? supplierId.value : this.supplierId,
    productId: productId ?? this.productId,
    qty: qty ?? this.qty,
    costPaise: costPaise ?? this.costPaise,
    expiryDate: expiryDate.present ? expiryDate.value : this.expiryDate,
    createdAt: createdAt ?? this.createdAt,
  );
  PurchaseEntryRow copyWithCompanion(PurchaseEntriesCompanion data) {
    return PurchaseEntryRow(
      id: data.id.present ? data.id.value : this.id,
      supplierId: data.supplierId.present
          ? data.supplierId.value
          : this.supplierId,
      productId: data.productId.present ? data.productId.value : this.productId,
      qty: data.qty.present ? data.qty.value : this.qty,
      costPaise: data.costPaise.present ? data.costPaise.value : this.costPaise,
      expiryDate: data.expiryDate.present
          ? data.expiryDate.value
          : this.expiryDate,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PurchaseEntryRow(')
          ..write('id: $id, ')
          ..write('supplierId: $supplierId, ')
          ..write('productId: $productId, ')
          ..write('qty: $qty, ')
          ..write('costPaise: $costPaise, ')
          ..write('expiryDate: $expiryDate, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    supplierId,
    productId,
    qty,
    costPaise,
    expiryDate,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PurchaseEntryRow &&
          other.id == this.id &&
          other.supplierId == this.supplierId &&
          other.productId == this.productId &&
          other.qty == this.qty &&
          other.costPaise == this.costPaise &&
          other.expiryDate == this.expiryDate &&
          other.createdAt == this.createdAt);
}

class PurchaseEntriesCompanion extends UpdateCompanion<PurchaseEntryRow> {
  final Value<int> id;
  final Value<int?> supplierId;
  final Value<int> productId;
  final Value<int> qty;
  final Value<int> costPaise;
  final Value<String?> expiryDate;
  final Value<String> createdAt;
  const PurchaseEntriesCompanion({
    this.id = const Value.absent(),
    this.supplierId = const Value.absent(),
    this.productId = const Value.absent(),
    this.qty = const Value.absent(),
    this.costPaise = const Value.absent(),
    this.expiryDate = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  PurchaseEntriesCompanion.insert({
    this.id = const Value.absent(),
    this.supplierId = const Value.absent(),
    required int productId,
    required int qty,
    required int costPaise,
    this.expiryDate = const Value.absent(),
    required String createdAt,
  }) : productId = Value(productId),
       qty = Value(qty),
       costPaise = Value(costPaise),
       createdAt = Value(createdAt);
  static Insertable<PurchaseEntryRow> custom({
    Expression<int>? id,
    Expression<int>? supplierId,
    Expression<int>? productId,
    Expression<int>? qty,
    Expression<int>? costPaise,
    Expression<String>? expiryDate,
    Expression<String>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (supplierId != null) 'supplier_id': supplierId,
      if (productId != null) 'product_id': productId,
      if (qty != null) 'qty': qty,
      if (costPaise != null) 'cost_paise': costPaise,
      if (expiryDate != null) 'expiry_date': expiryDate,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  PurchaseEntriesCompanion copyWith({
    Value<int>? id,
    Value<int?>? supplierId,
    Value<int>? productId,
    Value<int>? qty,
    Value<int>? costPaise,
    Value<String?>? expiryDate,
    Value<String>? createdAt,
  }) {
    return PurchaseEntriesCompanion(
      id: id ?? this.id,
      supplierId: supplierId ?? this.supplierId,
      productId: productId ?? this.productId,
      qty: qty ?? this.qty,
      costPaise: costPaise ?? this.costPaise,
      expiryDate: expiryDate ?? this.expiryDate,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (supplierId.present) {
      map['supplier_id'] = Variable<int>(supplierId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (qty.present) {
      map['qty'] = Variable<int>(qty.value);
    }
    if (costPaise.present) {
      map['cost_paise'] = Variable<int>(costPaise.value);
    }
    if (expiryDate.present) {
      map['expiry_date'] = Variable<String>(expiryDate.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PurchaseEntriesCompanion(')
          ..write('id: $id, ')
          ..write('supplierId: $supplierId, ')
          ..write('productId: $productId, ')
          ..write('qty: $qty, ')
          ..write('costPaise: $costPaise, ')
          ..write('expiryDate: $expiryDate, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $EventLogTable extends EventLog
    with TableInfo<$EventLogTable, EventLogRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $EventLogTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _eventIdMeta = const VerificationMeta(
    'eventId',
  );
  @override
  late final GeneratedColumn<String> eventId = GeneratedColumn<String>(
    'event_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<int> entityId = GeneratedColumn<int>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _eventTypeMeta = const VerificationMeta(
    'eventType',
  );
  @override
  late final GeneratedColumn<String> eventType = GeneratedColumn<String>(
    'event_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hlcPhysicalMsMeta = const VerificationMeta(
    'hlcPhysicalMs',
  );
  @override
  late final GeneratedColumn<int> hlcPhysicalMs = GeneratedColumn<int>(
    'hlc_physical_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hlcLogicalMeta = const VerificationMeta(
    'hlcLogical',
  );
  @override
  late final GeneratedColumn<int> hlcLogical = GeneratedColumn<int>(
    'hlc_logical',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nodeIdMeta = const VerificationMeta('nodeId');
  @override
  late final GeneratedColumn<String> nodeId = GeneratedColumn<String>(
    'node_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    eventId,
    entityType,
    entityId,
    eventType,
    hlcPhysicalMs,
    hlcLogical,
    nodeId,
    payloadJson,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'event_log';
  @override
  VerificationContext validateIntegrity(
    Insertable<EventLogRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('event_id')) {
      context.handle(
        _eventIdMeta,
        eventId.isAcceptableOrUnknown(data['event_id']!, _eventIdMeta),
      );
    } else if (isInserting) {
      context.missing(_eventIdMeta);
    }
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('event_type')) {
      context.handle(
        _eventTypeMeta,
        eventType.isAcceptableOrUnknown(data['event_type']!, _eventTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_eventTypeMeta);
    }
    if (data.containsKey('hlc_physical_ms')) {
      context.handle(
        _hlcPhysicalMsMeta,
        hlcPhysicalMs.isAcceptableOrUnknown(
          data['hlc_physical_ms']!,
          _hlcPhysicalMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcPhysicalMsMeta);
    }
    if (data.containsKey('hlc_logical')) {
      context.handle(
        _hlcLogicalMeta,
        hlcLogical.isAcceptableOrUnknown(data['hlc_logical']!, _hlcLogicalMeta),
      );
    } else if (isInserting) {
      context.missing(_hlcLogicalMeta);
    }
    if (data.containsKey('node_id')) {
      context.handle(
        _nodeIdMeta,
        nodeId.isAcceptableOrUnknown(data['node_id']!, _nodeIdMeta),
      );
    } else if (isInserting) {
      context.missing(_nodeIdMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  EventLogRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return EventLogRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      eventId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_id'],
      )!,
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}entity_id'],
      )!,
      eventType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_type'],
      )!,
      hlcPhysicalMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}hlc_physical_ms'],
      )!,
      hlcLogical: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}hlc_logical'],
      )!,
      nodeId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}node_id'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $EventLogTable createAlias(String alias) {
    return $EventLogTable(attachedDatabase, alias);
  }
}

class EventLogRow extends DataClass implements Insertable<EventLogRow> {
  final int id;
  final String eventId;
  final String entityType;
  final int entityId;
  final String eventType;
  final int hlcPhysicalMs;
  final int hlcLogical;
  final String nodeId;
  final String payloadJson;
  final String createdAt;
  const EventLogRow({
    required this.id,
    required this.eventId,
    required this.entityType,
    required this.entityId,
    required this.eventType,
    required this.hlcPhysicalMs,
    required this.hlcLogical,
    required this.nodeId,
    required this.payloadJson,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['event_id'] = Variable<String>(eventId);
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<int>(entityId);
    map['event_type'] = Variable<String>(eventType);
    map['hlc_physical_ms'] = Variable<int>(hlcPhysicalMs);
    map['hlc_logical'] = Variable<int>(hlcLogical);
    map['node_id'] = Variable<String>(nodeId);
    map['payload_json'] = Variable<String>(payloadJson);
    map['created_at'] = Variable<String>(createdAt);
    return map;
  }

  EventLogCompanion toCompanion(bool nullToAbsent) {
    return EventLogCompanion(
      id: Value(id),
      eventId: Value(eventId),
      entityType: Value(entityType),
      entityId: Value(entityId),
      eventType: Value(eventType),
      hlcPhysicalMs: Value(hlcPhysicalMs),
      hlcLogical: Value(hlcLogical),
      nodeId: Value(nodeId),
      payloadJson: Value(payloadJson),
      createdAt: Value(createdAt),
    );
  }

  factory EventLogRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return EventLogRow(
      id: serializer.fromJson<int>(json['id']),
      eventId: serializer.fromJson<String>(json['eventId']),
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<int>(json['entityId']),
      eventType: serializer.fromJson<String>(json['eventType']),
      hlcPhysicalMs: serializer.fromJson<int>(json['hlcPhysicalMs']),
      hlcLogical: serializer.fromJson<int>(json['hlcLogical']),
      nodeId: serializer.fromJson<String>(json['nodeId']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'eventId': serializer.toJson<String>(eventId),
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<int>(entityId),
      'eventType': serializer.toJson<String>(eventType),
      'hlcPhysicalMs': serializer.toJson<int>(hlcPhysicalMs),
      'hlcLogical': serializer.toJson<int>(hlcLogical),
      'nodeId': serializer.toJson<String>(nodeId),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'createdAt': serializer.toJson<String>(createdAt),
    };
  }

  EventLogRow copyWith({
    int? id,
    String? eventId,
    String? entityType,
    int? entityId,
    String? eventType,
    int? hlcPhysicalMs,
    int? hlcLogical,
    String? nodeId,
    String? payloadJson,
    String? createdAt,
  }) => EventLogRow(
    id: id ?? this.id,
    eventId: eventId ?? this.eventId,
    entityType: entityType ?? this.entityType,
    entityId: entityId ?? this.entityId,
    eventType: eventType ?? this.eventType,
    hlcPhysicalMs: hlcPhysicalMs ?? this.hlcPhysicalMs,
    hlcLogical: hlcLogical ?? this.hlcLogical,
    nodeId: nodeId ?? this.nodeId,
    payloadJson: payloadJson ?? this.payloadJson,
    createdAt: createdAt ?? this.createdAt,
  );
  EventLogRow copyWithCompanion(EventLogCompanion data) {
    return EventLogRow(
      id: data.id.present ? data.id.value : this.id,
      eventId: data.eventId.present ? data.eventId.value : this.eventId,
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      eventType: data.eventType.present ? data.eventType.value : this.eventType,
      hlcPhysicalMs: data.hlcPhysicalMs.present
          ? data.hlcPhysicalMs.value
          : this.hlcPhysicalMs,
      hlcLogical: data.hlcLogical.present
          ? data.hlcLogical.value
          : this.hlcLogical,
      nodeId: data.nodeId.present ? data.nodeId.value : this.nodeId,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('EventLogRow(')
          ..write('id: $id, ')
          ..write('eventId: $eventId, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('eventType: $eventType, ')
          ..write('hlcPhysicalMs: $hlcPhysicalMs, ')
          ..write('hlcLogical: $hlcLogical, ')
          ..write('nodeId: $nodeId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    eventId,
    entityType,
    entityId,
    eventType,
    hlcPhysicalMs,
    hlcLogical,
    nodeId,
    payloadJson,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is EventLogRow &&
          other.id == this.id &&
          other.eventId == this.eventId &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.eventType == this.eventType &&
          other.hlcPhysicalMs == this.hlcPhysicalMs &&
          other.hlcLogical == this.hlcLogical &&
          other.nodeId == this.nodeId &&
          other.payloadJson == this.payloadJson &&
          other.createdAt == this.createdAt);
}

class EventLogCompanion extends UpdateCompanion<EventLogRow> {
  final Value<int> id;
  final Value<String> eventId;
  final Value<String> entityType;
  final Value<int> entityId;
  final Value<String> eventType;
  final Value<int> hlcPhysicalMs;
  final Value<int> hlcLogical;
  final Value<String> nodeId;
  final Value<String> payloadJson;
  final Value<String> createdAt;
  const EventLogCompanion({
    this.id = const Value.absent(),
    this.eventId = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.eventType = const Value.absent(),
    this.hlcPhysicalMs = const Value.absent(),
    this.hlcLogical = const Value.absent(),
    this.nodeId = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  EventLogCompanion.insert({
    this.id = const Value.absent(),
    required String eventId,
    required String entityType,
    required int entityId,
    required String eventType,
    required int hlcPhysicalMs,
    required int hlcLogical,
    required String nodeId,
    required String payloadJson,
    required String createdAt,
  }) : eventId = Value(eventId),
       entityType = Value(entityType),
       entityId = Value(entityId),
       eventType = Value(eventType),
       hlcPhysicalMs = Value(hlcPhysicalMs),
       hlcLogical = Value(hlcLogical),
       nodeId = Value(nodeId),
       payloadJson = Value(payloadJson),
       createdAt = Value(createdAt);
  static Insertable<EventLogRow> custom({
    Expression<int>? id,
    Expression<String>? eventId,
    Expression<String>? entityType,
    Expression<int>? entityId,
    Expression<String>? eventType,
    Expression<int>? hlcPhysicalMs,
    Expression<int>? hlcLogical,
    Expression<String>? nodeId,
    Expression<String>? payloadJson,
    Expression<String>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (eventId != null) 'event_id': eventId,
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (eventType != null) 'event_type': eventType,
      if (hlcPhysicalMs != null) 'hlc_physical_ms': hlcPhysicalMs,
      if (hlcLogical != null) 'hlc_logical': hlcLogical,
      if (nodeId != null) 'node_id': nodeId,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  EventLogCompanion copyWith({
    Value<int>? id,
    Value<String>? eventId,
    Value<String>? entityType,
    Value<int>? entityId,
    Value<String>? eventType,
    Value<int>? hlcPhysicalMs,
    Value<int>? hlcLogical,
    Value<String>? nodeId,
    Value<String>? payloadJson,
    Value<String>? createdAt,
  }) {
    return EventLogCompanion(
      id: id ?? this.id,
      eventId: eventId ?? this.eventId,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      eventType: eventType ?? this.eventType,
      hlcPhysicalMs: hlcPhysicalMs ?? this.hlcPhysicalMs,
      hlcLogical: hlcLogical ?? this.hlcLogical,
      nodeId: nodeId ?? this.nodeId,
      payloadJson: payloadJson ?? this.payloadJson,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (eventId.present) {
      map['event_id'] = Variable<String>(eventId.value);
    }
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<int>(entityId.value);
    }
    if (eventType.present) {
      map['event_type'] = Variable<String>(eventType.value);
    }
    if (hlcPhysicalMs.present) {
      map['hlc_physical_ms'] = Variable<int>(hlcPhysicalMs.value);
    }
    if (hlcLogical.present) {
      map['hlc_logical'] = Variable<int>(hlcLogical.value);
    }
    if (nodeId.present) {
      map['node_id'] = Variable<String>(nodeId.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('EventLogCompanion(')
          ..write('id: $id, ')
          ..write('eventId: $eventId, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('eventType: $eventType, ')
          ..write('hlcPhysicalMs: $hlcPhysicalMs, ')
          ..write('hlcLogical: $hlcLogical, ')
          ..write('nodeId: $nodeId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $ActiveCartHeadersTable extends ActiveCartHeaders
    with TableInfo<$ActiveCartHeadersTable, ActiveCartHeaderRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ActiveCartHeadersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _discountPaiseMeta = const VerificationMeta(
    'discountPaise',
  );
  @override
  late final GeneratedColumn<int> discountPaise = GeneratedColumn<int>(
    'discount_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _selectedCustomerIdMeta =
      const VerificationMeta('selectedCustomerId');
  @override
  late final GeneratedColumn<int> selectedCustomerId = GeneratedColumn<int>(
    'selected_customer_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _selectedCustomerNameMeta =
      const VerificationMeta('selectedCustomerName');
  @override
  late final GeneratedColumn<String> selectedCustomerName =
      GeneratedColumn<String>(
        'selected_customer_name',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<String> updatedAt = GeneratedColumn<String>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    discountPaise,
    selectedCustomerId,
    selectedCustomerName,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'active_cart_header';
  @override
  VerificationContext validateIntegrity(
    Insertable<ActiveCartHeaderRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('discount_paise')) {
      context.handle(
        _discountPaiseMeta,
        discountPaise.isAcceptableOrUnknown(
          data['discount_paise']!,
          _discountPaiseMeta,
        ),
      );
    }
    if (data.containsKey('selected_customer_id')) {
      context.handle(
        _selectedCustomerIdMeta,
        selectedCustomerId.isAcceptableOrUnknown(
          data['selected_customer_id']!,
          _selectedCustomerIdMeta,
        ),
      );
    }
    if (data.containsKey('selected_customer_name')) {
      context.handle(
        _selectedCustomerNameMeta,
        selectedCustomerName.isAcceptableOrUnknown(
          data['selected_customer_name']!,
          _selectedCustomerNameMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ActiveCartHeaderRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ActiveCartHeaderRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      discountPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}discount_paise'],
      )!,
      selectedCustomerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}selected_customer_id'],
      ),
      selectedCustomerName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}selected_customer_name'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ActiveCartHeadersTable createAlias(String alias) {
    return $ActiveCartHeadersTable(attachedDatabase, alias);
  }
}

class ActiveCartHeaderRow extends DataClass
    implements Insertable<ActiveCartHeaderRow> {
  final int id;
  final int discountPaise;
  final int? selectedCustomerId;
  final String? selectedCustomerName;
  final String updatedAt;
  const ActiveCartHeaderRow({
    required this.id,
    required this.discountPaise,
    this.selectedCustomerId,
    this.selectedCustomerName,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['discount_paise'] = Variable<int>(discountPaise);
    if (!nullToAbsent || selectedCustomerId != null) {
      map['selected_customer_id'] = Variable<int>(selectedCustomerId);
    }
    if (!nullToAbsent || selectedCustomerName != null) {
      map['selected_customer_name'] = Variable<String>(selectedCustomerName);
    }
    map['updated_at'] = Variable<String>(updatedAt);
    return map;
  }

  ActiveCartHeadersCompanion toCompanion(bool nullToAbsent) {
    return ActiveCartHeadersCompanion(
      id: Value(id),
      discountPaise: Value(discountPaise),
      selectedCustomerId: selectedCustomerId == null && nullToAbsent
          ? const Value.absent()
          : Value(selectedCustomerId),
      selectedCustomerName: selectedCustomerName == null && nullToAbsent
          ? const Value.absent()
          : Value(selectedCustomerName),
      updatedAt: Value(updatedAt),
    );
  }

  factory ActiveCartHeaderRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ActiveCartHeaderRow(
      id: serializer.fromJson<int>(json['id']),
      discountPaise: serializer.fromJson<int>(json['discountPaise']),
      selectedCustomerId: serializer.fromJson<int?>(json['selectedCustomerId']),
      selectedCustomerName: serializer.fromJson<String?>(
        json['selectedCustomerName'],
      ),
      updatedAt: serializer.fromJson<String>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'discountPaise': serializer.toJson<int>(discountPaise),
      'selectedCustomerId': serializer.toJson<int?>(selectedCustomerId),
      'selectedCustomerName': serializer.toJson<String?>(selectedCustomerName),
      'updatedAt': serializer.toJson<String>(updatedAt),
    };
  }

  ActiveCartHeaderRow copyWith({
    int? id,
    int? discountPaise,
    Value<int?> selectedCustomerId = const Value.absent(),
    Value<String?> selectedCustomerName = const Value.absent(),
    String? updatedAt,
  }) => ActiveCartHeaderRow(
    id: id ?? this.id,
    discountPaise: discountPaise ?? this.discountPaise,
    selectedCustomerId: selectedCustomerId.present
        ? selectedCustomerId.value
        : this.selectedCustomerId,
    selectedCustomerName: selectedCustomerName.present
        ? selectedCustomerName.value
        : this.selectedCustomerName,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  ActiveCartHeaderRow copyWithCompanion(ActiveCartHeadersCompanion data) {
    return ActiveCartHeaderRow(
      id: data.id.present ? data.id.value : this.id,
      discountPaise: data.discountPaise.present
          ? data.discountPaise.value
          : this.discountPaise,
      selectedCustomerId: data.selectedCustomerId.present
          ? data.selectedCustomerId.value
          : this.selectedCustomerId,
      selectedCustomerName: data.selectedCustomerName.present
          ? data.selectedCustomerName.value
          : this.selectedCustomerName,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ActiveCartHeaderRow(')
          ..write('id: $id, ')
          ..write('discountPaise: $discountPaise, ')
          ..write('selectedCustomerId: $selectedCustomerId, ')
          ..write('selectedCustomerName: $selectedCustomerName, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    discountPaise,
    selectedCustomerId,
    selectedCustomerName,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ActiveCartHeaderRow &&
          other.id == this.id &&
          other.discountPaise == this.discountPaise &&
          other.selectedCustomerId == this.selectedCustomerId &&
          other.selectedCustomerName == this.selectedCustomerName &&
          other.updatedAt == this.updatedAt);
}

class ActiveCartHeadersCompanion extends UpdateCompanion<ActiveCartHeaderRow> {
  final Value<int> id;
  final Value<int> discountPaise;
  final Value<int?> selectedCustomerId;
  final Value<String?> selectedCustomerName;
  final Value<String> updatedAt;
  const ActiveCartHeadersCompanion({
    this.id = const Value.absent(),
    this.discountPaise = const Value.absent(),
    this.selectedCustomerId = const Value.absent(),
    this.selectedCustomerName = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  ActiveCartHeadersCompanion.insert({
    this.id = const Value.absent(),
    this.discountPaise = const Value.absent(),
    this.selectedCustomerId = const Value.absent(),
    this.selectedCustomerName = const Value.absent(),
    required String updatedAt,
  }) : updatedAt = Value(updatedAt);
  static Insertable<ActiveCartHeaderRow> custom({
    Expression<int>? id,
    Expression<int>? discountPaise,
    Expression<int>? selectedCustomerId,
    Expression<String>? selectedCustomerName,
    Expression<String>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (discountPaise != null) 'discount_paise': discountPaise,
      if (selectedCustomerId != null)
        'selected_customer_id': selectedCustomerId,
      if (selectedCustomerName != null)
        'selected_customer_name': selectedCustomerName,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  ActiveCartHeadersCompanion copyWith({
    Value<int>? id,
    Value<int>? discountPaise,
    Value<int?>? selectedCustomerId,
    Value<String?>? selectedCustomerName,
    Value<String>? updatedAt,
  }) {
    return ActiveCartHeadersCompanion(
      id: id ?? this.id,
      discountPaise: discountPaise ?? this.discountPaise,
      selectedCustomerId: selectedCustomerId ?? this.selectedCustomerId,
      selectedCustomerName: selectedCustomerName ?? this.selectedCustomerName,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (discountPaise.present) {
      map['discount_paise'] = Variable<int>(discountPaise.value);
    }
    if (selectedCustomerId.present) {
      map['selected_customer_id'] = Variable<int>(selectedCustomerId.value);
    }
    if (selectedCustomerName.present) {
      map['selected_customer_name'] = Variable<String>(
        selectedCustomerName.value,
      );
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<String>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ActiveCartHeadersCompanion(')
          ..write('id: $id, ')
          ..write('discountPaise: $discountPaise, ')
          ..write('selectedCustomerId: $selectedCustomerId, ')
          ..write('selectedCustomerName: $selectedCustomerName, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $ActiveCartLinesTable extends ActiveCartLines
    with TableInfo<$ActiveCartLinesTable, ActiveCartLineRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ActiveCartLinesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _lineOrderMeta = const VerificationMeta(
    'lineOrder',
  );
  @override
  late final GeneratedColumn<int> lineOrder = GeneratedColumn<int>(
    'line_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lineIdMeta = const VerificationMeta('lineId');
  @override
  late final GeneratedColumn<String> lineId = GeneratedColumn<String>(
    'line_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameSnapshotMeta = const VerificationMeta(
    'nameSnapshot',
  );
  @override
  late final GeneratedColumn<String> nameSnapshot = GeneratedColumn<String>(
    'name_snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _unitMeta = const VerificationMeta('unit');
  @override
  late final GeneratedColumn<String> unit = GeneratedColumn<String>(
    'unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _unitPricePaiseMeta = const VerificationMeta(
    'unitPricePaise',
  );
  @override
  late final GeneratedColumn<int> unitPricePaise = GeneratedColumn<int>(
    'unit_price_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _qtyMeta = const VerificationMeta('qty');
  @override
  late final GeneratedColumn<int> qty = GeneratedColumn<int>(
    'qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelIdMeta = const VerificationMeta(
    'labelId',
  );
  @override
  late final GeneratedColumn<int> labelId = GeneratedColumn<int>(
    'label_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isBudgetLockedMeta = const VerificationMeta(
    'isBudgetLocked',
  );
  @override
  late final GeneratedColumn<bool> isBudgetLocked = GeneratedColumn<bool>(
    'is_budget_locked',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_budget_locked" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(false),
  );
  static const VerificationMeta _lockedLineTotalPaiseMeta =
      const VerificationMeta('lockedLineTotalPaise');
  @override
  late final GeneratedColumn<int> lockedLineTotalPaise = GeneratedColumn<int>(
    'locked_line_total_paise',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _availableStockQtyMeta = const VerificationMeta(
    'availableStockQty',
  );
  @override
  late final GeneratedColumn<int> availableStockQty = GeneratedColumn<int>(
    'available_stock_qty',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    lineOrder,
    lineId,
    productId,
    nameSnapshot,
    unit,
    unitPricePaise,
    qty,
    labelId,
    isBudgetLocked,
    lockedLineTotalPaise,
    availableStockQty,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'active_cart_lines';
  @override
  VerificationContext validateIntegrity(
    Insertable<ActiveCartLineRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('line_order')) {
      context.handle(
        _lineOrderMeta,
        lineOrder.isAcceptableOrUnknown(data['line_order']!, _lineOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_lineOrderMeta);
    }
    if (data.containsKey('line_id')) {
      context.handle(
        _lineIdMeta,
        lineId.isAcceptableOrUnknown(data['line_id']!, _lineIdMeta),
      );
    } else if (isInserting) {
      context.missing(_lineIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('name_snapshot')) {
      context.handle(
        _nameSnapshotMeta,
        nameSnapshot.isAcceptableOrUnknown(
          data['name_snapshot']!,
          _nameSnapshotMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_nameSnapshotMeta);
    }
    if (data.containsKey('unit')) {
      context.handle(
        _unitMeta,
        unit.isAcceptableOrUnknown(data['unit']!, _unitMeta),
      );
    } else if (isInserting) {
      context.missing(_unitMeta);
    }
    if (data.containsKey('unit_price_paise')) {
      context.handle(
        _unitPricePaiseMeta,
        unitPricePaise.isAcceptableOrUnknown(
          data['unit_price_paise']!,
          _unitPricePaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_unitPricePaiseMeta);
    }
    if (data.containsKey('qty')) {
      context.handle(
        _qtyMeta,
        qty.isAcceptableOrUnknown(data['qty']!, _qtyMeta),
      );
    } else if (isInserting) {
      context.missing(_qtyMeta);
    }
    if (data.containsKey('label_id')) {
      context.handle(
        _labelIdMeta,
        labelId.isAcceptableOrUnknown(data['label_id']!, _labelIdMeta),
      );
    }
    if (data.containsKey('is_budget_locked')) {
      context.handle(
        _isBudgetLockedMeta,
        isBudgetLocked.isAcceptableOrUnknown(
          data['is_budget_locked']!,
          _isBudgetLockedMeta,
        ),
      );
    }
    if (data.containsKey('locked_line_total_paise')) {
      context.handle(
        _lockedLineTotalPaiseMeta,
        lockedLineTotalPaise.isAcceptableOrUnknown(
          data['locked_line_total_paise']!,
          _lockedLineTotalPaiseMeta,
        ),
      );
    }
    if (data.containsKey('available_stock_qty')) {
      context.handle(
        _availableStockQtyMeta,
        availableStockQty.isAcceptableOrUnknown(
          data['available_stock_qty']!,
          _availableStockQtyMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ActiveCartLineRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ActiveCartLineRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      lineOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}line_order'],
      )!,
      lineId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}line_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      nameSnapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_snapshot'],
      )!,
      unit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}unit'],
      )!,
      unitPricePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unit_price_paise'],
      )!,
      qty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}qty'],
      )!,
      labelId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}label_id'],
      ),
      isBudgetLocked: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_budget_locked'],
      )!,
      lockedLineTotalPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}locked_line_total_paise'],
      ),
      availableStockQty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}available_stock_qty'],
      ),
    );
  }

  @override
  $ActiveCartLinesTable createAlias(String alias) {
    return $ActiveCartLinesTable(attachedDatabase, alias);
  }
}

class ActiveCartLineRow extends DataClass
    implements Insertable<ActiveCartLineRow> {
  final int id;
  final int lineOrder;
  final String lineId;
  final int productId;
  final String nameSnapshot;
  final String unit;
  final int unitPricePaise;
  final int qty;
  final int? labelId;
  final bool isBudgetLocked;
  final int? lockedLineTotalPaise;
  final int? availableStockQty;
  const ActiveCartLineRow({
    required this.id,
    required this.lineOrder,
    required this.lineId,
    required this.productId,
    required this.nameSnapshot,
    required this.unit,
    required this.unitPricePaise,
    required this.qty,
    this.labelId,
    required this.isBudgetLocked,
    this.lockedLineTotalPaise,
    this.availableStockQty,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['line_order'] = Variable<int>(lineOrder);
    map['line_id'] = Variable<String>(lineId);
    map['product_id'] = Variable<int>(productId);
    map['name_snapshot'] = Variable<String>(nameSnapshot);
    map['unit'] = Variable<String>(unit);
    map['unit_price_paise'] = Variable<int>(unitPricePaise);
    map['qty'] = Variable<int>(qty);
    if (!nullToAbsent || labelId != null) {
      map['label_id'] = Variable<int>(labelId);
    }
    map['is_budget_locked'] = Variable<bool>(isBudgetLocked);
    if (!nullToAbsent || lockedLineTotalPaise != null) {
      map['locked_line_total_paise'] = Variable<int>(lockedLineTotalPaise);
    }
    if (!nullToAbsent || availableStockQty != null) {
      map['available_stock_qty'] = Variable<int>(availableStockQty);
    }
    return map;
  }

  ActiveCartLinesCompanion toCompanion(bool nullToAbsent) {
    return ActiveCartLinesCompanion(
      id: Value(id),
      lineOrder: Value(lineOrder),
      lineId: Value(lineId),
      productId: Value(productId),
      nameSnapshot: Value(nameSnapshot),
      unit: Value(unit),
      unitPricePaise: Value(unitPricePaise),
      qty: Value(qty),
      labelId: labelId == null && nullToAbsent
          ? const Value.absent()
          : Value(labelId),
      isBudgetLocked: Value(isBudgetLocked),
      lockedLineTotalPaise: lockedLineTotalPaise == null && nullToAbsent
          ? const Value.absent()
          : Value(lockedLineTotalPaise),
      availableStockQty: availableStockQty == null && nullToAbsent
          ? const Value.absent()
          : Value(availableStockQty),
    );
  }

  factory ActiveCartLineRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ActiveCartLineRow(
      id: serializer.fromJson<int>(json['id']),
      lineOrder: serializer.fromJson<int>(json['lineOrder']),
      lineId: serializer.fromJson<String>(json['lineId']),
      productId: serializer.fromJson<int>(json['productId']),
      nameSnapshot: serializer.fromJson<String>(json['nameSnapshot']),
      unit: serializer.fromJson<String>(json['unit']),
      unitPricePaise: serializer.fromJson<int>(json['unitPricePaise']),
      qty: serializer.fromJson<int>(json['qty']),
      labelId: serializer.fromJson<int?>(json['labelId']),
      isBudgetLocked: serializer.fromJson<bool>(json['isBudgetLocked']),
      lockedLineTotalPaise: serializer.fromJson<int?>(
        json['lockedLineTotalPaise'],
      ),
      availableStockQty: serializer.fromJson<int?>(json['availableStockQty']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'lineOrder': serializer.toJson<int>(lineOrder),
      'lineId': serializer.toJson<String>(lineId),
      'productId': serializer.toJson<int>(productId),
      'nameSnapshot': serializer.toJson<String>(nameSnapshot),
      'unit': serializer.toJson<String>(unit),
      'unitPricePaise': serializer.toJson<int>(unitPricePaise),
      'qty': serializer.toJson<int>(qty),
      'labelId': serializer.toJson<int?>(labelId),
      'isBudgetLocked': serializer.toJson<bool>(isBudgetLocked),
      'lockedLineTotalPaise': serializer.toJson<int?>(lockedLineTotalPaise),
      'availableStockQty': serializer.toJson<int?>(availableStockQty),
    };
  }

  ActiveCartLineRow copyWith({
    int? id,
    int? lineOrder,
    String? lineId,
    int? productId,
    String? nameSnapshot,
    String? unit,
    int? unitPricePaise,
    int? qty,
    Value<int?> labelId = const Value.absent(),
    bool? isBudgetLocked,
    Value<int?> lockedLineTotalPaise = const Value.absent(),
    Value<int?> availableStockQty = const Value.absent(),
  }) => ActiveCartLineRow(
    id: id ?? this.id,
    lineOrder: lineOrder ?? this.lineOrder,
    lineId: lineId ?? this.lineId,
    productId: productId ?? this.productId,
    nameSnapshot: nameSnapshot ?? this.nameSnapshot,
    unit: unit ?? this.unit,
    unitPricePaise: unitPricePaise ?? this.unitPricePaise,
    qty: qty ?? this.qty,
    labelId: labelId.present ? labelId.value : this.labelId,
    isBudgetLocked: isBudgetLocked ?? this.isBudgetLocked,
    lockedLineTotalPaise: lockedLineTotalPaise.present
        ? lockedLineTotalPaise.value
        : this.lockedLineTotalPaise,
    availableStockQty: availableStockQty.present
        ? availableStockQty.value
        : this.availableStockQty,
  );
  ActiveCartLineRow copyWithCompanion(ActiveCartLinesCompanion data) {
    return ActiveCartLineRow(
      id: data.id.present ? data.id.value : this.id,
      lineOrder: data.lineOrder.present ? data.lineOrder.value : this.lineOrder,
      lineId: data.lineId.present ? data.lineId.value : this.lineId,
      productId: data.productId.present ? data.productId.value : this.productId,
      nameSnapshot: data.nameSnapshot.present
          ? data.nameSnapshot.value
          : this.nameSnapshot,
      unit: data.unit.present ? data.unit.value : this.unit,
      unitPricePaise: data.unitPricePaise.present
          ? data.unitPricePaise.value
          : this.unitPricePaise,
      qty: data.qty.present ? data.qty.value : this.qty,
      labelId: data.labelId.present ? data.labelId.value : this.labelId,
      isBudgetLocked: data.isBudgetLocked.present
          ? data.isBudgetLocked.value
          : this.isBudgetLocked,
      lockedLineTotalPaise: data.lockedLineTotalPaise.present
          ? data.lockedLineTotalPaise.value
          : this.lockedLineTotalPaise,
      availableStockQty: data.availableStockQty.present
          ? data.availableStockQty.value
          : this.availableStockQty,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ActiveCartLineRow(')
          ..write('id: $id, ')
          ..write('lineOrder: $lineOrder, ')
          ..write('lineId: $lineId, ')
          ..write('productId: $productId, ')
          ..write('nameSnapshot: $nameSnapshot, ')
          ..write('unit: $unit, ')
          ..write('unitPricePaise: $unitPricePaise, ')
          ..write('qty: $qty, ')
          ..write('labelId: $labelId, ')
          ..write('isBudgetLocked: $isBudgetLocked, ')
          ..write('lockedLineTotalPaise: $lockedLineTotalPaise, ')
          ..write('availableStockQty: $availableStockQty')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    lineOrder,
    lineId,
    productId,
    nameSnapshot,
    unit,
    unitPricePaise,
    qty,
    labelId,
    isBudgetLocked,
    lockedLineTotalPaise,
    availableStockQty,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ActiveCartLineRow &&
          other.id == this.id &&
          other.lineOrder == this.lineOrder &&
          other.lineId == this.lineId &&
          other.productId == this.productId &&
          other.nameSnapshot == this.nameSnapshot &&
          other.unit == this.unit &&
          other.unitPricePaise == this.unitPricePaise &&
          other.qty == this.qty &&
          other.labelId == this.labelId &&
          other.isBudgetLocked == this.isBudgetLocked &&
          other.lockedLineTotalPaise == this.lockedLineTotalPaise &&
          other.availableStockQty == this.availableStockQty);
}

class ActiveCartLinesCompanion extends UpdateCompanion<ActiveCartLineRow> {
  final Value<int> id;
  final Value<int> lineOrder;
  final Value<String> lineId;
  final Value<int> productId;
  final Value<String> nameSnapshot;
  final Value<String> unit;
  final Value<int> unitPricePaise;
  final Value<int> qty;
  final Value<int?> labelId;
  final Value<bool> isBudgetLocked;
  final Value<int?> lockedLineTotalPaise;
  final Value<int?> availableStockQty;
  const ActiveCartLinesCompanion({
    this.id = const Value.absent(),
    this.lineOrder = const Value.absent(),
    this.lineId = const Value.absent(),
    this.productId = const Value.absent(),
    this.nameSnapshot = const Value.absent(),
    this.unit = const Value.absent(),
    this.unitPricePaise = const Value.absent(),
    this.qty = const Value.absent(),
    this.labelId = const Value.absent(),
    this.isBudgetLocked = const Value.absent(),
    this.lockedLineTotalPaise = const Value.absent(),
    this.availableStockQty = const Value.absent(),
  });
  ActiveCartLinesCompanion.insert({
    this.id = const Value.absent(),
    required int lineOrder,
    required String lineId,
    required int productId,
    required String nameSnapshot,
    required String unit,
    required int unitPricePaise,
    required int qty,
    this.labelId = const Value.absent(),
    this.isBudgetLocked = const Value.absent(),
    this.lockedLineTotalPaise = const Value.absent(),
    this.availableStockQty = const Value.absent(),
  }) : lineOrder = Value(lineOrder),
       lineId = Value(lineId),
       productId = Value(productId),
       nameSnapshot = Value(nameSnapshot),
       unit = Value(unit),
       unitPricePaise = Value(unitPricePaise),
       qty = Value(qty);
  static Insertable<ActiveCartLineRow> custom({
    Expression<int>? id,
    Expression<int>? lineOrder,
    Expression<String>? lineId,
    Expression<int>? productId,
    Expression<String>? nameSnapshot,
    Expression<String>? unit,
    Expression<int>? unitPricePaise,
    Expression<int>? qty,
    Expression<int>? labelId,
    Expression<bool>? isBudgetLocked,
    Expression<int>? lockedLineTotalPaise,
    Expression<int>? availableStockQty,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (lineOrder != null) 'line_order': lineOrder,
      if (lineId != null) 'line_id': lineId,
      if (productId != null) 'product_id': productId,
      if (nameSnapshot != null) 'name_snapshot': nameSnapshot,
      if (unit != null) 'unit': unit,
      if (unitPricePaise != null) 'unit_price_paise': unitPricePaise,
      if (qty != null) 'qty': qty,
      if (labelId != null) 'label_id': labelId,
      if (isBudgetLocked != null) 'is_budget_locked': isBudgetLocked,
      if (lockedLineTotalPaise != null)
        'locked_line_total_paise': lockedLineTotalPaise,
      if (availableStockQty != null) 'available_stock_qty': availableStockQty,
    });
  }

  ActiveCartLinesCompanion copyWith({
    Value<int>? id,
    Value<int>? lineOrder,
    Value<String>? lineId,
    Value<int>? productId,
    Value<String>? nameSnapshot,
    Value<String>? unit,
    Value<int>? unitPricePaise,
    Value<int>? qty,
    Value<int?>? labelId,
    Value<bool>? isBudgetLocked,
    Value<int?>? lockedLineTotalPaise,
    Value<int?>? availableStockQty,
  }) {
    return ActiveCartLinesCompanion(
      id: id ?? this.id,
      lineOrder: lineOrder ?? this.lineOrder,
      lineId: lineId ?? this.lineId,
      productId: productId ?? this.productId,
      nameSnapshot: nameSnapshot ?? this.nameSnapshot,
      unit: unit ?? this.unit,
      unitPricePaise: unitPricePaise ?? this.unitPricePaise,
      qty: qty ?? this.qty,
      labelId: labelId ?? this.labelId,
      isBudgetLocked: isBudgetLocked ?? this.isBudgetLocked,
      lockedLineTotalPaise: lockedLineTotalPaise ?? this.lockedLineTotalPaise,
      availableStockQty: availableStockQty ?? this.availableStockQty,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (lineOrder.present) {
      map['line_order'] = Variable<int>(lineOrder.value);
    }
    if (lineId.present) {
      map['line_id'] = Variable<String>(lineId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (nameSnapshot.present) {
      map['name_snapshot'] = Variable<String>(nameSnapshot.value);
    }
    if (unit.present) {
      map['unit'] = Variable<String>(unit.value);
    }
    if (unitPricePaise.present) {
      map['unit_price_paise'] = Variable<int>(unitPricePaise.value);
    }
    if (qty.present) {
      map['qty'] = Variable<int>(qty.value);
    }
    if (labelId.present) {
      map['label_id'] = Variable<int>(labelId.value);
    }
    if (isBudgetLocked.present) {
      map['is_budget_locked'] = Variable<bool>(isBudgetLocked.value);
    }
    if (lockedLineTotalPaise.present) {
      map['locked_line_total_paise'] = Variable<int>(
        lockedLineTotalPaise.value,
      );
    }
    if (availableStockQty.present) {
      map['available_stock_qty'] = Variable<int>(availableStockQty.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ActiveCartLinesCompanion(')
          ..write('id: $id, ')
          ..write('lineOrder: $lineOrder, ')
          ..write('lineId: $lineId, ')
          ..write('productId: $productId, ')
          ..write('nameSnapshot: $nameSnapshot, ')
          ..write('unit: $unit, ')
          ..write('unitPricePaise: $unitPricePaise, ')
          ..write('qty: $qty, ')
          ..write('labelId: $labelId, ')
          ..write('isBudgetLocked: $isBudgetLocked, ')
          ..write('lockedLineTotalPaise: $lockedLineTotalPaise, ')
          ..write('availableStockQty: $availableStockQty')
          ..write(')'))
        .toString();
  }
}

class $ParkedCartRecordsTable extends ParkedCartRecords
    with TableInfo<$ParkedCartRecordsTable, ParkedCartDbRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ParkedCartRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _parkedIdMeta = const VerificationMeta(
    'parkedId',
  );
  @override
  late final GeneratedColumn<String> parkedId = GeneratedColumn<String>(
    'parked_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _discountPaiseMeta = const VerificationMeta(
    'discountPaise',
  );
  @override
  late final GeneratedColumn<int> discountPaise = GeneratedColumn<int>(
    'discount_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _customerIdMeta = const VerificationMeta(
    'customerId',
  );
  @override
  late final GeneratedColumn<int> customerId = GeneratedColumn<int>(
    'customer_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _customerNameMeta = const VerificationMeta(
    'customerName',
  );
  @override
  late final GeneratedColumn<String> customerName = GeneratedColumn<String>(
    'customer_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _itemsJsonMeta = const VerificationMeta(
    'itemsJson',
  );
  @override
  late final GeneratedColumn<String> itemsJson = GeneratedColumn<String>(
    'items_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    parkedId,
    label,
    createdAt,
    discountPaise,
    customerId,
    customerName,
    itemsJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'parked_carts';
  @override
  VerificationContext validateIntegrity(
    Insertable<ParkedCartDbRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('parked_id')) {
      context.handle(
        _parkedIdMeta,
        parkedId.isAcceptableOrUnknown(data['parked_id']!, _parkedIdMeta),
      );
    } else if (isInserting) {
      context.missing(_parkedIdMeta);
    }
    if (data.containsKey('label')) {
      context.handle(
        _labelMeta,
        label.isAcceptableOrUnknown(data['label']!, _labelMeta),
      );
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('discount_paise')) {
      context.handle(
        _discountPaiseMeta,
        discountPaise.isAcceptableOrUnknown(
          data['discount_paise']!,
          _discountPaiseMeta,
        ),
      );
    }
    if (data.containsKey('customer_id')) {
      context.handle(
        _customerIdMeta,
        customerId.isAcceptableOrUnknown(data['customer_id']!, _customerIdMeta),
      );
    }
    if (data.containsKey('customer_name')) {
      context.handle(
        _customerNameMeta,
        customerName.isAcceptableOrUnknown(
          data['customer_name']!,
          _customerNameMeta,
        ),
      );
    }
    if (data.containsKey('items_json')) {
      context.handle(
        _itemsJsonMeta,
        itemsJson.isAcceptableOrUnknown(data['items_json']!, _itemsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_itemsJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {parkedId};
  @override
  ParkedCartDbRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ParkedCartDbRow(
      parkedId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parked_id'],
      )!,
      label: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}label'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
      discountPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}discount_paise'],
      )!,
      customerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}customer_id'],
      ),
      customerName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}customer_name'],
      ),
      itemsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}items_json'],
      )!,
    );
  }

  @override
  $ParkedCartRecordsTable createAlias(String alias) {
    return $ParkedCartRecordsTable(attachedDatabase, alias);
  }
}

class ParkedCartDbRow extends DataClass implements Insertable<ParkedCartDbRow> {
  final String parkedId;
  final String label;
  final String createdAt;
  final int discountPaise;
  final int? customerId;
  final String? customerName;
  final String itemsJson;
  const ParkedCartDbRow({
    required this.parkedId,
    required this.label,
    required this.createdAt,
    required this.discountPaise,
    this.customerId,
    this.customerName,
    required this.itemsJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['parked_id'] = Variable<String>(parkedId);
    map['label'] = Variable<String>(label);
    map['created_at'] = Variable<String>(createdAt);
    map['discount_paise'] = Variable<int>(discountPaise);
    if (!nullToAbsent || customerId != null) {
      map['customer_id'] = Variable<int>(customerId);
    }
    if (!nullToAbsent || customerName != null) {
      map['customer_name'] = Variable<String>(customerName);
    }
    map['items_json'] = Variable<String>(itemsJson);
    return map;
  }

  ParkedCartRecordsCompanion toCompanion(bool nullToAbsent) {
    return ParkedCartRecordsCompanion(
      parkedId: Value(parkedId),
      label: Value(label),
      createdAt: Value(createdAt),
      discountPaise: Value(discountPaise),
      customerId: customerId == null && nullToAbsent
          ? const Value.absent()
          : Value(customerId),
      customerName: customerName == null && nullToAbsent
          ? const Value.absent()
          : Value(customerName),
      itemsJson: Value(itemsJson),
    );
  }

  factory ParkedCartDbRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ParkedCartDbRow(
      parkedId: serializer.fromJson<String>(json['parkedId']),
      label: serializer.fromJson<String>(json['label']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
      discountPaise: serializer.fromJson<int>(json['discountPaise']),
      customerId: serializer.fromJson<int?>(json['customerId']),
      customerName: serializer.fromJson<String?>(json['customerName']),
      itemsJson: serializer.fromJson<String>(json['itemsJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'parkedId': serializer.toJson<String>(parkedId),
      'label': serializer.toJson<String>(label),
      'createdAt': serializer.toJson<String>(createdAt),
      'discountPaise': serializer.toJson<int>(discountPaise),
      'customerId': serializer.toJson<int?>(customerId),
      'customerName': serializer.toJson<String?>(customerName),
      'itemsJson': serializer.toJson<String>(itemsJson),
    };
  }

  ParkedCartDbRow copyWith({
    String? parkedId,
    String? label,
    String? createdAt,
    int? discountPaise,
    Value<int?> customerId = const Value.absent(),
    Value<String?> customerName = const Value.absent(),
    String? itemsJson,
  }) => ParkedCartDbRow(
    parkedId: parkedId ?? this.parkedId,
    label: label ?? this.label,
    createdAt: createdAt ?? this.createdAt,
    discountPaise: discountPaise ?? this.discountPaise,
    customerId: customerId.present ? customerId.value : this.customerId,
    customerName: customerName.present ? customerName.value : this.customerName,
    itemsJson: itemsJson ?? this.itemsJson,
  );
  ParkedCartDbRow copyWithCompanion(ParkedCartRecordsCompanion data) {
    return ParkedCartDbRow(
      parkedId: data.parkedId.present ? data.parkedId.value : this.parkedId,
      label: data.label.present ? data.label.value : this.label,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      discountPaise: data.discountPaise.present
          ? data.discountPaise.value
          : this.discountPaise,
      customerId: data.customerId.present
          ? data.customerId.value
          : this.customerId,
      customerName: data.customerName.present
          ? data.customerName.value
          : this.customerName,
      itemsJson: data.itemsJson.present ? data.itemsJson.value : this.itemsJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ParkedCartDbRow(')
          ..write('parkedId: $parkedId, ')
          ..write('label: $label, ')
          ..write('createdAt: $createdAt, ')
          ..write('discountPaise: $discountPaise, ')
          ..write('customerId: $customerId, ')
          ..write('customerName: $customerName, ')
          ..write('itemsJson: $itemsJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    parkedId,
    label,
    createdAt,
    discountPaise,
    customerId,
    customerName,
    itemsJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ParkedCartDbRow &&
          other.parkedId == this.parkedId &&
          other.label == this.label &&
          other.createdAt == this.createdAt &&
          other.discountPaise == this.discountPaise &&
          other.customerId == this.customerId &&
          other.customerName == this.customerName &&
          other.itemsJson == this.itemsJson);
}

class ParkedCartRecordsCompanion extends UpdateCompanion<ParkedCartDbRow> {
  final Value<String> parkedId;
  final Value<String> label;
  final Value<String> createdAt;
  final Value<int> discountPaise;
  final Value<int?> customerId;
  final Value<String?> customerName;
  final Value<String> itemsJson;
  final Value<int> rowid;
  const ParkedCartRecordsCompanion({
    this.parkedId = const Value.absent(),
    this.label = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.discountPaise = const Value.absent(),
    this.customerId = const Value.absent(),
    this.customerName = const Value.absent(),
    this.itemsJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ParkedCartRecordsCompanion.insert({
    required String parkedId,
    required String label,
    required String createdAt,
    this.discountPaise = const Value.absent(),
    this.customerId = const Value.absent(),
    this.customerName = const Value.absent(),
    required String itemsJson,
    this.rowid = const Value.absent(),
  }) : parkedId = Value(parkedId),
       label = Value(label),
       createdAt = Value(createdAt),
       itemsJson = Value(itemsJson);
  static Insertable<ParkedCartDbRow> custom({
    Expression<String>? parkedId,
    Expression<String>? label,
    Expression<String>? createdAt,
    Expression<int>? discountPaise,
    Expression<int>? customerId,
    Expression<String>? customerName,
    Expression<String>? itemsJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (parkedId != null) 'parked_id': parkedId,
      if (label != null) 'label': label,
      if (createdAt != null) 'created_at': createdAt,
      if (discountPaise != null) 'discount_paise': discountPaise,
      if (customerId != null) 'customer_id': customerId,
      if (customerName != null) 'customer_name': customerName,
      if (itemsJson != null) 'items_json': itemsJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ParkedCartRecordsCompanion copyWith({
    Value<String>? parkedId,
    Value<String>? label,
    Value<String>? createdAt,
    Value<int>? discountPaise,
    Value<int?>? customerId,
    Value<String?>? customerName,
    Value<String>? itemsJson,
    Value<int>? rowid,
  }) {
    return ParkedCartRecordsCompanion(
      parkedId: parkedId ?? this.parkedId,
      label: label ?? this.label,
      createdAt: createdAt ?? this.createdAt,
      discountPaise: discountPaise ?? this.discountPaise,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      itemsJson: itemsJson ?? this.itemsJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (parkedId.present) {
      map['parked_id'] = Variable<String>(parkedId.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    if (discountPaise.present) {
      map['discount_paise'] = Variable<int>(discountPaise.value);
    }
    if (customerId.present) {
      map['customer_id'] = Variable<int>(customerId.value);
    }
    if (customerName.present) {
      map['customer_name'] = Variable<String>(customerName.value);
    }
    if (itemsJson.present) {
      map['items_json'] = Variable<String>(itemsJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ParkedCartRecordsCompanion(')
          ..write('parkedId: $parkedId, ')
          ..write('label: $label, ')
          ..write('createdAt: $createdAt, ')
          ..write('discountPaise: $discountPaise, ')
          ..write('customerId: $customerId, ')
          ..write('customerName: $customerName, ')
          ..write('itemsJson: $itemsJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PriceListsTable extends PriceLists
    with TableInfo<$PriceListsTable, PriceListRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PriceListsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tierTypeMeta = const VerificationMeta(
    'tierType',
  );
  @override
  late final GeneratedColumn<String> tierType = GeneratedColumn<String>(
    'tier_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isDefaultMeta = const VerificationMeta(
    'isDefault',
  );
  @override
  late final GeneratedColumn<bool> isDefault = GeneratedColumn<bool>(
    'is_default',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_default" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(false),
  );
  static const VerificationMeta _activeMeta = const VerificationMeta('active');
  @override
  late final GeneratedColumn<bool> active = GeneratedColumn<bool>(
    'active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("active" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(true),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    code,
    name,
    tierType,
    isDefault,
    active,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'price_lists';
  @override
  VerificationContext validateIntegrity(
    Insertable<PriceListRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('tier_type')) {
      context.handle(
        _tierTypeMeta,
        tierType.isAcceptableOrUnknown(data['tier_type']!, _tierTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_tierTypeMeta);
    }
    if (data.containsKey('is_default')) {
      context.handle(
        _isDefaultMeta,
        isDefault.isAcceptableOrUnknown(data['is_default']!, _isDefaultMeta),
      );
    }
    if (data.containsKey('active')) {
      context.handle(
        _activeMeta,
        active.isAcceptableOrUnknown(data['active']!, _activeMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PriceListRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PriceListRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      tierType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tier_type'],
      )!,
      isDefault: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_default'],
      )!,
      active: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}active'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $PriceListsTable createAlias(String alias) {
    return $PriceListsTable(attachedDatabase, alias);
  }
}

class PriceListRow extends DataClass implements Insertable<PriceListRow> {
  final int id;
  final String code;
  final String name;
  final String tierType;
  final bool isDefault;
  final bool active;
  final String createdAt;
  const PriceListRow({
    required this.id,
    required this.code,
    required this.name,
    required this.tierType,
    required this.isDefault,
    required this.active,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['code'] = Variable<String>(code);
    map['name'] = Variable<String>(name);
    map['tier_type'] = Variable<String>(tierType);
    map['is_default'] = Variable<bool>(isDefault);
    map['active'] = Variable<bool>(active);
    map['created_at'] = Variable<String>(createdAt);
    return map;
  }

  PriceListsCompanion toCompanion(bool nullToAbsent) {
    return PriceListsCompanion(
      id: Value(id),
      code: Value(code),
      name: Value(name),
      tierType: Value(tierType),
      isDefault: Value(isDefault),
      active: Value(active),
      createdAt: Value(createdAt),
    );
  }

  factory PriceListRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PriceListRow(
      id: serializer.fromJson<int>(json['id']),
      code: serializer.fromJson<String>(json['code']),
      name: serializer.fromJson<String>(json['name']),
      tierType: serializer.fromJson<String>(json['tierType']),
      isDefault: serializer.fromJson<bool>(json['isDefault']),
      active: serializer.fromJson<bool>(json['active']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'code': serializer.toJson<String>(code),
      'name': serializer.toJson<String>(name),
      'tierType': serializer.toJson<String>(tierType),
      'isDefault': serializer.toJson<bool>(isDefault),
      'active': serializer.toJson<bool>(active),
      'createdAt': serializer.toJson<String>(createdAt),
    };
  }

  PriceListRow copyWith({
    int? id,
    String? code,
    String? name,
    String? tierType,
    bool? isDefault,
    bool? active,
    String? createdAt,
  }) => PriceListRow(
    id: id ?? this.id,
    code: code ?? this.code,
    name: name ?? this.name,
    tierType: tierType ?? this.tierType,
    isDefault: isDefault ?? this.isDefault,
    active: active ?? this.active,
    createdAt: createdAt ?? this.createdAt,
  );
  PriceListRow copyWithCompanion(PriceListsCompanion data) {
    return PriceListRow(
      id: data.id.present ? data.id.value : this.id,
      code: data.code.present ? data.code.value : this.code,
      name: data.name.present ? data.name.value : this.name,
      tierType: data.tierType.present ? data.tierType.value : this.tierType,
      isDefault: data.isDefault.present ? data.isDefault.value : this.isDefault,
      active: data.active.present ? data.active.value : this.active,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PriceListRow(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('tierType: $tierType, ')
          ..write('isDefault: $isDefault, ')
          ..write('active: $active, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, code, name, tierType, isDefault, active, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PriceListRow &&
          other.id == this.id &&
          other.code == this.code &&
          other.name == this.name &&
          other.tierType == this.tierType &&
          other.isDefault == this.isDefault &&
          other.active == this.active &&
          other.createdAt == this.createdAt);
}

class PriceListsCompanion extends UpdateCompanion<PriceListRow> {
  final Value<int> id;
  final Value<String> code;
  final Value<String> name;
  final Value<String> tierType;
  final Value<bool> isDefault;
  final Value<bool> active;
  final Value<String> createdAt;
  const PriceListsCompanion({
    this.id = const Value.absent(),
    this.code = const Value.absent(),
    this.name = const Value.absent(),
    this.tierType = const Value.absent(),
    this.isDefault = const Value.absent(),
    this.active = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  PriceListsCompanion.insert({
    this.id = const Value.absent(),
    required String code,
    required String name,
    required String tierType,
    this.isDefault = const Value.absent(),
    this.active = const Value.absent(),
    required String createdAt,
  }) : code = Value(code),
       name = Value(name),
       tierType = Value(tierType),
       createdAt = Value(createdAt);
  static Insertable<PriceListRow> custom({
    Expression<int>? id,
    Expression<String>? code,
    Expression<String>? name,
    Expression<String>? tierType,
    Expression<bool>? isDefault,
    Expression<bool>? active,
    Expression<String>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (code != null) 'code': code,
      if (name != null) 'name': name,
      if (tierType != null) 'tier_type': tierType,
      if (isDefault != null) 'is_default': isDefault,
      if (active != null) 'active': active,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  PriceListsCompanion copyWith({
    Value<int>? id,
    Value<String>? code,
    Value<String>? name,
    Value<String>? tierType,
    Value<bool>? isDefault,
    Value<bool>? active,
    Value<String>? createdAt,
  }) {
    return PriceListsCompanion(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      tierType: tierType ?? this.tierType,
      isDefault: isDefault ?? this.isDefault,
      active: active ?? this.active,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (tierType.present) {
      map['tier_type'] = Variable<String>(tierType.value);
    }
    if (isDefault.present) {
      map['is_default'] = Variable<bool>(isDefault.value);
    }
    if (active.present) {
      map['active'] = Variable<bool>(active.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PriceListsCompanion(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('tierType: $tierType, ')
          ..write('isDefault: $isDefault, ')
          ..write('active: $active, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $PriceTierRulesTable extends PriceTierRules
    with TableInfo<$PriceTierRulesTable, PriceTierRuleRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PriceTierRulesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _priceListIdMeta = const VerificationMeta(
    'priceListId',
  );
  @override
  late final GeneratedColumn<int> priceListId = GeneratedColumn<int>(
    'price_list_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES price_lists (id)',
    ),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _minQtyMeta = const VerificationMeta('minQty');
  @override
  late final GeneratedColumn<int> minQty = GeneratedColumn<int>(
    'min_qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _unitPricePaiseMeta = const VerificationMeta(
    'unitPricePaise',
  );
  @override
  late final GeneratedColumn<int> unitPricePaise = GeneratedColumn<int>(
    'unit_price_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _priorityMeta = const VerificationMeta(
    'priority',
  );
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
    'priority',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _validFromMeta = const VerificationMeta(
    'validFrom',
  );
  @override
  late final GeneratedColumn<String> validFrom = GeneratedColumn<String>(
    'valid_from',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _validToMeta = const VerificationMeta(
    'validTo',
  );
  @override
  late final GeneratedColumn<String> validTo = GeneratedColumn<String>(
    'valid_to',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _activeMeta = const VerificationMeta('active');
  @override
  late final GeneratedColumn<bool> active = GeneratedColumn<bool>(
    'active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("active" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(true),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<String> updatedAt = GeneratedColumn<String>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    priceListId,
    productId,
    minQty,
    unitPricePaise,
    priority,
    validFrom,
    validTo,
    active,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'price_tier_rules';
  @override
  VerificationContext validateIntegrity(
    Insertable<PriceTierRuleRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('price_list_id')) {
      context.handle(
        _priceListIdMeta,
        priceListId.isAcceptableOrUnknown(
          data['price_list_id']!,
          _priceListIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_priceListIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('min_qty')) {
      context.handle(
        _minQtyMeta,
        minQty.isAcceptableOrUnknown(data['min_qty']!, _minQtyMeta),
      );
    } else if (isInserting) {
      context.missing(_minQtyMeta);
    }
    if (data.containsKey('unit_price_paise')) {
      context.handle(
        _unitPricePaiseMeta,
        unitPricePaise.isAcceptableOrUnknown(
          data['unit_price_paise']!,
          _unitPricePaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_unitPricePaiseMeta);
    }
    if (data.containsKey('priority')) {
      context.handle(
        _priorityMeta,
        priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta),
      );
    }
    if (data.containsKey('valid_from')) {
      context.handle(
        _validFromMeta,
        validFrom.isAcceptableOrUnknown(data['valid_from']!, _validFromMeta),
      );
    }
    if (data.containsKey('valid_to')) {
      context.handle(
        _validToMeta,
        validTo.isAcceptableOrUnknown(data['valid_to']!, _validToMeta),
      );
    }
    if (data.containsKey('active')) {
      context.handle(
        _activeMeta,
        active.isAcceptableOrUnknown(data['active']!, _activeMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {priceListId, productId, minQty},
  ];
  @override
  PriceTierRuleRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PriceTierRuleRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      priceListId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}price_list_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      minQty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}min_qty'],
      )!,
      unitPricePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unit_price_paise'],
      )!,
      priority: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}priority'],
      )!,
      validFrom: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}valid_from'],
      ),
      validTo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}valid_to'],
      ),
      active: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}active'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PriceTierRulesTable createAlias(String alias) {
    return $PriceTierRulesTable(attachedDatabase, alias);
  }
}

class PriceTierRuleRow extends DataClass
    implements Insertable<PriceTierRuleRow> {
  final int id;
  final int priceListId;
  final int productId;

  /// Inclusive minimum quantity in base units (`piece`, `g`, or `ml`).
  final int minQty;

  /// Effective rate per base unit (`piece`, `kg`, or `litre`) in integer paise.
  final int unitPricePaise;
  final int priority;
  final String? validFrom;
  final String? validTo;
  final bool active;
  final String updatedAt;
  const PriceTierRuleRow({
    required this.id,
    required this.priceListId,
    required this.productId,
    required this.minQty,
    required this.unitPricePaise,
    required this.priority,
    this.validFrom,
    this.validTo,
    required this.active,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['price_list_id'] = Variable<int>(priceListId);
    map['product_id'] = Variable<int>(productId);
    map['min_qty'] = Variable<int>(minQty);
    map['unit_price_paise'] = Variable<int>(unitPricePaise);
    map['priority'] = Variable<int>(priority);
    if (!nullToAbsent || validFrom != null) {
      map['valid_from'] = Variable<String>(validFrom);
    }
    if (!nullToAbsent || validTo != null) {
      map['valid_to'] = Variable<String>(validTo);
    }
    map['active'] = Variable<bool>(active);
    map['updated_at'] = Variable<String>(updatedAt);
    return map;
  }

  PriceTierRulesCompanion toCompanion(bool nullToAbsent) {
    return PriceTierRulesCompanion(
      id: Value(id),
      priceListId: Value(priceListId),
      productId: Value(productId),
      minQty: Value(minQty),
      unitPricePaise: Value(unitPricePaise),
      priority: Value(priority),
      validFrom: validFrom == null && nullToAbsent
          ? const Value.absent()
          : Value(validFrom),
      validTo: validTo == null && nullToAbsent
          ? const Value.absent()
          : Value(validTo),
      active: Value(active),
      updatedAt: Value(updatedAt),
    );
  }

  factory PriceTierRuleRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PriceTierRuleRow(
      id: serializer.fromJson<int>(json['id']),
      priceListId: serializer.fromJson<int>(json['priceListId']),
      productId: serializer.fromJson<int>(json['productId']),
      minQty: serializer.fromJson<int>(json['minQty']),
      unitPricePaise: serializer.fromJson<int>(json['unitPricePaise']),
      priority: serializer.fromJson<int>(json['priority']),
      validFrom: serializer.fromJson<String?>(json['validFrom']),
      validTo: serializer.fromJson<String?>(json['validTo']),
      active: serializer.fromJson<bool>(json['active']),
      updatedAt: serializer.fromJson<String>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'priceListId': serializer.toJson<int>(priceListId),
      'productId': serializer.toJson<int>(productId),
      'minQty': serializer.toJson<int>(minQty),
      'unitPricePaise': serializer.toJson<int>(unitPricePaise),
      'priority': serializer.toJson<int>(priority),
      'validFrom': serializer.toJson<String?>(validFrom),
      'validTo': serializer.toJson<String?>(validTo),
      'active': serializer.toJson<bool>(active),
      'updatedAt': serializer.toJson<String>(updatedAt),
    };
  }

  PriceTierRuleRow copyWith({
    int? id,
    int? priceListId,
    int? productId,
    int? minQty,
    int? unitPricePaise,
    int? priority,
    Value<String?> validFrom = const Value.absent(),
    Value<String?> validTo = const Value.absent(),
    bool? active,
    String? updatedAt,
  }) => PriceTierRuleRow(
    id: id ?? this.id,
    priceListId: priceListId ?? this.priceListId,
    productId: productId ?? this.productId,
    minQty: minQty ?? this.minQty,
    unitPricePaise: unitPricePaise ?? this.unitPricePaise,
    priority: priority ?? this.priority,
    validFrom: validFrom.present ? validFrom.value : this.validFrom,
    validTo: validTo.present ? validTo.value : this.validTo,
    active: active ?? this.active,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PriceTierRuleRow copyWithCompanion(PriceTierRulesCompanion data) {
    return PriceTierRuleRow(
      id: data.id.present ? data.id.value : this.id,
      priceListId: data.priceListId.present
          ? data.priceListId.value
          : this.priceListId,
      productId: data.productId.present ? data.productId.value : this.productId,
      minQty: data.minQty.present ? data.minQty.value : this.minQty,
      unitPricePaise: data.unitPricePaise.present
          ? data.unitPricePaise.value
          : this.unitPricePaise,
      priority: data.priority.present ? data.priority.value : this.priority,
      validFrom: data.validFrom.present ? data.validFrom.value : this.validFrom,
      validTo: data.validTo.present ? data.validTo.value : this.validTo,
      active: data.active.present ? data.active.value : this.active,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PriceTierRuleRow(')
          ..write('id: $id, ')
          ..write('priceListId: $priceListId, ')
          ..write('productId: $productId, ')
          ..write('minQty: $minQty, ')
          ..write('unitPricePaise: $unitPricePaise, ')
          ..write('priority: $priority, ')
          ..write('validFrom: $validFrom, ')
          ..write('validTo: $validTo, ')
          ..write('active: $active, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    priceListId,
    productId,
    minQty,
    unitPricePaise,
    priority,
    validFrom,
    validTo,
    active,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PriceTierRuleRow &&
          other.id == this.id &&
          other.priceListId == this.priceListId &&
          other.productId == this.productId &&
          other.minQty == this.minQty &&
          other.unitPricePaise == this.unitPricePaise &&
          other.priority == this.priority &&
          other.validFrom == this.validFrom &&
          other.validTo == this.validTo &&
          other.active == this.active &&
          other.updatedAt == this.updatedAt);
}

class PriceTierRulesCompanion extends UpdateCompanion<PriceTierRuleRow> {
  final Value<int> id;
  final Value<int> priceListId;
  final Value<int> productId;
  final Value<int> minQty;
  final Value<int> unitPricePaise;
  final Value<int> priority;
  final Value<String?> validFrom;
  final Value<String?> validTo;
  final Value<bool> active;
  final Value<String> updatedAt;
  const PriceTierRulesCompanion({
    this.id = const Value.absent(),
    this.priceListId = const Value.absent(),
    this.productId = const Value.absent(),
    this.minQty = const Value.absent(),
    this.unitPricePaise = const Value.absent(),
    this.priority = const Value.absent(),
    this.validFrom = const Value.absent(),
    this.validTo = const Value.absent(),
    this.active = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  PriceTierRulesCompanion.insert({
    this.id = const Value.absent(),
    required int priceListId,
    required int productId,
    required int minQty,
    required int unitPricePaise,
    this.priority = const Value.absent(),
    this.validFrom = const Value.absent(),
    this.validTo = const Value.absent(),
    this.active = const Value.absent(),
    required String updatedAt,
  }) : priceListId = Value(priceListId),
       productId = Value(productId),
       minQty = Value(minQty),
       unitPricePaise = Value(unitPricePaise),
       updatedAt = Value(updatedAt);
  static Insertable<PriceTierRuleRow> custom({
    Expression<int>? id,
    Expression<int>? priceListId,
    Expression<int>? productId,
    Expression<int>? minQty,
    Expression<int>? unitPricePaise,
    Expression<int>? priority,
    Expression<String>? validFrom,
    Expression<String>? validTo,
    Expression<bool>? active,
    Expression<String>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (priceListId != null) 'price_list_id': priceListId,
      if (productId != null) 'product_id': productId,
      if (minQty != null) 'min_qty': minQty,
      if (unitPricePaise != null) 'unit_price_paise': unitPricePaise,
      if (priority != null) 'priority': priority,
      if (validFrom != null) 'valid_from': validFrom,
      if (validTo != null) 'valid_to': validTo,
      if (active != null) 'active': active,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  PriceTierRulesCompanion copyWith({
    Value<int>? id,
    Value<int>? priceListId,
    Value<int>? productId,
    Value<int>? minQty,
    Value<int>? unitPricePaise,
    Value<int>? priority,
    Value<String?>? validFrom,
    Value<String?>? validTo,
    Value<bool>? active,
    Value<String>? updatedAt,
  }) {
    return PriceTierRulesCompanion(
      id: id ?? this.id,
      priceListId: priceListId ?? this.priceListId,
      productId: productId ?? this.productId,
      minQty: minQty ?? this.minQty,
      unitPricePaise: unitPricePaise ?? this.unitPricePaise,
      priority: priority ?? this.priority,
      validFrom: validFrom ?? this.validFrom,
      validTo: validTo ?? this.validTo,
      active: active ?? this.active,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (priceListId.present) {
      map['price_list_id'] = Variable<int>(priceListId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (minQty.present) {
      map['min_qty'] = Variable<int>(minQty.value);
    }
    if (unitPricePaise.present) {
      map['unit_price_paise'] = Variable<int>(unitPricePaise.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (validFrom.present) {
      map['valid_from'] = Variable<String>(validFrom.value);
    }
    if (validTo.present) {
      map['valid_to'] = Variable<String>(validTo.value);
    }
    if (active.present) {
      map['active'] = Variable<bool>(active.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<String>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PriceTierRulesCompanion(')
          ..write('id: $id, ')
          ..write('priceListId: $priceListId, ')
          ..write('productId: $productId, ')
          ..write('minQty: $minQty, ')
          ..write('unitPricePaise: $unitPricePaise, ')
          ..write('priority: $priority, ')
          ..write('validFrom: $validFrom, ')
          ..write('validTo: $validTo, ')
          ..write('active: $active, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $CustomerPriceListsTable extends CustomerPriceLists
    with TableInfo<$CustomerPriceListsTable, CustomerPriceListRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CustomerPriceListsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _customerIdMeta = const VerificationMeta(
    'customerId',
  );
  @override
  late final GeneratedColumn<int> customerId = GeneratedColumn<int>(
    'customer_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES customers (id)',
    ),
  );
  static const VerificationMeta _priceListIdMeta = const VerificationMeta(
    'priceListId',
  );
  @override
  late final GeneratedColumn<int> priceListId = GeneratedColumn<int>(
    'price_list_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES price_lists (id)',
    ),
  );
  static const VerificationMeta _assignedAtMeta = const VerificationMeta(
    'assignedAt',
  );
  @override
  late final GeneratedColumn<String> assignedAt = GeneratedColumn<String>(
    'assigned_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [customerId, priceListId, assignedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'customer_price_lists';
  @override
  VerificationContext validateIntegrity(
    Insertable<CustomerPriceListRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('customer_id')) {
      context.handle(
        _customerIdMeta,
        customerId.isAcceptableOrUnknown(data['customer_id']!, _customerIdMeta),
      );
    }
    if (data.containsKey('price_list_id')) {
      context.handle(
        _priceListIdMeta,
        priceListId.isAcceptableOrUnknown(
          data['price_list_id']!,
          _priceListIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_priceListIdMeta);
    }
    if (data.containsKey('assigned_at')) {
      context.handle(
        _assignedAtMeta,
        assignedAt.isAcceptableOrUnknown(data['assigned_at']!, _assignedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_assignedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {customerId};
  @override
  CustomerPriceListRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CustomerPriceListRow(
      customerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}customer_id'],
      )!,
      priceListId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}price_list_id'],
      )!,
      assignedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}assigned_at'],
      )!,
    );
  }

  @override
  $CustomerPriceListsTable createAlias(String alias) {
    return $CustomerPriceListsTable(attachedDatabase, alias);
  }
}

class CustomerPriceListRow extends DataClass
    implements Insertable<CustomerPriceListRow> {
  final int customerId;
  final int priceListId;
  final String assignedAt;
  const CustomerPriceListRow({
    required this.customerId,
    required this.priceListId,
    required this.assignedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['customer_id'] = Variable<int>(customerId);
    map['price_list_id'] = Variable<int>(priceListId);
    map['assigned_at'] = Variable<String>(assignedAt);
    return map;
  }

  CustomerPriceListsCompanion toCompanion(bool nullToAbsent) {
    return CustomerPriceListsCompanion(
      customerId: Value(customerId),
      priceListId: Value(priceListId),
      assignedAt: Value(assignedAt),
    );
  }

  factory CustomerPriceListRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CustomerPriceListRow(
      customerId: serializer.fromJson<int>(json['customerId']),
      priceListId: serializer.fromJson<int>(json['priceListId']),
      assignedAt: serializer.fromJson<String>(json['assignedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'customerId': serializer.toJson<int>(customerId),
      'priceListId': serializer.toJson<int>(priceListId),
      'assignedAt': serializer.toJson<String>(assignedAt),
    };
  }

  CustomerPriceListRow copyWith({
    int? customerId,
    int? priceListId,
    String? assignedAt,
  }) => CustomerPriceListRow(
    customerId: customerId ?? this.customerId,
    priceListId: priceListId ?? this.priceListId,
    assignedAt: assignedAt ?? this.assignedAt,
  );
  CustomerPriceListRow copyWithCompanion(CustomerPriceListsCompanion data) {
    return CustomerPriceListRow(
      customerId: data.customerId.present
          ? data.customerId.value
          : this.customerId,
      priceListId: data.priceListId.present
          ? data.priceListId.value
          : this.priceListId,
      assignedAt: data.assignedAt.present
          ? data.assignedAt.value
          : this.assignedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CustomerPriceListRow(')
          ..write('customerId: $customerId, ')
          ..write('priceListId: $priceListId, ')
          ..write('assignedAt: $assignedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(customerId, priceListId, assignedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomerPriceListRow &&
          other.customerId == this.customerId &&
          other.priceListId == this.priceListId &&
          other.assignedAt == this.assignedAt);
}

class CustomerPriceListsCompanion
    extends UpdateCompanion<CustomerPriceListRow> {
  final Value<int> customerId;
  final Value<int> priceListId;
  final Value<String> assignedAt;
  const CustomerPriceListsCompanion({
    this.customerId = const Value.absent(),
    this.priceListId = const Value.absent(),
    this.assignedAt = const Value.absent(),
  });
  CustomerPriceListsCompanion.insert({
    this.customerId = const Value.absent(),
    required int priceListId,
    required String assignedAt,
  }) : priceListId = Value(priceListId),
       assignedAt = Value(assignedAt);
  static Insertable<CustomerPriceListRow> custom({
    Expression<int>? customerId,
    Expression<int>? priceListId,
    Expression<String>? assignedAt,
  }) {
    return RawValuesInsertable({
      if (customerId != null) 'customer_id': customerId,
      if (priceListId != null) 'price_list_id': priceListId,
      if (assignedAt != null) 'assigned_at': assignedAt,
    });
  }

  CustomerPriceListsCompanion copyWith({
    Value<int>? customerId,
    Value<int>? priceListId,
    Value<String>? assignedAt,
  }) {
    return CustomerPriceListsCompanion(
      customerId: customerId ?? this.customerId,
      priceListId: priceListId ?? this.priceListId,
      assignedAt: assignedAt ?? this.assignedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (customerId.present) {
      map['customer_id'] = Variable<int>(customerId.value);
    }
    if (priceListId.present) {
      map['price_list_id'] = Variable<int>(priceListId.value);
    }
    if (assignedAt.present) {
      map['assigned_at'] = Variable<String>(assignedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CustomerPriceListsCompanion(')
          ..write('customerId: $customerId, ')
          ..write('priceListId: $priceListId, ')
          ..write('assignedAt: $assignedAt')
          ..write(')'))
        .toString();
  }
}

class $PromoSchemesTable extends PromoSchemes
    with TableInfo<$PromoSchemesTable, PromoSchemeRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PromoSchemesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _schemeTypeMeta = const VerificationMeta(
    'schemeType',
  );
  @override
  late final GeneratedColumn<String> schemeType = GeneratedColumn<String>(
    'scheme_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _discountBpsMeta = const VerificationMeta(
    'discountBps',
  );
  @override
  late final GeneratedColumn<int> discountBps = GeneratedColumn<int>(
    'discount_bps',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _flatDiscountPaiseMeta = const VerificationMeta(
    'flatDiscountPaise',
  );
  @override
  late final GeneratedColumn<int> flatDiscountPaise = GeneratedColumn<int>(
    'flat_discount_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _bundlePricePaiseMeta = const VerificationMeta(
    'bundlePricePaise',
  );
  @override
  late final GeneratedColumn<int> bundlePricePaise = GeneratedColumn<int>(
    'bundle_price_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _minBillPaiseMeta = const VerificationMeta(
    'minBillPaise',
  );
  @override
  late final GeneratedColumn<int> minBillPaise = GeneratedColumn<int>(
    'min_bill_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _priorityMeta = const VerificationMeta(
    'priority',
  );
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
    'priority',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _isStackableMeta = const VerificationMeta(
    'isStackable',
  );
  @override
  late final GeneratedColumn<bool> isStackable = GeneratedColumn<bool>(
    'is_stackable',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_stackable" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(false),
  );
  static const VerificationMeta _maxApplicationsPerBillMeta =
      const VerificationMeta('maxApplicationsPerBill');
  @override
  late final GeneratedColumn<int> maxApplicationsPerBill = GeneratedColumn<int>(
    'max_applications_per_bill',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _validFromMeta = const VerificationMeta(
    'validFrom',
  );
  @override
  late final GeneratedColumn<String> validFrom = GeneratedColumn<String>(
    'valid_from',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _validToMeta = const VerificationMeta(
    'validTo',
  );
  @override
  late final GeneratedColumn<String> validTo = GeneratedColumn<String>(
    'valid_to',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _activeMeta = const VerificationMeta('active');
  @override
  late final GeneratedColumn<bool> active = GeneratedColumn<bool>(
    'active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("active" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(true),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<String> updatedAt = GeneratedColumn<String>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    code,
    name,
    schemeType,
    discountBps,
    flatDiscountPaise,
    bundlePricePaise,
    minBillPaise,
    priority,
    isStackable,
    maxApplicationsPerBill,
    validFrom,
    validTo,
    active,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'promo_schemes';
  @override
  VerificationContext validateIntegrity(
    Insertable<PromoSchemeRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('scheme_type')) {
      context.handle(
        _schemeTypeMeta,
        schemeType.isAcceptableOrUnknown(data['scheme_type']!, _schemeTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_schemeTypeMeta);
    }
    if (data.containsKey('discount_bps')) {
      context.handle(
        _discountBpsMeta,
        discountBps.isAcceptableOrUnknown(
          data['discount_bps']!,
          _discountBpsMeta,
        ),
      );
    }
    if (data.containsKey('flat_discount_paise')) {
      context.handle(
        _flatDiscountPaiseMeta,
        flatDiscountPaise.isAcceptableOrUnknown(
          data['flat_discount_paise']!,
          _flatDiscountPaiseMeta,
        ),
      );
    }
    if (data.containsKey('bundle_price_paise')) {
      context.handle(
        _bundlePricePaiseMeta,
        bundlePricePaise.isAcceptableOrUnknown(
          data['bundle_price_paise']!,
          _bundlePricePaiseMeta,
        ),
      );
    }
    if (data.containsKey('min_bill_paise')) {
      context.handle(
        _minBillPaiseMeta,
        minBillPaise.isAcceptableOrUnknown(
          data['min_bill_paise']!,
          _minBillPaiseMeta,
        ),
      );
    }
    if (data.containsKey('priority')) {
      context.handle(
        _priorityMeta,
        priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta),
      );
    }
    if (data.containsKey('is_stackable')) {
      context.handle(
        _isStackableMeta,
        isStackable.isAcceptableOrUnknown(
          data['is_stackable']!,
          _isStackableMeta,
        ),
      );
    }
    if (data.containsKey('max_applications_per_bill')) {
      context.handle(
        _maxApplicationsPerBillMeta,
        maxApplicationsPerBill.isAcceptableOrUnknown(
          data['max_applications_per_bill']!,
          _maxApplicationsPerBillMeta,
        ),
      );
    }
    if (data.containsKey('valid_from')) {
      context.handle(
        _validFromMeta,
        validFrom.isAcceptableOrUnknown(data['valid_from']!, _validFromMeta),
      );
    }
    if (data.containsKey('valid_to')) {
      context.handle(
        _validToMeta,
        validTo.isAcceptableOrUnknown(data['valid_to']!, _validToMeta),
      );
    }
    if (data.containsKey('active')) {
      context.handle(
        _activeMeta,
        active.isAcceptableOrUnknown(data['active']!, _activeMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PromoSchemeRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PromoSchemeRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      schemeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scheme_type'],
      )!,
      discountBps: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}discount_bps'],
      )!,
      flatDiscountPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}flat_discount_paise'],
      )!,
      bundlePricePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bundle_price_paise'],
      )!,
      minBillPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}min_bill_paise'],
      )!,
      priority: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}priority'],
      )!,
      isStackable: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_stackable'],
      )!,
      maxApplicationsPerBill: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}max_applications_per_bill'],
      ),
      validFrom: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}valid_from'],
      ),
      validTo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}valid_to'],
      ),
      active: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}active'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PromoSchemesTable createAlias(String alias) {
    return $PromoSchemesTable(attachedDatabase, alias);
  }
}

class PromoSchemeRow extends DataClass implements Insertable<PromoSchemeRow> {
  final int id;
  final String code;
  final String name;
  final String schemeType;

  /// Discount percentage in integer basis points (`0..10000`; `1000` = `10.00%`).
  final int discountBps;

  /// Flat bill/festival discount in whole paise.
  final int flatDiscountPaise;

  /// Fixed total bundle price in whole paise for `combo` packs.
  final int bundlePricePaise;

  /// Minimum bill/eligible subtotal in whole paise for bill-level schemes.
  final int minBillPaise;
  final int priority;
  final bool isStackable;
  final int? maxApplicationsPerBill;
  final String? validFrom;
  final String? validTo;
  final bool active;
  final String createdAt;
  final String updatedAt;
  const PromoSchemeRow({
    required this.id,
    required this.code,
    required this.name,
    required this.schemeType,
    required this.discountBps,
    required this.flatDiscountPaise,
    required this.bundlePricePaise,
    required this.minBillPaise,
    required this.priority,
    required this.isStackable,
    this.maxApplicationsPerBill,
    this.validFrom,
    this.validTo,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['code'] = Variable<String>(code);
    map['name'] = Variable<String>(name);
    map['scheme_type'] = Variable<String>(schemeType);
    map['discount_bps'] = Variable<int>(discountBps);
    map['flat_discount_paise'] = Variable<int>(flatDiscountPaise);
    map['bundle_price_paise'] = Variable<int>(bundlePricePaise);
    map['min_bill_paise'] = Variable<int>(minBillPaise);
    map['priority'] = Variable<int>(priority);
    map['is_stackable'] = Variable<bool>(isStackable);
    if (!nullToAbsent || maxApplicationsPerBill != null) {
      map['max_applications_per_bill'] = Variable<int>(maxApplicationsPerBill);
    }
    if (!nullToAbsent || validFrom != null) {
      map['valid_from'] = Variable<String>(validFrom);
    }
    if (!nullToAbsent || validTo != null) {
      map['valid_to'] = Variable<String>(validTo);
    }
    map['active'] = Variable<bool>(active);
    map['created_at'] = Variable<String>(createdAt);
    map['updated_at'] = Variable<String>(updatedAt);
    return map;
  }

  PromoSchemesCompanion toCompanion(bool nullToAbsent) {
    return PromoSchemesCompanion(
      id: Value(id),
      code: Value(code),
      name: Value(name),
      schemeType: Value(schemeType),
      discountBps: Value(discountBps),
      flatDiscountPaise: Value(flatDiscountPaise),
      bundlePricePaise: Value(bundlePricePaise),
      minBillPaise: Value(minBillPaise),
      priority: Value(priority),
      isStackable: Value(isStackable),
      maxApplicationsPerBill: maxApplicationsPerBill == null && nullToAbsent
          ? const Value.absent()
          : Value(maxApplicationsPerBill),
      validFrom: validFrom == null && nullToAbsent
          ? const Value.absent()
          : Value(validFrom),
      validTo: validTo == null && nullToAbsent
          ? const Value.absent()
          : Value(validTo),
      active: Value(active),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory PromoSchemeRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PromoSchemeRow(
      id: serializer.fromJson<int>(json['id']),
      code: serializer.fromJson<String>(json['code']),
      name: serializer.fromJson<String>(json['name']),
      schemeType: serializer.fromJson<String>(json['schemeType']),
      discountBps: serializer.fromJson<int>(json['discountBps']),
      flatDiscountPaise: serializer.fromJson<int>(json['flatDiscountPaise']),
      bundlePricePaise: serializer.fromJson<int>(json['bundlePricePaise']),
      minBillPaise: serializer.fromJson<int>(json['minBillPaise']),
      priority: serializer.fromJson<int>(json['priority']),
      isStackable: serializer.fromJson<bool>(json['isStackable']),
      maxApplicationsPerBill: serializer.fromJson<int?>(
        json['maxApplicationsPerBill'],
      ),
      validFrom: serializer.fromJson<String?>(json['validFrom']),
      validTo: serializer.fromJson<String?>(json['validTo']),
      active: serializer.fromJson<bool>(json['active']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
      updatedAt: serializer.fromJson<String>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'code': serializer.toJson<String>(code),
      'name': serializer.toJson<String>(name),
      'schemeType': serializer.toJson<String>(schemeType),
      'discountBps': serializer.toJson<int>(discountBps),
      'flatDiscountPaise': serializer.toJson<int>(flatDiscountPaise),
      'bundlePricePaise': serializer.toJson<int>(bundlePricePaise),
      'minBillPaise': serializer.toJson<int>(minBillPaise),
      'priority': serializer.toJson<int>(priority),
      'isStackable': serializer.toJson<bool>(isStackable),
      'maxApplicationsPerBill': serializer.toJson<int?>(maxApplicationsPerBill),
      'validFrom': serializer.toJson<String?>(validFrom),
      'validTo': serializer.toJson<String?>(validTo),
      'active': serializer.toJson<bool>(active),
      'createdAt': serializer.toJson<String>(createdAt),
      'updatedAt': serializer.toJson<String>(updatedAt),
    };
  }

  PromoSchemeRow copyWith({
    int? id,
    String? code,
    String? name,
    String? schemeType,
    int? discountBps,
    int? flatDiscountPaise,
    int? bundlePricePaise,
    int? minBillPaise,
    int? priority,
    bool? isStackable,
    Value<int?> maxApplicationsPerBill = const Value.absent(),
    Value<String?> validFrom = const Value.absent(),
    Value<String?> validTo = const Value.absent(),
    bool? active,
    String? createdAt,
    String? updatedAt,
  }) => PromoSchemeRow(
    id: id ?? this.id,
    code: code ?? this.code,
    name: name ?? this.name,
    schemeType: schemeType ?? this.schemeType,
    discountBps: discountBps ?? this.discountBps,
    flatDiscountPaise: flatDiscountPaise ?? this.flatDiscountPaise,
    bundlePricePaise: bundlePricePaise ?? this.bundlePricePaise,
    minBillPaise: minBillPaise ?? this.minBillPaise,
    priority: priority ?? this.priority,
    isStackable: isStackable ?? this.isStackable,
    maxApplicationsPerBill: maxApplicationsPerBill.present
        ? maxApplicationsPerBill.value
        : this.maxApplicationsPerBill,
    validFrom: validFrom.present ? validFrom.value : this.validFrom,
    validTo: validTo.present ? validTo.value : this.validTo,
    active: active ?? this.active,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PromoSchemeRow copyWithCompanion(PromoSchemesCompanion data) {
    return PromoSchemeRow(
      id: data.id.present ? data.id.value : this.id,
      code: data.code.present ? data.code.value : this.code,
      name: data.name.present ? data.name.value : this.name,
      schemeType: data.schemeType.present
          ? data.schemeType.value
          : this.schemeType,
      discountBps: data.discountBps.present
          ? data.discountBps.value
          : this.discountBps,
      flatDiscountPaise: data.flatDiscountPaise.present
          ? data.flatDiscountPaise.value
          : this.flatDiscountPaise,
      bundlePricePaise: data.bundlePricePaise.present
          ? data.bundlePricePaise.value
          : this.bundlePricePaise,
      minBillPaise: data.minBillPaise.present
          ? data.minBillPaise.value
          : this.minBillPaise,
      priority: data.priority.present ? data.priority.value : this.priority,
      isStackable: data.isStackable.present
          ? data.isStackable.value
          : this.isStackable,
      maxApplicationsPerBill: data.maxApplicationsPerBill.present
          ? data.maxApplicationsPerBill.value
          : this.maxApplicationsPerBill,
      validFrom: data.validFrom.present ? data.validFrom.value : this.validFrom,
      validTo: data.validTo.present ? data.validTo.value : this.validTo,
      active: data.active.present ? data.active.value : this.active,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PromoSchemeRow(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('schemeType: $schemeType, ')
          ..write('discountBps: $discountBps, ')
          ..write('flatDiscountPaise: $flatDiscountPaise, ')
          ..write('bundlePricePaise: $bundlePricePaise, ')
          ..write('minBillPaise: $minBillPaise, ')
          ..write('priority: $priority, ')
          ..write('isStackable: $isStackable, ')
          ..write('maxApplicationsPerBill: $maxApplicationsPerBill, ')
          ..write('validFrom: $validFrom, ')
          ..write('validTo: $validTo, ')
          ..write('active: $active, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    code,
    name,
    schemeType,
    discountBps,
    flatDiscountPaise,
    bundlePricePaise,
    minBillPaise,
    priority,
    isStackable,
    maxApplicationsPerBill,
    validFrom,
    validTo,
    active,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PromoSchemeRow &&
          other.id == this.id &&
          other.code == this.code &&
          other.name == this.name &&
          other.schemeType == this.schemeType &&
          other.discountBps == this.discountBps &&
          other.flatDiscountPaise == this.flatDiscountPaise &&
          other.bundlePricePaise == this.bundlePricePaise &&
          other.minBillPaise == this.minBillPaise &&
          other.priority == this.priority &&
          other.isStackable == this.isStackable &&
          other.maxApplicationsPerBill == this.maxApplicationsPerBill &&
          other.validFrom == this.validFrom &&
          other.validTo == this.validTo &&
          other.active == this.active &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class PromoSchemesCompanion extends UpdateCompanion<PromoSchemeRow> {
  final Value<int> id;
  final Value<String> code;
  final Value<String> name;
  final Value<String> schemeType;
  final Value<int> discountBps;
  final Value<int> flatDiscountPaise;
  final Value<int> bundlePricePaise;
  final Value<int> minBillPaise;
  final Value<int> priority;
  final Value<bool> isStackable;
  final Value<int?> maxApplicationsPerBill;
  final Value<String?> validFrom;
  final Value<String?> validTo;
  final Value<bool> active;
  final Value<String> createdAt;
  final Value<String> updatedAt;
  const PromoSchemesCompanion({
    this.id = const Value.absent(),
    this.code = const Value.absent(),
    this.name = const Value.absent(),
    this.schemeType = const Value.absent(),
    this.discountBps = const Value.absent(),
    this.flatDiscountPaise = const Value.absent(),
    this.bundlePricePaise = const Value.absent(),
    this.minBillPaise = const Value.absent(),
    this.priority = const Value.absent(),
    this.isStackable = const Value.absent(),
    this.maxApplicationsPerBill = const Value.absent(),
    this.validFrom = const Value.absent(),
    this.validTo = const Value.absent(),
    this.active = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  PromoSchemesCompanion.insert({
    this.id = const Value.absent(),
    required String code,
    required String name,
    required String schemeType,
    this.discountBps = const Value.absent(),
    this.flatDiscountPaise = const Value.absent(),
    this.bundlePricePaise = const Value.absent(),
    this.minBillPaise = const Value.absent(),
    this.priority = const Value.absent(),
    this.isStackable = const Value.absent(),
    this.maxApplicationsPerBill = const Value.absent(),
    this.validFrom = const Value.absent(),
    this.validTo = const Value.absent(),
    this.active = const Value.absent(),
    required String createdAt,
    required String updatedAt,
  }) : code = Value(code),
       name = Value(name),
       schemeType = Value(schemeType),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<PromoSchemeRow> custom({
    Expression<int>? id,
    Expression<String>? code,
    Expression<String>? name,
    Expression<String>? schemeType,
    Expression<int>? discountBps,
    Expression<int>? flatDiscountPaise,
    Expression<int>? bundlePricePaise,
    Expression<int>? minBillPaise,
    Expression<int>? priority,
    Expression<bool>? isStackable,
    Expression<int>? maxApplicationsPerBill,
    Expression<String>? validFrom,
    Expression<String>? validTo,
    Expression<bool>? active,
    Expression<String>? createdAt,
    Expression<String>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (code != null) 'code': code,
      if (name != null) 'name': name,
      if (schemeType != null) 'scheme_type': schemeType,
      if (discountBps != null) 'discount_bps': discountBps,
      if (flatDiscountPaise != null) 'flat_discount_paise': flatDiscountPaise,
      if (bundlePricePaise != null) 'bundle_price_paise': bundlePricePaise,
      if (minBillPaise != null) 'min_bill_paise': minBillPaise,
      if (priority != null) 'priority': priority,
      if (isStackable != null) 'is_stackable': isStackable,
      if (maxApplicationsPerBill != null)
        'max_applications_per_bill': maxApplicationsPerBill,
      if (validFrom != null) 'valid_from': validFrom,
      if (validTo != null) 'valid_to': validTo,
      if (active != null) 'active': active,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  PromoSchemesCompanion copyWith({
    Value<int>? id,
    Value<String>? code,
    Value<String>? name,
    Value<String>? schemeType,
    Value<int>? discountBps,
    Value<int>? flatDiscountPaise,
    Value<int>? bundlePricePaise,
    Value<int>? minBillPaise,
    Value<int>? priority,
    Value<bool>? isStackable,
    Value<int?>? maxApplicationsPerBill,
    Value<String?>? validFrom,
    Value<String?>? validTo,
    Value<bool>? active,
    Value<String>? createdAt,
    Value<String>? updatedAt,
  }) {
    return PromoSchemesCompanion(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      schemeType: schemeType ?? this.schemeType,
      discountBps: discountBps ?? this.discountBps,
      flatDiscountPaise: flatDiscountPaise ?? this.flatDiscountPaise,
      bundlePricePaise: bundlePricePaise ?? this.bundlePricePaise,
      minBillPaise: minBillPaise ?? this.minBillPaise,
      priority: priority ?? this.priority,
      isStackable: isStackable ?? this.isStackable,
      maxApplicationsPerBill:
          maxApplicationsPerBill ?? this.maxApplicationsPerBill,
      validFrom: validFrom ?? this.validFrom,
      validTo: validTo ?? this.validTo,
      active: active ?? this.active,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (schemeType.present) {
      map['scheme_type'] = Variable<String>(schemeType.value);
    }
    if (discountBps.present) {
      map['discount_bps'] = Variable<int>(discountBps.value);
    }
    if (flatDiscountPaise.present) {
      map['flat_discount_paise'] = Variable<int>(flatDiscountPaise.value);
    }
    if (bundlePricePaise.present) {
      map['bundle_price_paise'] = Variable<int>(bundlePricePaise.value);
    }
    if (minBillPaise.present) {
      map['min_bill_paise'] = Variable<int>(minBillPaise.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (isStackable.present) {
      map['is_stackable'] = Variable<bool>(isStackable.value);
    }
    if (maxApplicationsPerBill.present) {
      map['max_applications_per_bill'] = Variable<int>(
        maxApplicationsPerBill.value,
      );
    }
    if (validFrom.present) {
      map['valid_from'] = Variable<String>(validFrom.value);
    }
    if (validTo.present) {
      map['valid_to'] = Variable<String>(validTo.value);
    }
    if (active.present) {
      map['active'] = Variable<bool>(active.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<String>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PromoSchemesCompanion(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('schemeType: $schemeType, ')
          ..write('discountBps: $discountBps, ')
          ..write('flatDiscountPaise: $flatDiscountPaise, ')
          ..write('bundlePricePaise: $bundlePricePaise, ')
          ..write('minBillPaise: $minBillPaise, ')
          ..write('priority: $priority, ')
          ..write('isStackable: $isStackable, ')
          ..write('maxApplicationsPerBill: $maxApplicationsPerBill, ')
          ..write('validFrom: $validFrom, ')
          ..write('validTo: $validTo, ')
          ..write('active: $active, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $PromoSchemeComponentsTable extends PromoSchemeComponents
    with TableInfo<$PromoSchemeComponentsTable, PromoSchemeComponentRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PromoSchemeComponentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _schemeIdMeta = const VerificationMeta(
    'schemeId',
  );
  @override
  late final GeneratedColumn<int> schemeId = GeneratedColumn<int>(
    'scheme_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES promo_schemes (id)',
    ),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  @override
  late final GeneratedColumn<String> role = GeneratedColumn<String>(
    'role',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _requiredQtyMeta = const VerificationMeta(
    'requiredQty',
  );
  @override
  late final GeneratedColumn<int> requiredQty = GeneratedColumn<int>(
    'required_qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    schemeId,
    productId,
    role,
    requiredQty,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'promo_scheme_components';
  @override
  VerificationContext validateIntegrity(
    Insertable<PromoSchemeComponentRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('scheme_id')) {
      context.handle(
        _schemeIdMeta,
        schemeId.isAcceptableOrUnknown(data['scheme_id']!, _schemeIdMeta),
      );
    } else if (isInserting) {
      context.missing(_schemeIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('role')) {
      context.handle(
        _roleMeta,
        role.isAcceptableOrUnknown(data['role']!, _roleMeta),
      );
    } else if (isInserting) {
      context.missing(_roleMeta);
    }
    if (data.containsKey('required_qty')) {
      context.handle(
        _requiredQtyMeta,
        requiredQty.isAcceptableOrUnknown(
          data['required_qty']!,
          _requiredQtyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_requiredQtyMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PromoSchemeComponentRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PromoSchemeComponentRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      schemeId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}scheme_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      role: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role'],
      )!,
      requiredQty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}required_qty'],
      )!,
    );
  }

  @override
  $PromoSchemeComponentsTable createAlias(String alias) {
    return $PromoSchemeComponentsTable(attachedDatabase, alias);
  }
}

class PromoSchemeComponentRow extends DataClass
    implements Insertable<PromoSchemeComponentRow> {
  final int id;
  final int schemeId;
  final int productId;
  final String role;
  final int requiredQty;
  const PromoSchemeComponentRow({
    required this.id,
    required this.schemeId,
    required this.productId,
    required this.role,
    required this.requiredQty,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['scheme_id'] = Variable<int>(schemeId);
    map['product_id'] = Variable<int>(productId);
    map['role'] = Variable<String>(role);
    map['required_qty'] = Variable<int>(requiredQty);
    return map;
  }

  PromoSchemeComponentsCompanion toCompanion(bool nullToAbsent) {
    return PromoSchemeComponentsCompanion(
      id: Value(id),
      schemeId: Value(schemeId),
      productId: Value(productId),
      role: Value(role),
      requiredQty: Value(requiredQty),
    );
  }

  factory PromoSchemeComponentRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PromoSchemeComponentRow(
      id: serializer.fromJson<int>(json['id']),
      schemeId: serializer.fromJson<int>(json['schemeId']),
      productId: serializer.fromJson<int>(json['productId']),
      role: serializer.fromJson<String>(json['role']),
      requiredQty: serializer.fromJson<int>(json['requiredQty']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'schemeId': serializer.toJson<int>(schemeId),
      'productId': serializer.toJson<int>(productId),
      'role': serializer.toJson<String>(role),
      'requiredQty': serializer.toJson<int>(requiredQty),
    };
  }

  PromoSchemeComponentRow copyWith({
    int? id,
    int? schemeId,
    int? productId,
    String? role,
    int? requiredQty,
  }) => PromoSchemeComponentRow(
    id: id ?? this.id,
    schemeId: schemeId ?? this.schemeId,
    productId: productId ?? this.productId,
    role: role ?? this.role,
    requiredQty: requiredQty ?? this.requiredQty,
  );
  PromoSchemeComponentRow copyWithCompanion(
    PromoSchemeComponentsCompanion data,
  ) {
    return PromoSchemeComponentRow(
      id: data.id.present ? data.id.value : this.id,
      schemeId: data.schemeId.present ? data.schemeId.value : this.schemeId,
      productId: data.productId.present ? data.productId.value : this.productId,
      role: data.role.present ? data.role.value : this.role,
      requiredQty: data.requiredQty.present
          ? data.requiredQty.value
          : this.requiredQty,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PromoSchemeComponentRow(')
          ..write('id: $id, ')
          ..write('schemeId: $schemeId, ')
          ..write('productId: $productId, ')
          ..write('role: $role, ')
          ..write('requiredQty: $requiredQty')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, schemeId, productId, role, requiredQty);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PromoSchemeComponentRow &&
          other.id == this.id &&
          other.schemeId == this.schemeId &&
          other.productId == this.productId &&
          other.role == this.role &&
          other.requiredQty == this.requiredQty);
}

class PromoSchemeComponentsCompanion
    extends UpdateCompanion<PromoSchemeComponentRow> {
  final Value<int> id;
  final Value<int> schemeId;
  final Value<int> productId;
  final Value<String> role;
  final Value<int> requiredQty;
  const PromoSchemeComponentsCompanion({
    this.id = const Value.absent(),
    this.schemeId = const Value.absent(),
    this.productId = const Value.absent(),
    this.role = const Value.absent(),
    this.requiredQty = const Value.absent(),
  });
  PromoSchemeComponentsCompanion.insert({
    this.id = const Value.absent(),
    required int schemeId,
    required int productId,
    required String role,
    required int requiredQty,
  }) : schemeId = Value(schemeId),
       productId = Value(productId),
       role = Value(role),
       requiredQty = Value(requiredQty);
  static Insertable<PromoSchemeComponentRow> custom({
    Expression<int>? id,
    Expression<int>? schemeId,
    Expression<int>? productId,
    Expression<String>? role,
    Expression<int>? requiredQty,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (schemeId != null) 'scheme_id': schemeId,
      if (productId != null) 'product_id': productId,
      if (role != null) 'role': role,
      if (requiredQty != null) 'required_qty': requiredQty,
    });
  }

  PromoSchemeComponentsCompanion copyWith({
    Value<int>? id,
    Value<int>? schemeId,
    Value<int>? productId,
    Value<String>? role,
    Value<int>? requiredQty,
  }) {
    return PromoSchemeComponentsCompanion(
      id: id ?? this.id,
      schemeId: schemeId ?? this.schemeId,
      productId: productId ?? this.productId,
      role: role ?? this.role,
      requiredQty: requiredQty ?? this.requiredQty,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (schemeId.present) {
      map['scheme_id'] = Variable<int>(schemeId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (requiredQty.present) {
      map['required_qty'] = Variable<int>(requiredQty.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PromoSchemeComponentsCompanion(')
          ..write('id: $id, ')
          ..write('schemeId: $schemeId, ')
          ..write('productId: $productId, ')
          ..write('role: $role, ')
          ..write('requiredQty: $requiredQty')
          ..write(')'))
        .toString();
  }
}

class $SalesReturnsTable extends SalesReturns
    with TableInfo<$SalesReturnsTable, SalesReturnRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SalesReturnsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _creditNoteNoMeta = const VerificationMeta(
    'creditNoteNo',
  );
  @override
  late final GeneratedColumn<String> creditNoteNo = GeneratedColumn<String>(
    'credit_note_no',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _originalBillIdMeta = const VerificationMeta(
    'originalBillId',
  );
  @override
  late final GeneratedColumn<int> originalBillId = GeneratedColumn<int>(
    'original_bill_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES bills (id)',
    ),
  );
  static const VerificationMeta _customerIdMeta = const VerificationMeta(
    'customerId',
  );
  @override
  late final GeneratedColumn<int> customerId = GeneratedColumn<int>(
    'customer_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES customers (id)',
    ),
  );
  static const VerificationMeta _refundMethodMeta = const VerificationMeta(
    'refundMethod',
  );
  @override
  late final GeneratedColumn<String> refundMethod = GeneratedColumn<String>(
    'refund_method',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _cashRefundPaiseMeta = const VerificationMeta(
    'cashRefundPaise',
  );
  @override
  late final GeneratedColumn<int> cashRefundPaise = GeneratedColumn<int>(
    'cash_refund_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _upiRefundPaiseMeta = const VerificationMeta(
    'upiRefundPaise',
  );
  @override
  late final GeneratedColumn<int> upiRefundPaise = GeneratedColumn<int>(
    'upi_refund_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _khataCreditPaiseMeta = const VerificationMeta(
    'khataCreditPaise',
  );
  @override
  late final GeneratedColumn<int> khataCreditPaise = GeneratedColumn<int>(
    'khata_credit_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _totalRefundPaiseMeta = const VerificationMeta(
    'totalRefundPaise',
  );
  @override
  late final GeneratedColumn<int> totalRefundPaise = GeneratedColumn<int>(
    'total_refund_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reasonMeta = const VerificationMeta('reason');
  @override
  late final GeneratedColumn<String> reason = GeneratedColumn<String>(
    'reason',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    creditNoteNo,
    originalBillId,
    customerId,
    refundMethod,
    cashRefundPaise,
    upiRefundPaise,
    khataCreditPaise,
    totalRefundPaise,
    reason,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sales_returns';
  @override
  VerificationContext validateIntegrity(
    Insertable<SalesReturnRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('credit_note_no')) {
      context.handle(
        _creditNoteNoMeta,
        creditNoteNo.isAcceptableOrUnknown(
          data['credit_note_no']!,
          _creditNoteNoMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_creditNoteNoMeta);
    }
    if (data.containsKey('original_bill_id')) {
      context.handle(
        _originalBillIdMeta,
        originalBillId.isAcceptableOrUnknown(
          data['original_bill_id']!,
          _originalBillIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originalBillIdMeta);
    }
    if (data.containsKey('customer_id')) {
      context.handle(
        _customerIdMeta,
        customerId.isAcceptableOrUnknown(data['customer_id']!, _customerIdMeta),
      );
    }
    if (data.containsKey('refund_method')) {
      context.handle(
        _refundMethodMeta,
        refundMethod.isAcceptableOrUnknown(
          data['refund_method']!,
          _refundMethodMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_refundMethodMeta);
    }
    if (data.containsKey('cash_refund_paise')) {
      context.handle(
        _cashRefundPaiseMeta,
        cashRefundPaise.isAcceptableOrUnknown(
          data['cash_refund_paise']!,
          _cashRefundPaiseMeta,
        ),
      );
    }
    if (data.containsKey('upi_refund_paise')) {
      context.handle(
        _upiRefundPaiseMeta,
        upiRefundPaise.isAcceptableOrUnknown(
          data['upi_refund_paise']!,
          _upiRefundPaiseMeta,
        ),
      );
    }
    if (data.containsKey('khata_credit_paise')) {
      context.handle(
        _khataCreditPaiseMeta,
        khataCreditPaise.isAcceptableOrUnknown(
          data['khata_credit_paise']!,
          _khataCreditPaiseMeta,
        ),
      );
    }
    if (data.containsKey('total_refund_paise')) {
      context.handle(
        _totalRefundPaiseMeta,
        totalRefundPaise.isAcceptableOrUnknown(
          data['total_refund_paise']!,
          _totalRefundPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_totalRefundPaiseMeta);
    }
    if (data.containsKey('reason')) {
      context.handle(
        _reasonMeta,
        reason.isAcceptableOrUnknown(data['reason']!, _reasonMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SalesReturnRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SalesReturnRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      creditNoteNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}credit_note_no'],
      )!,
      originalBillId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}original_bill_id'],
      )!,
      customerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}customer_id'],
      ),
      refundMethod: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}refund_method'],
      )!,
      cashRefundPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cash_refund_paise'],
      )!,
      upiRefundPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}upi_refund_paise'],
      )!,
      khataCreditPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}khata_credit_paise'],
      )!,
      totalRefundPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_refund_paise'],
      )!,
      reason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SalesReturnsTable createAlias(String alias) {
    return $SalesReturnsTable(attachedDatabase, alias);
  }
}

class SalesReturnRow extends DataClass implements Insertable<SalesReturnRow> {
  final int id;
  final String creditNoteNo;
  final int originalBillId;
  final int? customerId;
  final String refundMethod;
  final int cashRefundPaise;
  final int upiRefundPaise;
  final int khataCreditPaise;
  final int totalRefundPaise;
  final String? reason;
  final String createdAt;
  const SalesReturnRow({
    required this.id,
    required this.creditNoteNo,
    required this.originalBillId,
    this.customerId,
    required this.refundMethod,
    required this.cashRefundPaise,
    required this.upiRefundPaise,
    required this.khataCreditPaise,
    required this.totalRefundPaise,
    this.reason,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['credit_note_no'] = Variable<String>(creditNoteNo);
    map['original_bill_id'] = Variable<int>(originalBillId);
    if (!nullToAbsent || customerId != null) {
      map['customer_id'] = Variable<int>(customerId);
    }
    map['refund_method'] = Variable<String>(refundMethod);
    map['cash_refund_paise'] = Variable<int>(cashRefundPaise);
    map['upi_refund_paise'] = Variable<int>(upiRefundPaise);
    map['khata_credit_paise'] = Variable<int>(khataCreditPaise);
    map['total_refund_paise'] = Variable<int>(totalRefundPaise);
    if (!nullToAbsent || reason != null) {
      map['reason'] = Variable<String>(reason);
    }
    map['created_at'] = Variable<String>(createdAt);
    return map;
  }

  SalesReturnsCompanion toCompanion(bool nullToAbsent) {
    return SalesReturnsCompanion(
      id: Value(id),
      creditNoteNo: Value(creditNoteNo),
      originalBillId: Value(originalBillId),
      customerId: customerId == null && nullToAbsent
          ? const Value.absent()
          : Value(customerId),
      refundMethod: Value(refundMethod),
      cashRefundPaise: Value(cashRefundPaise),
      upiRefundPaise: Value(upiRefundPaise),
      khataCreditPaise: Value(khataCreditPaise),
      totalRefundPaise: Value(totalRefundPaise),
      reason: reason == null && nullToAbsent
          ? const Value.absent()
          : Value(reason),
      createdAt: Value(createdAt),
    );
  }

  factory SalesReturnRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SalesReturnRow(
      id: serializer.fromJson<int>(json['id']),
      creditNoteNo: serializer.fromJson<String>(json['creditNoteNo']),
      originalBillId: serializer.fromJson<int>(json['originalBillId']),
      customerId: serializer.fromJson<int?>(json['customerId']),
      refundMethod: serializer.fromJson<String>(json['refundMethod']),
      cashRefundPaise: serializer.fromJson<int>(json['cashRefundPaise']),
      upiRefundPaise: serializer.fromJson<int>(json['upiRefundPaise']),
      khataCreditPaise: serializer.fromJson<int>(json['khataCreditPaise']),
      totalRefundPaise: serializer.fromJson<int>(json['totalRefundPaise']),
      reason: serializer.fromJson<String?>(json['reason']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'creditNoteNo': serializer.toJson<String>(creditNoteNo),
      'originalBillId': serializer.toJson<int>(originalBillId),
      'customerId': serializer.toJson<int?>(customerId),
      'refundMethod': serializer.toJson<String>(refundMethod),
      'cashRefundPaise': serializer.toJson<int>(cashRefundPaise),
      'upiRefundPaise': serializer.toJson<int>(upiRefundPaise),
      'khataCreditPaise': serializer.toJson<int>(khataCreditPaise),
      'totalRefundPaise': serializer.toJson<int>(totalRefundPaise),
      'reason': serializer.toJson<String?>(reason),
      'createdAt': serializer.toJson<String>(createdAt),
    };
  }

  SalesReturnRow copyWith({
    int? id,
    String? creditNoteNo,
    int? originalBillId,
    Value<int?> customerId = const Value.absent(),
    String? refundMethod,
    int? cashRefundPaise,
    int? upiRefundPaise,
    int? khataCreditPaise,
    int? totalRefundPaise,
    Value<String?> reason = const Value.absent(),
    String? createdAt,
  }) => SalesReturnRow(
    id: id ?? this.id,
    creditNoteNo: creditNoteNo ?? this.creditNoteNo,
    originalBillId: originalBillId ?? this.originalBillId,
    customerId: customerId.present ? customerId.value : this.customerId,
    refundMethod: refundMethod ?? this.refundMethod,
    cashRefundPaise: cashRefundPaise ?? this.cashRefundPaise,
    upiRefundPaise: upiRefundPaise ?? this.upiRefundPaise,
    khataCreditPaise: khataCreditPaise ?? this.khataCreditPaise,
    totalRefundPaise: totalRefundPaise ?? this.totalRefundPaise,
    reason: reason.present ? reason.value : this.reason,
    createdAt: createdAt ?? this.createdAt,
  );
  SalesReturnRow copyWithCompanion(SalesReturnsCompanion data) {
    return SalesReturnRow(
      id: data.id.present ? data.id.value : this.id,
      creditNoteNo: data.creditNoteNo.present
          ? data.creditNoteNo.value
          : this.creditNoteNo,
      originalBillId: data.originalBillId.present
          ? data.originalBillId.value
          : this.originalBillId,
      customerId: data.customerId.present
          ? data.customerId.value
          : this.customerId,
      refundMethod: data.refundMethod.present
          ? data.refundMethod.value
          : this.refundMethod,
      cashRefundPaise: data.cashRefundPaise.present
          ? data.cashRefundPaise.value
          : this.cashRefundPaise,
      upiRefundPaise: data.upiRefundPaise.present
          ? data.upiRefundPaise.value
          : this.upiRefundPaise,
      khataCreditPaise: data.khataCreditPaise.present
          ? data.khataCreditPaise.value
          : this.khataCreditPaise,
      totalRefundPaise: data.totalRefundPaise.present
          ? data.totalRefundPaise.value
          : this.totalRefundPaise,
      reason: data.reason.present ? data.reason.value : this.reason,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SalesReturnRow(')
          ..write('id: $id, ')
          ..write('creditNoteNo: $creditNoteNo, ')
          ..write('originalBillId: $originalBillId, ')
          ..write('customerId: $customerId, ')
          ..write('refundMethod: $refundMethod, ')
          ..write('cashRefundPaise: $cashRefundPaise, ')
          ..write('upiRefundPaise: $upiRefundPaise, ')
          ..write('khataCreditPaise: $khataCreditPaise, ')
          ..write('totalRefundPaise: $totalRefundPaise, ')
          ..write('reason: $reason, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    creditNoteNo,
    originalBillId,
    customerId,
    refundMethod,
    cashRefundPaise,
    upiRefundPaise,
    khataCreditPaise,
    totalRefundPaise,
    reason,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SalesReturnRow &&
          other.id == this.id &&
          other.creditNoteNo == this.creditNoteNo &&
          other.originalBillId == this.originalBillId &&
          other.customerId == this.customerId &&
          other.refundMethod == this.refundMethod &&
          other.cashRefundPaise == this.cashRefundPaise &&
          other.upiRefundPaise == this.upiRefundPaise &&
          other.khataCreditPaise == this.khataCreditPaise &&
          other.totalRefundPaise == this.totalRefundPaise &&
          other.reason == this.reason &&
          other.createdAt == this.createdAt);
}

class SalesReturnsCompanion extends UpdateCompanion<SalesReturnRow> {
  final Value<int> id;
  final Value<String> creditNoteNo;
  final Value<int> originalBillId;
  final Value<int?> customerId;
  final Value<String> refundMethod;
  final Value<int> cashRefundPaise;
  final Value<int> upiRefundPaise;
  final Value<int> khataCreditPaise;
  final Value<int> totalRefundPaise;
  final Value<String?> reason;
  final Value<String> createdAt;
  const SalesReturnsCompanion({
    this.id = const Value.absent(),
    this.creditNoteNo = const Value.absent(),
    this.originalBillId = const Value.absent(),
    this.customerId = const Value.absent(),
    this.refundMethod = const Value.absent(),
    this.cashRefundPaise = const Value.absent(),
    this.upiRefundPaise = const Value.absent(),
    this.khataCreditPaise = const Value.absent(),
    this.totalRefundPaise = const Value.absent(),
    this.reason = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  SalesReturnsCompanion.insert({
    this.id = const Value.absent(),
    required String creditNoteNo,
    required int originalBillId,
    this.customerId = const Value.absent(),
    required String refundMethod,
    this.cashRefundPaise = const Value.absent(),
    this.upiRefundPaise = const Value.absent(),
    this.khataCreditPaise = const Value.absent(),
    required int totalRefundPaise,
    this.reason = const Value.absent(),
    required String createdAt,
  }) : creditNoteNo = Value(creditNoteNo),
       originalBillId = Value(originalBillId),
       refundMethod = Value(refundMethod),
       totalRefundPaise = Value(totalRefundPaise),
       createdAt = Value(createdAt);
  static Insertable<SalesReturnRow> custom({
    Expression<int>? id,
    Expression<String>? creditNoteNo,
    Expression<int>? originalBillId,
    Expression<int>? customerId,
    Expression<String>? refundMethod,
    Expression<int>? cashRefundPaise,
    Expression<int>? upiRefundPaise,
    Expression<int>? khataCreditPaise,
    Expression<int>? totalRefundPaise,
    Expression<String>? reason,
    Expression<String>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (creditNoteNo != null) 'credit_note_no': creditNoteNo,
      if (originalBillId != null) 'original_bill_id': originalBillId,
      if (customerId != null) 'customer_id': customerId,
      if (refundMethod != null) 'refund_method': refundMethod,
      if (cashRefundPaise != null) 'cash_refund_paise': cashRefundPaise,
      if (upiRefundPaise != null) 'upi_refund_paise': upiRefundPaise,
      if (khataCreditPaise != null) 'khata_credit_paise': khataCreditPaise,
      if (totalRefundPaise != null) 'total_refund_paise': totalRefundPaise,
      if (reason != null) 'reason': reason,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  SalesReturnsCompanion copyWith({
    Value<int>? id,
    Value<String>? creditNoteNo,
    Value<int>? originalBillId,
    Value<int?>? customerId,
    Value<String>? refundMethod,
    Value<int>? cashRefundPaise,
    Value<int>? upiRefundPaise,
    Value<int>? khataCreditPaise,
    Value<int>? totalRefundPaise,
    Value<String?>? reason,
    Value<String>? createdAt,
  }) {
    return SalesReturnsCompanion(
      id: id ?? this.id,
      creditNoteNo: creditNoteNo ?? this.creditNoteNo,
      originalBillId: originalBillId ?? this.originalBillId,
      customerId: customerId ?? this.customerId,
      refundMethod: refundMethod ?? this.refundMethod,
      cashRefundPaise: cashRefundPaise ?? this.cashRefundPaise,
      upiRefundPaise: upiRefundPaise ?? this.upiRefundPaise,
      khataCreditPaise: khataCreditPaise ?? this.khataCreditPaise,
      totalRefundPaise: totalRefundPaise ?? this.totalRefundPaise,
      reason: reason ?? this.reason,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (creditNoteNo.present) {
      map['credit_note_no'] = Variable<String>(creditNoteNo.value);
    }
    if (originalBillId.present) {
      map['original_bill_id'] = Variable<int>(originalBillId.value);
    }
    if (customerId.present) {
      map['customer_id'] = Variable<int>(customerId.value);
    }
    if (refundMethod.present) {
      map['refund_method'] = Variable<String>(refundMethod.value);
    }
    if (cashRefundPaise.present) {
      map['cash_refund_paise'] = Variable<int>(cashRefundPaise.value);
    }
    if (upiRefundPaise.present) {
      map['upi_refund_paise'] = Variable<int>(upiRefundPaise.value);
    }
    if (khataCreditPaise.present) {
      map['khata_credit_paise'] = Variable<int>(khataCreditPaise.value);
    }
    if (totalRefundPaise.present) {
      map['total_refund_paise'] = Variable<int>(totalRefundPaise.value);
    }
    if (reason.present) {
      map['reason'] = Variable<String>(reason.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SalesReturnsCompanion(')
          ..write('id: $id, ')
          ..write('creditNoteNo: $creditNoteNo, ')
          ..write('originalBillId: $originalBillId, ')
          ..write('customerId: $customerId, ')
          ..write('refundMethod: $refundMethod, ')
          ..write('cashRefundPaise: $cashRefundPaise, ')
          ..write('upiRefundPaise: $upiRefundPaise, ')
          ..write('khataCreditPaise: $khataCreditPaise, ')
          ..write('totalRefundPaise: $totalRefundPaise, ')
          ..write('reason: $reason, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $SalesReturnItemsTable extends SalesReturnItems
    with TableInfo<$SalesReturnItemsTable, SalesReturnItemRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SalesReturnItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _salesReturnIdMeta = const VerificationMeta(
    'salesReturnId',
  );
  @override
  late final GeneratedColumn<int> salesReturnId = GeneratedColumn<int>(
    'sales_return_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES sales_returns (id)',
    ),
  );
  static const VerificationMeta _billItemIdMeta = const VerificationMeta(
    'billItemId',
  );
  @override
  late final GeneratedColumn<int> billItemId = GeneratedColumn<int>(
    'bill_item_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES bill_items (id)',
    ),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _nameSnapshotMeta = const VerificationMeta(
    'nameSnapshot',
  );
  @override
  late final GeneratedColumn<String> nameSnapshot = GeneratedColumn<String>(
    'name_snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _qtyReturnedMeta = const VerificationMeta(
    'qtyReturned',
  );
  @override
  late final GeneratedColumn<int> qtyReturned = GeneratedColumn<int>(
    'qty_returned',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _unitPricePaiseMeta = const VerificationMeta(
    'unitPricePaise',
  );
  @override
  late final GeneratedColumn<int> unitPricePaise = GeneratedColumn<int>(
    'unit_price_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _refundPaiseMeta = const VerificationMeta(
    'refundPaise',
  );
  @override
  late final GeneratedColumn<int> refundPaise = GeneratedColumn<int>(
    'refund_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    salesReturnId,
    billItemId,
    productId,
    nameSnapshot,
    qtyReturned,
    unitPricePaise,
    refundPaise,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sales_return_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<SalesReturnItemRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('sales_return_id')) {
      context.handle(
        _salesReturnIdMeta,
        salesReturnId.isAcceptableOrUnknown(
          data['sales_return_id']!,
          _salesReturnIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_salesReturnIdMeta);
    }
    if (data.containsKey('bill_item_id')) {
      context.handle(
        _billItemIdMeta,
        billItemId.isAcceptableOrUnknown(
          data['bill_item_id']!,
          _billItemIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_billItemIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('name_snapshot')) {
      context.handle(
        _nameSnapshotMeta,
        nameSnapshot.isAcceptableOrUnknown(
          data['name_snapshot']!,
          _nameSnapshotMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_nameSnapshotMeta);
    }
    if (data.containsKey('qty_returned')) {
      context.handle(
        _qtyReturnedMeta,
        qtyReturned.isAcceptableOrUnknown(
          data['qty_returned']!,
          _qtyReturnedMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_qtyReturnedMeta);
    }
    if (data.containsKey('unit_price_paise')) {
      context.handle(
        _unitPricePaiseMeta,
        unitPricePaise.isAcceptableOrUnknown(
          data['unit_price_paise']!,
          _unitPricePaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_unitPricePaiseMeta);
    }
    if (data.containsKey('refund_paise')) {
      context.handle(
        _refundPaiseMeta,
        refundPaise.isAcceptableOrUnknown(
          data['refund_paise']!,
          _refundPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_refundPaiseMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SalesReturnItemRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SalesReturnItemRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      salesReturnId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sales_return_id'],
      )!,
      billItemId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bill_item_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      nameSnapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_snapshot'],
      )!,
      qtyReturned: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}qty_returned'],
      )!,
      unitPricePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unit_price_paise'],
      )!,
      refundPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}refund_paise'],
      )!,
    );
  }

  @override
  $SalesReturnItemsTable createAlias(String alias) {
    return $SalesReturnItemsTable(attachedDatabase, alias);
  }
}

class SalesReturnItemRow extends DataClass
    implements Insertable<SalesReturnItemRow> {
  final int id;
  final int salesReturnId;
  final int billItemId;
  final int productId;
  final String nameSnapshot;
  final int qtyReturned;
  final int unitPricePaise;
  final int refundPaise;
  const SalesReturnItemRow({
    required this.id,
    required this.salesReturnId,
    required this.billItemId,
    required this.productId,
    required this.nameSnapshot,
    required this.qtyReturned,
    required this.unitPricePaise,
    required this.refundPaise,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['sales_return_id'] = Variable<int>(salesReturnId);
    map['bill_item_id'] = Variable<int>(billItemId);
    map['product_id'] = Variable<int>(productId);
    map['name_snapshot'] = Variable<String>(nameSnapshot);
    map['qty_returned'] = Variable<int>(qtyReturned);
    map['unit_price_paise'] = Variable<int>(unitPricePaise);
    map['refund_paise'] = Variable<int>(refundPaise);
    return map;
  }

  SalesReturnItemsCompanion toCompanion(bool nullToAbsent) {
    return SalesReturnItemsCompanion(
      id: Value(id),
      salesReturnId: Value(salesReturnId),
      billItemId: Value(billItemId),
      productId: Value(productId),
      nameSnapshot: Value(nameSnapshot),
      qtyReturned: Value(qtyReturned),
      unitPricePaise: Value(unitPricePaise),
      refundPaise: Value(refundPaise),
    );
  }

  factory SalesReturnItemRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SalesReturnItemRow(
      id: serializer.fromJson<int>(json['id']),
      salesReturnId: serializer.fromJson<int>(json['salesReturnId']),
      billItemId: serializer.fromJson<int>(json['billItemId']),
      productId: serializer.fromJson<int>(json['productId']),
      nameSnapshot: serializer.fromJson<String>(json['nameSnapshot']),
      qtyReturned: serializer.fromJson<int>(json['qtyReturned']),
      unitPricePaise: serializer.fromJson<int>(json['unitPricePaise']),
      refundPaise: serializer.fromJson<int>(json['refundPaise']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'salesReturnId': serializer.toJson<int>(salesReturnId),
      'billItemId': serializer.toJson<int>(billItemId),
      'productId': serializer.toJson<int>(productId),
      'nameSnapshot': serializer.toJson<String>(nameSnapshot),
      'qtyReturned': serializer.toJson<int>(qtyReturned),
      'unitPricePaise': serializer.toJson<int>(unitPricePaise),
      'refundPaise': serializer.toJson<int>(refundPaise),
    };
  }

  SalesReturnItemRow copyWith({
    int? id,
    int? salesReturnId,
    int? billItemId,
    int? productId,
    String? nameSnapshot,
    int? qtyReturned,
    int? unitPricePaise,
    int? refundPaise,
  }) => SalesReturnItemRow(
    id: id ?? this.id,
    salesReturnId: salesReturnId ?? this.salesReturnId,
    billItemId: billItemId ?? this.billItemId,
    productId: productId ?? this.productId,
    nameSnapshot: nameSnapshot ?? this.nameSnapshot,
    qtyReturned: qtyReturned ?? this.qtyReturned,
    unitPricePaise: unitPricePaise ?? this.unitPricePaise,
    refundPaise: refundPaise ?? this.refundPaise,
  );
  SalesReturnItemRow copyWithCompanion(SalesReturnItemsCompanion data) {
    return SalesReturnItemRow(
      id: data.id.present ? data.id.value : this.id,
      salesReturnId: data.salesReturnId.present
          ? data.salesReturnId.value
          : this.salesReturnId,
      billItemId: data.billItemId.present
          ? data.billItemId.value
          : this.billItemId,
      productId: data.productId.present ? data.productId.value : this.productId,
      nameSnapshot: data.nameSnapshot.present
          ? data.nameSnapshot.value
          : this.nameSnapshot,
      qtyReturned: data.qtyReturned.present
          ? data.qtyReturned.value
          : this.qtyReturned,
      unitPricePaise: data.unitPricePaise.present
          ? data.unitPricePaise.value
          : this.unitPricePaise,
      refundPaise: data.refundPaise.present
          ? data.refundPaise.value
          : this.refundPaise,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SalesReturnItemRow(')
          ..write('id: $id, ')
          ..write('salesReturnId: $salesReturnId, ')
          ..write('billItemId: $billItemId, ')
          ..write('productId: $productId, ')
          ..write('nameSnapshot: $nameSnapshot, ')
          ..write('qtyReturned: $qtyReturned, ')
          ..write('unitPricePaise: $unitPricePaise, ')
          ..write('refundPaise: $refundPaise')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    salesReturnId,
    billItemId,
    productId,
    nameSnapshot,
    qtyReturned,
    unitPricePaise,
    refundPaise,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SalesReturnItemRow &&
          other.id == this.id &&
          other.salesReturnId == this.salesReturnId &&
          other.billItemId == this.billItemId &&
          other.productId == this.productId &&
          other.nameSnapshot == this.nameSnapshot &&
          other.qtyReturned == this.qtyReturned &&
          other.unitPricePaise == this.unitPricePaise &&
          other.refundPaise == this.refundPaise);
}

class SalesReturnItemsCompanion extends UpdateCompanion<SalesReturnItemRow> {
  final Value<int> id;
  final Value<int> salesReturnId;
  final Value<int> billItemId;
  final Value<int> productId;
  final Value<String> nameSnapshot;
  final Value<int> qtyReturned;
  final Value<int> unitPricePaise;
  final Value<int> refundPaise;
  const SalesReturnItemsCompanion({
    this.id = const Value.absent(),
    this.salesReturnId = const Value.absent(),
    this.billItemId = const Value.absent(),
    this.productId = const Value.absent(),
    this.nameSnapshot = const Value.absent(),
    this.qtyReturned = const Value.absent(),
    this.unitPricePaise = const Value.absent(),
    this.refundPaise = const Value.absent(),
  });
  SalesReturnItemsCompanion.insert({
    this.id = const Value.absent(),
    required int salesReturnId,
    required int billItemId,
    required int productId,
    required String nameSnapshot,
    required int qtyReturned,
    required int unitPricePaise,
    required int refundPaise,
  }) : salesReturnId = Value(salesReturnId),
       billItemId = Value(billItemId),
       productId = Value(productId),
       nameSnapshot = Value(nameSnapshot),
       qtyReturned = Value(qtyReturned),
       unitPricePaise = Value(unitPricePaise),
       refundPaise = Value(refundPaise);
  static Insertable<SalesReturnItemRow> custom({
    Expression<int>? id,
    Expression<int>? salesReturnId,
    Expression<int>? billItemId,
    Expression<int>? productId,
    Expression<String>? nameSnapshot,
    Expression<int>? qtyReturned,
    Expression<int>? unitPricePaise,
    Expression<int>? refundPaise,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (salesReturnId != null) 'sales_return_id': salesReturnId,
      if (billItemId != null) 'bill_item_id': billItemId,
      if (productId != null) 'product_id': productId,
      if (nameSnapshot != null) 'name_snapshot': nameSnapshot,
      if (qtyReturned != null) 'qty_returned': qtyReturned,
      if (unitPricePaise != null) 'unit_price_paise': unitPricePaise,
      if (refundPaise != null) 'refund_paise': refundPaise,
    });
  }

  SalesReturnItemsCompanion copyWith({
    Value<int>? id,
    Value<int>? salesReturnId,
    Value<int>? billItemId,
    Value<int>? productId,
    Value<String>? nameSnapshot,
    Value<int>? qtyReturned,
    Value<int>? unitPricePaise,
    Value<int>? refundPaise,
  }) {
    return SalesReturnItemsCompanion(
      id: id ?? this.id,
      salesReturnId: salesReturnId ?? this.salesReturnId,
      billItemId: billItemId ?? this.billItemId,
      productId: productId ?? this.productId,
      nameSnapshot: nameSnapshot ?? this.nameSnapshot,
      qtyReturned: qtyReturned ?? this.qtyReturned,
      unitPricePaise: unitPricePaise ?? this.unitPricePaise,
      refundPaise: refundPaise ?? this.refundPaise,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (salesReturnId.present) {
      map['sales_return_id'] = Variable<int>(salesReturnId.value);
    }
    if (billItemId.present) {
      map['bill_item_id'] = Variable<int>(billItemId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (nameSnapshot.present) {
      map['name_snapshot'] = Variable<String>(nameSnapshot.value);
    }
    if (qtyReturned.present) {
      map['qty_returned'] = Variable<int>(qtyReturned.value);
    }
    if (unitPricePaise.present) {
      map['unit_price_paise'] = Variable<int>(unitPricePaise.value);
    }
    if (refundPaise.present) {
      map['refund_paise'] = Variable<int>(refundPaise.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SalesReturnItemsCompanion(')
          ..write('id: $id, ')
          ..write('salesReturnId: $salesReturnId, ')
          ..write('billItemId: $billItemId, ')
          ..write('productId: $productId, ')
          ..write('nameSnapshot: $nameSnapshot, ')
          ..write('qtyReturned: $qtyReturned, ')
          ..write('unitPricePaise: $unitPricePaise, ')
          ..write('refundPaise: $refundPaise')
          ..write(')'))
        .toString();
  }
}

class $StockWriteoffsTable extends StockWriteoffs
    with TableInfo<$StockWriteoffsTable, StockWriteoffRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StockWriteoffsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _writeoffNoMeta = const VerificationMeta(
    'writeoffNo',
  );
  @override
  late final GeneratedColumn<String> writeoffNo = GeneratedColumn<String>(
    'writeoff_no',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _supplierIdMeta = const VerificationMeta(
    'supplierId',
  );
  @override
  late final GeneratedColumn<int> supplierId = GeneratedColumn<int>(
    'supplier_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES suppliers (id)',
    ),
  );
  static const VerificationMeta _purchaseEntryIdMeta = const VerificationMeta(
    'purchaseEntryId',
  );
  @override
  late final GeneratedColumn<int> purchaseEntryId = GeneratedColumn<int>(
    'purchase_entry_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES purchase_entries (id)',
    ),
  );
  static const VerificationMeta _reasonCodeMeta = const VerificationMeta(
    'reasonCode',
  );
  @override
  late final GeneratedColumn<String> reasonCode = GeneratedColumn<String>(
    'reason_code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _qtyMeta = const VerificationMeta('qty');
  @override
  late final GeneratedColumn<int> qty = GeneratedColumn<int>(
    'qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _unitCostPaiseMeta = const VerificationMeta(
    'unitCostPaise',
  );
  @override
  late final GeneratedColumn<int> unitCostPaise = GeneratedColumn<int>(
    'unit_cost_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _costImpactPaiseMeta = const VerificationMeta(
    'costImpactPaise',
  );
  @override
  late final GeneratedColumn<int> costImpactPaise = GeneratedColumn<int>(
    'cost_impact_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recoveredPaiseMeta = const VerificationMeta(
    'recoveredPaise',
  );
  @override
  late final GeneratedColumn<int> recoveredPaise = GeneratedColumn<int>(
    'recovered_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _netLossPaiseMeta = const VerificationMeta(
    'netLossPaise',
  );
  @override
  late final GeneratedColumn<int> netLossPaise = GeneratedColumn<int>(
    'net_loss_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    writeoffNo,
    productId,
    supplierId,
    purchaseEntryId,
    reasonCode,
    qty,
    unitCostPaise,
    costImpactPaise,
    recoveredPaise,
    netLossPaise,
    notes,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stock_writeoffs';
  @override
  VerificationContext validateIntegrity(
    Insertable<StockWriteoffRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('writeoff_no')) {
      context.handle(
        _writeoffNoMeta,
        writeoffNo.isAcceptableOrUnknown(data['writeoff_no']!, _writeoffNoMeta),
      );
    } else if (isInserting) {
      context.missing(_writeoffNoMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('supplier_id')) {
      context.handle(
        _supplierIdMeta,
        supplierId.isAcceptableOrUnknown(data['supplier_id']!, _supplierIdMeta),
      );
    }
    if (data.containsKey('purchase_entry_id')) {
      context.handle(
        _purchaseEntryIdMeta,
        purchaseEntryId.isAcceptableOrUnknown(
          data['purchase_entry_id']!,
          _purchaseEntryIdMeta,
        ),
      );
    }
    if (data.containsKey('reason_code')) {
      context.handle(
        _reasonCodeMeta,
        reasonCode.isAcceptableOrUnknown(data['reason_code']!, _reasonCodeMeta),
      );
    } else if (isInserting) {
      context.missing(_reasonCodeMeta);
    }
    if (data.containsKey('qty')) {
      context.handle(
        _qtyMeta,
        qty.isAcceptableOrUnknown(data['qty']!, _qtyMeta),
      );
    } else if (isInserting) {
      context.missing(_qtyMeta);
    }
    if (data.containsKey('unit_cost_paise')) {
      context.handle(
        _unitCostPaiseMeta,
        unitCostPaise.isAcceptableOrUnknown(
          data['unit_cost_paise']!,
          _unitCostPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_unitCostPaiseMeta);
    }
    if (data.containsKey('cost_impact_paise')) {
      context.handle(
        _costImpactPaiseMeta,
        costImpactPaise.isAcceptableOrUnknown(
          data['cost_impact_paise']!,
          _costImpactPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_costImpactPaiseMeta);
    }
    if (data.containsKey('recovered_paise')) {
      context.handle(
        _recoveredPaiseMeta,
        recoveredPaise.isAcceptableOrUnknown(
          data['recovered_paise']!,
          _recoveredPaiseMeta,
        ),
      );
    }
    if (data.containsKey('net_loss_paise')) {
      context.handle(
        _netLossPaiseMeta,
        netLossPaise.isAcceptableOrUnknown(
          data['net_loss_paise']!,
          _netLossPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_netLossPaiseMeta);
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StockWriteoffRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StockWriteoffRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      writeoffNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}writeoff_no'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      supplierId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}supplier_id'],
      ),
      purchaseEntryId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}purchase_entry_id'],
      ),
      reasonCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason_code'],
      )!,
      qty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}qty'],
      )!,
      unitCostPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unit_cost_paise'],
      )!,
      costImpactPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cost_impact_paise'],
      )!,
      recoveredPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}recovered_paise'],
      )!,
      netLossPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}net_loss_paise'],
      )!,
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $StockWriteoffsTable createAlias(String alias) {
    return $StockWriteoffsTable(attachedDatabase, alias);
  }
}

class StockWriteoffRow extends DataClass
    implements Insertable<StockWriteoffRow> {
  final int id;
  final String writeoffNo;
  final int productId;
  final int? supplierId;
  final int? purchaseEntryId;
  final String reasonCode;
  final int qty;
  final int unitCostPaise;
  final int costImpactPaise;
  final int recoveredPaise;
  final int netLossPaise;
  final String? notes;
  final String createdAt;
  const StockWriteoffRow({
    required this.id,
    required this.writeoffNo,
    required this.productId,
    this.supplierId,
    this.purchaseEntryId,
    required this.reasonCode,
    required this.qty,
    required this.unitCostPaise,
    required this.costImpactPaise,
    required this.recoveredPaise,
    required this.netLossPaise,
    this.notes,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['writeoff_no'] = Variable<String>(writeoffNo);
    map['product_id'] = Variable<int>(productId);
    if (!nullToAbsent || supplierId != null) {
      map['supplier_id'] = Variable<int>(supplierId);
    }
    if (!nullToAbsent || purchaseEntryId != null) {
      map['purchase_entry_id'] = Variable<int>(purchaseEntryId);
    }
    map['reason_code'] = Variable<String>(reasonCode);
    map['qty'] = Variable<int>(qty);
    map['unit_cost_paise'] = Variable<int>(unitCostPaise);
    map['cost_impact_paise'] = Variable<int>(costImpactPaise);
    map['recovered_paise'] = Variable<int>(recoveredPaise);
    map['net_loss_paise'] = Variable<int>(netLossPaise);
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['created_at'] = Variable<String>(createdAt);
    return map;
  }

  StockWriteoffsCompanion toCompanion(bool nullToAbsent) {
    return StockWriteoffsCompanion(
      id: Value(id),
      writeoffNo: Value(writeoffNo),
      productId: Value(productId),
      supplierId: supplierId == null && nullToAbsent
          ? const Value.absent()
          : Value(supplierId),
      purchaseEntryId: purchaseEntryId == null && nullToAbsent
          ? const Value.absent()
          : Value(purchaseEntryId),
      reasonCode: Value(reasonCode),
      qty: Value(qty),
      unitCostPaise: Value(unitCostPaise),
      costImpactPaise: Value(costImpactPaise),
      recoveredPaise: Value(recoveredPaise),
      netLossPaise: Value(netLossPaise),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      createdAt: Value(createdAt),
    );
  }

  factory StockWriteoffRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StockWriteoffRow(
      id: serializer.fromJson<int>(json['id']),
      writeoffNo: serializer.fromJson<String>(json['writeoffNo']),
      productId: serializer.fromJson<int>(json['productId']),
      supplierId: serializer.fromJson<int?>(json['supplierId']),
      purchaseEntryId: serializer.fromJson<int?>(json['purchaseEntryId']),
      reasonCode: serializer.fromJson<String>(json['reasonCode']),
      qty: serializer.fromJson<int>(json['qty']),
      unitCostPaise: serializer.fromJson<int>(json['unitCostPaise']),
      costImpactPaise: serializer.fromJson<int>(json['costImpactPaise']),
      recoveredPaise: serializer.fromJson<int>(json['recoveredPaise']),
      netLossPaise: serializer.fromJson<int>(json['netLossPaise']),
      notes: serializer.fromJson<String?>(json['notes']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'writeoffNo': serializer.toJson<String>(writeoffNo),
      'productId': serializer.toJson<int>(productId),
      'supplierId': serializer.toJson<int?>(supplierId),
      'purchaseEntryId': serializer.toJson<int?>(purchaseEntryId),
      'reasonCode': serializer.toJson<String>(reasonCode),
      'qty': serializer.toJson<int>(qty),
      'unitCostPaise': serializer.toJson<int>(unitCostPaise),
      'costImpactPaise': serializer.toJson<int>(costImpactPaise),
      'recoveredPaise': serializer.toJson<int>(recoveredPaise),
      'netLossPaise': serializer.toJson<int>(netLossPaise),
      'notes': serializer.toJson<String?>(notes),
      'createdAt': serializer.toJson<String>(createdAt),
    };
  }

  StockWriteoffRow copyWith({
    int? id,
    String? writeoffNo,
    int? productId,
    Value<int?> supplierId = const Value.absent(),
    Value<int?> purchaseEntryId = const Value.absent(),
    String? reasonCode,
    int? qty,
    int? unitCostPaise,
    int? costImpactPaise,
    int? recoveredPaise,
    int? netLossPaise,
    Value<String?> notes = const Value.absent(),
    String? createdAt,
  }) => StockWriteoffRow(
    id: id ?? this.id,
    writeoffNo: writeoffNo ?? this.writeoffNo,
    productId: productId ?? this.productId,
    supplierId: supplierId.present ? supplierId.value : this.supplierId,
    purchaseEntryId: purchaseEntryId.present
        ? purchaseEntryId.value
        : this.purchaseEntryId,
    reasonCode: reasonCode ?? this.reasonCode,
    qty: qty ?? this.qty,
    unitCostPaise: unitCostPaise ?? this.unitCostPaise,
    costImpactPaise: costImpactPaise ?? this.costImpactPaise,
    recoveredPaise: recoveredPaise ?? this.recoveredPaise,
    netLossPaise: netLossPaise ?? this.netLossPaise,
    notes: notes.present ? notes.value : this.notes,
    createdAt: createdAt ?? this.createdAt,
  );
  StockWriteoffRow copyWithCompanion(StockWriteoffsCompanion data) {
    return StockWriteoffRow(
      id: data.id.present ? data.id.value : this.id,
      writeoffNo: data.writeoffNo.present
          ? data.writeoffNo.value
          : this.writeoffNo,
      productId: data.productId.present ? data.productId.value : this.productId,
      supplierId: data.supplierId.present
          ? data.supplierId.value
          : this.supplierId,
      purchaseEntryId: data.purchaseEntryId.present
          ? data.purchaseEntryId.value
          : this.purchaseEntryId,
      reasonCode: data.reasonCode.present
          ? data.reasonCode.value
          : this.reasonCode,
      qty: data.qty.present ? data.qty.value : this.qty,
      unitCostPaise: data.unitCostPaise.present
          ? data.unitCostPaise.value
          : this.unitCostPaise,
      costImpactPaise: data.costImpactPaise.present
          ? data.costImpactPaise.value
          : this.costImpactPaise,
      recoveredPaise: data.recoveredPaise.present
          ? data.recoveredPaise.value
          : this.recoveredPaise,
      netLossPaise: data.netLossPaise.present
          ? data.netLossPaise.value
          : this.netLossPaise,
      notes: data.notes.present ? data.notes.value : this.notes,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StockWriteoffRow(')
          ..write('id: $id, ')
          ..write('writeoffNo: $writeoffNo, ')
          ..write('productId: $productId, ')
          ..write('supplierId: $supplierId, ')
          ..write('purchaseEntryId: $purchaseEntryId, ')
          ..write('reasonCode: $reasonCode, ')
          ..write('qty: $qty, ')
          ..write('unitCostPaise: $unitCostPaise, ')
          ..write('costImpactPaise: $costImpactPaise, ')
          ..write('recoveredPaise: $recoveredPaise, ')
          ..write('netLossPaise: $netLossPaise, ')
          ..write('notes: $notes, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    writeoffNo,
    productId,
    supplierId,
    purchaseEntryId,
    reasonCode,
    qty,
    unitCostPaise,
    costImpactPaise,
    recoveredPaise,
    netLossPaise,
    notes,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StockWriteoffRow &&
          other.id == this.id &&
          other.writeoffNo == this.writeoffNo &&
          other.productId == this.productId &&
          other.supplierId == this.supplierId &&
          other.purchaseEntryId == this.purchaseEntryId &&
          other.reasonCode == this.reasonCode &&
          other.qty == this.qty &&
          other.unitCostPaise == this.unitCostPaise &&
          other.costImpactPaise == this.costImpactPaise &&
          other.recoveredPaise == this.recoveredPaise &&
          other.netLossPaise == this.netLossPaise &&
          other.notes == this.notes &&
          other.createdAt == this.createdAt);
}

class StockWriteoffsCompanion extends UpdateCompanion<StockWriteoffRow> {
  final Value<int> id;
  final Value<String> writeoffNo;
  final Value<int> productId;
  final Value<int?> supplierId;
  final Value<int?> purchaseEntryId;
  final Value<String> reasonCode;
  final Value<int> qty;
  final Value<int> unitCostPaise;
  final Value<int> costImpactPaise;
  final Value<int> recoveredPaise;
  final Value<int> netLossPaise;
  final Value<String?> notes;
  final Value<String> createdAt;
  const StockWriteoffsCompanion({
    this.id = const Value.absent(),
    this.writeoffNo = const Value.absent(),
    this.productId = const Value.absent(),
    this.supplierId = const Value.absent(),
    this.purchaseEntryId = const Value.absent(),
    this.reasonCode = const Value.absent(),
    this.qty = const Value.absent(),
    this.unitCostPaise = const Value.absent(),
    this.costImpactPaise = const Value.absent(),
    this.recoveredPaise = const Value.absent(),
    this.netLossPaise = const Value.absent(),
    this.notes = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  StockWriteoffsCompanion.insert({
    this.id = const Value.absent(),
    required String writeoffNo,
    required int productId,
    this.supplierId = const Value.absent(),
    this.purchaseEntryId = const Value.absent(),
    required String reasonCode,
    required int qty,
    required int unitCostPaise,
    required int costImpactPaise,
    this.recoveredPaise = const Value.absent(),
    required int netLossPaise,
    this.notes = const Value.absent(),
    required String createdAt,
  }) : writeoffNo = Value(writeoffNo),
       productId = Value(productId),
       reasonCode = Value(reasonCode),
       qty = Value(qty),
       unitCostPaise = Value(unitCostPaise),
       costImpactPaise = Value(costImpactPaise),
       netLossPaise = Value(netLossPaise),
       createdAt = Value(createdAt);
  static Insertable<StockWriteoffRow> custom({
    Expression<int>? id,
    Expression<String>? writeoffNo,
    Expression<int>? productId,
    Expression<int>? supplierId,
    Expression<int>? purchaseEntryId,
    Expression<String>? reasonCode,
    Expression<int>? qty,
    Expression<int>? unitCostPaise,
    Expression<int>? costImpactPaise,
    Expression<int>? recoveredPaise,
    Expression<int>? netLossPaise,
    Expression<String>? notes,
    Expression<String>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (writeoffNo != null) 'writeoff_no': writeoffNo,
      if (productId != null) 'product_id': productId,
      if (supplierId != null) 'supplier_id': supplierId,
      if (purchaseEntryId != null) 'purchase_entry_id': purchaseEntryId,
      if (reasonCode != null) 'reason_code': reasonCode,
      if (qty != null) 'qty': qty,
      if (unitCostPaise != null) 'unit_cost_paise': unitCostPaise,
      if (costImpactPaise != null) 'cost_impact_paise': costImpactPaise,
      if (recoveredPaise != null) 'recovered_paise': recoveredPaise,
      if (netLossPaise != null) 'net_loss_paise': netLossPaise,
      if (notes != null) 'notes': notes,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  StockWriteoffsCompanion copyWith({
    Value<int>? id,
    Value<String>? writeoffNo,
    Value<int>? productId,
    Value<int?>? supplierId,
    Value<int?>? purchaseEntryId,
    Value<String>? reasonCode,
    Value<int>? qty,
    Value<int>? unitCostPaise,
    Value<int>? costImpactPaise,
    Value<int>? recoveredPaise,
    Value<int>? netLossPaise,
    Value<String?>? notes,
    Value<String>? createdAt,
  }) {
    return StockWriteoffsCompanion(
      id: id ?? this.id,
      writeoffNo: writeoffNo ?? this.writeoffNo,
      productId: productId ?? this.productId,
      supplierId: supplierId ?? this.supplierId,
      purchaseEntryId: purchaseEntryId ?? this.purchaseEntryId,
      reasonCode: reasonCode ?? this.reasonCode,
      qty: qty ?? this.qty,
      unitCostPaise: unitCostPaise ?? this.unitCostPaise,
      costImpactPaise: costImpactPaise ?? this.costImpactPaise,
      recoveredPaise: recoveredPaise ?? this.recoveredPaise,
      netLossPaise: netLossPaise ?? this.netLossPaise,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (writeoffNo.present) {
      map['writeoff_no'] = Variable<String>(writeoffNo.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (supplierId.present) {
      map['supplier_id'] = Variable<int>(supplierId.value);
    }
    if (purchaseEntryId.present) {
      map['purchase_entry_id'] = Variable<int>(purchaseEntryId.value);
    }
    if (reasonCode.present) {
      map['reason_code'] = Variable<String>(reasonCode.value);
    }
    if (qty.present) {
      map['qty'] = Variable<int>(qty.value);
    }
    if (unitCostPaise.present) {
      map['unit_cost_paise'] = Variable<int>(unitCostPaise.value);
    }
    if (costImpactPaise.present) {
      map['cost_impact_paise'] = Variable<int>(costImpactPaise.value);
    }
    if (recoveredPaise.present) {
      map['recovered_paise'] = Variable<int>(recoveredPaise.value);
    }
    if (netLossPaise.present) {
      map['net_loss_paise'] = Variable<int>(netLossPaise.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StockWriteoffsCompanion(')
          ..write('id: $id, ')
          ..write('writeoffNo: $writeoffNo, ')
          ..write('productId: $productId, ')
          ..write('supplierId: $supplierId, ')
          ..write('purchaseEntryId: $purchaseEntryId, ')
          ..write('reasonCode: $reasonCode, ')
          ..write('qty: $qty, ')
          ..write('unitCostPaise: $unitCostPaise, ')
          ..write('costImpactPaise: $costImpactPaise, ')
          ..write('recoveredPaise: $recoveredPaise, ')
          ..write('netLossPaise: $netLossPaise, ')
          ..write('notes: $notes, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $PriceHistoryTable extends PriceHistory
    with TableInfo<$PriceHistoryTable, PriceHistoryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PriceHistoryTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES products (id)',
    ),
  );
  static const VerificationMeta _oldPricePaiseMeta = const VerificationMeta(
    'oldPricePaise',
  );
  @override
  late final GeneratedColumn<int> oldPricePaise = GeneratedColumn<int>(
    'old_price_paise',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _newPricePaiseMeta = const VerificationMeta(
    'newPricePaise',
  );
  @override
  late final GeneratedColumn<int> newPricePaise = GeneratedColumn<int>(
    'new_price_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _oldCostPaiseMeta = const VerificationMeta(
    'oldCostPaise',
  );
  @override
  late final GeneratedColumn<int> oldCostPaise = GeneratedColumn<int>(
    'old_cost_paise',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _newCostPaiseMeta = const VerificationMeta(
    'newCostPaise',
  );
  @override
  late final GeneratedColumn<int> newCostPaise = GeneratedColumn<int>(
    'new_cost_paise',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _changeSourceMeta = const VerificationMeta(
    'changeSource',
  );
  @override
  late final GeneratedColumn<String> changeSource = GeneratedColumn<String>(
    'change_source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reasonMeta = const VerificationMeta('reason');
  @override
  late final GeneratedColumn<String> reason = GeneratedColumn<String>(
    'reason',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _changedAtMeta = const VerificationMeta(
    'changedAt',
  );
  @override
  late final GeneratedColumn<String> changedAt = GeneratedColumn<String>(
    'changed_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    productId,
    oldPricePaise,
    newPricePaise,
    oldCostPaise,
    newCostPaise,
    changeSource,
    reason,
    changedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'price_history';
  @override
  VerificationContext validateIntegrity(
    Insertable<PriceHistoryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('old_price_paise')) {
      context.handle(
        _oldPricePaiseMeta,
        oldPricePaise.isAcceptableOrUnknown(
          data['old_price_paise']!,
          _oldPricePaiseMeta,
        ),
      );
    }
    if (data.containsKey('new_price_paise')) {
      context.handle(
        _newPricePaiseMeta,
        newPricePaise.isAcceptableOrUnknown(
          data['new_price_paise']!,
          _newPricePaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_newPricePaiseMeta);
    }
    if (data.containsKey('old_cost_paise')) {
      context.handle(
        _oldCostPaiseMeta,
        oldCostPaise.isAcceptableOrUnknown(
          data['old_cost_paise']!,
          _oldCostPaiseMeta,
        ),
      );
    }
    if (data.containsKey('new_cost_paise')) {
      context.handle(
        _newCostPaiseMeta,
        newCostPaise.isAcceptableOrUnknown(
          data['new_cost_paise']!,
          _newCostPaiseMeta,
        ),
      );
    }
    if (data.containsKey('change_source')) {
      context.handle(
        _changeSourceMeta,
        changeSource.isAcceptableOrUnknown(
          data['change_source']!,
          _changeSourceMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_changeSourceMeta);
    }
    if (data.containsKey('reason')) {
      context.handle(
        _reasonMeta,
        reason.isAcceptableOrUnknown(data['reason']!, _reasonMeta),
      );
    }
    if (data.containsKey('changed_at')) {
      context.handle(
        _changedAtMeta,
        changedAt.isAcceptableOrUnknown(data['changed_at']!, _changedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_changedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PriceHistoryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PriceHistoryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      oldPricePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}old_price_paise'],
      ),
      newPricePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}new_price_paise'],
      )!,
      oldCostPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}old_cost_paise'],
      ),
      newCostPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}new_cost_paise'],
      ),
      changeSource: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}change_source'],
      )!,
      reason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason'],
      ),
      changedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}changed_at'],
      )!,
    );
  }

  @override
  $PriceHistoryTable createAlias(String alias) {
    return $PriceHistoryTable(attachedDatabase, alias);
  }
}

class PriceHistoryRow extends DataClass implements Insertable<PriceHistoryRow> {
  final int id;
  final int productId;
  final int? oldPricePaise;
  final int newPricePaise;
  final int? oldCostPaise;
  final int? newCostPaise;
  final String changeSource;
  final String? reason;
  final String changedAt;
  const PriceHistoryRow({
    required this.id,
    required this.productId,
    this.oldPricePaise,
    required this.newPricePaise,
    this.oldCostPaise,
    this.newCostPaise,
    required this.changeSource,
    this.reason,
    required this.changedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['product_id'] = Variable<int>(productId);
    if (!nullToAbsent || oldPricePaise != null) {
      map['old_price_paise'] = Variable<int>(oldPricePaise);
    }
    map['new_price_paise'] = Variable<int>(newPricePaise);
    if (!nullToAbsent || oldCostPaise != null) {
      map['old_cost_paise'] = Variable<int>(oldCostPaise);
    }
    if (!nullToAbsent || newCostPaise != null) {
      map['new_cost_paise'] = Variable<int>(newCostPaise);
    }
    map['change_source'] = Variable<String>(changeSource);
    if (!nullToAbsent || reason != null) {
      map['reason'] = Variable<String>(reason);
    }
    map['changed_at'] = Variable<String>(changedAt);
    return map;
  }

  PriceHistoryCompanion toCompanion(bool nullToAbsent) {
    return PriceHistoryCompanion(
      id: Value(id),
      productId: Value(productId),
      oldPricePaise: oldPricePaise == null && nullToAbsent
          ? const Value.absent()
          : Value(oldPricePaise),
      newPricePaise: Value(newPricePaise),
      oldCostPaise: oldCostPaise == null && nullToAbsent
          ? const Value.absent()
          : Value(oldCostPaise),
      newCostPaise: newCostPaise == null && nullToAbsent
          ? const Value.absent()
          : Value(newCostPaise),
      changeSource: Value(changeSource),
      reason: reason == null && nullToAbsent
          ? const Value.absent()
          : Value(reason),
      changedAt: Value(changedAt),
    );
  }

  factory PriceHistoryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PriceHistoryRow(
      id: serializer.fromJson<int>(json['id']),
      productId: serializer.fromJson<int>(json['productId']),
      oldPricePaise: serializer.fromJson<int?>(json['oldPricePaise']),
      newPricePaise: serializer.fromJson<int>(json['newPricePaise']),
      oldCostPaise: serializer.fromJson<int?>(json['oldCostPaise']),
      newCostPaise: serializer.fromJson<int?>(json['newCostPaise']),
      changeSource: serializer.fromJson<String>(json['changeSource']),
      reason: serializer.fromJson<String?>(json['reason']),
      changedAt: serializer.fromJson<String>(json['changedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'productId': serializer.toJson<int>(productId),
      'oldPricePaise': serializer.toJson<int?>(oldPricePaise),
      'newPricePaise': serializer.toJson<int>(newPricePaise),
      'oldCostPaise': serializer.toJson<int?>(oldCostPaise),
      'newCostPaise': serializer.toJson<int?>(newCostPaise),
      'changeSource': serializer.toJson<String>(changeSource),
      'reason': serializer.toJson<String?>(reason),
      'changedAt': serializer.toJson<String>(changedAt),
    };
  }

  PriceHistoryRow copyWith({
    int? id,
    int? productId,
    Value<int?> oldPricePaise = const Value.absent(),
    int? newPricePaise,
    Value<int?> oldCostPaise = const Value.absent(),
    Value<int?> newCostPaise = const Value.absent(),
    String? changeSource,
    Value<String?> reason = const Value.absent(),
    String? changedAt,
  }) => PriceHistoryRow(
    id: id ?? this.id,
    productId: productId ?? this.productId,
    oldPricePaise: oldPricePaise.present
        ? oldPricePaise.value
        : this.oldPricePaise,
    newPricePaise: newPricePaise ?? this.newPricePaise,
    oldCostPaise: oldCostPaise.present ? oldCostPaise.value : this.oldCostPaise,
    newCostPaise: newCostPaise.present ? newCostPaise.value : this.newCostPaise,
    changeSource: changeSource ?? this.changeSource,
    reason: reason.present ? reason.value : this.reason,
    changedAt: changedAt ?? this.changedAt,
  );
  PriceHistoryRow copyWithCompanion(PriceHistoryCompanion data) {
    return PriceHistoryRow(
      id: data.id.present ? data.id.value : this.id,
      productId: data.productId.present ? data.productId.value : this.productId,
      oldPricePaise: data.oldPricePaise.present
          ? data.oldPricePaise.value
          : this.oldPricePaise,
      newPricePaise: data.newPricePaise.present
          ? data.newPricePaise.value
          : this.newPricePaise,
      oldCostPaise: data.oldCostPaise.present
          ? data.oldCostPaise.value
          : this.oldCostPaise,
      newCostPaise: data.newCostPaise.present
          ? data.newCostPaise.value
          : this.newCostPaise,
      changeSource: data.changeSource.present
          ? data.changeSource.value
          : this.changeSource,
      reason: data.reason.present ? data.reason.value : this.reason,
      changedAt: data.changedAt.present ? data.changedAt.value : this.changedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PriceHistoryRow(')
          ..write('id: $id, ')
          ..write('productId: $productId, ')
          ..write('oldPricePaise: $oldPricePaise, ')
          ..write('newPricePaise: $newPricePaise, ')
          ..write('oldCostPaise: $oldCostPaise, ')
          ..write('newCostPaise: $newCostPaise, ')
          ..write('changeSource: $changeSource, ')
          ..write('reason: $reason, ')
          ..write('changedAt: $changedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    productId,
    oldPricePaise,
    newPricePaise,
    oldCostPaise,
    newCostPaise,
    changeSource,
    reason,
    changedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PriceHistoryRow &&
          other.id == this.id &&
          other.productId == this.productId &&
          other.oldPricePaise == this.oldPricePaise &&
          other.newPricePaise == this.newPricePaise &&
          other.oldCostPaise == this.oldCostPaise &&
          other.newCostPaise == this.newCostPaise &&
          other.changeSource == this.changeSource &&
          other.reason == this.reason &&
          other.changedAt == this.changedAt);
}

class PriceHistoryCompanion extends UpdateCompanion<PriceHistoryRow> {
  final Value<int> id;
  final Value<int> productId;
  final Value<int?> oldPricePaise;
  final Value<int> newPricePaise;
  final Value<int?> oldCostPaise;
  final Value<int?> newCostPaise;
  final Value<String> changeSource;
  final Value<String?> reason;
  final Value<String> changedAt;
  const PriceHistoryCompanion({
    this.id = const Value.absent(),
    this.productId = const Value.absent(),
    this.oldPricePaise = const Value.absent(),
    this.newPricePaise = const Value.absent(),
    this.oldCostPaise = const Value.absent(),
    this.newCostPaise = const Value.absent(),
    this.changeSource = const Value.absent(),
    this.reason = const Value.absent(),
    this.changedAt = const Value.absent(),
  });
  PriceHistoryCompanion.insert({
    this.id = const Value.absent(),
    required int productId,
    this.oldPricePaise = const Value.absent(),
    required int newPricePaise,
    this.oldCostPaise = const Value.absent(),
    this.newCostPaise = const Value.absent(),
    required String changeSource,
    this.reason = const Value.absent(),
    required String changedAt,
  }) : productId = Value(productId),
       newPricePaise = Value(newPricePaise),
       changeSource = Value(changeSource),
       changedAt = Value(changedAt);
  static Insertable<PriceHistoryRow> custom({
    Expression<int>? id,
    Expression<int>? productId,
    Expression<int>? oldPricePaise,
    Expression<int>? newPricePaise,
    Expression<int>? oldCostPaise,
    Expression<int>? newCostPaise,
    Expression<String>? changeSource,
    Expression<String>? reason,
    Expression<String>? changedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (productId != null) 'product_id': productId,
      if (oldPricePaise != null) 'old_price_paise': oldPricePaise,
      if (newPricePaise != null) 'new_price_paise': newPricePaise,
      if (oldCostPaise != null) 'old_cost_paise': oldCostPaise,
      if (newCostPaise != null) 'new_cost_paise': newCostPaise,
      if (changeSource != null) 'change_source': changeSource,
      if (reason != null) 'reason': reason,
      if (changedAt != null) 'changed_at': changedAt,
    });
  }

  PriceHistoryCompanion copyWith({
    Value<int>? id,
    Value<int>? productId,
    Value<int?>? oldPricePaise,
    Value<int>? newPricePaise,
    Value<int?>? oldCostPaise,
    Value<int?>? newCostPaise,
    Value<String>? changeSource,
    Value<String?>? reason,
    Value<String>? changedAt,
  }) {
    return PriceHistoryCompanion(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      oldPricePaise: oldPricePaise ?? this.oldPricePaise,
      newPricePaise: newPricePaise ?? this.newPricePaise,
      oldCostPaise: oldCostPaise ?? this.oldCostPaise,
      newCostPaise: newCostPaise ?? this.newCostPaise,
      changeSource: changeSource ?? this.changeSource,
      reason: reason ?? this.reason,
      changedAt: changedAt ?? this.changedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (oldPricePaise.present) {
      map['old_price_paise'] = Variable<int>(oldPricePaise.value);
    }
    if (newPricePaise.present) {
      map['new_price_paise'] = Variable<int>(newPricePaise.value);
    }
    if (oldCostPaise.present) {
      map['old_cost_paise'] = Variable<int>(oldCostPaise.value);
    }
    if (newCostPaise.present) {
      map['new_cost_paise'] = Variable<int>(newCostPaise.value);
    }
    if (changeSource.present) {
      map['change_source'] = Variable<String>(changeSource.value);
    }
    if (reason.present) {
      map['reason'] = Variable<String>(reason.value);
    }
    if (changedAt.present) {
      map['changed_at'] = Variable<String>(changedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PriceHistoryCompanion(')
          ..write('id: $id, ')
          ..write('productId: $productId, ')
          ..write('oldPricePaise: $oldPricePaise, ')
          ..write('newPricePaise: $newPricePaise, ')
          ..write('oldCostPaise: $oldCostPaise, ')
          ..write('newCostPaise: $newCostPaise, ')
          ..write('changeSource: $changeSource, ')
          ..write('reason: $reason, ')
          ..write('changedAt: $changedAt')
          ..write(')'))
        .toString();
  }
}

class $StaffProfilesTable extends StaffProfiles
    with TableInfo<$StaffProfilesTable, StaffProfileRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StaffProfilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  @override
  late final GeneratedColumn<String> role = GeneratedColumn<String>(
    'role',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pinHashMeta = const VerificationMeta(
    'pinHash',
  );
  @override
  late final GeneratedColumn<String> pinHash = GeneratedColumn<String>(
    'pin_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _maxDiscountBpsMeta = const VerificationMeta(
    'maxDiscountBps',
  );
  @override
  late final GeneratedColumn<int> maxDiscountBps = GeneratedColumn<int>(
    'max_discount_bps',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _canVoidBillMeta = const VerificationMeta(
    'canVoidBill',
  );
  @override
  late final GeneratedColumn<bool> canVoidBill = GeneratedColumn<bool>(
    'can_void_bill',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("can_void_bill" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(false),
  );
  static const VerificationMeta _canViewKhataMeta = const VerificationMeta(
    'canViewKhata',
  );
  @override
  late final GeneratedColumn<bool> canViewKhata = GeneratedColumn<bool>(
    'can_view_khata',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("can_view_khata" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(false),
  );
  static const VerificationMeta _canViewCostMeta = const VerificationMeta(
    'canViewCost',
  );
  @override
  late final GeneratedColumn<bool> canViewCost = GeneratedColumn<bool>(
    'can_view_cost',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("can_view_cost" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(false),
  );
  static const VerificationMeta _canManageStaffMeta = const VerificationMeta(
    'canManageStaff',
  );
  @override
  late final GeneratedColumn<bool> canManageStaff = GeneratedColumn<bool>(
    'can_manage_staff',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("can_manage_staff" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(false),
  );
  static const VerificationMeta _canEditPricesMeta = const VerificationMeta(
    'canEditPrices',
  );
  @override
  late final GeneratedColumn<bool> canEditPrices = GeneratedColumn<bool>(
    'can_edit_prices',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("can_edit_prices" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(false),
  );
  static const VerificationMeta _activeMeta = const VerificationMeta('active');
  @override
  late final GeneratedColumn<bool> active = GeneratedColumn<bool>(
    'active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("active" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(true),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<String> updatedAt = GeneratedColumn<String>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    role,
    pinHash,
    maxDiscountBps,
    canVoidBill,
    canViewKhata,
    canViewCost,
    canManageStaff,
    canEditPrices,
    active,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'staff_profiles';
  @override
  VerificationContext validateIntegrity(
    Insertable<StaffProfileRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('role')) {
      context.handle(
        _roleMeta,
        role.isAcceptableOrUnknown(data['role']!, _roleMeta),
      );
    } else if (isInserting) {
      context.missing(_roleMeta);
    }
    if (data.containsKey('pin_hash')) {
      context.handle(
        _pinHashMeta,
        pinHash.isAcceptableOrUnknown(data['pin_hash']!, _pinHashMeta),
      );
    } else if (isInserting) {
      context.missing(_pinHashMeta);
    }
    if (data.containsKey('max_discount_bps')) {
      context.handle(
        _maxDiscountBpsMeta,
        maxDiscountBps.isAcceptableOrUnknown(
          data['max_discount_bps']!,
          _maxDiscountBpsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_maxDiscountBpsMeta);
    }
    if (data.containsKey('can_void_bill')) {
      context.handle(
        _canVoidBillMeta,
        canVoidBill.isAcceptableOrUnknown(
          data['can_void_bill']!,
          _canVoidBillMeta,
        ),
      );
    }
    if (data.containsKey('can_view_khata')) {
      context.handle(
        _canViewKhataMeta,
        canViewKhata.isAcceptableOrUnknown(
          data['can_view_khata']!,
          _canViewKhataMeta,
        ),
      );
    }
    if (data.containsKey('can_view_cost')) {
      context.handle(
        _canViewCostMeta,
        canViewCost.isAcceptableOrUnknown(
          data['can_view_cost']!,
          _canViewCostMeta,
        ),
      );
    }
    if (data.containsKey('can_manage_staff')) {
      context.handle(
        _canManageStaffMeta,
        canManageStaff.isAcceptableOrUnknown(
          data['can_manage_staff']!,
          _canManageStaffMeta,
        ),
      );
    }
    if (data.containsKey('can_edit_prices')) {
      context.handle(
        _canEditPricesMeta,
        canEditPrices.isAcceptableOrUnknown(
          data['can_edit_prices']!,
          _canEditPricesMeta,
        ),
      );
    }
    if (data.containsKey('active')) {
      context.handle(
        _activeMeta,
        active.isAcceptableOrUnknown(data['active']!, _activeMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StaffProfileRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StaffProfileRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      role: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role'],
      )!,
      pinHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pin_hash'],
      )!,
      maxDiscountBps: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}max_discount_bps'],
      )!,
      canVoidBill: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}can_void_bill'],
      )!,
      canViewKhata: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}can_view_khata'],
      )!,
      canViewCost: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}can_view_cost'],
      )!,
      canManageStaff: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}can_manage_staff'],
      )!,
      canEditPrices: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}can_edit_prices'],
      )!,
      active: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}active'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $StaffProfilesTable createAlias(String alias) {
    return $StaffProfilesTable(attachedDatabase, alias);
  }
}

class StaffProfileRow extends DataClass implements Insertable<StaffProfileRow> {
  final int id;
  final String name;
  final String role;
  final String pinHash;

  /// Maximum bill discount allowed without manager override (`0..10000` bps).
  final int maxDiscountBps;
  final bool canVoidBill;
  final bool canViewKhata;
  final bool canViewCost;
  final bool canManageStaff;
  final bool canEditPrices;
  final bool active;
  final String createdAt;
  final String updatedAt;
  const StaffProfileRow({
    required this.id,
    required this.name,
    required this.role,
    required this.pinHash,
    required this.maxDiscountBps,
    required this.canVoidBill,
    required this.canViewKhata,
    required this.canViewCost,
    required this.canManageStaff,
    required this.canEditPrices,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['role'] = Variable<String>(role);
    map['pin_hash'] = Variable<String>(pinHash);
    map['max_discount_bps'] = Variable<int>(maxDiscountBps);
    map['can_void_bill'] = Variable<bool>(canVoidBill);
    map['can_view_khata'] = Variable<bool>(canViewKhata);
    map['can_view_cost'] = Variable<bool>(canViewCost);
    map['can_manage_staff'] = Variable<bool>(canManageStaff);
    map['can_edit_prices'] = Variable<bool>(canEditPrices);
    map['active'] = Variable<bool>(active);
    map['created_at'] = Variable<String>(createdAt);
    map['updated_at'] = Variable<String>(updatedAt);
    return map;
  }

  StaffProfilesCompanion toCompanion(bool nullToAbsent) {
    return StaffProfilesCompanion(
      id: Value(id),
      name: Value(name),
      role: Value(role),
      pinHash: Value(pinHash),
      maxDiscountBps: Value(maxDiscountBps),
      canVoidBill: Value(canVoidBill),
      canViewKhata: Value(canViewKhata),
      canViewCost: Value(canViewCost),
      canManageStaff: Value(canManageStaff),
      canEditPrices: Value(canEditPrices),
      active: Value(active),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory StaffProfileRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StaffProfileRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      role: serializer.fromJson<String>(json['role']),
      pinHash: serializer.fromJson<String>(json['pinHash']),
      maxDiscountBps: serializer.fromJson<int>(json['maxDiscountBps']),
      canVoidBill: serializer.fromJson<bool>(json['canVoidBill']),
      canViewKhata: serializer.fromJson<bool>(json['canViewKhata']),
      canViewCost: serializer.fromJson<bool>(json['canViewCost']),
      canManageStaff: serializer.fromJson<bool>(json['canManageStaff']),
      canEditPrices: serializer.fromJson<bool>(json['canEditPrices']),
      active: serializer.fromJson<bool>(json['active']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
      updatedAt: serializer.fromJson<String>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'role': serializer.toJson<String>(role),
      'pinHash': serializer.toJson<String>(pinHash),
      'maxDiscountBps': serializer.toJson<int>(maxDiscountBps),
      'canVoidBill': serializer.toJson<bool>(canVoidBill),
      'canViewKhata': serializer.toJson<bool>(canViewKhata),
      'canViewCost': serializer.toJson<bool>(canViewCost),
      'canManageStaff': serializer.toJson<bool>(canManageStaff),
      'canEditPrices': serializer.toJson<bool>(canEditPrices),
      'active': serializer.toJson<bool>(active),
      'createdAt': serializer.toJson<String>(createdAt),
      'updatedAt': serializer.toJson<String>(updatedAt),
    };
  }

  StaffProfileRow copyWith({
    int? id,
    String? name,
    String? role,
    String? pinHash,
    int? maxDiscountBps,
    bool? canVoidBill,
    bool? canViewKhata,
    bool? canViewCost,
    bool? canManageStaff,
    bool? canEditPrices,
    bool? active,
    String? createdAt,
    String? updatedAt,
  }) => StaffProfileRow(
    id: id ?? this.id,
    name: name ?? this.name,
    role: role ?? this.role,
    pinHash: pinHash ?? this.pinHash,
    maxDiscountBps: maxDiscountBps ?? this.maxDiscountBps,
    canVoidBill: canVoidBill ?? this.canVoidBill,
    canViewKhata: canViewKhata ?? this.canViewKhata,
    canViewCost: canViewCost ?? this.canViewCost,
    canManageStaff: canManageStaff ?? this.canManageStaff,
    canEditPrices: canEditPrices ?? this.canEditPrices,
    active: active ?? this.active,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  StaffProfileRow copyWithCompanion(StaffProfilesCompanion data) {
    return StaffProfileRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      role: data.role.present ? data.role.value : this.role,
      pinHash: data.pinHash.present ? data.pinHash.value : this.pinHash,
      maxDiscountBps: data.maxDiscountBps.present
          ? data.maxDiscountBps.value
          : this.maxDiscountBps,
      canVoidBill: data.canVoidBill.present
          ? data.canVoidBill.value
          : this.canVoidBill,
      canViewKhata: data.canViewKhata.present
          ? data.canViewKhata.value
          : this.canViewKhata,
      canViewCost: data.canViewCost.present
          ? data.canViewCost.value
          : this.canViewCost,
      canManageStaff: data.canManageStaff.present
          ? data.canManageStaff.value
          : this.canManageStaff,
      canEditPrices: data.canEditPrices.present
          ? data.canEditPrices.value
          : this.canEditPrices,
      active: data.active.present ? data.active.value : this.active,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StaffProfileRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('role: $role, ')
          ..write('pinHash: $pinHash, ')
          ..write('maxDiscountBps: $maxDiscountBps, ')
          ..write('canVoidBill: $canVoidBill, ')
          ..write('canViewKhata: $canViewKhata, ')
          ..write('canViewCost: $canViewCost, ')
          ..write('canManageStaff: $canManageStaff, ')
          ..write('canEditPrices: $canEditPrices, ')
          ..write('active: $active, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    role,
    pinHash,
    maxDiscountBps,
    canVoidBill,
    canViewKhata,
    canViewCost,
    canManageStaff,
    canEditPrices,
    active,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StaffProfileRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.role == this.role &&
          other.pinHash == this.pinHash &&
          other.maxDiscountBps == this.maxDiscountBps &&
          other.canVoidBill == this.canVoidBill &&
          other.canViewKhata == this.canViewKhata &&
          other.canViewCost == this.canViewCost &&
          other.canManageStaff == this.canManageStaff &&
          other.canEditPrices == this.canEditPrices &&
          other.active == this.active &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class StaffProfilesCompanion extends UpdateCompanion<StaffProfileRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<String> role;
  final Value<String> pinHash;
  final Value<int> maxDiscountBps;
  final Value<bool> canVoidBill;
  final Value<bool> canViewKhata;
  final Value<bool> canViewCost;
  final Value<bool> canManageStaff;
  final Value<bool> canEditPrices;
  final Value<bool> active;
  final Value<String> createdAt;
  final Value<String> updatedAt;
  const StaffProfilesCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.role = const Value.absent(),
    this.pinHash = const Value.absent(),
    this.maxDiscountBps = const Value.absent(),
    this.canVoidBill = const Value.absent(),
    this.canViewKhata = const Value.absent(),
    this.canViewCost = const Value.absent(),
    this.canManageStaff = const Value.absent(),
    this.canEditPrices = const Value.absent(),
    this.active = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  StaffProfilesCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    required String role,
    required String pinHash,
    required int maxDiscountBps,
    this.canVoidBill = const Value.absent(),
    this.canViewKhata = const Value.absent(),
    this.canViewCost = const Value.absent(),
    this.canManageStaff = const Value.absent(),
    this.canEditPrices = const Value.absent(),
    this.active = const Value.absent(),
    required String createdAt,
    required String updatedAt,
  }) : name = Value(name),
       role = Value(role),
       pinHash = Value(pinHash),
       maxDiscountBps = Value(maxDiscountBps),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<StaffProfileRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? role,
    Expression<String>? pinHash,
    Expression<int>? maxDiscountBps,
    Expression<bool>? canVoidBill,
    Expression<bool>? canViewKhata,
    Expression<bool>? canViewCost,
    Expression<bool>? canManageStaff,
    Expression<bool>? canEditPrices,
    Expression<bool>? active,
    Expression<String>? createdAt,
    Expression<String>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (role != null) 'role': role,
      if (pinHash != null) 'pin_hash': pinHash,
      if (maxDiscountBps != null) 'max_discount_bps': maxDiscountBps,
      if (canVoidBill != null) 'can_void_bill': canVoidBill,
      if (canViewKhata != null) 'can_view_khata': canViewKhata,
      if (canViewCost != null) 'can_view_cost': canViewCost,
      if (canManageStaff != null) 'can_manage_staff': canManageStaff,
      if (canEditPrices != null) 'can_edit_prices': canEditPrices,
      if (active != null) 'active': active,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  StaffProfilesCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String>? role,
    Value<String>? pinHash,
    Value<int>? maxDiscountBps,
    Value<bool>? canVoidBill,
    Value<bool>? canViewKhata,
    Value<bool>? canViewCost,
    Value<bool>? canManageStaff,
    Value<bool>? canEditPrices,
    Value<bool>? active,
    Value<String>? createdAt,
    Value<String>? updatedAt,
  }) {
    return StaffProfilesCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      role: role ?? this.role,
      pinHash: pinHash ?? this.pinHash,
      maxDiscountBps: maxDiscountBps ?? this.maxDiscountBps,
      canVoidBill: canVoidBill ?? this.canVoidBill,
      canViewKhata: canViewKhata ?? this.canViewKhata,
      canViewCost: canViewCost ?? this.canViewCost,
      canManageStaff: canManageStaff ?? this.canManageStaff,
      canEditPrices: canEditPrices ?? this.canEditPrices,
      active: active ?? this.active,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (pinHash.present) {
      map['pin_hash'] = Variable<String>(pinHash.value);
    }
    if (maxDiscountBps.present) {
      map['max_discount_bps'] = Variable<int>(maxDiscountBps.value);
    }
    if (canVoidBill.present) {
      map['can_void_bill'] = Variable<bool>(canVoidBill.value);
    }
    if (canViewKhata.present) {
      map['can_view_khata'] = Variable<bool>(canViewKhata.value);
    }
    if (canViewCost.present) {
      map['can_view_cost'] = Variable<bool>(canViewCost.value);
    }
    if (canManageStaff.present) {
      map['can_manage_staff'] = Variable<bool>(canManageStaff.value);
    }
    if (canEditPrices.present) {
      map['can_edit_prices'] = Variable<bool>(canEditPrices.value);
    }
    if (active.present) {
      map['active'] = Variable<bool>(active.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<String>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StaffProfilesCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('role: $role, ')
          ..write('pinHash: $pinHash, ')
          ..write('maxDiscountBps: $maxDiscountBps, ')
          ..write('canVoidBill: $canVoidBill, ')
          ..write('canViewKhata: $canViewKhata, ')
          ..write('canViewCost: $canViewCost, ')
          ..write('canManageStaff: $canManageStaff, ')
          ..write('canEditPrices: $canEditPrices, ')
          ..write('active: $active, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $CashShiftsTable extends CashShifts
    with TableInfo<$CashShiftsTable, CashShiftRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CashShiftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _shiftNoMeta = const VerificationMeta(
    'shiftNo',
  );
  @override
  late final GeneratedColumn<String> shiftNo = GeneratedColumn<String>(
    'shift_no',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _staffIdMeta = const VerificationMeta(
    'staffId',
  );
  @override
  late final GeneratedColumn<int> staffId = GeneratedColumn<int>(
    'staff_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES staff_profiles (id)',
    ),
  );
  static const VerificationMeta _staffNameSnapshotMeta = const VerificationMeta(
    'staffNameSnapshot',
  );
  @override
  late final GeneratedColumn<String> staffNameSnapshot =
      GeneratedColumn<String>(
        'staff_name_snapshot',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _openedAtMeta = const VerificationMeta(
    'openedAt',
  );
  @override
  late final GeneratedColumn<String> openedAt = GeneratedColumn<String>(
    'opened_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _closedAtMeta = const VerificationMeta(
    'closedAt',
  );
  @override
  late final GeneratedColumn<String> closedAt = GeneratedColumn<String>(
    'closed_at',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _openingCashPaiseMeta = const VerificationMeta(
    'openingCashPaise',
  );
  @override
  late final GeneratedColumn<int> openingCashPaise = GeneratedColumn<int>(
    'opening_cash_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _openingDenomJsonMeta = const VerificationMeta(
    'openingDenomJson',
  );
  @override
  late final GeneratedColumn<String> openingDenomJson = GeneratedColumn<String>(
    'opening_denom_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _cashOutPaiseMeta = const VerificationMeta(
    'cashOutPaise',
  );
  @override
  late final GeneratedColumn<int> cashOutPaise = GeneratedColumn<int>(
    'cash_out_paise',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _expectedCashPaiseMeta = const VerificationMeta(
    'expectedCashPaise',
  );
  @override
  late final GeneratedColumn<int> expectedCashPaise = GeneratedColumn<int>(
    'expected_cash_paise',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _countedCashPaiseMeta = const VerificationMeta(
    'countedCashPaise',
  );
  @override
  late final GeneratedColumn<int> countedCashPaise = GeneratedColumn<int>(
    'counted_cash_paise',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _countedDenomJsonMeta = const VerificationMeta(
    'countedDenomJson',
  );
  @override
  late final GeneratedColumn<String> countedDenomJson = GeneratedColumn<String>(
    'counted_denom_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _variancePaiseMeta = const VerificationMeta(
    'variancePaise',
  );
  @override
  late final GeneratedColumn<int> variancePaise = GeneratedColumn<int>(
    'variance_paise',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _handoverToStaffIdMeta = const VerificationMeta(
    'handoverToStaffId',
  );
  @override
  late final GeneratedColumn<int> handoverToStaffId = GeneratedColumn<int>(
    'handover_to_staff_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES staff_profiles (id)',
    ),
  );
  static const VerificationMeta _handoverToNameSnapshotMeta =
      const VerificationMeta('handoverToNameSnapshot');
  @override
  late final GeneratedColumn<String> handoverToNameSnapshot =
      GeneratedColumn<String>(
        'handover_to_name_snapshot',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    shiftNo,
    staffId,
    staffNameSnapshot,
    status,
    openedAt,
    closedAt,
    openingCashPaise,
    openingDenomJson,
    cashOutPaise,
    expectedCashPaise,
    countedCashPaise,
    countedDenomJson,
    variancePaise,
    handoverToStaffId,
    handoverToNameSnapshot,
    notes,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'cash_shifts';
  @override
  VerificationContext validateIntegrity(
    Insertable<CashShiftRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('shift_no')) {
      context.handle(
        _shiftNoMeta,
        shiftNo.isAcceptableOrUnknown(data['shift_no']!, _shiftNoMeta),
      );
    } else if (isInserting) {
      context.missing(_shiftNoMeta);
    }
    if (data.containsKey('staff_id')) {
      context.handle(
        _staffIdMeta,
        staffId.isAcceptableOrUnknown(data['staff_id']!, _staffIdMeta),
      );
    }
    if (data.containsKey('staff_name_snapshot')) {
      context.handle(
        _staffNameSnapshotMeta,
        staffNameSnapshot.isAcceptableOrUnknown(
          data['staff_name_snapshot']!,
          _staffNameSnapshotMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_staffNameSnapshotMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('opened_at')) {
      context.handle(
        _openedAtMeta,
        openedAt.isAcceptableOrUnknown(data['opened_at']!, _openedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_openedAtMeta);
    }
    if (data.containsKey('closed_at')) {
      context.handle(
        _closedAtMeta,
        closedAt.isAcceptableOrUnknown(data['closed_at']!, _closedAtMeta),
      );
    }
    if (data.containsKey('opening_cash_paise')) {
      context.handle(
        _openingCashPaiseMeta,
        openingCashPaise.isAcceptableOrUnknown(
          data['opening_cash_paise']!,
          _openingCashPaiseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_openingCashPaiseMeta);
    }
    if (data.containsKey('opening_denom_json')) {
      context.handle(
        _openingDenomJsonMeta,
        openingDenomJson.isAcceptableOrUnknown(
          data['opening_denom_json']!,
          _openingDenomJsonMeta,
        ),
      );
    }
    if (data.containsKey('cash_out_paise')) {
      context.handle(
        _cashOutPaiseMeta,
        cashOutPaise.isAcceptableOrUnknown(
          data['cash_out_paise']!,
          _cashOutPaiseMeta,
        ),
      );
    }
    if (data.containsKey('expected_cash_paise')) {
      context.handle(
        _expectedCashPaiseMeta,
        expectedCashPaise.isAcceptableOrUnknown(
          data['expected_cash_paise']!,
          _expectedCashPaiseMeta,
        ),
      );
    }
    if (data.containsKey('counted_cash_paise')) {
      context.handle(
        _countedCashPaiseMeta,
        countedCashPaise.isAcceptableOrUnknown(
          data['counted_cash_paise']!,
          _countedCashPaiseMeta,
        ),
      );
    }
    if (data.containsKey('counted_denom_json')) {
      context.handle(
        _countedDenomJsonMeta,
        countedDenomJson.isAcceptableOrUnknown(
          data['counted_denom_json']!,
          _countedDenomJsonMeta,
        ),
      );
    }
    if (data.containsKey('variance_paise')) {
      context.handle(
        _variancePaiseMeta,
        variancePaise.isAcceptableOrUnknown(
          data['variance_paise']!,
          _variancePaiseMeta,
        ),
      );
    }
    if (data.containsKey('handover_to_staff_id')) {
      context.handle(
        _handoverToStaffIdMeta,
        handoverToStaffId.isAcceptableOrUnknown(
          data['handover_to_staff_id']!,
          _handoverToStaffIdMeta,
        ),
      );
    }
    if (data.containsKey('handover_to_name_snapshot')) {
      context.handle(
        _handoverToNameSnapshotMeta,
        handoverToNameSnapshot.isAcceptableOrUnknown(
          data['handover_to_name_snapshot']!,
          _handoverToNameSnapshotMeta,
        ),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CashShiftRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CashShiftRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      shiftNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}shift_no'],
      )!,
      staffId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}staff_id'],
      ),
      staffNameSnapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}staff_name_snapshot'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      openedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}opened_at'],
      )!,
      closedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}closed_at'],
      ),
      openingCashPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}opening_cash_paise'],
      )!,
      openingDenomJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}opening_denom_json'],
      ),
      cashOutPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cash_out_paise'],
      )!,
      expectedCashPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}expected_cash_paise'],
      ),
      countedCashPaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}counted_cash_paise'],
      ),
      countedDenomJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}counted_denom_json'],
      ),
      variancePaise: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}variance_paise'],
      ),
      handoverToStaffId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}handover_to_staff_id'],
      ),
      handoverToNameSnapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}handover_to_name_snapshot'],
      ),
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
    );
  }

  @override
  $CashShiftsTable createAlias(String alias) {
    return $CashShiftsTable(attachedDatabase, alias);
  }
}

class CashShiftRow extends DataClass implements Insertable<CashShiftRow> {
  final int id;
  final String shiftNo;
  final int? staffId;
  final String staffNameSnapshot;
  final String status;
  final String openedAt;
  final String? closedAt;
  final int openingCashPaise;
  final String? openingDenomJson;
  final int cashOutPaise;
  final int? expectedCashPaise;
  final int? countedCashPaise;
  final String? countedDenomJson;
  final int? variancePaise;
  final int? handoverToStaffId;
  final String? handoverToNameSnapshot;
  final String? notes;
  const CashShiftRow({
    required this.id,
    required this.shiftNo,
    this.staffId,
    required this.staffNameSnapshot,
    required this.status,
    required this.openedAt,
    this.closedAt,
    required this.openingCashPaise,
    this.openingDenomJson,
    required this.cashOutPaise,
    this.expectedCashPaise,
    this.countedCashPaise,
    this.countedDenomJson,
    this.variancePaise,
    this.handoverToStaffId,
    this.handoverToNameSnapshot,
    this.notes,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['shift_no'] = Variable<String>(shiftNo);
    if (!nullToAbsent || staffId != null) {
      map['staff_id'] = Variable<int>(staffId);
    }
    map['staff_name_snapshot'] = Variable<String>(staffNameSnapshot);
    map['status'] = Variable<String>(status);
    map['opened_at'] = Variable<String>(openedAt);
    if (!nullToAbsent || closedAt != null) {
      map['closed_at'] = Variable<String>(closedAt);
    }
    map['opening_cash_paise'] = Variable<int>(openingCashPaise);
    if (!nullToAbsent || openingDenomJson != null) {
      map['opening_denom_json'] = Variable<String>(openingDenomJson);
    }
    map['cash_out_paise'] = Variable<int>(cashOutPaise);
    if (!nullToAbsent || expectedCashPaise != null) {
      map['expected_cash_paise'] = Variable<int>(expectedCashPaise);
    }
    if (!nullToAbsent || countedCashPaise != null) {
      map['counted_cash_paise'] = Variable<int>(countedCashPaise);
    }
    if (!nullToAbsent || countedDenomJson != null) {
      map['counted_denom_json'] = Variable<String>(countedDenomJson);
    }
    if (!nullToAbsent || variancePaise != null) {
      map['variance_paise'] = Variable<int>(variancePaise);
    }
    if (!nullToAbsent || handoverToStaffId != null) {
      map['handover_to_staff_id'] = Variable<int>(handoverToStaffId);
    }
    if (!nullToAbsent || handoverToNameSnapshot != null) {
      map['handover_to_name_snapshot'] = Variable<String>(
        handoverToNameSnapshot,
      );
    }
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    return map;
  }

  CashShiftsCompanion toCompanion(bool nullToAbsent) {
    return CashShiftsCompanion(
      id: Value(id),
      shiftNo: Value(shiftNo),
      staffId: staffId == null && nullToAbsent
          ? const Value.absent()
          : Value(staffId),
      staffNameSnapshot: Value(staffNameSnapshot),
      status: Value(status),
      openedAt: Value(openedAt),
      closedAt: closedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(closedAt),
      openingCashPaise: Value(openingCashPaise),
      openingDenomJson: openingDenomJson == null && nullToAbsent
          ? const Value.absent()
          : Value(openingDenomJson),
      cashOutPaise: Value(cashOutPaise),
      expectedCashPaise: expectedCashPaise == null && nullToAbsent
          ? const Value.absent()
          : Value(expectedCashPaise),
      countedCashPaise: countedCashPaise == null && nullToAbsent
          ? const Value.absent()
          : Value(countedCashPaise),
      countedDenomJson: countedDenomJson == null && nullToAbsent
          ? const Value.absent()
          : Value(countedDenomJson),
      variancePaise: variancePaise == null && nullToAbsent
          ? const Value.absent()
          : Value(variancePaise),
      handoverToStaffId: handoverToStaffId == null && nullToAbsent
          ? const Value.absent()
          : Value(handoverToStaffId),
      handoverToNameSnapshot: handoverToNameSnapshot == null && nullToAbsent
          ? const Value.absent()
          : Value(handoverToNameSnapshot),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
    );
  }

  factory CashShiftRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CashShiftRow(
      id: serializer.fromJson<int>(json['id']),
      shiftNo: serializer.fromJson<String>(json['shiftNo']),
      staffId: serializer.fromJson<int?>(json['staffId']),
      staffNameSnapshot: serializer.fromJson<String>(json['staffNameSnapshot']),
      status: serializer.fromJson<String>(json['status']),
      openedAt: serializer.fromJson<String>(json['openedAt']),
      closedAt: serializer.fromJson<String?>(json['closedAt']),
      openingCashPaise: serializer.fromJson<int>(json['openingCashPaise']),
      openingDenomJson: serializer.fromJson<String?>(json['openingDenomJson']),
      cashOutPaise: serializer.fromJson<int>(json['cashOutPaise']),
      expectedCashPaise: serializer.fromJson<int?>(json['expectedCashPaise']),
      countedCashPaise: serializer.fromJson<int?>(json['countedCashPaise']),
      countedDenomJson: serializer.fromJson<String?>(json['countedDenomJson']),
      variancePaise: serializer.fromJson<int?>(json['variancePaise']),
      handoverToStaffId: serializer.fromJson<int?>(json['handoverToStaffId']),
      handoverToNameSnapshot: serializer.fromJson<String?>(
        json['handoverToNameSnapshot'],
      ),
      notes: serializer.fromJson<String?>(json['notes']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'shiftNo': serializer.toJson<String>(shiftNo),
      'staffId': serializer.toJson<int?>(staffId),
      'staffNameSnapshot': serializer.toJson<String>(staffNameSnapshot),
      'status': serializer.toJson<String>(status),
      'openedAt': serializer.toJson<String>(openedAt),
      'closedAt': serializer.toJson<String?>(closedAt),
      'openingCashPaise': serializer.toJson<int>(openingCashPaise),
      'openingDenomJson': serializer.toJson<String?>(openingDenomJson),
      'cashOutPaise': serializer.toJson<int>(cashOutPaise),
      'expectedCashPaise': serializer.toJson<int?>(expectedCashPaise),
      'countedCashPaise': serializer.toJson<int?>(countedCashPaise),
      'countedDenomJson': serializer.toJson<String?>(countedDenomJson),
      'variancePaise': serializer.toJson<int?>(variancePaise),
      'handoverToStaffId': serializer.toJson<int?>(handoverToStaffId),
      'handoverToNameSnapshot': serializer.toJson<String?>(
        handoverToNameSnapshot,
      ),
      'notes': serializer.toJson<String?>(notes),
    };
  }

  CashShiftRow copyWith({
    int? id,
    String? shiftNo,
    Value<int?> staffId = const Value.absent(),
    String? staffNameSnapshot,
    String? status,
    String? openedAt,
    Value<String?> closedAt = const Value.absent(),
    int? openingCashPaise,
    Value<String?> openingDenomJson = const Value.absent(),
    int? cashOutPaise,
    Value<int?> expectedCashPaise = const Value.absent(),
    Value<int?> countedCashPaise = const Value.absent(),
    Value<String?> countedDenomJson = const Value.absent(),
    Value<int?> variancePaise = const Value.absent(),
    Value<int?> handoverToStaffId = const Value.absent(),
    Value<String?> handoverToNameSnapshot = const Value.absent(),
    Value<String?> notes = const Value.absent(),
  }) => CashShiftRow(
    id: id ?? this.id,
    shiftNo: shiftNo ?? this.shiftNo,
    staffId: staffId.present ? staffId.value : this.staffId,
    staffNameSnapshot: staffNameSnapshot ?? this.staffNameSnapshot,
    status: status ?? this.status,
    openedAt: openedAt ?? this.openedAt,
    closedAt: closedAt.present ? closedAt.value : this.closedAt,
    openingCashPaise: openingCashPaise ?? this.openingCashPaise,
    openingDenomJson: openingDenomJson.present
        ? openingDenomJson.value
        : this.openingDenomJson,
    cashOutPaise: cashOutPaise ?? this.cashOutPaise,
    expectedCashPaise: expectedCashPaise.present
        ? expectedCashPaise.value
        : this.expectedCashPaise,
    countedCashPaise: countedCashPaise.present
        ? countedCashPaise.value
        : this.countedCashPaise,
    countedDenomJson: countedDenomJson.present
        ? countedDenomJson.value
        : this.countedDenomJson,
    variancePaise: variancePaise.present
        ? variancePaise.value
        : this.variancePaise,
    handoverToStaffId: handoverToStaffId.present
        ? handoverToStaffId.value
        : this.handoverToStaffId,
    handoverToNameSnapshot: handoverToNameSnapshot.present
        ? handoverToNameSnapshot.value
        : this.handoverToNameSnapshot,
    notes: notes.present ? notes.value : this.notes,
  );
  CashShiftRow copyWithCompanion(CashShiftsCompanion data) {
    return CashShiftRow(
      id: data.id.present ? data.id.value : this.id,
      shiftNo: data.shiftNo.present ? data.shiftNo.value : this.shiftNo,
      staffId: data.staffId.present ? data.staffId.value : this.staffId,
      staffNameSnapshot: data.staffNameSnapshot.present
          ? data.staffNameSnapshot.value
          : this.staffNameSnapshot,
      status: data.status.present ? data.status.value : this.status,
      openedAt: data.openedAt.present ? data.openedAt.value : this.openedAt,
      closedAt: data.closedAt.present ? data.closedAt.value : this.closedAt,
      openingCashPaise: data.openingCashPaise.present
          ? data.openingCashPaise.value
          : this.openingCashPaise,
      openingDenomJson: data.openingDenomJson.present
          ? data.openingDenomJson.value
          : this.openingDenomJson,
      cashOutPaise: data.cashOutPaise.present
          ? data.cashOutPaise.value
          : this.cashOutPaise,
      expectedCashPaise: data.expectedCashPaise.present
          ? data.expectedCashPaise.value
          : this.expectedCashPaise,
      countedCashPaise: data.countedCashPaise.present
          ? data.countedCashPaise.value
          : this.countedCashPaise,
      countedDenomJson: data.countedDenomJson.present
          ? data.countedDenomJson.value
          : this.countedDenomJson,
      variancePaise: data.variancePaise.present
          ? data.variancePaise.value
          : this.variancePaise,
      handoverToStaffId: data.handoverToStaffId.present
          ? data.handoverToStaffId.value
          : this.handoverToStaffId,
      handoverToNameSnapshot: data.handoverToNameSnapshot.present
          ? data.handoverToNameSnapshot.value
          : this.handoverToNameSnapshot,
      notes: data.notes.present ? data.notes.value : this.notes,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CashShiftRow(')
          ..write('id: $id, ')
          ..write('shiftNo: $shiftNo, ')
          ..write('staffId: $staffId, ')
          ..write('staffNameSnapshot: $staffNameSnapshot, ')
          ..write('status: $status, ')
          ..write('openedAt: $openedAt, ')
          ..write('closedAt: $closedAt, ')
          ..write('openingCashPaise: $openingCashPaise, ')
          ..write('openingDenomJson: $openingDenomJson, ')
          ..write('cashOutPaise: $cashOutPaise, ')
          ..write('expectedCashPaise: $expectedCashPaise, ')
          ..write('countedCashPaise: $countedCashPaise, ')
          ..write('countedDenomJson: $countedDenomJson, ')
          ..write('variancePaise: $variancePaise, ')
          ..write('handoverToStaffId: $handoverToStaffId, ')
          ..write('handoverToNameSnapshot: $handoverToNameSnapshot, ')
          ..write('notes: $notes')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    shiftNo,
    staffId,
    staffNameSnapshot,
    status,
    openedAt,
    closedAt,
    openingCashPaise,
    openingDenomJson,
    cashOutPaise,
    expectedCashPaise,
    countedCashPaise,
    countedDenomJson,
    variancePaise,
    handoverToStaffId,
    handoverToNameSnapshot,
    notes,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CashShiftRow &&
          other.id == this.id &&
          other.shiftNo == this.shiftNo &&
          other.staffId == this.staffId &&
          other.staffNameSnapshot == this.staffNameSnapshot &&
          other.status == this.status &&
          other.openedAt == this.openedAt &&
          other.closedAt == this.closedAt &&
          other.openingCashPaise == this.openingCashPaise &&
          other.openingDenomJson == this.openingDenomJson &&
          other.cashOutPaise == this.cashOutPaise &&
          other.expectedCashPaise == this.expectedCashPaise &&
          other.countedCashPaise == this.countedCashPaise &&
          other.countedDenomJson == this.countedDenomJson &&
          other.variancePaise == this.variancePaise &&
          other.handoverToStaffId == this.handoverToStaffId &&
          other.handoverToNameSnapshot == this.handoverToNameSnapshot &&
          other.notes == this.notes);
}

class CashShiftsCompanion extends UpdateCompanion<CashShiftRow> {
  final Value<int> id;
  final Value<String> shiftNo;
  final Value<int?> staffId;
  final Value<String> staffNameSnapshot;
  final Value<String> status;
  final Value<String> openedAt;
  final Value<String?> closedAt;
  final Value<int> openingCashPaise;
  final Value<String?> openingDenomJson;
  final Value<int> cashOutPaise;
  final Value<int?> expectedCashPaise;
  final Value<int?> countedCashPaise;
  final Value<String?> countedDenomJson;
  final Value<int?> variancePaise;
  final Value<int?> handoverToStaffId;
  final Value<String?> handoverToNameSnapshot;
  final Value<String?> notes;
  const CashShiftsCompanion({
    this.id = const Value.absent(),
    this.shiftNo = const Value.absent(),
    this.staffId = const Value.absent(),
    this.staffNameSnapshot = const Value.absent(),
    this.status = const Value.absent(),
    this.openedAt = const Value.absent(),
    this.closedAt = const Value.absent(),
    this.openingCashPaise = const Value.absent(),
    this.openingDenomJson = const Value.absent(),
    this.cashOutPaise = const Value.absent(),
    this.expectedCashPaise = const Value.absent(),
    this.countedCashPaise = const Value.absent(),
    this.countedDenomJson = const Value.absent(),
    this.variancePaise = const Value.absent(),
    this.handoverToStaffId = const Value.absent(),
    this.handoverToNameSnapshot = const Value.absent(),
    this.notes = const Value.absent(),
  });
  CashShiftsCompanion.insert({
    this.id = const Value.absent(),
    required String shiftNo,
    this.staffId = const Value.absent(),
    required String staffNameSnapshot,
    required String status,
    required String openedAt,
    this.closedAt = const Value.absent(),
    required int openingCashPaise,
    this.openingDenomJson = const Value.absent(),
    this.cashOutPaise = const Value.absent(),
    this.expectedCashPaise = const Value.absent(),
    this.countedCashPaise = const Value.absent(),
    this.countedDenomJson = const Value.absent(),
    this.variancePaise = const Value.absent(),
    this.handoverToStaffId = const Value.absent(),
    this.handoverToNameSnapshot = const Value.absent(),
    this.notes = const Value.absent(),
  }) : shiftNo = Value(shiftNo),
       staffNameSnapshot = Value(staffNameSnapshot),
       status = Value(status),
       openedAt = Value(openedAt),
       openingCashPaise = Value(openingCashPaise);
  static Insertable<CashShiftRow> custom({
    Expression<int>? id,
    Expression<String>? shiftNo,
    Expression<int>? staffId,
    Expression<String>? staffNameSnapshot,
    Expression<String>? status,
    Expression<String>? openedAt,
    Expression<String>? closedAt,
    Expression<int>? openingCashPaise,
    Expression<String>? openingDenomJson,
    Expression<int>? cashOutPaise,
    Expression<int>? expectedCashPaise,
    Expression<int>? countedCashPaise,
    Expression<String>? countedDenomJson,
    Expression<int>? variancePaise,
    Expression<int>? handoverToStaffId,
    Expression<String>? handoverToNameSnapshot,
    Expression<String>? notes,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (shiftNo != null) 'shift_no': shiftNo,
      if (staffId != null) 'staff_id': staffId,
      if (staffNameSnapshot != null) 'staff_name_snapshot': staffNameSnapshot,
      if (status != null) 'status': status,
      if (openedAt != null) 'opened_at': openedAt,
      if (closedAt != null) 'closed_at': closedAt,
      if (openingCashPaise != null) 'opening_cash_paise': openingCashPaise,
      if (openingDenomJson != null) 'opening_denom_json': openingDenomJson,
      if (cashOutPaise != null) 'cash_out_paise': cashOutPaise,
      if (expectedCashPaise != null) 'expected_cash_paise': expectedCashPaise,
      if (countedCashPaise != null) 'counted_cash_paise': countedCashPaise,
      if (countedDenomJson != null) 'counted_denom_json': countedDenomJson,
      if (variancePaise != null) 'variance_paise': variancePaise,
      if (handoverToStaffId != null) 'handover_to_staff_id': handoverToStaffId,
      if (handoverToNameSnapshot != null)
        'handover_to_name_snapshot': handoverToNameSnapshot,
      if (notes != null) 'notes': notes,
    });
  }

  CashShiftsCompanion copyWith({
    Value<int>? id,
    Value<String>? shiftNo,
    Value<int?>? staffId,
    Value<String>? staffNameSnapshot,
    Value<String>? status,
    Value<String>? openedAt,
    Value<String?>? closedAt,
    Value<int>? openingCashPaise,
    Value<String?>? openingDenomJson,
    Value<int>? cashOutPaise,
    Value<int?>? expectedCashPaise,
    Value<int?>? countedCashPaise,
    Value<String?>? countedDenomJson,
    Value<int?>? variancePaise,
    Value<int?>? handoverToStaffId,
    Value<String?>? handoverToNameSnapshot,
    Value<String?>? notes,
  }) {
    return CashShiftsCompanion(
      id: id ?? this.id,
      shiftNo: shiftNo ?? this.shiftNo,
      staffId: staffId ?? this.staffId,
      staffNameSnapshot: staffNameSnapshot ?? this.staffNameSnapshot,
      status: status ?? this.status,
      openedAt: openedAt ?? this.openedAt,
      closedAt: closedAt ?? this.closedAt,
      openingCashPaise: openingCashPaise ?? this.openingCashPaise,
      openingDenomJson: openingDenomJson ?? this.openingDenomJson,
      cashOutPaise: cashOutPaise ?? this.cashOutPaise,
      expectedCashPaise: expectedCashPaise ?? this.expectedCashPaise,
      countedCashPaise: countedCashPaise ?? this.countedCashPaise,
      countedDenomJson: countedDenomJson ?? this.countedDenomJson,
      variancePaise: variancePaise ?? this.variancePaise,
      handoverToStaffId: handoverToStaffId ?? this.handoverToStaffId,
      handoverToNameSnapshot:
          handoverToNameSnapshot ?? this.handoverToNameSnapshot,
      notes: notes ?? this.notes,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (shiftNo.present) {
      map['shift_no'] = Variable<String>(shiftNo.value);
    }
    if (staffId.present) {
      map['staff_id'] = Variable<int>(staffId.value);
    }
    if (staffNameSnapshot.present) {
      map['staff_name_snapshot'] = Variable<String>(staffNameSnapshot.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (openedAt.present) {
      map['opened_at'] = Variable<String>(openedAt.value);
    }
    if (closedAt.present) {
      map['closed_at'] = Variable<String>(closedAt.value);
    }
    if (openingCashPaise.present) {
      map['opening_cash_paise'] = Variable<int>(openingCashPaise.value);
    }
    if (openingDenomJson.present) {
      map['opening_denom_json'] = Variable<String>(openingDenomJson.value);
    }
    if (cashOutPaise.present) {
      map['cash_out_paise'] = Variable<int>(cashOutPaise.value);
    }
    if (expectedCashPaise.present) {
      map['expected_cash_paise'] = Variable<int>(expectedCashPaise.value);
    }
    if (countedCashPaise.present) {
      map['counted_cash_paise'] = Variable<int>(countedCashPaise.value);
    }
    if (countedDenomJson.present) {
      map['counted_denom_json'] = Variable<String>(countedDenomJson.value);
    }
    if (variancePaise.present) {
      map['variance_paise'] = Variable<int>(variancePaise.value);
    }
    if (handoverToStaffId.present) {
      map['handover_to_staff_id'] = Variable<int>(handoverToStaffId.value);
    }
    if (handoverToNameSnapshot.present) {
      map['handover_to_name_snapshot'] = Variable<String>(
        handoverToNameSnapshot.value,
      );
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CashShiftsCompanion(')
          ..write('id: $id, ')
          ..write('shiftNo: $shiftNo, ')
          ..write('staffId: $staffId, ')
          ..write('staffNameSnapshot: $staffNameSnapshot, ')
          ..write('status: $status, ')
          ..write('openedAt: $openedAt, ')
          ..write('closedAt: $closedAt, ')
          ..write('openingCashPaise: $openingCashPaise, ')
          ..write('openingDenomJson: $openingDenomJson, ')
          ..write('cashOutPaise: $cashOutPaise, ')
          ..write('expectedCashPaise: $expectedCashPaise, ')
          ..write('countedCashPaise: $countedCashPaise, ')
          ..write('countedDenomJson: $countedDenomJson, ')
          ..write('variancePaise: $variancePaise, ')
          ..write('handoverToStaffId: $handoverToStaffId, ')
          ..write('handoverToNameSnapshot: $handoverToNameSnapshot, ')
          ..write('notes: $notes')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ShopsTable shops = $ShopsTable(this);
  late final $ProductsTable products = $ProductsTable(this);
  late final $ProductAliasesTable productAliases = $ProductAliasesTable(this);
  late final $CustomersTable customers = $CustomersTable(this);
  late final $BillsTable bills = $BillsTable(this);
  late final $LabelsTable labels = $LabelsTable(this);
  late final $BillItemsTable billItems = $BillItemsTable(this);
  late final $PaymentsTable payments = $PaymentsTable(this);
  late final $KhataEntriesTable khataEntries = $KhataEntriesTable(this);
  late final $StockMovementsTable stockMovements = $StockMovementsTable(this);
  late final $DayClosingsTable dayClosings = $DayClosingsTable(this);
  late final $SuppliersTable suppliers = $SuppliersTable(this);
  late final $PurchaseEntriesTable purchaseEntries = $PurchaseEntriesTable(
    this,
  );
  late final $EventLogTable eventLog = $EventLogTable(this);
  late final $ActiveCartHeadersTable activeCartHeaders =
      $ActiveCartHeadersTable(this);
  late final $ActiveCartLinesTable activeCartLines = $ActiveCartLinesTable(
    this,
  );
  late final $ParkedCartRecordsTable parkedCartRecords =
      $ParkedCartRecordsTable(this);
  late final $PriceListsTable priceLists = $PriceListsTable(this);
  late final $PriceTierRulesTable priceTierRules = $PriceTierRulesTable(this);
  late final $CustomerPriceListsTable customerPriceLists =
      $CustomerPriceListsTable(this);
  late final $PromoSchemesTable promoSchemes = $PromoSchemesTable(this);
  late final $PromoSchemeComponentsTable promoSchemeComponents =
      $PromoSchemeComponentsTable(this);
  late final $SalesReturnsTable salesReturns = $SalesReturnsTable(this);
  late final $SalesReturnItemsTable salesReturnItems = $SalesReturnItemsTable(
    this,
  );
  late final $StockWriteoffsTable stockWriteoffs = $StockWriteoffsTable(this);
  late final $PriceHistoryTable priceHistory = $PriceHistoryTable(this);
  late final $StaffProfilesTable staffProfiles = $StaffProfilesTable(this);
  late final $CashShiftsTable cashShifts = $CashShiftsTable(this);
  late final Index idxProductsActiveName = Index(
    'idx_products_active_name',
    'CREATE INDEX idx_products_active_name ON products (active, name)',
  );
  late final Index idxBillsDate = Index(
    'idx_bills_date',
    'CREATE INDEX idx_bills_date ON bills (created_at)',
  );
  late final Index idxKhataCustomer = Index(
    'idx_khata_customer',
    'CREATE INDEX idx_khata_customer ON khata_entries (customer_id)',
  );
  late final Index idxPurchaseEntriesProduct = Index(
    'idx_purchase_entries_product',
    'CREATE INDEX idx_purchase_entries_product ON purchase_entries (product_id)',
  );
  late final Index idxPurchaseEntriesSupplier = Index(
    'idx_purchase_entries_supplier',
    'CREATE INDEX idx_purchase_entries_supplier ON purchase_entries (supplier_id)',
  );
  late final Index idxPurchaseEntriesExpiry = Index(
    'idx_purchase_entries_expiry',
    'CREATE INDEX idx_purchase_entries_expiry ON purchase_entries (expiry_date)',
  );
  late final Index idxEventLogHlc = Index(
    'idx_event_log_hlc',
    'CREATE INDEX idx_event_log_hlc ON event_log (hlc_physical_ms, hlc_logical, node_id)',
  );
  late final Index idxEventLogEntity = Index(
    'idx_event_log_entity',
    'CREATE INDEX idx_event_log_entity ON event_log (entity_type, entity_id)',
  );
  late final Index idxActiveCartLinesOrder = Index(
    'idx_active_cart_lines_order',
    'CREATE INDEX idx_active_cart_lines_order ON active_cart_lines (line_order)',
  );
  late final Index idxParkedCartsCreated = Index(
    'idx_parked_carts_created',
    'CREATE INDEX idx_parked_carts_created ON parked_carts (created_at)',
  );
  late final Index idxPriceListsActive = Index(
    'idx_price_lists_active',
    'CREATE INDEX idx_price_lists_active ON price_lists (active, tier_type)',
  );
  late final Index idxPriceTierRulesLookup = Index(
    'idx_price_tier_rules_lookup',
    'CREATE INDEX idx_price_tier_rules_lookup ON price_tier_rules (product_id, price_list_id, min_qty)',
  );
  late final Index idxCustomerPriceListsList = Index(
    'idx_customer_price_lists_list',
    'CREATE INDEX idx_customer_price_lists_list ON customer_price_lists (price_list_id)',
  );
  late final Index idxPromoSchemesActive = Index(
    'idx_promo_schemes_active',
    'CREATE INDEX idx_promo_schemes_active ON promo_schemes (active, priority)',
  );
  late final Index idxPromoComponentsScheme = Index(
    'idx_promo_components_scheme',
    'CREATE INDEX idx_promo_components_scheme ON promo_scheme_components (scheme_id, product_id)',
  );
  late final Index idxSalesReturnsBill = Index(
    'idx_sales_returns_bill',
    'CREATE INDEX idx_sales_returns_bill ON sales_returns (original_bill_id, created_at)',
  );
  late final Index idxSalesReturnItemsBillItem = Index(
    'idx_sales_return_items_bill_item',
    'CREATE INDEX idx_sales_return_items_bill_item ON sales_return_items (bill_item_id)',
  );
  late final Index idxStockWriteoffsProduct = Index(
    'idx_stock_writeoffs_product',
    'CREATE INDEX idx_stock_writeoffs_product ON stock_writeoffs (product_id, created_at)',
  );
  late final Index idxStockWriteoffsReason = Index(
    'idx_stock_writeoffs_reason',
    'CREATE INDEX idx_stock_writeoffs_reason ON stock_writeoffs (reason_code)',
  );
  late final Index idxPriceHistoryProductTime = Index(
    'idx_price_history_product_time',
    'CREATE INDEX idx_price_history_product_time ON price_history (product_id, changed_at)',
  );
  late final Index idxStaffProfilesRoleActive = Index(
    'idx_staff_profiles_role_active',
    'CREATE INDEX idx_staff_profiles_role_active ON staff_profiles (active, role)',
  );
  late final Index idxCashShiftsStatusOpened = Index(
    'idx_cash_shifts_status_opened',
    'CREATE INDEX idx_cash_shifts_status_opened ON cash_shifts (status, opened_at)',
  );
  late final Index idxCashShiftsStaff = Index(
    'idx_cash_shifts_staff',
    'CREATE INDEX idx_cash_shifts_staff ON cash_shifts (staff_id, opened_at)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    shops,
    products,
    productAliases,
    customers,
    bills,
    labels,
    billItems,
    payments,
    khataEntries,
    stockMovements,
    dayClosings,
    suppliers,
    purchaseEntries,
    eventLog,
    activeCartHeaders,
    activeCartLines,
    parkedCartRecords,
    priceLists,
    priceTierRules,
    customerPriceLists,
    promoSchemes,
    promoSchemeComponents,
    salesReturns,
    salesReturnItems,
    stockWriteoffs,
    priceHistory,
    staffProfiles,
    cashShifts,
    idxProductsActiveName,
    idxBillsDate,
    idxKhataCustomer,
    idxPurchaseEntriesProduct,
    idxPurchaseEntriesSupplier,
    idxPurchaseEntriesExpiry,
    idxEventLogHlc,
    idxEventLogEntity,
    idxActiveCartLinesOrder,
    idxParkedCartsCreated,
    idxPriceListsActive,
    idxPriceTierRulesLookup,
    idxCustomerPriceListsList,
    idxPromoSchemesActive,
    idxPromoComponentsScheme,
    idxSalesReturnsBill,
    idxSalesReturnItemsBillItem,
    idxStockWriteoffsProduct,
    idxStockWriteoffsReason,
    idxPriceHistoryProductTime,
    idxStaffProfilesRoleActive,
    idxCashShiftsStatusOpened,
    idxCashShiftsStaff,
  ];
}

typedef $$ShopsTableCreateCompanionBuilder = ShopsCompanion Function({
  Value<int> id,
  required String name,
  Value<String?> phone,
  Value<String?> address,
  Value<String?> upiId,
  Value<String> language,
  Value<String?> pinHash,
});
typedef $$ShopsTableUpdateCompanionBuilder = ShopsCompanion Function({
  Value<int> id,
  Value<String> name,
  Value<String?> phone,
  Value<String?> address,
  Value<String?> upiId,
  Value<String> language,
  Value<String?> pinHash,
});

class $$ShopsTableFilterComposer extends Composer<_$AppDatabase, $ShopsTable> {
  $$ShopsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get address => $composableBuilder(
    column: $table.address,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get upiId => $composableBuilder(
    column: $table.upiId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get language => $composableBuilder(
    column: $table.language,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pinHash => $composableBuilder(
    column: $table.pinHash,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ShopsTableOrderingComposer
    extends Composer<_$AppDatabase, $ShopsTable> {
  $$ShopsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get address => $composableBuilder(
    column: $table.address,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get upiId => $composableBuilder(
    column: $table.upiId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get language => $composableBuilder(
    column: $table.language,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pinHash => $composableBuilder(
    column: $table.pinHash,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ShopsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ShopsTable> {
  $$ShopsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get phone =>
      $composableBuilder(column: $table.phone, builder: (column) => column);

  GeneratedColumn<String> get address =>
      $composableBuilder(column: $table.address, builder: (column) => column);

  GeneratedColumn<String> get upiId =>
      $composableBuilder(column: $table.upiId, builder: (column) => column);

  GeneratedColumn<String> get language =>
      $composableBuilder(column: $table.language, builder: (column) => column);

  GeneratedColumn<String> get pinHash =>
      $composableBuilder(column: $table.pinHash, builder: (column) => column);
}

class $$ShopsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ShopsTable,
          ShopRow,
          $$ShopsTableFilterComposer,
          $$ShopsTableOrderingComposer,
          $$ShopsTableAnnotationComposer,
          $$ShopsTableCreateCompanionBuilder,
          $$ShopsTableUpdateCompanionBuilder,
          (ShopRow, BaseReferences<_$AppDatabase, $ShopsTable, ShopRow>),
          ShopRow,
          PrefetchHooks Function()
        > {
  $$ShopsTableTableManager(_$AppDatabase db, $ShopsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ShopsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ShopsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ShopsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> phone = const Value.absent(),
                Value<String?> address = const Value.absent(),
                Value<String?> upiId = const Value.absent(),
                Value<String> language = const Value.absent(),
                Value<String?> pinHash = const Value.absent(),
              }) => ShopsCompanion(
                id: id,
                name: name,
                phone: phone,
                address: address,
                upiId: upiId,
                language: language,
                pinHash: pinHash,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<String?> phone = const Value.absent(),
                Value<String?> address = const Value.absent(),
                Value<String?> upiId = const Value.absent(),
                Value<String> language = const Value.absent(),
                Value<String?> pinHash = const Value.absent(),
              }) => ShopsCompanion.insert(
                id: id,
                name: name,
                phone: phone,
                address: address,
                upiId: upiId,
                language: language,
                pinHash: pinHash,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ShopsTable, ShopRow>(table),
                  BaseReferences<_$AppDatabase, $ShopsTable, ShopRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ShopsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ShopsTable,
      ShopRow,
      $$ShopsTableFilterComposer,
      $$ShopsTableOrderingComposer,
      $$ShopsTableAnnotationComposer,
      $$ShopsTableCreateCompanionBuilder,
      $$ShopsTableUpdateCompanionBuilder,
      (ShopRow, BaseReferences<_$AppDatabase, $ShopsTable, ShopRow>),
      ShopRow,
      PrefetchHooks Function()
    >;
typedef $$ProductsTableCreateCompanionBuilder = ProductsCompanion Function({
  Value<int> id,
  required String name,
  Value<String?> localName,
  required String unit,
  required int pricePaise,
  Value<int?> costPaise,
  Value<String?> barcode,
  Value<int> stockQty,
  Value<int> lowStockQty,
  Value<String?> imagePath,
  Value<bool> active,
});
typedef $$ProductsTableUpdateCompanionBuilder = ProductsCompanion Function({
  Value<int> id,
  Value<String> name,
  Value<String?> localName,
  Value<String> unit,
  Value<int> pricePaise,
  Value<int?> costPaise,
  Value<String?> barcode,
  Value<int> stockQty,
  Value<int> lowStockQty,
  Value<String?> imagePath,
  Value<bool> active,
});

final class $$ProductsTableReferences
    extends BaseReferences<_$AppDatabase, $ProductsTable, ProductRow> {
  $$ProductsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ProductAliasesTable, List<ProductAliasRow>>
  _productAliasesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.productAliases,
    aliasName: 'products__id__product_aliases__product_id',
  );

  $$ProductAliasesTableProcessedTableManager get productAliasesRefs {
    final manager = $$ProductAliasesTableTableManager(
      $_db,
      $_db.productAliases,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_productAliasesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$LabelsTable, List<LabelRow>> _labelsRefsTable(
    _$AppDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.labels,
    aliasName: 'products__id__labels__product_id',
  );

  $$LabelsTableProcessedTableManager get labelsRefs {
    final manager = $$LabelsTableTableManager(
      $_db,
      $_db.labels,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_labelsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$BillItemsTable, List<BillItemRow>>
  _billItemsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.billItems,
    aliasName: 'products__id__bill_items__product_id',
  );

  $$BillItemsTableProcessedTableManager get billItemsRefs {
    final manager = $$BillItemsTableTableManager(
      $_db,
      $_db.billItems,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_billItemsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$StockMovementsTable, List<StockMovementRow>>
  _stockMovementsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.stockMovements,
    aliasName: 'products__id__stock_movements__product_id',
  );

  $$StockMovementsTableProcessedTableManager get stockMovementsRefs {
    final manager = $$StockMovementsTableTableManager(
      $_db,
      $_db.stockMovements,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_stockMovementsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PurchaseEntriesTable, List<PurchaseEntryRow>>
  _purchaseEntriesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.purchaseEntries,
    aliasName: 'products__id__purchase_entries__product_id',
  );

  $$PurchaseEntriesTableProcessedTableManager get purchaseEntriesRefs {
    final manager = $$PurchaseEntriesTableTableManager(
      $_db,
      $_db.purchaseEntries,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _purchaseEntriesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PriceTierRulesTable, List<PriceTierRuleRow>>
  _priceTierRulesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.priceTierRules,
    aliasName: 'products__id__price_tier_rules__product_id',
  );

  $$PriceTierRulesTableProcessedTableManager get priceTierRulesRefs {
    final manager = $$PriceTierRulesTableTableManager(
      $_db,
      $_db.priceTierRules,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_priceTierRulesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $PromoSchemeComponentsTable,
    List<PromoSchemeComponentRow>
  >
  _promoSchemeComponentsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.promoSchemeComponents,
        aliasName: 'products__id__promo_scheme_components__product_id',
      );

  $$PromoSchemeComponentsTableProcessedTableManager
  get promoSchemeComponentsRefs {
    final manager = $$PromoSchemeComponentsTableTableManager(
      $_db,
      $_db.promoSchemeComponents,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _promoSchemeComponentsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$SalesReturnItemsTable, List<SalesReturnItemRow>>
  _salesReturnItemsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.salesReturnItems,
    aliasName: 'products__id__sales_return_items__product_id',
  );

  $$SalesReturnItemsTableProcessedTableManager get salesReturnItemsRefs {
    final manager = $$SalesReturnItemsTableTableManager(
      $_db,
      $_db.salesReturnItems,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _salesReturnItemsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$StockWriteoffsTable, List<StockWriteoffRow>>
  _stockWriteoffsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.stockWriteoffs,
    aliasName: 'products__id__stock_writeoffs__product_id',
  );

  $$StockWriteoffsTableProcessedTableManager get stockWriteoffsRefs {
    final manager = $$StockWriteoffsTableTableManager(
      $_db,
      $_db.stockWriteoffs,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_stockWriteoffsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PriceHistoryTable, List<PriceHistoryRow>>
  _priceHistoryRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.priceHistory,
    aliasName: 'products__id__price_history__product_id',
  );

  $$PriceHistoryTableProcessedTableManager get priceHistoryRefs {
    final manager = $$PriceHistoryTableTableManager(
      $_db,
      $_db.priceHistory,
    ).filter((f) => f.productId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_priceHistoryRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ProductsTableFilterComposer
    extends Composer<_$AppDatabase, $ProductsTable> {
  $$ProductsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localName => $composableBuilder(
    column: $table.localName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get unit => $composableBuilder(
    column: $table.unit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pricePaise => $composableBuilder(
    column: $table.pricePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get costPaise => $composableBuilder(
    column: $table.costPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get barcode => $composableBuilder(
    column: $table.barcode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get stockQty => $composableBuilder(
    column: $table.stockQty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lowStockQty => $composableBuilder(
    column: $table.lowStockQty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get imagePath => $composableBuilder(
    column: $table.imagePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> productAliasesRefs(
    Expression<bool> Function($$ProductAliasesTableFilterComposer f) f,
  ) {
    final $$ProductAliasesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.productAliases,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductAliasesTableFilterComposer(
            $db: $db,
            $table: $db.productAliases,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> labelsRefs(
    Expression<bool> Function($$LabelsTableFilterComposer f) f,
  ) {
    final $$LabelsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.labels,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LabelsTableFilterComposer(
            $db: $db,
            $table: $db.labels,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> billItemsRefs(
    Expression<bool> Function($$BillItemsTableFilterComposer f) f,
  ) {
    final $$BillItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.billItems,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillItemsTableFilterComposer(
            $db: $db,
            $table: $db.billItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> stockMovementsRefs(
    Expression<bool> Function($$StockMovementsTableFilterComposer f) f,
  ) {
    final $$StockMovementsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockMovements,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockMovementsTableFilterComposer(
            $db: $db,
            $table: $db.stockMovements,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> purchaseEntriesRefs(
    Expression<bool> Function($$PurchaseEntriesTableFilterComposer f) f,
  ) {
    final $$PurchaseEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.purchaseEntries,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PurchaseEntriesTableFilterComposer(
            $db: $db,
            $table: $db.purchaseEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> priceTierRulesRefs(
    Expression<bool> Function($$PriceTierRulesTableFilterComposer f) f,
  ) {
    final $$PriceTierRulesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.priceTierRules,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceTierRulesTableFilterComposer(
            $db: $db,
            $table: $db.priceTierRules,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> promoSchemeComponentsRefs(
    Expression<bool> Function($$PromoSchemeComponentsTableFilterComposer f) f,
  ) {
    final $$PromoSchemeComponentsTableFilterComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.promoSchemeComponents,
          getReferencedColumn: (t) => t.productId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$PromoSchemeComponentsTableFilterComposer(
                $db: $db,
                $table: $db.promoSchemeComponents,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<bool> salesReturnItemsRefs(
    Expression<bool> Function($$SalesReturnItemsTableFilterComposer f) f,
  ) {
    final $$SalesReturnItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturnItems,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnItemsTableFilterComposer(
            $db: $db,
            $table: $db.salesReturnItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> stockWriteoffsRefs(
    Expression<bool> Function($$StockWriteoffsTableFilterComposer f) f,
  ) {
    final $$StockWriteoffsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockWriteoffs,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockWriteoffsTableFilterComposer(
            $db: $db,
            $table: $db.stockWriteoffs,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> priceHistoryRefs(
    Expression<bool> Function($$PriceHistoryTableFilterComposer f) f,
  ) {
    final $$PriceHistoryTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.priceHistory,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceHistoryTableFilterComposer(
            $db: $db,
            $table: $db.priceHistory,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ProductsTableOrderingComposer
    extends Composer<_$AppDatabase, $ProductsTable> {
  $$ProductsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localName => $composableBuilder(
    column: $table.localName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get unit => $composableBuilder(
    column: $table.unit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pricePaise => $composableBuilder(
    column: $table.pricePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get costPaise => $composableBuilder(
    column: $table.costPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get barcode => $composableBuilder(
    column: $table.barcode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get stockQty => $composableBuilder(
    column: $table.stockQty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lowStockQty => $composableBuilder(
    column: $table.lowStockQty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get imagePath => $composableBuilder(
    column: $table.imagePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProductsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProductsTable> {
  $$ProductsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get localName =>
      $composableBuilder(column: $table.localName, builder: (column) => column);

  GeneratedColumn<String> get unit =>
      $composableBuilder(column: $table.unit, builder: (column) => column);

  GeneratedColumn<int> get pricePaise => $composableBuilder(
    column: $table.pricePaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get costPaise =>
      $composableBuilder(column: $table.costPaise, builder: (column) => column);

  GeneratedColumn<String> get barcode =>
      $composableBuilder(column: $table.barcode, builder: (column) => column);

  GeneratedColumn<int> get stockQty =>
      $composableBuilder(column: $table.stockQty, builder: (column) => column);

  GeneratedColumn<int> get lowStockQty => $composableBuilder(
    column: $table.lowStockQty,
    builder: (column) => column,
  );

  GeneratedColumn<String> get imagePath =>
      $composableBuilder(column: $table.imagePath, builder: (column) => column);

  GeneratedColumn<bool> get active =>
      $composableBuilder(column: $table.active, builder: (column) => column);

  Expression<T> productAliasesRefs<T extends Object>(
    Expression<T> Function($$ProductAliasesTableAnnotationComposer a) f,
  ) {
    final $$ProductAliasesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.productAliases,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductAliasesTableAnnotationComposer(
            $db: $db,
            $table: $db.productAliases,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> labelsRefs<T extends Object>(
    Expression<T> Function($$LabelsTableAnnotationComposer a) f,
  ) {
    final $$LabelsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.labels,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LabelsTableAnnotationComposer(
            $db: $db,
            $table: $db.labels,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> billItemsRefs<T extends Object>(
    Expression<T> Function($$BillItemsTableAnnotationComposer a) f,
  ) {
    final $$BillItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.billItems,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.billItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> stockMovementsRefs<T extends Object>(
    Expression<T> Function($$StockMovementsTableAnnotationComposer a) f,
  ) {
    final $$StockMovementsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockMovements,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockMovementsTableAnnotationComposer(
            $db: $db,
            $table: $db.stockMovements,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> purchaseEntriesRefs<T extends Object>(
    Expression<T> Function($$PurchaseEntriesTableAnnotationComposer a) f,
  ) {
    final $$PurchaseEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.purchaseEntries,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PurchaseEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.purchaseEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> priceTierRulesRefs<T extends Object>(
    Expression<T> Function($$PriceTierRulesTableAnnotationComposer a) f,
  ) {
    final $$PriceTierRulesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.priceTierRules,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceTierRulesTableAnnotationComposer(
            $db: $db,
            $table: $db.priceTierRules,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> promoSchemeComponentsRefs<T extends Object>(
    Expression<T> Function($$PromoSchemeComponentsTableAnnotationComposer a) f,
  ) {
    final $$PromoSchemeComponentsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.promoSchemeComponents,
          getReferencedColumn: (t) => t.productId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$PromoSchemeComponentsTableAnnotationComposer(
                $db: $db,
                $table: $db.promoSchemeComponents,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> salesReturnItemsRefs<T extends Object>(
    Expression<T> Function($$SalesReturnItemsTableAnnotationComposer a) f,
  ) {
    final $$SalesReturnItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturnItems,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.salesReturnItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> stockWriteoffsRefs<T extends Object>(
    Expression<T> Function($$StockWriteoffsTableAnnotationComposer a) f,
  ) {
    final $$StockWriteoffsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockWriteoffs,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockWriteoffsTableAnnotationComposer(
            $db: $db,
            $table: $db.stockWriteoffs,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> priceHistoryRefs<T extends Object>(
    Expression<T> Function($$PriceHistoryTableAnnotationComposer a) f,
  ) {
    final $$PriceHistoryTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.priceHistory,
      getReferencedColumn: (t) => t.productId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceHistoryTableAnnotationComposer(
            $db: $db,
            $table: $db.priceHistory,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ProductsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProductsTable,
          ProductRow,
          $$ProductsTableFilterComposer,
          $$ProductsTableOrderingComposer,
          $$ProductsTableAnnotationComposer,
          $$ProductsTableCreateCompanionBuilder,
          $$ProductsTableUpdateCompanionBuilder,
          (ProductRow, $$ProductsTableReferences),
          ProductRow,
          PrefetchHooks Function({
            bool productAliasesRefs,
            bool labelsRefs,
            bool billItemsRefs,
            bool stockMovementsRefs,
            bool purchaseEntriesRefs,
            bool priceTierRulesRefs,
            bool promoSchemeComponentsRefs,
            bool salesReturnItemsRefs,
            bool stockWriteoffsRefs,
            bool priceHistoryRefs,
          })
        > {
  $$ProductsTableTableManager(_$AppDatabase db, $ProductsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProductsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProductsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProductsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> localName = const Value.absent(),
                Value<String> unit = const Value.absent(),
                Value<int> pricePaise = const Value.absent(),
                Value<int?> costPaise = const Value.absent(),
                Value<String?> barcode = const Value.absent(),
                Value<int> stockQty = const Value.absent(),
                Value<int> lowStockQty = const Value.absent(),
                Value<String?> imagePath = const Value.absent(),
                Value<bool> active = const Value.absent(),
              }) => ProductsCompanion(
                id: id,
                name: name,
                localName: localName,
                unit: unit,
                pricePaise: pricePaise,
                costPaise: costPaise,
                barcode: barcode,
                stockQty: stockQty,
                lowStockQty: lowStockQty,
                imagePath: imagePath,
                active: active,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<String?> localName = const Value.absent(),
                required String unit,
                required int pricePaise,
                Value<int?> costPaise = const Value.absent(),
                Value<String?> barcode = const Value.absent(),
                Value<int> stockQty = const Value.absent(),
                Value<int> lowStockQty = const Value.absent(),
                Value<String?> imagePath = const Value.absent(),
                Value<bool> active = const Value.absent(),
              }) => ProductsCompanion.insert(
                id: id,
                name: name,
                localName: localName,
                unit: unit,
                pricePaise: pricePaise,
                costPaise: costPaise,
                barcode: barcode,
                stockQty: stockQty,
                lowStockQty: lowStockQty,
                imagePath: imagePath,
                active: active,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProductsTable, ProductRow>(table),
                  $$ProductsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                productAliasesRefs = false,
                labelsRefs = false,
                billItemsRefs = false,
                stockMovementsRefs = false,
                purchaseEntriesRefs = false,
                priceTierRulesRefs = false,
                promoSchemeComponentsRefs = false,
                salesReturnItemsRefs = false,
                stockWriteoffsRefs = false,
                priceHistoryRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (productAliasesRefs) db.productAliases,
                    if (labelsRefs) db.labels,
                    if (billItemsRefs) db.billItems,
                    if (stockMovementsRefs) db.stockMovements,
                    if (purchaseEntriesRefs) db.purchaseEntries,
                    if (priceTierRulesRefs) db.priceTierRules,
                    if (promoSchemeComponentsRefs) db.promoSchemeComponents,
                    if (salesReturnItemsRefs) db.salesReturnItems,
                    if (stockWriteoffsRefs) db.stockWriteoffs,
                    if (priceHistoryRefs) db.priceHistory,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (productAliasesRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          ProductAliasRow,
                          $ProductAliasesTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._productAliasesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).productAliasesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                      if (labelsRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          LabelRow,
                          $LabelsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._labelsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).labelsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                      if (billItemsRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          BillItemRow,
                          $BillItemsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._billItemsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).billItemsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                      if (stockMovementsRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          StockMovementRow,
                          $StockMovementsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._stockMovementsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).stockMovementsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                      if (purchaseEntriesRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          PurchaseEntryRow,
                          $PurchaseEntriesTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._purchaseEntriesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).purchaseEntriesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                      if (priceTierRulesRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          PriceTierRuleRow,
                          $PriceTierRulesTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._priceTierRulesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).priceTierRulesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                      if (promoSchemeComponentsRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          PromoSchemeComponentRow,
                          $PromoSchemeComponentsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._promoSchemeComponentsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).promoSchemeComponentsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                      if (salesReturnItemsRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          SalesReturnItemRow,
                          $SalesReturnItemsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._salesReturnItemsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).salesReturnItemsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                      if (stockWriteoffsRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          StockWriteoffRow,
                          $StockWriteoffsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._stockWriteoffsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).stockWriteoffsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                      if (priceHistoryRefs)
                        await $_getPrefetchedDataByColumns<
                          ProductRow,
                          $ProductsTable,
                          PriceHistoryRow,
                          $PriceHistoryTable
                        >(
                          currentTable: table,
                          referencedTable: $$ProductsTableReferences
                              ._priceHistoryRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ProductsTableReferences(
                                db,
                                table,
                                p0,
                              ).priceHistoryRefs,
                          currentColumn: 'id',
                          referencedColumn: 'product_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$ProductsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProductsTable,
      ProductRow,
      $$ProductsTableFilterComposer,
      $$ProductsTableOrderingComposer,
      $$ProductsTableAnnotationComposer,
      $$ProductsTableCreateCompanionBuilder,
      $$ProductsTableUpdateCompanionBuilder,
      (ProductRow, $$ProductsTableReferences),
      ProductRow,
      PrefetchHooks Function({
        bool productAliasesRefs,
        bool labelsRefs,
        bool billItemsRefs,
        bool stockMovementsRefs,
        bool purchaseEntriesRefs,
        bool priceTierRulesRefs,
        bool promoSchemeComponentsRefs,
        bool salesReturnItemsRefs,
        bool stockWriteoffsRefs,
        bool priceHistoryRefs,
      })
    >;
typedef $$ProductAliasesTableCreateCompanionBuilder =
    ProductAliasesCompanion Function({
      Value<int> id,
      required int productId,
      required String alias,
      required String language,
    });
typedef $$ProductAliasesTableUpdateCompanionBuilder =
    ProductAliasesCompanion Function({
      Value<int> id,
      Value<int> productId,
      Value<String> alias,
      Value<String> language,
    });

final class $$ProductAliasesTableReferences
    extends
        BaseReferences<_$AppDatabase, $ProductAliasesTable, ProductAliasRow> {
  $$ProductAliasesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ProductsTable _productIdTable(_$AppDatabase db) =>
      db.products.createAlias('product_aliases__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ProductAliasesTableFilterComposer
    extends Composer<_$AppDatabase, $ProductAliasesTable> {
  $$ProductAliasesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get alias => $composableBuilder(
    column: $table.alias,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get language => $composableBuilder(
    column: $table.language,
    builder: (column) => ColumnFilters(column),
  );

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ProductAliasesTableOrderingComposer
    extends Composer<_$AppDatabase, $ProductAliasesTable> {
  $$ProductAliasesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get alias => $composableBuilder(
    column: $table.alias,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get language => $composableBuilder(
    column: $table.language,
    builder: (column) => ColumnOrderings(column),
  );

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ProductAliasesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProductAliasesTable> {
  $$ProductAliasesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get alias =>
      $composableBuilder(column: $table.alias, builder: (column) => column);

  GeneratedColumn<String> get language =>
      $composableBuilder(column: $table.language, builder: (column) => column);

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ProductAliasesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProductAliasesTable,
          ProductAliasRow,
          $$ProductAliasesTableFilterComposer,
          $$ProductAliasesTableOrderingComposer,
          $$ProductAliasesTableAnnotationComposer,
          $$ProductAliasesTableCreateCompanionBuilder,
          $$ProductAliasesTableUpdateCompanionBuilder,
          (ProductAliasRow, $$ProductAliasesTableReferences),
          ProductAliasRow,
          PrefetchHooks Function({bool productId})
        > {
  $$ProductAliasesTableTableManager(
    _$AppDatabase db,
    $ProductAliasesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProductAliasesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProductAliasesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProductAliasesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<String> alias = const Value.absent(),
                Value<String> language = const Value.absent(),
              }) => ProductAliasesCompanion(
                id: id,
                productId: productId,
                alias: alias,
                language: language,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int productId,
                required String alias,
                required String language,
              }) => ProductAliasesCompanion.insert(
                id: id,
                productId: productId,
                alias: alias,
                language: language,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProductAliasesTable, ProductAliasRow>(table),
                  $$ProductAliasesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({productId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (productId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.productId,
                        referencedTable: $$ProductAliasesTableReferences
                            ._productIdTable(db),
                        referencedColumn: $$ProductAliasesTableReferences
                            ._productIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ProductAliasesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProductAliasesTable,
      ProductAliasRow,
      $$ProductAliasesTableFilterComposer,
      $$ProductAliasesTableOrderingComposer,
      $$ProductAliasesTableAnnotationComposer,
      $$ProductAliasesTableCreateCompanionBuilder,
      $$ProductAliasesTableUpdateCompanionBuilder,
      (ProductAliasRow, $$ProductAliasesTableReferences),
      ProductAliasRow,
      PrefetchHooks Function({bool productId})
    >;
typedef $$CustomersTableCreateCompanionBuilder = CustomersCompanion Function({
  Value<int> id,
  required String name,
  Value<String?> phone,
  Value<int?> creditLimitPaise,
  Value<bool> isPinned,
});
typedef $$CustomersTableUpdateCompanionBuilder = CustomersCompanion Function({
  Value<int> id,
  Value<String> name,
  Value<String?> phone,
  Value<int?> creditLimitPaise,
  Value<bool> isPinned,
});

final class $$CustomersTableReferences
    extends BaseReferences<_$AppDatabase, $CustomersTable, CustomerRow> {
  $$CustomersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$BillsTable, List<BillRow>> _billsRefsTable(
    _$AppDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.bills,
    aliasName: 'customers__id__bills__customer_id',
  );

  $$BillsTableProcessedTableManager get billsRefs {
    final manager = $$BillsTableTableManager(
      $_db,
      $_db.bills,
    ).filter((f) => f.customerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_billsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PaymentsTable, List<PaymentRow>>
  _paymentsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.payments,
    aliasName: 'customers__id__payments__customer_id',
  );

  $$PaymentsTableProcessedTableManager get paymentsRefs {
    final manager = $$PaymentsTableTableManager(
      $_db,
      $_db.payments,
    ).filter((f) => f.customerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_paymentsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$KhataEntriesTable, List<KhataEntryRow>>
  _khataEntriesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.khataEntries,
    aliasName: 'customers__id__khata_entries__customer_id',
  );

  $$KhataEntriesTableProcessedTableManager get khataEntriesRefs {
    final manager = $$KhataEntriesTableTableManager(
      $_db,
      $_db.khataEntries,
    ).filter((f) => f.customerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_khataEntriesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $CustomerPriceListsTable,
    List<CustomerPriceListRow>
  >
  _customerPriceListsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.customerPriceLists,
        aliasName: 'customers__id__customer_price_lists__customer_id',
      );

  $$CustomerPriceListsTableProcessedTableManager get customerPriceListsRefs {
    final manager = $$CustomerPriceListsTableTableManager(
      $_db,
      $_db.customerPriceLists,
    ).filter((f) => f.customerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _customerPriceListsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$SalesReturnsTable, List<SalesReturnRow>>
  _salesReturnsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.salesReturns,
    aliasName: 'customers__id__sales_returns__customer_id',
  );

  $$SalesReturnsTableProcessedTableManager get salesReturnsRefs {
    final manager = $$SalesReturnsTableTableManager(
      $_db,
      $_db.salesReturns,
    ).filter((f) => f.customerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_salesReturnsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$CustomersTableFilterComposer
    extends Composer<_$AppDatabase, $CustomersTable> {
  $$CustomersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get creditLimitPaise => $composableBuilder(
    column: $table.creditLimitPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> billsRefs(
    Expression<bool> Function($$BillsTableFilterComposer f) f,
  ) {
    final $$BillsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.customerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableFilterComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> paymentsRefs(
    Expression<bool> Function($$PaymentsTableFilterComposer f) f,
  ) {
    final $$PaymentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.payments,
      getReferencedColumn: (t) => t.customerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PaymentsTableFilterComposer(
            $db: $db,
            $table: $db.payments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> khataEntriesRefs(
    Expression<bool> Function($$KhataEntriesTableFilterComposer f) f,
  ) {
    final $$KhataEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.khataEntries,
      getReferencedColumn: (t) => t.customerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$KhataEntriesTableFilterComposer(
            $db: $db,
            $table: $db.khataEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> customerPriceListsRefs(
    Expression<bool> Function($$CustomerPriceListsTableFilterComposer f) f,
  ) {
    final $$CustomerPriceListsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.customerPriceLists,
      getReferencedColumn: (t) => t.customerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomerPriceListsTableFilterComposer(
            $db: $db,
            $table: $db.customerPriceLists,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> salesReturnsRefs(
    Expression<bool> Function($$SalesReturnsTableFilterComposer f) f,
  ) {
    final $$SalesReturnsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturns,
      getReferencedColumn: (t) => t.customerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnsTableFilterComposer(
            $db: $db,
            $table: $db.salesReturns,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$CustomersTableOrderingComposer
    extends Composer<_$AppDatabase, $CustomersTable> {
  $$CustomersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get creditLimitPaise => $composableBuilder(
    column: $table.creditLimitPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CustomersTableAnnotationComposer
    extends Composer<_$AppDatabase, $CustomersTable> {
  $$CustomersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get phone =>
      $composableBuilder(column: $table.phone, builder: (column) => column);

  GeneratedColumn<int> get creditLimitPaise => $composableBuilder(
    column: $table.creditLimitPaise,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isPinned =>
      $composableBuilder(column: $table.isPinned, builder: (column) => column);

  Expression<T> billsRefs<T extends Object>(
    Expression<T> Function($$BillsTableAnnotationComposer a) f,
  ) {
    final $$BillsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.customerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableAnnotationComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> paymentsRefs<T extends Object>(
    Expression<T> Function($$PaymentsTableAnnotationComposer a) f,
  ) {
    final $$PaymentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.payments,
      getReferencedColumn: (t) => t.customerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PaymentsTableAnnotationComposer(
            $db: $db,
            $table: $db.payments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> khataEntriesRefs<T extends Object>(
    Expression<T> Function($$KhataEntriesTableAnnotationComposer a) f,
  ) {
    final $$KhataEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.khataEntries,
      getReferencedColumn: (t) => t.customerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$KhataEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.khataEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> customerPriceListsRefs<T extends Object>(
    Expression<T> Function($$CustomerPriceListsTableAnnotationComposer a) f,
  ) {
    final $$CustomerPriceListsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.customerPriceLists,
          getReferencedColumn: (t) => t.customerId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CustomerPriceListsTableAnnotationComposer(
                $db: $db,
                $table: $db.customerPriceLists,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> salesReturnsRefs<T extends Object>(
    Expression<T> Function($$SalesReturnsTableAnnotationComposer a) f,
  ) {
    final $$SalesReturnsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturns,
      getReferencedColumn: (t) => t.customerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnsTableAnnotationComposer(
            $db: $db,
            $table: $db.salesReturns,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$CustomersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CustomersTable,
          CustomerRow,
          $$CustomersTableFilterComposer,
          $$CustomersTableOrderingComposer,
          $$CustomersTableAnnotationComposer,
          $$CustomersTableCreateCompanionBuilder,
          $$CustomersTableUpdateCompanionBuilder,
          (CustomerRow, $$CustomersTableReferences),
          CustomerRow,
          PrefetchHooks Function({
            bool billsRefs,
            bool paymentsRefs,
            bool khataEntriesRefs,
            bool customerPriceListsRefs,
            bool salesReturnsRefs,
          })
        > {
  $$CustomersTableTableManager(_$AppDatabase db, $CustomersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CustomersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CustomersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CustomersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> phone = const Value.absent(),
                Value<int?> creditLimitPaise = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
              }) => CustomersCompanion(
                id: id,
                name: name,
                phone: phone,
                creditLimitPaise: creditLimitPaise,
                isPinned: isPinned,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<String?> phone = const Value.absent(),
                Value<int?> creditLimitPaise = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
              }) => CustomersCompanion.insert(
                id: id,
                name: name,
                phone: phone,
                creditLimitPaise: creditLimitPaise,
                isPinned: isPinned,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CustomersTable, CustomerRow>(table),
                  $$CustomersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                billsRefs = false,
                paymentsRefs = false,
                khataEntriesRefs = false,
                customerPriceListsRefs = false,
                salesReturnsRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (billsRefs) db.bills,
                    if (paymentsRefs) db.payments,
                    if (khataEntriesRefs) db.khataEntries,
                    if (customerPriceListsRefs) db.customerPriceLists,
                    if (salesReturnsRefs) db.salesReturns,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (billsRefs)
                        await $_getPrefetchedDataByColumns<
                          CustomerRow,
                          $CustomersTable,
                          BillRow,
                          $BillsTable
                        >(
                          currentTable: table,
                          referencedTable: $$CustomersTableReferences
                              ._billsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$CustomersTableReferences(
                                db,
                                table,
                                p0,
                              ).billsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'customer_id',
                          typedResults: items,
                        ),
                      if (paymentsRefs)
                        await $_getPrefetchedDataByColumns<
                          CustomerRow,
                          $CustomersTable,
                          PaymentRow,
                          $PaymentsTable
                        >(
                          currentTable: table,
                          referencedTable: $$CustomersTableReferences
                              ._paymentsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$CustomersTableReferences(
                                db,
                                table,
                                p0,
                              ).paymentsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'customer_id',
                          typedResults: items,
                        ),
                      if (khataEntriesRefs)
                        await $_getPrefetchedDataByColumns<
                          CustomerRow,
                          $CustomersTable,
                          KhataEntryRow,
                          $KhataEntriesTable
                        >(
                          currentTable: table,
                          referencedTable: $$CustomersTableReferences
                              ._khataEntriesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$CustomersTableReferences(
                                db,
                                table,
                                p0,
                              ).khataEntriesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'customer_id',
                          typedResults: items,
                        ),
                      if (customerPriceListsRefs)
                        await $_getPrefetchedDataByColumns<
                          CustomerRow,
                          $CustomersTable,
                          CustomerPriceListRow,
                          $CustomerPriceListsTable
                        >(
                          currentTable: table,
                          referencedTable: $$CustomersTableReferences
                              ._customerPriceListsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$CustomersTableReferences(
                                db,
                                table,
                                p0,
                              ).customerPriceListsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'customer_id',
                          typedResults: items,
                        ),
                      if (salesReturnsRefs)
                        await $_getPrefetchedDataByColumns<
                          CustomerRow,
                          $CustomersTable,
                          SalesReturnRow,
                          $SalesReturnsTable
                        >(
                          currentTable: table,
                          referencedTable: $$CustomersTableReferences
                              ._salesReturnsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$CustomersTableReferences(
                                db,
                                table,
                                p0,
                              ).salesReturnsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'customer_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$CustomersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CustomersTable,
      CustomerRow,
      $$CustomersTableFilterComposer,
      $$CustomersTableOrderingComposer,
      $$CustomersTableAnnotationComposer,
      $$CustomersTableCreateCompanionBuilder,
      $$CustomersTableUpdateCompanionBuilder,
      (CustomerRow, $$CustomersTableReferences),
      CustomerRow,
      PrefetchHooks Function({
        bool billsRefs,
        bool paymentsRefs,
        bool khataEntriesRefs,
        bool customerPriceListsRefs,
        bool salesReturnsRefs,
      })
    >;
typedef $$BillsTableCreateCompanionBuilder = BillsCompanion Function({
  Value<int> id,
  required String billNo,
  required String createdAt,
  Value<int?> customerId,
  required int subtotalPaise,
  Value<int> discountPaise,
  Value<int> miscChargesPaise,
  Value<String?> miscChargeLabel,
  Value<int> roundOffPaise,
  required int totalPaise,
  Value<String> status,
});
typedef $$BillsTableUpdateCompanionBuilder = BillsCompanion Function({
  Value<int> id,
  Value<String> billNo,
  Value<String> createdAt,
  Value<int?> customerId,
  Value<int> subtotalPaise,
  Value<int> discountPaise,
  Value<int> miscChargesPaise,
  Value<String?> miscChargeLabel,
  Value<int> roundOffPaise,
  Value<int> totalPaise,
  Value<String> status,
});

final class $$BillsTableReferences
    extends BaseReferences<_$AppDatabase, $BillsTable, BillRow> {
  $$BillsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $CustomersTable _customerIdTable(_$AppDatabase db) =>
      db.customers.createAlias('bills__customer_id__customers__id');

  $$CustomersTableProcessedTableManager? get customerId {
    final $_column = $_itemColumn<int>('customer_id');
    if ($_column == null) return null;
    final manager = $$CustomersTableTableManager(
      $_db,
      $_db.customers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_customerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$LabelsTable, List<LabelRow>> _labelsRefsTable(
    _$AppDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.labels,
    aliasName: 'bills__id__labels__sold_bill_id',
  );

  $$LabelsTableProcessedTableManager get labelsRefs {
    final manager = $$LabelsTableTableManager(
      $_db,
      $_db.labels,
    ).filter((f) => f.soldBillId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_labelsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$BillItemsTable, List<BillItemRow>>
  _billItemsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.billItems,
    aliasName: 'bills__id__bill_items__bill_id',
  );

  $$BillItemsTableProcessedTableManager get billItemsRefs {
    final manager = $$BillItemsTableTableManager(
      $_db,
      $_db.billItems,
    ).filter((f) => f.billId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_billItemsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PaymentsTable, List<PaymentRow>>
  _paymentsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.payments,
    aliasName: 'bills__id__payments__bill_id',
  );

  $$PaymentsTableProcessedTableManager get paymentsRefs {
    final manager = $$PaymentsTableTableManager(
      $_db,
      $_db.payments,
    ).filter((f) => f.billId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_paymentsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$KhataEntriesTable, List<KhataEntryRow>>
  _khataEntriesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.khataEntries,
    aliasName: 'bills__id__khata_entries__bill_id',
  );

  $$KhataEntriesTableProcessedTableManager get khataEntriesRefs {
    final manager = $$KhataEntriesTableTableManager(
      $_db,
      $_db.khataEntries,
    ).filter((f) => f.billId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_khataEntriesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$StockMovementsTable, List<StockMovementRow>>
  _stockMovementsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.stockMovements,
    aliasName: 'bills__id__stock_movements__bill_id',
  );

  $$StockMovementsTableProcessedTableManager get stockMovementsRefs {
    final manager = $$StockMovementsTableTableManager(
      $_db,
      $_db.stockMovements,
    ).filter((f) => f.billId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_stockMovementsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$SalesReturnsTable, List<SalesReturnRow>>
  _salesReturnsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.salesReturns,
    aliasName: 'bills__id__sales_returns__original_bill_id',
  );

  $$SalesReturnsTableProcessedTableManager get salesReturnsRefs {
    final manager = $$SalesReturnsTableTableManager(
      $_db,
      $_db.salesReturns,
    ).filter((f) => f.originalBillId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_salesReturnsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$BillsTableFilterComposer extends Composer<_$AppDatabase, $BillsTable> {
  $$BillsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get billNo => $composableBuilder(
    column: $table.billNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get subtotalPaise => $composableBuilder(
    column: $table.subtotalPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get discountPaise => $composableBuilder(
    column: $table.discountPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get miscChargesPaise => $composableBuilder(
    column: $table.miscChargesPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get miscChargeLabel => $composableBuilder(
    column: $table.miscChargeLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get roundOffPaise => $composableBuilder(
    column: $table.roundOffPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalPaise => $composableBuilder(
    column: $table.totalPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  $$CustomersTableFilterComposer get customerId {
    final $$CustomersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableFilterComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> labelsRefs(
    Expression<bool> Function($$LabelsTableFilterComposer f) f,
  ) {
    final $$LabelsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.labels,
      getReferencedColumn: (t) => t.soldBillId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LabelsTableFilterComposer(
            $db: $db,
            $table: $db.labels,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> billItemsRefs(
    Expression<bool> Function($$BillItemsTableFilterComposer f) f,
  ) {
    final $$BillItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.billItems,
      getReferencedColumn: (t) => t.billId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillItemsTableFilterComposer(
            $db: $db,
            $table: $db.billItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> paymentsRefs(
    Expression<bool> Function($$PaymentsTableFilterComposer f) f,
  ) {
    final $$PaymentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.payments,
      getReferencedColumn: (t) => t.billId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PaymentsTableFilterComposer(
            $db: $db,
            $table: $db.payments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> khataEntriesRefs(
    Expression<bool> Function($$KhataEntriesTableFilterComposer f) f,
  ) {
    final $$KhataEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.khataEntries,
      getReferencedColumn: (t) => t.billId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$KhataEntriesTableFilterComposer(
            $db: $db,
            $table: $db.khataEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> stockMovementsRefs(
    Expression<bool> Function($$StockMovementsTableFilterComposer f) f,
  ) {
    final $$StockMovementsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockMovements,
      getReferencedColumn: (t) => t.billId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockMovementsTableFilterComposer(
            $db: $db,
            $table: $db.stockMovements,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> salesReturnsRefs(
    Expression<bool> Function($$SalesReturnsTableFilterComposer f) f,
  ) {
    final $$SalesReturnsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturns,
      getReferencedColumn: (t) => t.originalBillId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnsTableFilterComposer(
            $db: $db,
            $table: $db.salesReturns,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$BillsTableOrderingComposer
    extends Composer<_$AppDatabase, $BillsTable> {
  $$BillsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get billNo => $composableBuilder(
    column: $table.billNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get subtotalPaise => $composableBuilder(
    column: $table.subtotalPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get discountPaise => $composableBuilder(
    column: $table.discountPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get miscChargesPaise => $composableBuilder(
    column: $table.miscChargesPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get miscChargeLabel => $composableBuilder(
    column: $table.miscChargeLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get roundOffPaise => $composableBuilder(
    column: $table.roundOffPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalPaise => $composableBuilder(
    column: $table.totalPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  $$CustomersTableOrderingComposer get customerId {
    final $$CustomersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableOrderingComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BillsTableAnnotationComposer
    extends Composer<_$AppDatabase, $BillsTable> {
  $$BillsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get billNo =>
      $composableBuilder(column: $table.billNo, builder: (column) => column);

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get subtotalPaise => $composableBuilder(
    column: $table.subtotalPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get discountPaise => $composableBuilder(
    column: $table.discountPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get miscChargesPaise => $composableBuilder(
    column: $table.miscChargesPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get miscChargeLabel => $composableBuilder(
    column: $table.miscChargeLabel,
    builder: (column) => column,
  );

  GeneratedColumn<int> get roundOffPaise => $composableBuilder(
    column: $table.roundOffPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get totalPaise => $composableBuilder(
    column: $table.totalPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  $$CustomersTableAnnotationComposer get customerId {
    final $$CustomersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableAnnotationComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> labelsRefs<T extends Object>(
    Expression<T> Function($$LabelsTableAnnotationComposer a) f,
  ) {
    final $$LabelsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.labels,
      getReferencedColumn: (t) => t.soldBillId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LabelsTableAnnotationComposer(
            $db: $db,
            $table: $db.labels,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> billItemsRefs<T extends Object>(
    Expression<T> Function($$BillItemsTableAnnotationComposer a) f,
  ) {
    final $$BillItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.billItems,
      getReferencedColumn: (t) => t.billId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.billItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> paymentsRefs<T extends Object>(
    Expression<T> Function($$PaymentsTableAnnotationComposer a) f,
  ) {
    final $$PaymentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.payments,
      getReferencedColumn: (t) => t.billId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PaymentsTableAnnotationComposer(
            $db: $db,
            $table: $db.payments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> khataEntriesRefs<T extends Object>(
    Expression<T> Function($$KhataEntriesTableAnnotationComposer a) f,
  ) {
    final $$KhataEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.khataEntries,
      getReferencedColumn: (t) => t.billId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$KhataEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.khataEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> stockMovementsRefs<T extends Object>(
    Expression<T> Function($$StockMovementsTableAnnotationComposer a) f,
  ) {
    final $$StockMovementsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockMovements,
      getReferencedColumn: (t) => t.billId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockMovementsTableAnnotationComposer(
            $db: $db,
            $table: $db.stockMovements,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> salesReturnsRefs<T extends Object>(
    Expression<T> Function($$SalesReturnsTableAnnotationComposer a) f,
  ) {
    final $$SalesReturnsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturns,
      getReferencedColumn: (t) => t.originalBillId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnsTableAnnotationComposer(
            $db: $db,
            $table: $db.salesReturns,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$BillsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $BillsTable,
          BillRow,
          $$BillsTableFilterComposer,
          $$BillsTableOrderingComposer,
          $$BillsTableAnnotationComposer,
          $$BillsTableCreateCompanionBuilder,
          $$BillsTableUpdateCompanionBuilder,
          (BillRow, $$BillsTableReferences),
          BillRow,
          PrefetchHooks Function({
            bool customerId,
            bool labelsRefs,
            bool billItemsRefs,
            bool paymentsRefs,
            bool khataEntriesRefs,
            bool stockMovementsRefs,
            bool salesReturnsRefs,
          })
        > {
  $$BillsTableTableManager(_$AppDatabase db, $BillsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BillsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BillsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BillsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> billNo = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
                Value<int?> customerId = const Value.absent(),
                Value<int> subtotalPaise = const Value.absent(),
                Value<int> discountPaise = const Value.absent(),
                Value<int> miscChargesPaise = const Value.absent(),
                Value<String?> miscChargeLabel = const Value.absent(),
                Value<int> roundOffPaise = const Value.absent(),
                Value<int> totalPaise = const Value.absent(),
                Value<String> status = const Value.absent(),
              }) => BillsCompanion(
                id: id,
                billNo: billNo,
                createdAt: createdAt,
                customerId: customerId,
                subtotalPaise: subtotalPaise,
                discountPaise: discountPaise,
                miscChargesPaise: miscChargesPaise,
                miscChargeLabel: miscChargeLabel,
                roundOffPaise: roundOffPaise,
                totalPaise: totalPaise,
                status: status,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String billNo,
                required String createdAt,
                Value<int?> customerId = const Value.absent(),
                required int subtotalPaise,
                Value<int> discountPaise = const Value.absent(),
                Value<int> miscChargesPaise = const Value.absent(),
                Value<String?> miscChargeLabel = const Value.absent(),
                Value<int> roundOffPaise = const Value.absent(),
                required int totalPaise,
                Value<String> status = const Value.absent(),
              }) => BillsCompanion.insert(
                id: id,
                billNo: billNo,
                createdAt: createdAt,
                customerId: customerId,
                subtotalPaise: subtotalPaise,
                discountPaise: discountPaise,
                miscChargesPaise: miscChargesPaise,
                miscChargeLabel: miscChargeLabel,
                roundOffPaise: roundOffPaise,
                totalPaise: totalPaise,
                status: status,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BillsTable, BillRow>(table),
                  $$BillsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                customerId = false,
                labelsRefs = false,
                billItemsRefs = false,
                paymentsRefs = false,
                khataEntriesRefs = false,
                stockMovementsRefs = false,
                salesReturnsRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (labelsRefs) db.labels,
                    if (billItemsRefs) db.billItems,
                    if (paymentsRefs) db.payments,
                    if (khataEntriesRefs) db.khataEntries,
                    if (stockMovementsRefs) db.stockMovements,
                    if (salesReturnsRefs) db.salesReturns,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (customerId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.customerId,
                            referencedTable: $$BillsTableReferences
                                ._customerIdTable(db),
                            referencedColumn: $$BillsTableReferences
                                ._customerIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (labelsRefs)
                        await $_getPrefetchedDataByColumns<
                          BillRow,
                          $BillsTable,
                          LabelRow,
                          $LabelsTable
                        >(
                          currentTable: table,
                          referencedTable: $$BillsTableReferences
                              ._labelsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$BillsTableReferences(db, table, p0).labelsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'sold_bill_id',
                          typedResults: items,
                        ),
                      if (billItemsRefs)
                        await $_getPrefetchedDataByColumns<
                          BillRow,
                          $BillsTable,
                          BillItemRow,
                          $BillItemsTable
                        >(
                          currentTable: table,
                          referencedTable: $$BillsTableReferences
                              ._billItemsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$BillsTableReferences(
                                db,
                                table,
                                p0,
                              ).billItemsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'bill_id',
                          typedResults: items,
                        ),
                      if (paymentsRefs)
                        await $_getPrefetchedDataByColumns<
                          BillRow,
                          $BillsTable,
                          PaymentRow,
                          $PaymentsTable
                        >(
                          currentTable: table,
                          referencedTable: $$BillsTableReferences
                              ._paymentsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$BillsTableReferences(
                                db,
                                table,
                                p0,
                              ).paymentsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'bill_id',
                          typedResults: items,
                        ),
                      if (khataEntriesRefs)
                        await $_getPrefetchedDataByColumns<
                          BillRow,
                          $BillsTable,
                          KhataEntryRow,
                          $KhataEntriesTable
                        >(
                          currentTable: table,
                          referencedTable: $$BillsTableReferences
                              ._khataEntriesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$BillsTableReferences(
                                db,
                                table,
                                p0,
                              ).khataEntriesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'bill_id',
                          typedResults: items,
                        ),
                      if (stockMovementsRefs)
                        await $_getPrefetchedDataByColumns<
                          BillRow,
                          $BillsTable,
                          StockMovementRow,
                          $StockMovementsTable
                        >(
                          currentTable: table,
                          referencedTable: $$BillsTableReferences
                              ._stockMovementsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$BillsTableReferences(
                                db,
                                table,
                                p0,
                              ).stockMovementsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'bill_id',
                          typedResults: items,
                        ),
                      if (salesReturnsRefs)
                        await $_getPrefetchedDataByColumns<
                          BillRow,
                          $BillsTable,
                          SalesReturnRow,
                          $SalesReturnsTable
                        >(
                          currentTable: table,
                          referencedTable: $$BillsTableReferences
                              ._salesReturnsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$BillsTableReferences(
                                db,
                                table,
                                p0,
                              ).salesReturnsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'original_bill_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$BillsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $BillsTable,
      BillRow,
      $$BillsTableFilterComposer,
      $$BillsTableOrderingComposer,
      $$BillsTableAnnotationComposer,
      $$BillsTableCreateCompanionBuilder,
      $$BillsTableUpdateCompanionBuilder,
      (BillRow, $$BillsTableReferences),
      BillRow,
      PrefetchHooks Function({
        bool customerId,
        bool labelsRefs,
        bool billItemsRefs,
        bool paymentsRefs,
        bool khataEntriesRefs,
        bool stockMovementsRefs,
        bool salesReturnsRefs,
      })
    >;
typedef $$LabelsTableCreateCompanionBuilder = LabelsCompanion Function({
  Value<int> id,
  required String code,
  required int productId,
  required int qty,
  required int pricePaise,
  required String createdAt,
  Value<int?> soldBillId,
});
typedef $$LabelsTableUpdateCompanionBuilder = LabelsCompanion Function({
  Value<int> id,
  Value<String> code,
  Value<int> productId,
  Value<int> qty,
  Value<int> pricePaise,
  Value<String> createdAt,
  Value<int?> soldBillId,
});

final class $$LabelsTableReferences
    extends BaseReferences<_$AppDatabase, $LabelsTable, LabelRow> {
  $$LabelsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ProductsTable _productIdTable(_$AppDatabase db) =>
      db.products.createAlias('labels__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $BillsTable _soldBillIdTable(_$AppDatabase db) =>
      db.bills.createAlias('labels__sold_bill_id__bills__id');

  $$BillsTableProcessedTableManager? get soldBillId {
    final $_column = $_itemColumn<int>('sold_bill_id');
    if ($_column == null) return null;
    final manager = $$BillsTableTableManager(
      $_db,
      $_db.bills,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_soldBillIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$BillItemsTable, List<BillItemRow>>
  _billItemsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.billItems,
    aliasName: 'labels__id__bill_items__label_id',
  );

  $$BillItemsTableProcessedTableManager get billItemsRefs {
    final manager = $$BillItemsTableTableManager(
      $_db,
      $_db.billItems,
    ).filter((f) => f.labelId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_billItemsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$LabelsTableFilterComposer
    extends Composer<_$AppDatabase, $LabelsTable> {
  $$LabelsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pricePaise => $composableBuilder(
    column: $table.pricePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillsTableFilterComposer get soldBillId {
    final $$BillsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.soldBillId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableFilterComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> billItemsRefs(
    Expression<bool> Function($$BillItemsTableFilterComposer f) f,
  ) {
    final $$BillItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.billItems,
      getReferencedColumn: (t) => t.labelId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillItemsTableFilterComposer(
            $db: $db,
            $table: $db.billItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$LabelsTableOrderingComposer
    extends Composer<_$AppDatabase, $LabelsTable> {
  $$LabelsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pricePaise => $composableBuilder(
    column: $table.pricePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillsTableOrderingComposer get soldBillId {
    final $$BillsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.soldBillId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableOrderingComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$LabelsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LabelsTable> {
  $$LabelsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<int> get qty =>
      $composableBuilder(column: $table.qty, builder: (column) => column);

  GeneratedColumn<int> get pricePaise => $composableBuilder(
    column: $table.pricePaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillsTableAnnotationComposer get soldBillId {
    final $$BillsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.soldBillId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableAnnotationComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> billItemsRefs<T extends Object>(
    Expression<T> Function($$BillItemsTableAnnotationComposer a) f,
  ) {
    final $$BillItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.billItems,
      getReferencedColumn: (t) => t.labelId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.billItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$LabelsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LabelsTable,
          LabelRow,
          $$LabelsTableFilterComposer,
          $$LabelsTableOrderingComposer,
          $$LabelsTableAnnotationComposer,
          $$LabelsTableCreateCompanionBuilder,
          $$LabelsTableUpdateCompanionBuilder,
          (LabelRow, $$LabelsTableReferences),
          LabelRow,
          PrefetchHooks Function({
            bool productId,
            bool soldBillId,
            bool billItemsRefs,
          })
        > {
  $$LabelsTableTableManager(_$AppDatabase db, $LabelsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LabelsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LabelsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LabelsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> code = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<int> qty = const Value.absent(),
                Value<int> pricePaise = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
                Value<int?> soldBillId = const Value.absent(),
              }) => LabelsCompanion(
                id: id,
                code: code,
                productId: productId,
                qty: qty,
                pricePaise: pricePaise,
                createdAt: createdAt,
                soldBillId: soldBillId,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String code,
                required int productId,
                required int qty,
                required int pricePaise,
                required String createdAt,
                Value<int?> soldBillId = const Value.absent(),
              }) => LabelsCompanion.insert(
                id: id,
                code: code,
                productId: productId,
                qty: qty,
                pricePaise: pricePaise,
                createdAt: createdAt,
                soldBillId: soldBillId,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LabelsTable, LabelRow>(table),
                  $$LabelsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({productId = false, soldBillId = false, billItemsRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [if (billItemsRefs) db.billItems],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (productId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.productId,
                            referencedTable: $$LabelsTableReferences
                                ._productIdTable(db),
                            referencedColumn: $$LabelsTableReferences
                                ._productIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (soldBillId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.soldBillId,
                            referencedTable: $$LabelsTableReferences
                                ._soldBillIdTable(db),
                            referencedColumn: $$LabelsTableReferences
                                ._soldBillIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (billItemsRefs)
                        await $_getPrefetchedDataByColumns<
                          LabelRow,
                          $LabelsTable,
                          BillItemRow,
                          $BillItemsTable
                        >(
                          currentTable: table,
                          referencedTable: $$LabelsTableReferences
                              ._billItemsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$LabelsTableReferences(
                                db,
                                table,
                                p0,
                              ).billItemsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'label_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$LabelsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LabelsTable,
      LabelRow,
      $$LabelsTableFilterComposer,
      $$LabelsTableOrderingComposer,
      $$LabelsTableAnnotationComposer,
      $$LabelsTableCreateCompanionBuilder,
      $$LabelsTableUpdateCompanionBuilder,
      (LabelRow, $$LabelsTableReferences),
      LabelRow,
      PrefetchHooks Function({
        bool productId,
        bool soldBillId,
        bool billItemsRefs,
      })
    >;
typedef $$BillItemsTableCreateCompanionBuilder = BillItemsCompanion Function({
  Value<int> id,
  required int billId,
  required int productId,
  Value<int?> labelId,
  required String nameSnapshot,
  required int qty,
  required int unitPricePaise,
  required int lineTotalPaise,
});
typedef $$BillItemsTableUpdateCompanionBuilder = BillItemsCompanion Function({
  Value<int> id,
  Value<int> billId,
  Value<int> productId,
  Value<int?> labelId,
  Value<String> nameSnapshot,
  Value<int> qty,
  Value<int> unitPricePaise,
  Value<int> lineTotalPaise,
});

final class $$BillItemsTableReferences
    extends BaseReferences<_$AppDatabase, $BillItemsTable, BillItemRow> {
  $$BillItemsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $BillsTable _billIdTable(_$AppDatabase db) =>
      db.bills.createAlias('bill_items__bill_id__bills__id');

  $$BillsTableProcessedTableManager get billId {
    final $_column = $_itemColumn<int>('bill_id')!;

    final manager = $$BillsTableTableManager(
      $_db,
      $_db.bills,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_billIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ProductsTable _productIdTable(_$AppDatabase db) =>
      db.products.createAlias('bill_items__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $LabelsTable _labelIdTable(_$AppDatabase db) =>
      db.labels.createAlias('bill_items__label_id__labels__id');

  $$LabelsTableProcessedTableManager? get labelId {
    final $_column = $_itemColumn<int>('label_id');
    if ($_column == null) return null;
    final manager = $$LabelsTableTableManager(
      $_db,
      $_db.labels,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_labelIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$SalesReturnItemsTable, List<SalesReturnItemRow>>
  _salesReturnItemsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.salesReturnItems,
    aliasName: 'bill_items__id__sales_return_items__bill_item_id',
  );

  $$SalesReturnItemsTableProcessedTableManager get salesReturnItemsRefs {
    final manager = $$SalesReturnItemsTableTableManager(
      $_db,
      $_db.salesReturnItems,
    ).filter((f) => f.billItemId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _salesReturnItemsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$BillItemsTableFilterComposer
    extends Composer<_$AppDatabase, $BillItemsTable> {
  $$BillItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameSnapshot => $composableBuilder(
    column: $table.nameSnapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lineTotalPaise => $composableBuilder(
    column: $table.lineTotalPaise,
    builder: (column) => ColumnFilters(column),
  );

  $$BillsTableFilterComposer get billId {
    final $$BillsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableFilterComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$LabelsTableFilterComposer get labelId {
    final $$LabelsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.labelId,
      referencedTable: $db.labels,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LabelsTableFilterComposer(
            $db: $db,
            $table: $db.labels,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> salesReturnItemsRefs(
    Expression<bool> Function($$SalesReturnItemsTableFilterComposer f) f,
  ) {
    final $$SalesReturnItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturnItems,
      getReferencedColumn: (t) => t.billItemId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnItemsTableFilterComposer(
            $db: $db,
            $table: $db.salesReturnItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$BillItemsTableOrderingComposer
    extends Composer<_$AppDatabase, $BillItemsTable> {
  $$BillItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameSnapshot => $composableBuilder(
    column: $table.nameSnapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lineTotalPaise => $composableBuilder(
    column: $table.lineTotalPaise,
    builder: (column) => ColumnOrderings(column),
  );

  $$BillsTableOrderingComposer get billId {
    final $$BillsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableOrderingComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$LabelsTableOrderingComposer get labelId {
    final $$LabelsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.labelId,
      referencedTable: $db.labels,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LabelsTableOrderingComposer(
            $db: $db,
            $table: $db.labels,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BillItemsTableAnnotationComposer
    extends Composer<_$AppDatabase, $BillItemsTable> {
  $$BillItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get nameSnapshot => $composableBuilder(
    column: $table.nameSnapshot,
    builder: (column) => column,
  );

  GeneratedColumn<int> get qty =>
      $composableBuilder(column: $table.qty, builder: (column) => column);

  GeneratedColumn<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lineTotalPaise => $composableBuilder(
    column: $table.lineTotalPaise,
    builder: (column) => column,
  );

  $$BillsTableAnnotationComposer get billId {
    final $$BillsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableAnnotationComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$LabelsTableAnnotationComposer get labelId {
    final $$LabelsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.labelId,
      referencedTable: $db.labels,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LabelsTableAnnotationComposer(
            $db: $db,
            $table: $db.labels,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> salesReturnItemsRefs<T extends Object>(
    Expression<T> Function($$SalesReturnItemsTableAnnotationComposer a) f,
  ) {
    final $$SalesReturnItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturnItems,
      getReferencedColumn: (t) => t.billItemId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.salesReturnItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$BillItemsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $BillItemsTable,
          BillItemRow,
          $$BillItemsTableFilterComposer,
          $$BillItemsTableOrderingComposer,
          $$BillItemsTableAnnotationComposer,
          $$BillItemsTableCreateCompanionBuilder,
          $$BillItemsTableUpdateCompanionBuilder,
          (BillItemRow, $$BillItemsTableReferences),
          BillItemRow,
          PrefetchHooks Function({
            bool billId,
            bool productId,
            bool labelId,
            bool salesReturnItemsRefs,
          })
        > {
  $$BillItemsTableTableManager(_$AppDatabase db, $BillItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BillItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BillItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BillItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> billId = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<int?> labelId = const Value.absent(),
                Value<String> nameSnapshot = const Value.absent(),
                Value<int> qty = const Value.absent(),
                Value<int> unitPricePaise = const Value.absent(),
                Value<int> lineTotalPaise = const Value.absent(),
              }) => BillItemsCompanion(
                id: id,
                billId: billId,
                productId: productId,
                labelId: labelId,
                nameSnapshot: nameSnapshot,
                qty: qty,
                unitPricePaise: unitPricePaise,
                lineTotalPaise: lineTotalPaise,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int billId,
                required int productId,
                Value<int?> labelId = const Value.absent(),
                required String nameSnapshot,
                required int qty,
                required int unitPricePaise,
                required int lineTotalPaise,
              }) => BillItemsCompanion.insert(
                id: id,
                billId: billId,
                productId: productId,
                labelId: labelId,
                nameSnapshot: nameSnapshot,
                qty: qty,
                unitPricePaise: unitPricePaise,
                lineTotalPaise: lineTotalPaise,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BillItemsTable, BillItemRow>(table),
                  $$BillItemsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                billId = false,
                productId = false,
                labelId = false,
                salesReturnItemsRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (salesReturnItemsRefs) db.salesReturnItems,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (billId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.billId,
                            referencedTable: $$BillItemsTableReferences
                                ._billIdTable(db),
                            referencedColumn: $$BillItemsTableReferences
                                ._billIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (productId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.productId,
                            referencedTable: $$BillItemsTableReferences
                                ._productIdTable(db),
                            referencedColumn: $$BillItemsTableReferences
                                ._productIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (labelId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.labelId,
                            referencedTable: $$BillItemsTableReferences
                                ._labelIdTable(db),
                            referencedColumn: $$BillItemsTableReferences
                                ._labelIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (salesReturnItemsRefs)
                        await $_getPrefetchedDataByColumns<
                          BillItemRow,
                          $BillItemsTable,
                          SalesReturnItemRow,
                          $SalesReturnItemsTable
                        >(
                          currentTable: table,
                          referencedTable: $$BillItemsTableReferences
                              ._salesReturnItemsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$BillItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).salesReturnItemsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'bill_item_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$BillItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $BillItemsTable,
      BillItemRow,
      $$BillItemsTableFilterComposer,
      $$BillItemsTableOrderingComposer,
      $$BillItemsTableAnnotationComposer,
      $$BillItemsTableCreateCompanionBuilder,
      $$BillItemsTableUpdateCompanionBuilder,
      (BillItemRow, $$BillItemsTableReferences),
      BillItemRow,
      PrefetchHooks Function({
        bool billId,
        bool productId,
        bool labelId,
        bool salesReturnItemsRefs,
      })
    >;
typedef $$PaymentsTableCreateCompanionBuilder = PaymentsCompanion Function({
  Value<int> id,
  Value<int?> billId,
  Value<int?> customerId,
  required String method,
  required int amountPaise,
  required String paidAt,
});
typedef $$PaymentsTableUpdateCompanionBuilder = PaymentsCompanion Function({
  Value<int> id,
  Value<int?> billId,
  Value<int?> customerId,
  Value<String> method,
  Value<int> amountPaise,
  Value<String> paidAt,
});

final class $$PaymentsTableReferences
    extends BaseReferences<_$AppDatabase, $PaymentsTable, PaymentRow> {
  $$PaymentsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $BillsTable _billIdTable(_$AppDatabase db) =>
      db.bills.createAlias('payments__bill_id__bills__id');

  $$BillsTableProcessedTableManager? get billId {
    final $_column = $_itemColumn<int>('bill_id');
    if ($_column == null) return null;
    final manager = $$BillsTableTableManager(
      $_db,
      $_db.bills,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_billIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $CustomersTable _customerIdTable(_$AppDatabase db) =>
      db.customers.createAlias('payments__customer_id__customers__id');

  $$CustomersTableProcessedTableManager? get customerId {
    final $_column = $_itemColumn<int>('customer_id');
    if ($_column == null) return null;
    final manager = $$CustomersTableTableManager(
      $_db,
      $_db.customers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_customerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$KhataEntriesTable, List<KhataEntryRow>>
  _khataEntriesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.khataEntries,
    aliasName: 'payments__id__khata_entries__payment_id',
  );

  $$KhataEntriesTableProcessedTableManager get khataEntriesRefs {
    final manager = $$KhataEntriesTableTableManager(
      $_db,
      $_db.khataEntries,
    ).filter((f) => f.paymentId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_khataEntriesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$PaymentsTableFilterComposer
    extends Composer<_$AppDatabase, $PaymentsTable> {
  $$PaymentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountPaise => $composableBuilder(
    column: $table.amountPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get paidAt => $composableBuilder(
    column: $table.paidAt,
    builder: (column) => ColumnFilters(column),
  );

  $$BillsTableFilterComposer get billId {
    final $$BillsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableFilterComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CustomersTableFilterComposer get customerId {
    final $$CustomersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableFilterComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> khataEntriesRefs(
    Expression<bool> Function($$KhataEntriesTableFilterComposer f) f,
  ) {
    final $$KhataEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.khataEntries,
      getReferencedColumn: (t) => t.paymentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$KhataEntriesTableFilterComposer(
            $db: $db,
            $table: $db.khataEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PaymentsTableOrderingComposer
    extends Composer<_$AppDatabase, $PaymentsTable> {
  $$PaymentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountPaise => $composableBuilder(
    column: $table.amountPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get paidAt => $composableBuilder(
    column: $table.paidAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$BillsTableOrderingComposer get billId {
    final $$BillsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableOrderingComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CustomersTableOrderingComposer get customerId {
    final $$CustomersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableOrderingComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PaymentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PaymentsTable> {
  $$PaymentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get method =>
      $composableBuilder(column: $table.method, builder: (column) => column);

  GeneratedColumn<int> get amountPaise => $composableBuilder(
    column: $table.amountPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get paidAt =>
      $composableBuilder(column: $table.paidAt, builder: (column) => column);

  $$BillsTableAnnotationComposer get billId {
    final $$BillsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableAnnotationComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CustomersTableAnnotationComposer get customerId {
    final $$CustomersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableAnnotationComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> khataEntriesRefs<T extends Object>(
    Expression<T> Function($$KhataEntriesTableAnnotationComposer a) f,
  ) {
    final $$KhataEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.khataEntries,
      getReferencedColumn: (t) => t.paymentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$KhataEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.khataEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PaymentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PaymentsTable,
          PaymentRow,
          $$PaymentsTableFilterComposer,
          $$PaymentsTableOrderingComposer,
          $$PaymentsTableAnnotationComposer,
          $$PaymentsTableCreateCompanionBuilder,
          $$PaymentsTableUpdateCompanionBuilder,
          (PaymentRow, $$PaymentsTableReferences),
          PaymentRow,
          PrefetchHooks Function({
            bool billId,
            bool customerId,
            bool khataEntriesRefs,
          })
        > {
  $$PaymentsTableTableManager(_$AppDatabase db, $PaymentsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PaymentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PaymentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PaymentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> billId = const Value.absent(),
                Value<int?> customerId = const Value.absent(),
                Value<String> method = const Value.absent(),
                Value<int> amountPaise = const Value.absent(),
                Value<String> paidAt = const Value.absent(),
              }) => PaymentsCompanion(
                id: id,
                billId: billId,
                customerId: customerId,
                method: method,
                amountPaise: amountPaise,
                paidAt: paidAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> billId = const Value.absent(),
                Value<int?> customerId = const Value.absent(),
                required String method,
                required int amountPaise,
                required String paidAt,
              }) => PaymentsCompanion.insert(
                id: id,
                billId: billId,
                customerId: customerId,
                method: method,
                amountPaise: amountPaise,
                paidAt: paidAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PaymentsTable, PaymentRow>(table),
                  $$PaymentsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({billId = false, customerId = false, khataEntriesRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (khataEntriesRefs) db.khataEntries,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (billId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.billId,
                            referencedTable: $$PaymentsTableReferences
                                ._billIdTable(db),
                            referencedColumn: $$PaymentsTableReferences
                                ._billIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (customerId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.customerId,
                            referencedTable: $$PaymentsTableReferences
                                ._customerIdTable(db),
                            referencedColumn: $$PaymentsTableReferences
                                ._customerIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (khataEntriesRefs)
                        await $_getPrefetchedDataByColumns<
                          PaymentRow,
                          $PaymentsTable,
                          KhataEntryRow,
                          $KhataEntriesTable
                        >(
                          currentTable: table,
                          referencedTable: $$PaymentsTableReferences
                              ._khataEntriesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$PaymentsTableReferences(
                                db,
                                table,
                                p0,
                              ).khataEntriesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'payment_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$PaymentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PaymentsTable,
      PaymentRow,
      $$PaymentsTableFilterComposer,
      $$PaymentsTableOrderingComposer,
      $$PaymentsTableAnnotationComposer,
      $$PaymentsTableCreateCompanionBuilder,
      $$PaymentsTableUpdateCompanionBuilder,
      (PaymentRow, $$PaymentsTableReferences),
      PaymentRow,
      PrefetchHooks Function({
        bool billId,
        bool customerId,
        bool khataEntriesRefs,
      })
    >;
typedef $$KhataEntriesTableCreateCompanionBuilder =
    KhataEntriesCompanion Function({
      Value<int> id,
      required int customerId,
      Value<int?> billId,
      Value<int?> paymentId,
      required int amountPaise,
      required String createdAt,
      Value<String?> note,
    });
typedef $$KhataEntriesTableUpdateCompanionBuilder =
    KhataEntriesCompanion Function({
      Value<int> id,
      Value<int> customerId,
      Value<int?> billId,
      Value<int?> paymentId,
      Value<int> amountPaise,
      Value<String> createdAt,
      Value<String?> note,
    });

final class $$KhataEntriesTableReferences
    extends BaseReferences<_$AppDatabase, $KhataEntriesTable, KhataEntryRow> {
  $$KhataEntriesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $CustomersTable _customerIdTable(_$AppDatabase db) =>
      db.customers.createAlias('khata_entries__customer_id__customers__id');

  $$CustomersTableProcessedTableManager get customerId {
    final $_column = $_itemColumn<int>('customer_id')!;

    final manager = $$CustomersTableTableManager(
      $_db,
      $_db.customers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_customerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $BillsTable _billIdTable(_$AppDatabase db) =>
      db.bills.createAlias('khata_entries__bill_id__bills__id');

  $$BillsTableProcessedTableManager? get billId {
    final $_column = $_itemColumn<int>('bill_id');
    if ($_column == null) return null;
    final manager = $$BillsTableTableManager(
      $_db,
      $_db.bills,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_billIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $PaymentsTable _paymentIdTable(_$AppDatabase db) =>
      db.payments.createAlias('khata_entries__payment_id__payments__id');

  $$PaymentsTableProcessedTableManager? get paymentId {
    final $_column = $_itemColumn<int>('payment_id');
    if ($_column == null) return null;
    final manager = $$PaymentsTableTableManager(
      $_db,
      $_db.payments,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_paymentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$KhataEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $KhataEntriesTable> {
  $$KhataEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountPaise => $composableBuilder(
    column: $table.amountPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  $$CustomersTableFilterComposer get customerId {
    final $$CustomersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableFilterComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillsTableFilterComposer get billId {
    final $$BillsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableFilterComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$PaymentsTableFilterComposer get paymentId {
    final $$PaymentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.paymentId,
      referencedTable: $db.payments,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PaymentsTableFilterComposer(
            $db: $db,
            $table: $db.payments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$KhataEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $KhataEntriesTable> {
  $$KhataEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountPaise => $composableBuilder(
    column: $table.amountPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  $$CustomersTableOrderingComposer get customerId {
    final $$CustomersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableOrderingComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillsTableOrderingComposer get billId {
    final $$BillsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableOrderingComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$PaymentsTableOrderingComposer get paymentId {
    final $$PaymentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.paymentId,
      referencedTable: $db.payments,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PaymentsTableOrderingComposer(
            $db: $db,
            $table: $db.payments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$KhataEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $KhataEntriesTable> {
  $$KhataEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get amountPaise => $composableBuilder(
    column: $table.amountPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  $$CustomersTableAnnotationComposer get customerId {
    final $$CustomersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableAnnotationComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillsTableAnnotationComposer get billId {
    final $$BillsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableAnnotationComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$PaymentsTableAnnotationComposer get paymentId {
    final $$PaymentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.paymentId,
      referencedTable: $db.payments,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PaymentsTableAnnotationComposer(
            $db: $db,
            $table: $db.payments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$KhataEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $KhataEntriesTable,
          KhataEntryRow,
          $$KhataEntriesTableFilterComposer,
          $$KhataEntriesTableOrderingComposer,
          $$KhataEntriesTableAnnotationComposer,
          $$KhataEntriesTableCreateCompanionBuilder,
          $$KhataEntriesTableUpdateCompanionBuilder,
          (KhataEntryRow, $$KhataEntriesTableReferences),
          KhataEntryRow,
          PrefetchHooks Function({bool customerId, bool billId, bool paymentId})
        > {
  $$KhataEntriesTableTableManager(_$AppDatabase db, $KhataEntriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$KhataEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$KhataEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$KhataEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> customerId = const Value.absent(),
                Value<int?> billId = const Value.absent(),
                Value<int?> paymentId = const Value.absent(),
                Value<int> amountPaise = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
                Value<String?> note = const Value.absent(),
              }) => KhataEntriesCompanion(
                id: id,
                customerId: customerId,
                billId: billId,
                paymentId: paymentId,
                amountPaise: amountPaise,
                createdAt: createdAt,
                note: note,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int customerId,
                Value<int?> billId = const Value.absent(),
                Value<int?> paymentId = const Value.absent(),
                required int amountPaise,
                required String createdAt,
                Value<String?> note = const Value.absent(),
              }) => KhataEntriesCompanion.insert(
                id: id,
                customerId: customerId,
                billId: billId,
                paymentId: paymentId,
                amountPaise: amountPaise,
                createdAt: createdAt,
                note: note,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$KhataEntriesTable, KhataEntryRow>(table),
                  $$KhataEntriesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({customerId = false, billId = false, paymentId = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (customerId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.customerId,
                            referencedTable: $$KhataEntriesTableReferences
                                ._customerIdTable(db),
                            referencedColumn: $$KhataEntriesTableReferences
                                ._customerIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (billId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.billId,
                            referencedTable: $$KhataEntriesTableReferences
                                ._billIdTable(db),
                            referencedColumn: $$KhataEntriesTableReferences
                                ._billIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (paymentId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.paymentId,
                            referencedTable: $$KhataEntriesTableReferences
                                ._paymentIdTable(db),
                            referencedColumn: $$KhataEntriesTableReferences
                                ._paymentIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$KhataEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $KhataEntriesTable,
      KhataEntryRow,
      $$KhataEntriesTableFilterComposer,
      $$KhataEntriesTableOrderingComposer,
      $$KhataEntriesTableAnnotationComposer,
      $$KhataEntriesTableCreateCompanionBuilder,
      $$KhataEntriesTableUpdateCompanionBuilder,
      (KhataEntryRow, $$KhataEntriesTableReferences),
      KhataEntryRow,
      PrefetchHooks Function({bool customerId, bool billId, bool paymentId})
    >;
typedef $$StockMovementsTableCreateCompanionBuilder =
    StockMovementsCompanion Function({
      Value<int> id,
      required int productId,
      required int qtyChange,
      required String reason,
      Value<int?> billId,
      required String createdAt,
    });
typedef $$StockMovementsTableUpdateCompanionBuilder =
    StockMovementsCompanion Function({
      Value<int> id,
      Value<int> productId,
      Value<int> qtyChange,
      Value<String> reason,
      Value<int?> billId,
      Value<String> createdAt,
    });

final class $$StockMovementsTableReferences
    extends
        BaseReferences<_$AppDatabase, $StockMovementsTable, StockMovementRow> {
  $$StockMovementsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ProductsTable _productIdTable(_$AppDatabase db) =>
      db.products.createAlias('stock_movements__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $BillsTable _billIdTable(_$AppDatabase db) =>
      db.bills.createAlias('stock_movements__bill_id__bills__id');

  $$BillsTableProcessedTableManager? get billId {
    final $_column = $_itemColumn<int>('bill_id');
    if ($_column == null) return null;
    final manager = $$BillsTableTableManager(
      $_db,
      $_db.bills,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_billIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$StockMovementsTableFilterComposer
    extends Composer<_$AppDatabase, $StockMovementsTable> {
  $$StockMovementsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get qtyChange => $composableBuilder(
    column: $table.qtyChange,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillsTableFilterComposer get billId {
    final $$BillsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableFilterComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$StockMovementsTableOrderingComposer
    extends Composer<_$AppDatabase, $StockMovementsTable> {
  $$StockMovementsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get qtyChange => $composableBuilder(
    column: $table.qtyChange,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillsTableOrderingComposer get billId {
    final $$BillsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableOrderingComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$StockMovementsTableAnnotationComposer
    extends Composer<_$AppDatabase, $StockMovementsTable> {
  $$StockMovementsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get qtyChange =>
      $composableBuilder(column: $table.qtyChange, builder: (column) => column);

  GeneratedColumn<String> get reason =>
      $composableBuilder(column: $table.reason, builder: (column) => column);

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillsTableAnnotationComposer get billId {
    final $$BillsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableAnnotationComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$StockMovementsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $StockMovementsTable,
          StockMovementRow,
          $$StockMovementsTableFilterComposer,
          $$StockMovementsTableOrderingComposer,
          $$StockMovementsTableAnnotationComposer,
          $$StockMovementsTableCreateCompanionBuilder,
          $$StockMovementsTableUpdateCompanionBuilder,
          (StockMovementRow, $$StockMovementsTableReferences),
          StockMovementRow,
          PrefetchHooks Function({bool productId, bool billId})
        > {
  $$StockMovementsTableTableManager(
    _$AppDatabase db,
    $StockMovementsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StockMovementsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StockMovementsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StockMovementsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<int> qtyChange = const Value.absent(),
                Value<String> reason = const Value.absent(),
                Value<int?> billId = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
              }) => StockMovementsCompanion(
                id: id,
                productId: productId,
                qtyChange: qtyChange,
                reason: reason,
                billId: billId,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int productId,
                required int qtyChange,
                required String reason,
                Value<int?> billId = const Value.absent(),
                required String createdAt,
              }) => StockMovementsCompanion.insert(
                id: id,
                productId: productId,
                qtyChange: qtyChange,
                reason: reason,
                billId: billId,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StockMovementsTable, StockMovementRow>(table),
                  $$StockMovementsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({productId = false, billId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (productId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.productId,
                        referencedTable: $$StockMovementsTableReferences
                            ._productIdTable(db),
                        referencedColumn: $$StockMovementsTableReferences
                            ._productIdTable(db)
                            .id,
                      ) as T;
                    }
                    if (billId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.billId,
                        referencedTable: $$StockMovementsTableReferences
                            ._billIdTable(db),
                        referencedColumn: $$StockMovementsTableReferences
                            ._billIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$StockMovementsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $StockMovementsTable,
      StockMovementRow,
      $$StockMovementsTableFilterComposer,
      $$StockMovementsTableOrderingComposer,
      $$StockMovementsTableAnnotationComposer,
      $$StockMovementsTableCreateCompanionBuilder,
      $$StockMovementsTableUpdateCompanionBuilder,
      (StockMovementRow, $$StockMovementsTableReferences),
      StockMovementRow,
      PrefetchHooks Function({bool productId, bool billId})
    >;
typedef $$DayClosingsTableCreateCompanionBuilder =
    DayClosingsCompanion Function({
      Value<int> id,
      required String businessDate,
      required int openingCashPaise,
      Value<int> cashOutPaise,
      required int expectedCashPaise,
      required int countedCashPaise,
      Value<String?> note,
    });
typedef $$DayClosingsTableUpdateCompanionBuilder =
    DayClosingsCompanion Function({
      Value<int> id,
      Value<String> businessDate,
      Value<int> openingCashPaise,
      Value<int> cashOutPaise,
      Value<int> expectedCashPaise,
      Value<int> countedCashPaise,
      Value<String?> note,
    });

class $$DayClosingsTableFilterComposer
    extends Composer<_$AppDatabase, $DayClosingsTable> {
  $$DayClosingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get businessDate => $composableBuilder(
    column: $table.businessDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get openingCashPaise => $composableBuilder(
    column: $table.openingCashPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cashOutPaise => $composableBuilder(
    column: $table.cashOutPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get expectedCashPaise => $composableBuilder(
    column: $table.expectedCashPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get countedCashPaise => $composableBuilder(
    column: $table.countedCashPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DayClosingsTableOrderingComposer
    extends Composer<_$AppDatabase, $DayClosingsTable> {
  $$DayClosingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get businessDate => $composableBuilder(
    column: $table.businessDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get openingCashPaise => $composableBuilder(
    column: $table.openingCashPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cashOutPaise => $composableBuilder(
    column: $table.cashOutPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get expectedCashPaise => $composableBuilder(
    column: $table.expectedCashPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get countedCashPaise => $composableBuilder(
    column: $table.countedCashPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DayClosingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DayClosingsTable> {
  $$DayClosingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get businessDate => $composableBuilder(
    column: $table.businessDate,
    builder: (column) => column,
  );

  GeneratedColumn<int> get openingCashPaise => $composableBuilder(
    column: $table.openingCashPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get cashOutPaise => $composableBuilder(
    column: $table.cashOutPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get expectedCashPaise => $composableBuilder(
    column: $table.expectedCashPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get countedCashPaise => $composableBuilder(
    column: $table.countedCashPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);
}

class $$DayClosingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DayClosingsTable,
          DayClosingRow,
          $$DayClosingsTableFilterComposer,
          $$DayClosingsTableOrderingComposer,
          $$DayClosingsTableAnnotationComposer,
          $$DayClosingsTableCreateCompanionBuilder,
          $$DayClosingsTableUpdateCompanionBuilder,
          (
            DayClosingRow,
            BaseReferences<_$AppDatabase, $DayClosingsTable, DayClosingRow>,
          ),
          DayClosingRow,
          PrefetchHooks Function()
        > {
  $$DayClosingsTableTableManager(_$AppDatabase db, $DayClosingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DayClosingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DayClosingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DayClosingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> businessDate = const Value.absent(),
                Value<int> openingCashPaise = const Value.absent(),
                Value<int> cashOutPaise = const Value.absent(),
                Value<int> expectedCashPaise = const Value.absent(),
                Value<int> countedCashPaise = const Value.absent(),
                Value<String?> note = const Value.absent(),
              }) => DayClosingsCompanion(
                id: id,
                businessDate: businessDate,
                openingCashPaise: openingCashPaise,
                cashOutPaise: cashOutPaise,
                expectedCashPaise: expectedCashPaise,
                countedCashPaise: countedCashPaise,
                note: note,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String businessDate,
                required int openingCashPaise,
                Value<int> cashOutPaise = const Value.absent(),
                required int expectedCashPaise,
                required int countedCashPaise,
                Value<String?> note = const Value.absent(),
              }) => DayClosingsCompanion.insert(
                id: id,
                businessDate: businessDate,
                openingCashPaise: openingCashPaise,
                cashOutPaise: cashOutPaise,
                expectedCashPaise: expectedCashPaise,
                countedCashPaise: countedCashPaise,
                note: note,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DayClosingsTable, DayClosingRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $DayClosingsTable,
                    DayClosingRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DayClosingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DayClosingsTable,
      DayClosingRow,
      $$DayClosingsTableFilterComposer,
      $$DayClosingsTableOrderingComposer,
      $$DayClosingsTableAnnotationComposer,
      $$DayClosingsTableCreateCompanionBuilder,
      $$DayClosingsTableUpdateCompanionBuilder,
      (
        DayClosingRow,
        BaseReferences<_$AppDatabase, $DayClosingsTable, DayClosingRow>,
      ),
      DayClosingRow,
      PrefetchHooks Function()
    >;
typedef $$SuppliersTableCreateCompanionBuilder = SuppliersCompanion Function({
  Value<int> id,
  required String name,
  Value<String?> phone,
  Value<String?> notes,
});
typedef $$SuppliersTableUpdateCompanionBuilder = SuppliersCompanion Function({
  Value<int> id,
  Value<String> name,
  Value<String?> phone,
  Value<String?> notes,
});

final class $$SuppliersTableReferences
    extends BaseReferences<_$AppDatabase, $SuppliersTable, SupplierRow> {
  $$SuppliersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$PurchaseEntriesTable, List<PurchaseEntryRow>>
  _purchaseEntriesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.purchaseEntries,
    aliasName: 'suppliers__id__purchase_entries__supplier_id',
  );

  $$PurchaseEntriesTableProcessedTableManager get purchaseEntriesRefs {
    final manager = $$PurchaseEntriesTableTableManager(
      $_db,
      $_db.purchaseEntries,
    ).filter((f) => f.supplierId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _purchaseEntriesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$StockWriteoffsTable, List<StockWriteoffRow>>
  _stockWriteoffsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.stockWriteoffs,
    aliasName: 'suppliers__id__stock_writeoffs__supplier_id',
  );

  $$StockWriteoffsTableProcessedTableManager get stockWriteoffsRefs {
    final manager = $$StockWriteoffsTableTableManager(
      $_db,
      $_db.stockWriteoffs,
    ).filter((f) => f.supplierId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_stockWriteoffsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$SuppliersTableFilterComposer
    extends Composer<_$AppDatabase, $SuppliersTable> {
  $$SuppliersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> purchaseEntriesRefs(
    Expression<bool> Function($$PurchaseEntriesTableFilterComposer f) f,
  ) {
    final $$PurchaseEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.purchaseEntries,
      getReferencedColumn: (t) => t.supplierId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PurchaseEntriesTableFilterComposer(
            $db: $db,
            $table: $db.purchaseEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> stockWriteoffsRefs(
    Expression<bool> Function($$StockWriteoffsTableFilterComposer f) f,
  ) {
    final $$StockWriteoffsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockWriteoffs,
      getReferencedColumn: (t) => t.supplierId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockWriteoffsTableFilterComposer(
            $db: $db,
            $table: $db.stockWriteoffs,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SuppliersTableOrderingComposer
    extends Composer<_$AppDatabase, $SuppliersTable> {
  $$SuppliersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SuppliersTableAnnotationComposer
    extends Composer<_$AppDatabase, $SuppliersTable> {
  $$SuppliersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get phone =>
      $composableBuilder(column: $table.phone, builder: (column) => column);

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  Expression<T> purchaseEntriesRefs<T extends Object>(
    Expression<T> Function($$PurchaseEntriesTableAnnotationComposer a) f,
  ) {
    final $$PurchaseEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.purchaseEntries,
      getReferencedColumn: (t) => t.supplierId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PurchaseEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.purchaseEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> stockWriteoffsRefs<T extends Object>(
    Expression<T> Function($$StockWriteoffsTableAnnotationComposer a) f,
  ) {
    final $$StockWriteoffsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockWriteoffs,
      getReferencedColumn: (t) => t.supplierId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockWriteoffsTableAnnotationComposer(
            $db: $db,
            $table: $db.stockWriteoffs,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SuppliersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SuppliersTable,
          SupplierRow,
          $$SuppliersTableFilterComposer,
          $$SuppliersTableOrderingComposer,
          $$SuppliersTableAnnotationComposer,
          $$SuppliersTableCreateCompanionBuilder,
          $$SuppliersTableUpdateCompanionBuilder,
          (SupplierRow, $$SuppliersTableReferences),
          SupplierRow,
          PrefetchHooks Function({
            bool purchaseEntriesRefs,
            bool stockWriteoffsRefs,
          })
        > {
  $$SuppliersTableTableManager(_$AppDatabase db, $SuppliersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SuppliersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SuppliersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SuppliersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> phone = const Value.absent(),
                Value<String?> notes = const Value.absent(),
              }) => SuppliersCompanion(
                id: id,
                name: name,
                phone: phone,
                notes: notes,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<String?> phone = const Value.absent(),
                Value<String?> notes = const Value.absent(),
              }) => SuppliersCompanion.insert(
                id: id,
                name: name,
                phone: phone,
                notes: notes,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SuppliersTable, SupplierRow>(table),
                  $$SuppliersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({purchaseEntriesRefs = false, stockWriteoffsRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (purchaseEntriesRefs) db.purchaseEntries,
                    if (stockWriteoffsRefs) db.stockWriteoffs,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (purchaseEntriesRefs)
                        await $_getPrefetchedDataByColumns<
                          SupplierRow,
                          $SuppliersTable,
                          PurchaseEntryRow,
                          $PurchaseEntriesTable
                        >(
                          currentTable: table,
                          referencedTable: $$SuppliersTableReferences
                              ._purchaseEntriesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$SuppliersTableReferences(
                                db,
                                table,
                                p0,
                              ).purchaseEntriesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'supplier_id',
                          typedResults: items,
                        ),
                      if (stockWriteoffsRefs)
                        await $_getPrefetchedDataByColumns<
                          SupplierRow,
                          $SuppliersTable,
                          StockWriteoffRow,
                          $StockWriteoffsTable
                        >(
                          currentTable: table,
                          referencedTable: $$SuppliersTableReferences
                              ._stockWriteoffsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$SuppliersTableReferences(
                                db,
                                table,
                                p0,
                              ).stockWriteoffsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'supplier_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$SuppliersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SuppliersTable,
      SupplierRow,
      $$SuppliersTableFilterComposer,
      $$SuppliersTableOrderingComposer,
      $$SuppliersTableAnnotationComposer,
      $$SuppliersTableCreateCompanionBuilder,
      $$SuppliersTableUpdateCompanionBuilder,
      (SupplierRow, $$SuppliersTableReferences),
      SupplierRow,
      PrefetchHooks Function({
        bool purchaseEntriesRefs,
        bool stockWriteoffsRefs,
      })
    >;
typedef $$PurchaseEntriesTableCreateCompanionBuilder =
    PurchaseEntriesCompanion Function({
      Value<int> id,
      Value<int?> supplierId,
      required int productId,
      required int qty,
      required int costPaise,
      Value<String?> expiryDate,
      required String createdAt,
    });
typedef $$PurchaseEntriesTableUpdateCompanionBuilder =
    PurchaseEntriesCompanion Function({
      Value<int> id,
      Value<int?> supplierId,
      Value<int> productId,
      Value<int> qty,
      Value<int> costPaise,
      Value<String?> expiryDate,
      Value<String> createdAt,
    });

final class $$PurchaseEntriesTableReferences
    extends
        BaseReferences<_$AppDatabase, $PurchaseEntriesTable, PurchaseEntryRow> {
  $$PurchaseEntriesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $SuppliersTable _supplierIdTable(_$AppDatabase db) =>
      db.suppliers.createAlias('purchase_entries__supplier_id__suppliers__id');

  $$SuppliersTableProcessedTableManager? get supplierId {
    final $_column = $_itemColumn<int>('supplier_id');
    if ($_column == null) return null;
    final manager = $$SuppliersTableTableManager(
      $_db,
      $_db.suppliers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_supplierIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ProductsTable _productIdTable(_$AppDatabase db) =>
      db.products.createAlias('purchase_entries__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$StockWriteoffsTable, List<StockWriteoffRow>>
  _stockWriteoffsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.stockWriteoffs,
    aliasName: 'purchase_entries__id__stock_writeoffs__purchase_entry_id',
  );

  $$StockWriteoffsTableProcessedTableManager get stockWriteoffsRefs {
    final manager = $$StockWriteoffsTableTableManager(
      $_db,
      $_db.stockWriteoffs,
    ).filter((f) => f.purchaseEntryId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_stockWriteoffsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$PurchaseEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $PurchaseEntriesTable> {
  $$PurchaseEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get costPaise => $composableBuilder(
    column: $table.costPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get expiryDate => $composableBuilder(
    column: $table.expiryDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$SuppliersTableFilterComposer get supplierId {
    final $$SuppliersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.supplierId,
      referencedTable: $db.suppliers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SuppliersTableFilterComposer(
            $db: $db,
            $table: $db.suppliers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> stockWriteoffsRefs(
    Expression<bool> Function($$StockWriteoffsTableFilterComposer f) f,
  ) {
    final $$StockWriteoffsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockWriteoffs,
      getReferencedColumn: (t) => t.purchaseEntryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockWriteoffsTableFilterComposer(
            $db: $db,
            $table: $db.stockWriteoffs,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PurchaseEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $PurchaseEntriesTable> {
  $$PurchaseEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get costPaise => $composableBuilder(
    column: $table.costPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get expiryDate => $composableBuilder(
    column: $table.expiryDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$SuppliersTableOrderingComposer get supplierId {
    final $$SuppliersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.supplierId,
      referencedTable: $db.suppliers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SuppliersTableOrderingComposer(
            $db: $db,
            $table: $db.suppliers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PurchaseEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PurchaseEntriesTable> {
  $$PurchaseEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get qty =>
      $composableBuilder(column: $table.qty, builder: (column) => column);

  GeneratedColumn<int> get costPaise =>
      $composableBuilder(column: $table.costPaise, builder: (column) => column);

  GeneratedColumn<String> get expiryDate => $composableBuilder(
    column: $table.expiryDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$SuppliersTableAnnotationComposer get supplierId {
    final $$SuppliersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.supplierId,
      referencedTable: $db.suppliers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SuppliersTableAnnotationComposer(
            $db: $db,
            $table: $db.suppliers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> stockWriteoffsRefs<T extends Object>(
    Expression<T> Function($$StockWriteoffsTableAnnotationComposer a) f,
  ) {
    final $$StockWriteoffsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.stockWriteoffs,
      getReferencedColumn: (t) => t.purchaseEntryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StockWriteoffsTableAnnotationComposer(
            $db: $db,
            $table: $db.stockWriteoffs,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PurchaseEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PurchaseEntriesTable,
          PurchaseEntryRow,
          $$PurchaseEntriesTableFilterComposer,
          $$PurchaseEntriesTableOrderingComposer,
          $$PurchaseEntriesTableAnnotationComposer,
          $$PurchaseEntriesTableCreateCompanionBuilder,
          $$PurchaseEntriesTableUpdateCompanionBuilder,
          (PurchaseEntryRow, $$PurchaseEntriesTableReferences),
          PurchaseEntryRow,
          PrefetchHooks Function({
            bool supplierId,
            bool productId,
            bool stockWriteoffsRefs,
          })
        > {
  $$PurchaseEntriesTableTableManager(
    _$AppDatabase db,
    $PurchaseEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PurchaseEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PurchaseEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PurchaseEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> supplierId = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<int> qty = const Value.absent(),
                Value<int> costPaise = const Value.absent(),
                Value<String?> expiryDate = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
              }) => PurchaseEntriesCompanion(
                id: id,
                supplierId: supplierId,
                productId: productId,
                qty: qty,
                costPaise: costPaise,
                expiryDate: expiryDate,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> supplierId = const Value.absent(),
                required int productId,
                required int qty,
                required int costPaise,
                Value<String?> expiryDate = const Value.absent(),
                required String createdAt,
              }) => PurchaseEntriesCompanion.insert(
                id: id,
                supplierId: supplierId,
                productId: productId,
                qty: qty,
                costPaise: costPaise,
                expiryDate: expiryDate,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PurchaseEntriesTable, PurchaseEntryRow>(table),
                  $$PurchaseEntriesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                supplierId = false,
                productId = false,
                stockWriteoffsRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (stockWriteoffsRefs) db.stockWriteoffs,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (supplierId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.supplierId,
                            referencedTable: $$PurchaseEntriesTableReferences
                                ._supplierIdTable(db),
                            referencedColumn: $$PurchaseEntriesTableReferences
                                ._supplierIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (productId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.productId,
                            referencedTable: $$PurchaseEntriesTableReferences
                                ._productIdTable(db),
                            referencedColumn: $$PurchaseEntriesTableReferences
                                ._productIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (stockWriteoffsRefs)
                        await $_getPrefetchedDataByColumns<
                          PurchaseEntryRow,
                          $PurchaseEntriesTable,
                          StockWriteoffRow,
                          $StockWriteoffsTable
                        >(
                          currentTable: table,
                          referencedTable: $$PurchaseEntriesTableReferences
                              ._stockWriteoffsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$PurchaseEntriesTableReferences(
                                db,
                                table,
                                p0,
                              ).stockWriteoffsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'purchase_entry_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$PurchaseEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PurchaseEntriesTable,
      PurchaseEntryRow,
      $$PurchaseEntriesTableFilterComposer,
      $$PurchaseEntriesTableOrderingComposer,
      $$PurchaseEntriesTableAnnotationComposer,
      $$PurchaseEntriesTableCreateCompanionBuilder,
      $$PurchaseEntriesTableUpdateCompanionBuilder,
      (PurchaseEntryRow, $$PurchaseEntriesTableReferences),
      PurchaseEntryRow,
      PrefetchHooks Function({
        bool supplierId,
        bool productId,
        bool stockWriteoffsRefs,
      })
    >;
typedef $$EventLogTableCreateCompanionBuilder = EventLogCompanion Function({
  Value<int> id,
  required String eventId,
  required String entityType,
  required int entityId,
  required String eventType,
  required int hlcPhysicalMs,
  required int hlcLogical,
  required String nodeId,
  required String payloadJson,
  required String createdAt,
});
typedef $$EventLogTableUpdateCompanionBuilder = EventLogCompanion Function({
  Value<int> id,
  Value<String> eventId,
  Value<String> entityType,
  Value<int> entityId,
  Value<String> eventType,
  Value<int> hlcPhysicalMs,
  Value<int> hlcLogical,
  Value<String> nodeId,
  Value<String> payloadJson,
  Value<String> createdAt,
});

class $$EventLogTableFilterComposer
    extends Composer<_$AppDatabase, $EventLogTable> {
  $$EventLogTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get eventType => $composableBuilder(
    column: $table.eventType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get hlcPhysicalMs => $composableBuilder(
    column: $table.hlcPhysicalMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get hlcLogical => $composableBuilder(
    column: $table.hlcLogical,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nodeId => $composableBuilder(
    column: $table.nodeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$EventLogTableOrderingComposer
    extends Composer<_$AppDatabase, $EventLogTable> {
  $$EventLogTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get eventType => $composableBuilder(
    column: $table.eventType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get hlcPhysicalMs => $composableBuilder(
    column: $table.hlcPhysicalMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get hlcLogical => $composableBuilder(
    column: $table.hlcLogical,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nodeId => $composableBuilder(
    column: $table.nodeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$EventLogTableAnnotationComposer
    extends Composer<_$AppDatabase, $EventLogTable> {
  $$EventLogTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get eventId =>
      $composableBuilder(column: $table.eventId, builder: (column) => column);

  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<int> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get eventType =>
      $composableBuilder(column: $table.eventType, builder: (column) => column);

  GeneratedColumn<int> get hlcPhysicalMs => $composableBuilder(
    column: $table.hlcPhysicalMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get hlcLogical => $composableBuilder(
    column: $table.hlcLogical,
    builder: (column) => column,
  );

  GeneratedColumn<String> get nodeId =>
      $composableBuilder(column: $table.nodeId, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$EventLogTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $EventLogTable,
          EventLogRow,
          $$EventLogTableFilterComposer,
          $$EventLogTableOrderingComposer,
          $$EventLogTableAnnotationComposer,
          $$EventLogTableCreateCompanionBuilder,
          $$EventLogTableUpdateCompanionBuilder,
          (
            EventLogRow,
            BaseReferences<_$AppDatabase, $EventLogTable, EventLogRow>,
          ),
          EventLogRow,
          PrefetchHooks Function()
        > {
  $$EventLogTableTableManager(_$AppDatabase db, $EventLogTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$EventLogTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$EventLogTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$EventLogTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> eventId = const Value.absent(),
                Value<String> entityType = const Value.absent(),
                Value<int> entityId = const Value.absent(),
                Value<String> eventType = const Value.absent(),
                Value<int> hlcPhysicalMs = const Value.absent(),
                Value<int> hlcLogical = const Value.absent(),
                Value<String> nodeId = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
              }) => EventLogCompanion(
                id: id,
                eventId: eventId,
                entityType: entityType,
                entityId: entityId,
                eventType: eventType,
                hlcPhysicalMs: hlcPhysicalMs,
                hlcLogical: hlcLogical,
                nodeId: nodeId,
                payloadJson: payloadJson,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String eventId,
                required String entityType,
                required int entityId,
                required String eventType,
                required int hlcPhysicalMs,
                required int hlcLogical,
                required String nodeId,
                required String payloadJson,
                required String createdAt,
              }) => EventLogCompanion.insert(
                id: id,
                eventId: eventId,
                entityType: entityType,
                entityId: entityId,
                eventType: eventType,
                hlcPhysicalMs: hlcPhysicalMs,
                hlcLogical: hlcLogical,
                nodeId: nodeId,
                payloadJson: payloadJson,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$EventLogTable, EventLogRow>(table),
                  BaseReferences<_$AppDatabase, $EventLogTable, EventLogRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$EventLogTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $EventLogTable,
      EventLogRow,
      $$EventLogTableFilterComposer,
      $$EventLogTableOrderingComposer,
      $$EventLogTableAnnotationComposer,
      $$EventLogTableCreateCompanionBuilder,
      $$EventLogTableUpdateCompanionBuilder,
      (EventLogRow, BaseReferences<_$AppDatabase, $EventLogTable, EventLogRow>),
      EventLogRow,
      PrefetchHooks Function()
    >;
typedef $$ActiveCartHeadersTableCreateCompanionBuilder =
    ActiveCartHeadersCompanion Function({
      Value<int> id,
      Value<int> discountPaise,
      Value<int?> selectedCustomerId,
      Value<String?> selectedCustomerName,
      required String updatedAt,
    });
typedef $$ActiveCartHeadersTableUpdateCompanionBuilder =
    ActiveCartHeadersCompanion Function({
      Value<int> id,
      Value<int> discountPaise,
      Value<int?> selectedCustomerId,
      Value<String?> selectedCustomerName,
      Value<String> updatedAt,
    });

class $$ActiveCartHeadersTableFilterComposer
    extends Composer<_$AppDatabase, $ActiveCartHeadersTable> {
  $$ActiveCartHeadersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get discountPaise => $composableBuilder(
    column: $table.discountPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get selectedCustomerId => $composableBuilder(
    column: $table.selectedCustomerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get selectedCustomerName => $composableBuilder(
    column: $table.selectedCustomerName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ActiveCartHeadersTableOrderingComposer
    extends Composer<_$AppDatabase, $ActiveCartHeadersTable> {
  $$ActiveCartHeadersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get discountPaise => $composableBuilder(
    column: $table.discountPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get selectedCustomerId => $composableBuilder(
    column: $table.selectedCustomerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get selectedCustomerName => $composableBuilder(
    column: $table.selectedCustomerName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ActiveCartHeadersTableAnnotationComposer
    extends Composer<_$AppDatabase, $ActiveCartHeadersTable> {
  $$ActiveCartHeadersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get discountPaise => $composableBuilder(
    column: $table.discountPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get selectedCustomerId => $composableBuilder(
    column: $table.selectedCustomerId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get selectedCustomerName => $composableBuilder(
    column: $table.selectedCustomerName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$ActiveCartHeadersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ActiveCartHeadersTable,
          ActiveCartHeaderRow,
          $$ActiveCartHeadersTableFilterComposer,
          $$ActiveCartHeadersTableOrderingComposer,
          $$ActiveCartHeadersTableAnnotationComposer,
          $$ActiveCartHeadersTableCreateCompanionBuilder,
          $$ActiveCartHeadersTableUpdateCompanionBuilder,
          (
            ActiveCartHeaderRow,
            BaseReferences<
              _$AppDatabase,
              $ActiveCartHeadersTable,
              ActiveCartHeaderRow
            >,
          ),
          ActiveCartHeaderRow,
          PrefetchHooks Function()
        > {
  $$ActiveCartHeadersTableTableManager(
    _$AppDatabase db,
    $ActiveCartHeadersTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ActiveCartHeadersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ActiveCartHeadersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ActiveCartHeadersTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> discountPaise = const Value.absent(),
                Value<int?> selectedCustomerId = const Value.absent(),
                Value<String?> selectedCustomerName = const Value.absent(),
                Value<String> updatedAt = const Value.absent(),
              }) => ActiveCartHeadersCompanion(
                id: id,
                discountPaise: discountPaise,
                selectedCustomerId: selectedCustomerId,
                selectedCustomerName: selectedCustomerName,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> discountPaise = const Value.absent(),
                Value<int?> selectedCustomerId = const Value.absent(),
                Value<String?> selectedCustomerName = const Value.absent(),
                required String updatedAt,
              }) => ActiveCartHeadersCompanion.insert(
                id: id,
                discountPaise: discountPaise,
                selectedCustomerId: selectedCustomerId,
                selectedCustomerName: selectedCustomerName,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ActiveCartHeadersTable, ActiveCartHeaderRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $ActiveCartHeadersTable,
                    ActiveCartHeaderRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ActiveCartHeadersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ActiveCartHeadersTable,
      ActiveCartHeaderRow,
      $$ActiveCartHeadersTableFilterComposer,
      $$ActiveCartHeadersTableOrderingComposer,
      $$ActiveCartHeadersTableAnnotationComposer,
      $$ActiveCartHeadersTableCreateCompanionBuilder,
      $$ActiveCartHeadersTableUpdateCompanionBuilder,
      (
        ActiveCartHeaderRow,
        BaseReferences<
          _$AppDatabase,
          $ActiveCartHeadersTable,
          ActiveCartHeaderRow
        >,
      ),
      ActiveCartHeaderRow,
      PrefetchHooks Function()
    >;
typedef $$ActiveCartLinesTableCreateCompanionBuilder =
    ActiveCartLinesCompanion Function({
      Value<int> id,
      required int lineOrder,
      required String lineId,
      required int productId,
      required String nameSnapshot,
      required String unit,
      required int unitPricePaise,
      required int qty,
      Value<int?> labelId,
      Value<bool> isBudgetLocked,
      Value<int?> lockedLineTotalPaise,
      Value<int?> availableStockQty,
    });
typedef $$ActiveCartLinesTableUpdateCompanionBuilder =
    ActiveCartLinesCompanion Function({
      Value<int> id,
      Value<int> lineOrder,
      Value<String> lineId,
      Value<int> productId,
      Value<String> nameSnapshot,
      Value<String> unit,
      Value<int> unitPricePaise,
      Value<int> qty,
      Value<int?> labelId,
      Value<bool> isBudgetLocked,
      Value<int?> lockedLineTotalPaise,
      Value<int?> availableStockQty,
    });

class $$ActiveCartLinesTableFilterComposer
    extends Composer<_$AppDatabase, $ActiveCartLinesTable> {
  $$ActiveCartLinesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lineOrder => $composableBuilder(
    column: $table.lineOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lineId => $composableBuilder(
    column: $table.lineId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameSnapshot => $composableBuilder(
    column: $table.nameSnapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get unit => $composableBuilder(
    column: $table.unit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get labelId => $composableBuilder(
    column: $table.labelId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isBudgetLocked => $composableBuilder(
    column: $table.isBudgetLocked,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lockedLineTotalPaise => $composableBuilder(
    column: $table.lockedLineTotalPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get availableStockQty => $composableBuilder(
    column: $table.availableStockQty,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ActiveCartLinesTableOrderingComposer
    extends Composer<_$AppDatabase, $ActiveCartLinesTable> {
  $$ActiveCartLinesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lineOrder => $composableBuilder(
    column: $table.lineOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lineId => $composableBuilder(
    column: $table.lineId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameSnapshot => $composableBuilder(
    column: $table.nameSnapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get unit => $composableBuilder(
    column: $table.unit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get labelId => $composableBuilder(
    column: $table.labelId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isBudgetLocked => $composableBuilder(
    column: $table.isBudgetLocked,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lockedLineTotalPaise => $composableBuilder(
    column: $table.lockedLineTotalPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get availableStockQty => $composableBuilder(
    column: $table.availableStockQty,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ActiveCartLinesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ActiveCartLinesTable> {
  $$ActiveCartLinesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get lineOrder =>
      $composableBuilder(column: $table.lineOrder, builder: (column) => column);

  GeneratedColumn<String> get lineId =>
      $composableBuilder(column: $table.lineId, builder: (column) => column);

  GeneratedColumn<int> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<String> get nameSnapshot => $composableBuilder(
    column: $table.nameSnapshot,
    builder: (column) => column,
  );

  GeneratedColumn<String> get unit =>
      $composableBuilder(column: $table.unit, builder: (column) => column);

  GeneratedColumn<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get qty =>
      $composableBuilder(column: $table.qty, builder: (column) => column);

  GeneratedColumn<int> get labelId =>
      $composableBuilder(column: $table.labelId, builder: (column) => column);

  GeneratedColumn<bool> get isBudgetLocked => $composableBuilder(
    column: $table.isBudgetLocked,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lockedLineTotalPaise => $composableBuilder(
    column: $table.lockedLineTotalPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get availableStockQty => $composableBuilder(
    column: $table.availableStockQty,
    builder: (column) => column,
  );
}

class $$ActiveCartLinesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ActiveCartLinesTable,
          ActiveCartLineRow,
          $$ActiveCartLinesTableFilterComposer,
          $$ActiveCartLinesTableOrderingComposer,
          $$ActiveCartLinesTableAnnotationComposer,
          $$ActiveCartLinesTableCreateCompanionBuilder,
          $$ActiveCartLinesTableUpdateCompanionBuilder,
          (
            ActiveCartLineRow,
            BaseReferences<
              _$AppDatabase,
              $ActiveCartLinesTable,
              ActiveCartLineRow
            >,
          ),
          ActiveCartLineRow,
          PrefetchHooks Function()
        > {
  $$ActiveCartLinesTableTableManager(
    _$AppDatabase db,
    $ActiveCartLinesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ActiveCartLinesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ActiveCartLinesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ActiveCartLinesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> lineOrder = const Value.absent(),
                Value<String> lineId = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<String> nameSnapshot = const Value.absent(),
                Value<String> unit = const Value.absent(),
                Value<int> unitPricePaise = const Value.absent(),
                Value<int> qty = const Value.absent(),
                Value<int?> labelId = const Value.absent(),
                Value<bool> isBudgetLocked = const Value.absent(),
                Value<int?> lockedLineTotalPaise = const Value.absent(),
                Value<int?> availableStockQty = const Value.absent(),
              }) => ActiveCartLinesCompanion(
                id: id,
                lineOrder: lineOrder,
                lineId: lineId,
                productId: productId,
                nameSnapshot: nameSnapshot,
                unit: unit,
                unitPricePaise: unitPricePaise,
                qty: qty,
                labelId: labelId,
                isBudgetLocked: isBudgetLocked,
                lockedLineTotalPaise: lockedLineTotalPaise,
                availableStockQty: availableStockQty,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int lineOrder,
                required String lineId,
                required int productId,
                required String nameSnapshot,
                required String unit,
                required int unitPricePaise,
                required int qty,
                Value<int?> labelId = const Value.absent(),
                Value<bool> isBudgetLocked = const Value.absent(),
                Value<int?> lockedLineTotalPaise = const Value.absent(),
                Value<int?> availableStockQty = const Value.absent(),
              }) => ActiveCartLinesCompanion.insert(
                id: id,
                lineOrder: lineOrder,
                lineId: lineId,
                productId: productId,
                nameSnapshot: nameSnapshot,
                unit: unit,
                unitPricePaise: unitPricePaise,
                qty: qty,
                labelId: labelId,
                isBudgetLocked: isBudgetLocked,
                lockedLineTotalPaise: lockedLineTotalPaise,
                availableStockQty: availableStockQty,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ActiveCartLinesTable, ActiveCartLineRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $ActiveCartLinesTable,
                    ActiveCartLineRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ActiveCartLinesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ActiveCartLinesTable,
      ActiveCartLineRow,
      $$ActiveCartLinesTableFilterComposer,
      $$ActiveCartLinesTableOrderingComposer,
      $$ActiveCartLinesTableAnnotationComposer,
      $$ActiveCartLinesTableCreateCompanionBuilder,
      $$ActiveCartLinesTableUpdateCompanionBuilder,
      (
        ActiveCartLineRow,
        BaseReferences<_$AppDatabase, $ActiveCartLinesTable, ActiveCartLineRow>,
      ),
      ActiveCartLineRow,
      PrefetchHooks Function()
    >;
typedef $$ParkedCartRecordsTableCreateCompanionBuilder =
    ParkedCartRecordsCompanion Function({
      required String parkedId,
      required String label,
      required String createdAt,
      Value<int> discountPaise,
      Value<int?> customerId,
      Value<String?> customerName,
      required String itemsJson,
      Value<int> rowid,
    });
typedef $$ParkedCartRecordsTableUpdateCompanionBuilder =
    ParkedCartRecordsCompanion Function({
      Value<String> parkedId,
      Value<String> label,
      Value<String> createdAt,
      Value<int> discountPaise,
      Value<int?> customerId,
      Value<String?> customerName,
      Value<String> itemsJson,
      Value<int> rowid,
    });

class $$ParkedCartRecordsTableFilterComposer
    extends Composer<_$AppDatabase, $ParkedCartRecordsTable> {
  $$ParkedCartRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get parkedId => $composableBuilder(
    column: $table.parkedId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get discountPaise => $composableBuilder(
    column: $table.discountPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get customerId => $composableBuilder(
    column: $table.customerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get customerName => $composableBuilder(
    column: $table.customerName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemsJson => $composableBuilder(
    column: $table.itemsJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ParkedCartRecordsTableOrderingComposer
    extends Composer<_$AppDatabase, $ParkedCartRecordsTable> {
  $$ParkedCartRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get parkedId => $composableBuilder(
    column: $table.parkedId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get discountPaise => $composableBuilder(
    column: $table.discountPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get customerId => $composableBuilder(
    column: $table.customerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get customerName => $composableBuilder(
    column: $table.customerName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemsJson => $composableBuilder(
    column: $table.itemsJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ParkedCartRecordsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ParkedCartRecordsTable> {
  $$ParkedCartRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get parkedId =>
      $composableBuilder(column: $table.parkedId, builder: (column) => column);

  GeneratedColumn<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get discountPaise => $composableBuilder(
    column: $table.discountPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get customerId => $composableBuilder(
    column: $table.customerId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get customerName => $composableBuilder(
    column: $table.customerName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get itemsJson =>
      $composableBuilder(column: $table.itemsJson, builder: (column) => column);
}

class $$ParkedCartRecordsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ParkedCartRecordsTable,
          ParkedCartDbRow,
          $$ParkedCartRecordsTableFilterComposer,
          $$ParkedCartRecordsTableOrderingComposer,
          $$ParkedCartRecordsTableAnnotationComposer,
          $$ParkedCartRecordsTableCreateCompanionBuilder,
          $$ParkedCartRecordsTableUpdateCompanionBuilder,
          (
            ParkedCartDbRow,
            BaseReferences<
              _$AppDatabase,
              $ParkedCartRecordsTable,
              ParkedCartDbRow
            >,
          ),
          ParkedCartDbRow,
          PrefetchHooks Function()
        > {
  $$ParkedCartRecordsTableTableManager(
    _$AppDatabase db,
    $ParkedCartRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ParkedCartRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ParkedCartRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ParkedCartRecordsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> parkedId = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
                Value<int> discountPaise = const Value.absent(),
                Value<int?> customerId = const Value.absent(),
                Value<String?> customerName = const Value.absent(),
                Value<String> itemsJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ParkedCartRecordsCompanion(
                parkedId: parkedId,
                label: label,
                createdAt: createdAt,
                discountPaise: discountPaise,
                customerId: customerId,
                customerName: customerName,
                itemsJson: itemsJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String parkedId,
                required String label,
                required String createdAt,
                Value<int> discountPaise = const Value.absent(),
                Value<int?> customerId = const Value.absent(),
                Value<String?> customerName = const Value.absent(),
                required String itemsJson,
                Value<int> rowid = const Value.absent(),
              }) => ParkedCartRecordsCompanion.insert(
                parkedId: parkedId,
                label: label,
                createdAt: createdAt,
                discountPaise: discountPaise,
                customerId: customerId,
                customerName: customerName,
                itemsJson: itemsJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ParkedCartRecordsTable, ParkedCartDbRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $ParkedCartRecordsTable,
                    ParkedCartDbRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ParkedCartRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ParkedCartRecordsTable,
      ParkedCartDbRow,
      $$ParkedCartRecordsTableFilterComposer,
      $$ParkedCartRecordsTableOrderingComposer,
      $$ParkedCartRecordsTableAnnotationComposer,
      $$ParkedCartRecordsTableCreateCompanionBuilder,
      $$ParkedCartRecordsTableUpdateCompanionBuilder,
      (
        ParkedCartDbRow,
        BaseReferences<_$AppDatabase, $ParkedCartRecordsTable, ParkedCartDbRow>,
      ),
      ParkedCartDbRow,
      PrefetchHooks Function()
    >;
typedef $$PriceListsTableCreateCompanionBuilder = PriceListsCompanion Function({
  Value<int> id,
  required String code,
  required String name,
  required String tierType,
  Value<bool> isDefault,
  Value<bool> active,
  required String createdAt,
});
typedef $$PriceListsTableUpdateCompanionBuilder = PriceListsCompanion Function({
  Value<int> id,
  Value<String> code,
  Value<String> name,
  Value<String> tierType,
  Value<bool> isDefault,
  Value<bool> active,
  Value<String> createdAt,
});

final class $$PriceListsTableReferences
    extends BaseReferences<_$AppDatabase, $PriceListsTable, PriceListRow> {
  $$PriceListsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$PriceTierRulesTable, List<PriceTierRuleRow>>
  _priceTierRulesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.priceTierRules,
    aliasName: 'price_lists__id__price_tier_rules__price_list_id',
  );

  $$PriceTierRulesTableProcessedTableManager get priceTierRulesRefs {
    final manager = $$PriceTierRulesTableTableManager(
      $_db,
      $_db.priceTierRules,
    ).filter((f) => f.priceListId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_priceTierRulesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $CustomerPriceListsTable,
    List<CustomerPriceListRow>
  >
  _customerPriceListsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.customerPriceLists,
        aliasName: 'price_lists__id__customer_price_lists__price_list_id',
      );

  $$CustomerPriceListsTableProcessedTableManager get customerPriceListsRefs {
    final manager = $$CustomerPriceListsTableTableManager(
      $_db,
      $_db.customerPriceLists,
    ).filter((f) => f.priceListId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _customerPriceListsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$PriceListsTableFilterComposer
    extends Composer<_$AppDatabase, $PriceListsTable> {
  $$PriceListsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tierType => $composableBuilder(
    column: $table.tierType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDefault => $composableBuilder(
    column: $table.isDefault,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> priceTierRulesRefs(
    Expression<bool> Function($$PriceTierRulesTableFilterComposer f) f,
  ) {
    final $$PriceTierRulesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.priceTierRules,
      getReferencedColumn: (t) => t.priceListId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceTierRulesTableFilterComposer(
            $db: $db,
            $table: $db.priceTierRules,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> customerPriceListsRefs(
    Expression<bool> Function($$CustomerPriceListsTableFilterComposer f) f,
  ) {
    final $$CustomerPriceListsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.customerPriceLists,
      getReferencedColumn: (t) => t.priceListId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomerPriceListsTableFilterComposer(
            $db: $db,
            $table: $db.customerPriceLists,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PriceListsTableOrderingComposer
    extends Composer<_$AppDatabase, $PriceListsTable> {
  $$PriceListsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tierType => $composableBuilder(
    column: $table.tierType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDefault => $composableBuilder(
    column: $table.isDefault,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PriceListsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PriceListsTable> {
  $$PriceListsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get tierType =>
      $composableBuilder(column: $table.tierType, builder: (column) => column);

  GeneratedColumn<bool> get isDefault =>
      $composableBuilder(column: $table.isDefault, builder: (column) => column);

  GeneratedColumn<bool> get active =>
      $composableBuilder(column: $table.active, builder: (column) => column);

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  Expression<T> priceTierRulesRefs<T extends Object>(
    Expression<T> Function($$PriceTierRulesTableAnnotationComposer a) f,
  ) {
    final $$PriceTierRulesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.priceTierRules,
      getReferencedColumn: (t) => t.priceListId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceTierRulesTableAnnotationComposer(
            $db: $db,
            $table: $db.priceTierRules,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> customerPriceListsRefs<T extends Object>(
    Expression<T> Function($$CustomerPriceListsTableAnnotationComposer a) f,
  ) {
    final $$CustomerPriceListsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.customerPriceLists,
          getReferencedColumn: (t) => t.priceListId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CustomerPriceListsTableAnnotationComposer(
                $db: $db,
                $table: $db.customerPriceLists,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$PriceListsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PriceListsTable,
          PriceListRow,
          $$PriceListsTableFilterComposer,
          $$PriceListsTableOrderingComposer,
          $$PriceListsTableAnnotationComposer,
          $$PriceListsTableCreateCompanionBuilder,
          $$PriceListsTableUpdateCompanionBuilder,
          (PriceListRow, $$PriceListsTableReferences),
          PriceListRow,
          PrefetchHooks Function({
            bool priceTierRulesRefs,
            bool customerPriceListsRefs,
          })
        > {
  $$PriceListsTableTableManager(_$AppDatabase db, $PriceListsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PriceListsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PriceListsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PriceListsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> code = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> tierType = const Value.absent(),
                Value<bool> isDefault = const Value.absent(),
                Value<bool> active = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
              }) => PriceListsCompanion(
                id: id,
                code: code,
                name: name,
                tierType: tierType,
                isDefault: isDefault,
                active: active,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String code,
                required String name,
                required String tierType,
                Value<bool> isDefault = const Value.absent(),
                Value<bool> active = const Value.absent(),
                required String createdAt,
              }) => PriceListsCompanion.insert(
                id: id,
                code: code,
                name: name,
                tierType: tierType,
                isDefault: isDefault,
                active: active,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PriceListsTable, PriceListRow>(table),
                  $$PriceListsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({priceTierRulesRefs = false, customerPriceListsRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (priceTierRulesRefs) db.priceTierRules,
                    if (customerPriceListsRefs) db.customerPriceLists,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (priceTierRulesRefs)
                        await $_getPrefetchedDataByColumns<
                          PriceListRow,
                          $PriceListsTable,
                          PriceTierRuleRow,
                          $PriceTierRulesTable
                        >(
                          currentTable: table,
                          referencedTable: $$PriceListsTableReferences
                              ._priceTierRulesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$PriceListsTableReferences(
                                db,
                                table,
                                p0,
                              ).priceTierRulesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'price_list_id',
                          typedResults: items,
                        ),
                      if (customerPriceListsRefs)
                        await $_getPrefetchedDataByColumns<
                          PriceListRow,
                          $PriceListsTable,
                          CustomerPriceListRow,
                          $CustomerPriceListsTable
                        >(
                          currentTable: table,
                          referencedTable: $$PriceListsTableReferences
                              ._customerPriceListsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$PriceListsTableReferences(
                                db,
                                table,
                                p0,
                              ).customerPriceListsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'price_list_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$PriceListsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PriceListsTable,
      PriceListRow,
      $$PriceListsTableFilterComposer,
      $$PriceListsTableOrderingComposer,
      $$PriceListsTableAnnotationComposer,
      $$PriceListsTableCreateCompanionBuilder,
      $$PriceListsTableUpdateCompanionBuilder,
      (PriceListRow, $$PriceListsTableReferences),
      PriceListRow,
      PrefetchHooks Function({
        bool priceTierRulesRefs,
        bool customerPriceListsRefs,
      })
    >;
typedef $$PriceTierRulesTableCreateCompanionBuilder =
    PriceTierRulesCompanion Function({
      Value<int> id,
      required int priceListId,
      required int productId,
      required int minQty,
      required int unitPricePaise,
      Value<int> priority,
      Value<String?> validFrom,
      Value<String?> validTo,
      Value<bool> active,
      required String updatedAt,
    });
typedef $$PriceTierRulesTableUpdateCompanionBuilder =
    PriceTierRulesCompanion Function({
      Value<int> id,
      Value<int> priceListId,
      Value<int> productId,
      Value<int> minQty,
      Value<int> unitPricePaise,
      Value<int> priority,
      Value<String?> validFrom,
      Value<String?> validTo,
      Value<bool> active,
      Value<String> updatedAt,
    });

final class $$PriceTierRulesTableReferences
    extends
        BaseReferences<_$AppDatabase, $PriceTierRulesTable, PriceTierRuleRow> {
  $$PriceTierRulesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $PriceListsTable _priceListIdTable(_$AppDatabase db) => db.priceLists
      .createAlias('price_tier_rules__price_list_id__price_lists__id');

  $$PriceListsTableProcessedTableManager get priceListId {
    final $_column = $_itemColumn<int>('price_list_id')!;

    final manager = $$PriceListsTableTableManager(
      $_db,
      $_db.priceLists,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_priceListIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ProductsTable _productIdTable(_$AppDatabase db) =>
      db.products.createAlias('price_tier_rules__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PriceTierRulesTableFilterComposer
    extends Composer<_$AppDatabase, $PriceTierRulesTable> {
  $$PriceTierRulesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get minQty => $composableBuilder(
    column: $table.minQty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get validFrom => $composableBuilder(
    column: $table.validFrom,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get validTo => $composableBuilder(
    column: $table.validTo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$PriceListsTableFilterComposer get priceListId {
    final $$PriceListsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.priceListId,
      referencedTable: $db.priceLists,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceListsTableFilterComposer(
            $db: $db,
            $table: $db.priceLists,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PriceTierRulesTableOrderingComposer
    extends Composer<_$AppDatabase, $PriceTierRulesTable> {
  $$PriceTierRulesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get minQty => $composableBuilder(
    column: $table.minQty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get validFrom => $composableBuilder(
    column: $table.validFrom,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get validTo => $composableBuilder(
    column: $table.validTo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$PriceListsTableOrderingComposer get priceListId {
    final $$PriceListsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.priceListId,
      referencedTable: $db.priceLists,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceListsTableOrderingComposer(
            $db: $db,
            $table: $db.priceLists,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PriceTierRulesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PriceTierRulesTable> {
  $$PriceTierRulesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get minQty =>
      $composableBuilder(column: $table.minQty, builder: (column) => column);

  GeneratedColumn<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<String> get validFrom =>
      $composableBuilder(column: $table.validFrom, builder: (column) => column);

  GeneratedColumn<String> get validTo =>
      $composableBuilder(column: $table.validTo, builder: (column) => column);

  GeneratedColumn<bool> get active =>
      $composableBuilder(column: $table.active, builder: (column) => column);

  GeneratedColumn<String> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$PriceListsTableAnnotationComposer get priceListId {
    final $$PriceListsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.priceListId,
      referencedTable: $db.priceLists,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceListsTableAnnotationComposer(
            $db: $db,
            $table: $db.priceLists,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PriceTierRulesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PriceTierRulesTable,
          PriceTierRuleRow,
          $$PriceTierRulesTableFilterComposer,
          $$PriceTierRulesTableOrderingComposer,
          $$PriceTierRulesTableAnnotationComposer,
          $$PriceTierRulesTableCreateCompanionBuilder,
          $$PriceTierRulesTableUpdateCompanionBuilder,
          (PriceTierRuleRow, $$PriceTierRulesTableReferences),
          PriceTierRuleRow,
          PrefetchHooks Function({bool priceListId, bool productId})
        > {
  $$PriceTierRulesTableTableManager(
    _$AppDatabase db,
    $PriceTierRulesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PriceTierRulesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PriceTierRulesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PriceTierRulesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> priceListId = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<int> minQty = const Value.absent(),
                Value<int> unitPricePaise = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<String?> validFrom = const Value.absent(),
                Value<String?> validTo = const Value.absent(),
                Value<bool> active = const Value.absent(),
                Value<String> updatedAt = const Value.absent(),
              }) => PriceTierRulesCompanion(
                id: id,
                priceListId: priceListId,
                productId: productId,
                minQty: minQty,
                unitPricePaise: unitPricePaise,
                priority: priority,
                validFrom: validFrom,
                validTo: validTo,
                active: active,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int priceListId,
                required int productId,
                required int minQty,
                required int unitPricePaise,
                Value<int> priority = const Value.absent(),
                Value<String?> validFrom = const Value.absent(),
                Value<String?> validTo = const Value.absent(),
                Value<bool> active = const Value.absent(),
                required String updatedAt,
              }) => PriceTierRulesCompanion.insert(
                id: id,
                priceListId: priceListId,
                productId: productId,
                minQty: minQty,
                unitPricePaise: unitPricePaise,
                priority: priority,
                validFrom: validFrom,
                validTo: validTo,
                active: active,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PriceTierRulesTable, PriceTierRuleRow>(table),
                  $$PriceTierRulesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({priceListId = false, productId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (priceListId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.priceListId,
                        referencedTable: $$PriceTierRulesTableReferences
                            ._priceListIdTable(db),
                        referencedColumn: $$PriceTierRulesTableReferences
                            ._priceListIdTable(db)
                            .id,
                      ) as T;
                    }
                    if (productId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.productId,
                        referencedTable: $$PriceTierRulesTableReferences
                            ._productIdTable(db),
                        referencedColumn: $$PriceTierRulesTableReferences
                            ._productIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PriceTierRulesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PriceTierRulesTable,
      PriceTierRuleRow,
      $$PriceTierRulesTableFilterComposer,
      $$PriceTierRulesTableOrderingComposer,
      $$PriceTierRulesTableAnnotationComposer,
      $$PriceTierRulesTableCreateCompanionBuilder,
      $$PriceTierRulesTableUpdateCompanionBuilder,
      (PriceTierRuleRow, $$PriceTierRulesTableReferences),
      PriceTierRuleRow,
      PrefetchHooks Function({bool priceListId, bool productId})
    >;
typedef $$CustomerPriceListsTableCreateCompanionBuilder =
    CustomerPriceListsCompanion Function({
      Value<int> customerId,
      required int priceListId,
      required String assignedAt,
    });
typedef $$CustomerPriceListsTableUpdateCompanionBuilder =
    CustomerPriceListsCompanion Function({
      Value<int> customerId,
      Value<int> priceListId,
      Value<String> assignedAt,
    });

final class $$CustomerPriceListsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $CustomerPriceListsTable,
          CustomerPriceListRow
        > {
  $$CustomerPriceListsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $CustomersTable _customerIdTable(_$AppDatabase db) => db.customers
      .createAlias('customer_price_lists__customer_id__customers__id');

  $$CustomersTableProcessedTableManager get customerId {
    final $_column = $_itemColumn<int>('customer_id')!;

    final manager = $$CustomersTableTableManager(
      $_db,
      $_db.customers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_customerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $PriceListsTable _priceListIdTable(_$AppDatabase db) => db.priceLists
      .createAlias('customer_price_lists__price_list_id__price_lists__id');

  $$PriceListsTableProcessedTableManager get priceListId {
    final $_column = $_itemColumn<int>('price_list_id')!;

    final manager = $$PriceListsTableTableManager(
      $_db,
      $_db.priceLists,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_priceListIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$CustomerPriceListsTableFilterComposer
    extends Composer<_$AppDatabase, $CustomerPriceListsTable> {
  $$CustomerPriceListsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get assignedAt => $composableBuilder(
    column: $table.assignedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$CustomersTableFilterComposer get customerId {
    final $$CustomersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableFilterComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$PriceListsTableFilterComposer get priceListId {
    final $$PriceListsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.priceListId,
      referencedTable: $db.priceLists,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceListsTableFilterComposer(
            $db: $db,
            $table: $db.priceLists,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CustomerPriceListsTableOrderingComposer
    extends Composer<_$AppDatabase, $CustomerPriceListsTable> {
  $$CustomerPriceListsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get assignedAt => $composableBuilder(
    column: $table.assignedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$CustomersTableOrderingComposer get customerId {
    final $$CustomersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableOrderingComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$PriceListsTableOrderingComposer get priceListId {
    final $$PriceListsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.priceListId,
      referencedTable: $db.priceLists,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceListsTableOrderingComposer(
            $db: $db,
            $table: $db.priceLists,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CustomerPriceListsTableAnnotationComposer
    extends Composer<_$AppDatabase, $CustomerPriceListsTable> {
  $$CustomerPriceListsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get assignedAt => $composableBuilder(
    column: $table.assignedAt,
    builder: (column) => column,
  );

  $$CustomersTableAnnotationComposer get customerId {
    final $$CustomersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableAnnotationComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$PriceListsTableAnnotationComposer get priceListId {
    final $$PriceListsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.priceListId,
      referencedTable: $db.priceLists,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PriceListsTableAnnotationComposer(
            $db: $db,
            $table: $db.priceLists,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CustomerPriceListsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CustomerPriceListsTable,
          CustomerPriceListRow,
          $$CustomerPriceListsTableFilterComposer,
          $$CustomerPriceListsTableOrderingComposer,
          $$CustomerPriceListsTableAnnotationComposer,
          $$CustomerPriceListsTableCreateCompanionBuilder,
          $$CustomerPriceListsTableUpdateCompanionBuilder,
          (CustomerPriceListRow, $$CustomerPriceListsTableReferences),
          CustomerPriceListRow,
          PrefetchHooks Function({bool customerId, bool priceListId})
        > {
  $$CustomerPriceListsTableTableManager(
    _$AppDatabase db,
    $CustomerPriceListsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CustomerPriceListsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CustomerPriceListsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CustomerPriceListsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> customerId = const Value.absent(),
                Value<int> priceListId = const Value.absent(),
                Value<String> assignedAt = const Value.absent(),
              }) => CustomerPriceListsCompanion(
                customerId: customerId,
                priceListId: priceListId,
                assignedAt: assignedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> customerId = const Value.absent(),
                required int priceListId,
                required String assignedAt,
              }) => CustomerPriceListsCompanion.insert(
                customerId: customerId,
                priceListId: priceListId,
                assignedAt: assignedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CustomerPriceListsTable, CustomerPriceListRow>(
                    table,
                  ),
                  $$CustomerPriceListsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({customerId = false, priceListId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (customerId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.customerId,
                        referencedTable: $$CustomerPriceListsTableReferences
                            ._customerIdTable(db),
                        referencedColumn: $$CustomerPriceListsTableReferences
                            ._customerIdTable(db)
                            .id,
                      ) as T;
                    }
                    if (priceListId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.priceListId,
                        referencedTable: $$CustomerPriceListsTableReferences
                            ._priceListIdTable(db),
                        referencedColumn: $$CustomerPriceListsTableReferences
                            ._priceListIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$CustomerPriceListsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CustomerPriceListsTable,
      CustomerPriceListRow,
      $$CustomerPriceListsTableFilterComposer,
      $$CustomerPriceListsTableOrderingComposer,
      $$CustomerPriceListsTableAnnotationComposer,
      $$CustomerPriceListsTableCreateCompanionBuilder,
      $$CustomerPriceListsTableUpdateCompanionBuilder,
      (CustomerPriceListRow, $$CustomerPriceListsTableReferences),
      CustomerPriceListRow,
      PrefetchHooks Function({bool customerId, bool priceListId})
    >;
typedef $$PromoSchemesTableCreateCompanionBuilder =
    PromoSchemesCompanion Function({
      Value<int> id,
      required String code,
      required String name,
      required String schemeType,
      Value<int> discountBps,
      Value<int> flatDiscountPaise,
      Value<int> bundlePricePaise,
      Value<int> minBillPaise,
      Value<int> priority,
      Value<bool> isStackable,
      Value<int?> maxApplicationsPerBill,
      Value<String?> validFrom,
      Value<String?> validTo,
      Value<bool> active,
      required String createdAt,
      required String updatedAt,
    });
typedef $$PromoSchemesTableUpdateCompanionBuilder =
    PromoSchemesCompanion Function({
      Value<int> id,
      Value<String> code,
      Value<String> name,
      Value<String> schemeType,
      Value<int> discountBps,
      Value<int> flatDiscountPaise,
      Value<int> bundlePricePaise,
      Value<int> minBillPaise,
      Value<int> priority,
      Value<bool> isStackable,
      Value<int?> maxApplicationsPerBill,
      Value<String?> validFrom,
      Value<String?> validTo,
      Value<bool> active,
      Value<String> createdAt,
      Value<String> updatedAt,
    });

final class $$PromoSchemesTableReferences
    extends BaseReferences<_$AppDatabase, $PromoSchemesTable, PromoSchemeRow> {
  $$PromoSchemesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<
    $PromoSchemeComponentsTable,
    List<PromoSchemeComponentRow>
  >
  _promoSchemeComponentsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.promoSchemeComponents,
        aliasName: 'promo_schemes__id__promo_scheme_components__scheme_id',
      );

  $$PromoSchemeComponentsTableProcessedTableManager
  get promoSchemeComponentsRefs {
    final manager = $$PromoSchemeComponentsTableTableManager(
      $_db,
      $_db.promoSchemeComponents,
    ).filter((f) => f.schemeId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _promoSchemeComponentsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$PromoSchemesTableFilterComposer
    extends Composer<_$AppDatabase, $PromoSchemesTable> {
  $$PromoSchemesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get schemeType => $composableBuilder(
    column: $table.schemeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get discountBps => $composableBuilder(
    column: $table.discountBps,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get flatDiscountPaise => $composableBuilder(
    column: $table.flatDiscountPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bundlePricePaise => $composableBuilder(
    column: $table.bundlePricePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get minBillPaise => $composableBuilder(
    column: $table.minBillPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isStackable => $composableBuilder(
    column: $table.isStackable,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get maxApplicationsPerBill => $composableBuilder(
    column: $table.maxApplicationsPerBill,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get validFrom => $composableBuilder(
    column: $table.validFrom,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get validTo => $composableBuilder(
    column: $table.validTo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> promoSchemeComponentsRefs(
    Expression<bool> Function($$PromoSchemeComponentsTableFilterComposer f) f,
  ) {
    final $$PromoSchemeComponentsTableFilterComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.promoSchemeComponents,
          getReferencedColumn: (t) => t.schemeId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$PromoSchemeComponentsTableFilterComposer(
                $db: $db,
                $table: $db.promoSchemeComponents,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$PromoSchemesTableOrderingComposer
    extends Composer<_$AppDatabase, $PromoSchemesTable> {
  $$PromoSchemesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get schemeType => $composableBuilder(
    column: $table.schemeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get discountBps => $composableBuilder(
    column: $table.discountBps,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get flatDiscountPaise => $composableBuilder(
    column: $table.flatDiscountPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bundlePricePaise => $composableBuilder(
    column: $table.bundlePricePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get minBillPaise => $composableBuilder(
    column: $table.minBillPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isStackable => $composableBuilder(
    column: $table.isStackable,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get maxApplicationsPerBill => $composableBuilder(
    column: $table.maxApplicationsPerBill,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get validFrom => $composableBuilder(
    column: $table.validFrom,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get validTo => $composableBuilder(
    column: $table.validTo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PromoSchemesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PromoSchemesTable> {
  $$PromoSchemesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get schemeType => $composableBuilder(
    column: $table.schemeType,
    builder: (column) => column,
  );

  GeneratedColumn<int> get discountBps => $composableBuilder(
    column: $table.discountBps,
    builder: (column) => column,
  );

  GeneratedColumn<int> get flatDiscountPaise => $composableBuilder(
    column: $table.flatDiscountPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get bundlePricePaise => $composableBuilder(
    column: $table.bundlePricePaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get minBillPaise => $composableBuilder(
    column: $table.minBillPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<bool> get isStackable => $composableBuilder(
    column: $table.isStackable,
    builder: (column) => column,
  );

  GeneratedColumn<int> get maxApplicationsPerBill => $composableBuilder(
    column: $table.maxApplicationsPerBill,
    builder: (column) => column,
  );

  GeneratedColumn<String> get validFrom =>
      $composableBuilder(column: $table.validFrom, builder: (column) => column);

  GeneratedColumn<String> get validTo =>
      $composableBuilder(column: $table.validTo, builder: (column) => column);

  GeneratedColumn<bool> get active =>
      $composableBuilder(column: $table.active, builder: (column) => column);

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<String> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  Expression<T> promoSchemeComponentsRefs<T extends Object>(
    Expression<T> Function($$PromoSchemeComponentsTableAnnotationComposer a) f,
  ) {
    final $$PromoSchemeComponentsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.promoSchemeComponents,
          getReferencedColumn: (t) => t.schemeId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$PromoSchemeComponentsTableAnnotationComposer(
                $db: $db,
                $table: $db.promoSchemeComponents,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$PromoSchemesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PromoSchemesTable,
          PromoSchemeRow,
          $$PromoSchemesTableFilterComposer,
          $$PromoSchemesTableOrderingComposer,
          $$PromoSchemesTableAnnotationComposer,
          $$PromoSchemesTableCreateCompanionBuilder,
          $$PromoSchemesTableUpdateCompanionBuilder,
          (PromoSchemeRow, $$PromoSchemesTableReferences),
          PromoSchemeRow,
          PrefetchHooks Function({bool promoSchemeComponentsRefs})
        > {
  $$PromoSchemesTableTableManager(_$AppDatabase db, $PromoSchemesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PromoSchemesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PromoSchemesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PromoSchemesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> code = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> schemeType = const Value.absent(),
                Value<int> discountBps = const Value.absent(),
                Value<int> flatDiscountPaise = const Value.absent(),
                Value<int> bundlePricePaise = const Value.absent(),
                Value<int> minBillPaise = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<bool> isStackable = const Value.absent(),
                Value<int?> maxApplicationsPerBill = const Value.absent(),
                Value<String?> validFrom = const Value.absent(),
                Value<String?> validTo = const Value.absent(),
                Value<bool> active = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
                Value<String> updatedAt = const Value.absent(),
              }) => PromoSchemesCompanion(
                id: id,
                code: code,
                name: name,
                schemeType: schemeType,
                discountBps: discountBps,
                flatDiscountPaise: flatDiscountPaise,
                bundlePricePaise: bundlePricePaise,
                minBillPaise: minBillPaise,
                priority: priority,
                isStackable: isStackable,
                maxApplicationsPerBill: maxApplicationsPerBill,
                validFrom: validFrom,
                validTo: validTo,
                active: active,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String code,
                required String name,
                required String schemeType,
                Value<int> discountBps = const Value.absent(),
                Value<int> flatDiscountPaise = const Value.absent(),
                Value<int> bundlePricePaise = const Value.absent(),
                Value<int> minBillPaise = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<bool> isStackable = const Value.absent(),
                Value<int?> maxApplicationsPerBill = const Value.absent(),
                Value<String?> validFrom = const Value.absent(),
                Value<String?> validTo = const Value.absent(),
                Value<bool> active = const Value.absent(),
                required String createdAt,
                required String updatedAt,
              }) => PromoSchemesCompanion.insert(
                id: id,
                code: code,
                name: name,
                schemeType: schemeType,
                discountBps: discountBps,
                flatDiscountPaise: flatDiscountPaise,
                bundlePricePaise: bundlePricePaise,
                minBillPaise: minBillPaise,
                priority: priority,
                isStackable: isStackable,
                maxApplicationsPerBill: maxApplicationsPerBill,
                validFrom: validFrom,
                validTo: validTo,
                active: active,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PromoSchemesTable, PromoSchemeRow>(table),
                  $$PromoSchemesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({promoSchemeComponentsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (promoSchemeComponentsRefs) db.promoSchemeComponents,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (promoSchemeComponentsRefs)
                    await $_getPrefetchedDataByColumns<
                      PromoSchemeRow,
                      $PromoSchemesTable,
                      PromoSchemeComponentRow,
                      $PromoSchemeComponentsTable
                    >(
                      currentTable: table,
                      referencedTable: $$PromoSchemesTableReferences
                          ._promoSchemeComponentsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$PromoSchemesTableReferences(
                            db,
                            table,
                            p0,
                          ).promoSchemeComponentsRefs,
                      currentColumn: 'id',
                      referencedColumn: 'scheme_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$PromoSchemesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PromoSchemesTable,
      PromoSchemeRow,
      $$PromoSchemesTableFilterComposer,
      $$PromoSchemesTableOrderingComposer,
      $$PromoSchemesTableAnnotationComposer,
      $$PromoSchemesTableCreateCompanionBuilder,
      $$PromoSchemesTableUpdateCompanionBuilder,
      (PromoSchemeRow, $$PromoSchemesTableReferences),
      PromoSchemeRow,
      PrefetchHooks Function({bool promoSchemeComponentsRefs})
    >;
typedef $$PromoSchemeComponentsTableCreateCompanionBuilder =
    PromoSchemeComponentsCompanion Function({
      Value<int> id,
      required int schemeId,
      required int productId,
      required String role,
      required int requiredQty,
    });
typedef $$PromoSchemeComponentsTableUpdateCompanionBuilder =
    PromoSchemeComponentsCompanion Function({
      Value<int> id,
      Value<int> schemeId,
      Value<int> productId,
      Value<String> role,
      Value<int> requiredQty,
    });

final class $$PromoSchemeComponentsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $PromoSchemeComponentsTable,
          PromoSchemeComponentRow
        > {
  $$PromoSchemeComponentsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $PromoSchemesTable _schemeIdTable(_$AppDatabase db) => db.promoSchemes
      .createAlias('promo_scheme_components__scheme_id__promo_schemes__id');

  $$PromoSchemesTableProcessedTableManager get schemeId {
    final $_column = $_itemColumn<int>('scheme_id')!;

    final manager = $$PromoSchemesTableTableManager(
      $_db,
      $_db.promoSchemes,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_schemeIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ProductsTable _productIdTable(_$AppDatabase db) => db.products
      .createAlias('promo_scheme_components__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PromoSchemeComponentsTableFilterComposer
    extends Composer<_$AppDatabase, $PromoSchemeComponentsTable> {
  $$PromoSchemeComponentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get requiredQty => $composableBuilder(
    column: $table.requiredQty,
    builder: (column) => ColumnFilters(column),
  );

  $$PromoSchemesTableFilterComposer get schemeId {
    final $$PromoSchemesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.schemeId,
      referencedTable: $db.promoSchemes,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PromoSchemesTableFilterComposer(
            $db: $db,
            $table: $db.promoSchemes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PromoSchemeComponentsTableOrderingComposer
    extends Composer<_$AppDatabase, $PromoSchemeComponentsTable> {
  $$PromoSchemeComponentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get requiredQty => $composableBuilder(
    column: $table.requiredQty,
    builder: (column) => ColumnOrderings(column),
  );

  $$PromoSchemesTableOrderingComposer get schemeId {
    final $$PromoSchemesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.schemeId,
      referencedTable: $db.promoSchemes,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PromoSchemesTableOrderingComposer(
            $db: $db,
            $table: $db.promoSchemes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PromoSchemeComponentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PromoSchemeComponentsTable> {
  $$PromoSchemeComponentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<int> get requiredQty => $composableBuilder(
    column: $table.requiredQty,
    builder: (column) => column,
  );

  $$PromoSchemesTableAnnotationComposer get schemeId {
    final $$PromoSchemesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.schemeId,
      referencedTable: $db.promoSchemes,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PromoSchemesTableAnnotationComposer(
            $db: $db,
            $table: $db.promoSchemes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PromoSchemeComponentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PromoSchemeComponentsTable,
          PromoSchemeComponentRow,
          $$PromoSchemeComponentsTableFilterComposer,
          $$PromoSchemeComponentsTableOrderingComposer,
          $$PromoSchemeComponentsTableAnnotationComposer,
          $$PromoSchemeComponentsTableCreateCompanionBuilder,
          $$PromoSchemeComponentsTableUpdateCompanionBuilder,
          (PromoSchemeComponentRow, $$PromoSchemeComponentsTableReferences),
          PromoSchemeComponentRow,
          PrefetchHooks Function({bool schemeId, bool productId})
        > {
  $$PromoSchemeComponentsTableTableManager(
    _$AppDatabase db,
    $PromoSchemeComponentsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PromoSchemeComponentsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$PromoSchemeComponentsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$PromoSchemeComponentsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> schemeId = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<String> role = const Value.absent(),
                Value<int> requiredQty = const Value.absent(),
              }) => PromoSchemeComponentsCompanion(
                id: id,
                schemeId: schemeId,
                productId: productId,
                role: role,
                requiredQty: requiredQty,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int schemeId,
                required int productId,
                required String role,
                required int requiredQty,
              }) => PromoSchemeComponentsCompanion.insert(
                id: id,
                schemeId: schemeId,
                productId: productId,
                role: role,
                requiredQty: requiredQty,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $PromoSchemeComponentsTable,
                    PromoSchemeComponentRow
                  >(table),
                  $$PromoSchemeComponentsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({schemeId = false, productId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (schemeId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.schemeId,
                        referencedTable: $$PromoSchemeComponentsTableReferences
                            ._schemeIdTable(db),
                        referencedColumn: $$PromoSchemeComponentsTableReferences
                            ._schemeIdTable(db)
                            .id,
                      ) as T;
                    }
                    if (productId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.productId,
                        referencedTable: $$PromoSchemeComponentsTableReferences
                            ._productIdTable(db),
                        referencedColumn: $$PromoSchemeComponentsTableReferences
                            ._productIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PromoSchemeComponentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PromoSchemeComponentsTable,
      PromoSchemeComponentRow,
      $$PromoSchemeComponentsTableFilterComposer,
      $$PromoSchemeComponentsTableOrderingComposer,
      $$PromoSchemeComponentsTableAnnotationComposer,
      $$PromoSchemeComponentsTableCreateCompanionBuilder,
      $$PromoSchemeComponentsTableUpdateCompanionBuilder,
      (PromoSchemeComponentRow, $$PromoSchemeComponentsTableReferences),
      PromoSchemeComponentRow,
      PrefetchHooks Function({bool schemeId, bool productId})
    >;
typedef $$SalesReturnsTableCreateCompanionBuilder =
    SalesReturnsCompanion Function({
      Value<int> id,
      required String creditNoteNo,
      required int originalBillId,
      Value<int?> customerId,
      required String refundMethod,
      Value<int> cashRefundPaise,
      Value<int> upiRefundPaise,
      Value<int> khataCreditPaise,
      required int totalRefundPaise,
      Value<String?> reason,
      required String createdAt,
    });
typedef $$SalesReturnsTableUpdateCompanionBuilder =
    SalesReturnsCompanion Function({
      Value<int> id,
      Value<String> creditNoteNo,
      Value<int> originalBillId,
      Value<int?> customerId,
      Value<String> refundMethod,
      Value<int> cashRefundPaise,
      Value<int> upiRefundPaise,
      Value<int> khataCreditPaise,
      Value<int> totalRefundPaise,
      Value<String?> reason,
      Value<String> createdAt,
    });

final class $$SalesReturnsTableReferences
    extends BaseReferences<_$AppDatabase, $SalesReturnsTable, SalesReturnRow> {
  $$SalesReturnsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $BillsTable _originalBillIdTable(_$AppDatabase db) =>
      db.bills.createAlias('sales_returns__original_bill_id__bills__id');

  $$BillsTableProcessedTableManager get originalBillId {
    final $_column = $_itemColumn<int>('original_bill_id')!;

    final manager = $$BillsTableTableManager(
      $_db,
      $_db.bills,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_originalBillIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $CustomersTable _customerIdTable(_$AppDatabase db) =>
      db.customers.createAlias('sales_returns__customer_id__customers__id');

  $$CustomersTableProcessedTableManager? get customerId {
    final $_column = $_itemColumn<int>('customer_id');
    if ($_column == null) return null;
    final manager = $$CustomersTableTableManager(
      $_db,
      $_db.customers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_customerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$SalesReturnItemsTable, List<SalesReturnItemRow>>
  _salesReturnItemsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.salesReturnItems,
    aliasName: 'sales_returns__id__sales_return_items__sales_return_id',
  );

  $$SalesReturnItemsTableProcessedTableManager get salesReturnItemsRefs {
    final manager = $$SalesReturnItemsTableTableManager(
      $_db,
      $_db.salesReturnItems,
    ).filter((f) => f.salesReturnId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _salesReturnItemsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$SalesReturnsTableFilterComposer
    extends Composer<_$AppDatabase, $SalesReturnsTable> {
  $$SalesReturnsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get creditNoteNo => $composableBuilder(
    column: $table.creditNoteNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get refundMethod => $composableBuilder(
    column: $table.refundMethod,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cashRefundPaise => $composableBuilder(
    column: $table.cashRefundPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get upiRefundPaise => $composableBuilder(
    column: $table.upiRefundPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get khataCreditPaise => $composableBuilder(
    column: $table.khataCreditPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalRefundPaise => $composableBuilder(
    column: $table.totalRefundPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$BillsTableFilterComposer get originalBillId {
    final $$BillsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.originalBillId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableFilterComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CustomersTableFilterComposer get customerId {
    final $$CustomersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableFilterComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> salesReturnItemsRefs(
    Expression<bool> Function($$SalesReturnItemsTableFilterComposer f) f,
  ) {
    final $$SalesReturnItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturnItems,
      getReferencedColumn: (t) => t.salesReturnId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnItemsTableFilterComposer(
            $db: $db,
            $table: $db.salesReturnItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SalesReturnsTableOrderingComposer
    extends Composer<_$AppDatabase, $SalesReturnsTable> {
  $$SalesReturnsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get creditNoteNo => $composableBuilder(
    column: $table.creditNoteNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get refundMethod => $composableBuilder(
    column: $table.refundMethod,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cashRefundPaise => $composableBuilder(
    column: $table.cashRefundPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get upiRefundPaise => $composableBuilder(
    column: $table.upiRefundPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get khataCreditPaise => $composableBuilder(
    column: $table.khataCreditPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalRefundPaise => $composableBuilder(
    column: $table.totalRefundPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$BillsTableOrderingComposer get originalBillId {
    final $$BillsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.originalBillId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableOrderingComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CustomersTableOrderingComposer get customerId {
    final $$CustomersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableOrderingComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SalesReturnsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SalesReturnsTable> {
  $$SalesReturnsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get creditNoteNo => $composableBuilder(
    column: $table.creditNoteNo,
    builder: (column) => column,
  );

  GeneratedColumn<String> get refundMethod => $composableBuilder(
    column: $table.refundMethod,
    builder: (column) => column,
  );

  GeneratedColumn<int> get cashRefundPaise => $composableBuilder(
    column: $table.cashRefundPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get upiRefundPaise => $composableBuilder(
    column: $table.upiRefundPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get khataCreditPaise => $composableBuilder(
    column: $table.khataCreditPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get totalRefundPaise => $composableBuilder(
    column: $table.totalRefundPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reason =>
      $composableBuilder(column: $table.reason, builder: (column) => column);

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$BillsTableAnnotationComposer get originalBillId {
    final $$BillsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.originalBillId,
      referencedTable: $db.bills,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillsTableAnnotationComposer(
            $db: $db,
            $table: $db.bills,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CustomersTableAnnotationComposer get customerId {
    final $$CustomersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.customerId,
      referencedTable: $db.customers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CustomersTableAnnotationComposer(
            $db: $db,
            $table: $db.customers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> salesReturnItemsRefs<T extends Object>(
    Expression<T> Function($$SalesReturnItemsTableAnnotationComposer a) f,
  ) {
    final $$SalesReturnItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.salesReturnItems,
      getReferencedColumn: (t) => t.salesReturnId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.salesReturnItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SalesReturnsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SalesReturnsTable,
          SalesReturnRow,
          $$SalesReturnsTableFilterComposer,
          $$SalesReturnsTableOrderingComposer,
          $$SalesReturnsTableAnnotationComposer,
          $$SalesReturnsTableCreateCompanionBuilder,
          $$SalesReturnsTableUpdateCompanionBuilder,
          (SalesReturnRow, $$SalesReturnsTableReferences),
          SalesReturnRow,
          PrefetchHooks Function({
            bool originalBillId,
            bool customerId,
            bool salesReturnItemsRefs,
          })
        > {
  $$SalesReturnsTableTableManager(_$AppDatabase db, $SalesReturnsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SalesReturnsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SalesReturnsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SalesReturnsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> creditNoteNo = const Value.absent(),
                Value<int> originalBillId = const Value.absent(),
                Value<int?> customerId = const Value.absent(),
                Value<String> refundMethod = const Value.absent(),
                Value<int> cashRefundPaise = const Value.absent(),
                Value<int> upiRefundPaise = const Value.absent(),
                Value<int> khataCreditPaise = const Value.absent(),
                Value<int> totalRefundPaise = const Value.absent(),
                Value<String?> reason = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
              }) => SalesReturnsCompanion(
                id: id,
                creditNoteNo: creditNoteNo,
                originalBillId: originalBillId,
                customerId: customerId,
                refundMethod: refundMethod,
                cashRefundPaise: cashRefundPaise,
                upiRefundPaise: upiRefundPaise,
                khataCreditPaise: khataCreditPaise,
                totalRefundPaise: totalRefundPaise,
                reason: reason,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String creditNoteNo,
                required int originalBillId,
                Value<int?> customerId = const Value.absent(),
                required String refundMethod,
                Value<int> cashRefundPaise = const Value.absent(),
                Value<int> upiRefundPaise = const Value.absent(),
                Value<int> khataCreditPaise = const Value.absent(),
                required int totalRefundPaise,
                Value<String?> reason = const Value.absent(),
                required String createdAt,
              }) => SalesReturnsCompanion.insert(
                id: id,
                creditNoteNo: creditNoteNo,
                originalBillId: originalBillId,
                customerId: customerId,
                refundMethod: refundMethod,
                cashRefundPaise: cashRefundPaise,
                upiRefundPaise: upiRefundPaise,
                khataCreditPaise: khataCreditPaise,
                totalRefundPaise: totalRefundPaise,
                reason: reason,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SalesReturnsTable, SalesReturnRow>(table),
                  $$SalesReturnsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                originalBillId = false,
                customerId = false,
                salesReturnItemsRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (salesReturnItemsRefs) db.salesReturnItems,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (originalBillId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.originalBillId,
                            referencedTable: $$SalesReturnsTableReferences
                                ._originalBillIdTable(db),
                            referencedColumn: $$SalesReturnsTableReferences
                                ._originalBillIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (customerId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.customerId,
                            referencedTable: $$SalesReturnsTableReferences
                                ._customerIdTable(db),
                            referencedColumn: $$SalesReturnsTableReferences
                                ._customerIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (salesReturnItemsRefs)
                        await $_getPrefetchedDataByColumns<
                          SalesReturnRow,
                          $SalesReturnsTable,
                          SalesReturnItemRow,
                          $SalesReturnItemsTable
                        >(
                          currentTable: table,
                          referencedTable: $$SalesReturnsTableReferences
                              ._salesReturnItemsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$SalesReturnsTableReferences(
                                db,
                                table,
                                p0,
                              ).salesReturnItemsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'sales_return_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$SalesReturnsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SalesReturnsTable,
      SalesReturnRow,
      $$SalesReturnsTableFilterComposer,
      $$SalesReturnsTableOrderingComposer,
      $$SalesReturnsTableAnnotationComposer,
      $$SalesReturnsTableCreateCompanionBuilder,
      $$SalesReturnsTableUpdateCompanionBuilder,
      (SalesReturnRow, $$SalesReturnsTableReferences),
      SalesReturnRow,
      PrefetchHooks Function({
        bool originalBillId,
        bool customerId,
        bool salesReturnItemsRefs,
      })
    >;
typedef $$SalesReturnItemsTableCreateCompanionBuilder =
    SalesReturnItemsCompanion Function({
      Value<int> id,
      required int salesReturnId,
      required int billItemId,
      required int productId,
      required String nameSnapshot,
      required int qtyReturned,
      required int unitPricePaise,
      required int refundPaise,
    });
typedef $$SalesReturnItemsTableUpdateCompanionBuilder =
    SalesReturnItemsCompanion Function({
      Value<int> id,
      Value<int> salesReturnId,
      Value<int> billItemId,
      Value<int> productId,
      Value<String> nameSnapshot,
      Value<int> qtyReturned,
      Value<int> unitPricePaise,
      Value<int> refundPaise,
    });

final class $$SalesReturnItemsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $SalesReturnItemsTable,
          SalesReturnItemRow
        > {
  $$SalesReturnItemsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $SalesReturnsTable _salesReturnIdTable(_$AppDatabase db) => db
      .salesReturns
      .createAlias('sales_return_items__sales_return_id__sales_returns__id');

  $$SalesReturnsTableProcessedTableManager get salesReturnId {
    final $_column = $_itemColumn<int>('sales_return_id')!;

    final manager = $$SalesReturnsTableTableManager(
      $_db,
      $_db.salesReturns,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_salesReturnIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $BillItemsTable _billItemIdTable(_$AppDatabase db) => db.billItems
      .createAlias('sales_return_items__bill_item_id__bill_items__id');

  $$BillItemsTableProcessedTableManager get billItemId {
    final $_column = $_itemColumn<int>('bill_item_id')!;

    final manager = $$BillItemsTableTableManager(
      $_db,
      $_db.billItems,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_billItemIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ProductsTable _productIdTable(_$AppDatabase db) =>
      db.products.createAlias('sales_return_items__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$SalesReturnItemsTableFilterComposer
    extends Composer<_$AppDatabase, $SalesReturnItemsTable> {
  $$SalesReturnItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameSnapshot => $composableBuilder(
    column: $table.nameSnapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get qtyReturned => $composableBuilder(
    column: $table.qtyReturned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get refundPaise => $composableBuilder(
    column: $table.refundPaise,
    builder: (column) => ColumnFilters(column),
  );

  $$SalesReturnsTableFilterComposer get salesReturnId {
    final $$SalesReturnsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.salesReturnId,
      referencedTable: $db.salesReturns,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnsTableFilterComposer(
            $db: $db,
            $table: $db.salesReturns,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillItemsTableFilterComposer get billItemId {
    final $$BillItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billItemId,
      referencedTable: $db.billItems,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillItemsTableFilterComposer(
            $db: $db,
            $table: $db.billItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SalesReturnItemsTableOrderingComposer
    extends Composer<_$AppDatabase, $SalesReturnItemsTable> {
  $$SalesReturnItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameSnapshot => $composableBuilder(
    column: $table.nameSnapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get qtyReturned => $composableBuilder(
    column: $table.qtyReturned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get refundPaise => $composableBuilder(
    column: $table.refundPaise,
    builder: (column) => ColumnOrderings(column),
  );

  $$SalesReturnsTableOrderingComposer get salesReturnId {
    final $$SalesReturnsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.salesReturnId,
      referencedTable: $db.salesReturns,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnsTableOrderingComposer(
            $db: $db,
            $table: $db.salesReturns,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillItemsTableOrderingComposer get billItemId {
    final $$BillItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billItemId,
      referencedTable: $db.billItems,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillItemsTableOrderingComposer(
            $db: $db,
            $table: $db.billItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SalesReturnItemsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SalesReturnItemsTable> {
  $$SalesReturnItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get nameSnapshot => $composableBuilder(
    column: $table.nameSnapshot,
    builder: (column) => column,
  );

  GeneratedColumn<int> get qtyReturned => $composableBuilder(
    column: $table.qtyReturned,
    builder: (column) => column,
  );

  GeneratedColumn<int> get unitPricePaise => $composableBuilder(
    column: $table.unitPricePaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get refundPaise => $composableBuilder(
    column: $table.refundPaise,
    builder: (column) => column,
  );

  $$SalesReturnsTableAnnotationComposer get salesReturnId {
    final $$SalesReturnsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.salesReturnId,
      referencedTable: $db.salesReturns,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SalesReturnsTableAnnotationComposer(
            $db: $db,
            $table: $db.salesReturns,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$BillItemsTableAnnotationComposer get billItemId {
    final $$BillItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.billItemId,
      referencedTable: $db.billItems,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BillItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.billItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SalesReturnItemsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SalesReturnItemsTable,
          SalesReturnItemRow,
          $$SalesReturnItemsTableFilterComposer,
          $$SalesReturnItemsTableOrderingComposer,
          $$SalesReturnItemsTableAnnotationComposer,
          $$SalesReturnItemsTableCreateCompanionBuilder,
          $$SalesReturnItemsTableUpdateCompanionBuilder,
          (SalesReturnItemRow, $$SalesReturnItemsTableReferences),
          SalesReturnItemRow,
          PrefetchHooks Function({
            bool salesReturnId,
            bool billItemId,
            bool productId,
          })
        > {
  $$SalesReturnItemsTableTableManager(
    _$AppDatabase db,
    $SalesReturnItemsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SalesReturnItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SalesReturnItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SalesReturnItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> salesReturnId = const Value.absent(),
                Value<int> billItemId = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<String> nameSnapshot = const Value.absent(),
                Value<int> qtyReturned = const Value.absent(),
                Value<int> unitPricePaise = const Value.absent(),
                Value<int> refundPaise = const Value.absent(),
              }) => SalesReturnItemsCompanion(
                id: id,
                salesReturnId: salesReturnId,
                billItemId: billItemId,
                productId: productId,
                nameSnapshot: nameSnapshot,
                qtyReturned: qtyReturned,
                unitPricePaise: unitPricePaise,
                refundPaise: refundPaise,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int salesReturnId,
                required int billItemId,
                required int productId,
                required String nameSnapshot,
                required int qtyReturned,
                required int unitPricePaise,
                required int refundPaise,
              }) => SalesReturnItemsCompanion.insert(
                id: id,
                salesReturnId: salesReturnId,
                billItemId: billItemId,
                productId: productId,
                nameSnapshot: nameSnapshot,
                qtyReturned: qtyReturned,
                unitPricePaise: unitPricePaise,
                refundPaise: refundPaise,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SalesReturnItemsTable, SalesReturnItemRow>(
                    table,
                  ),
                  $$SalesReturnItemsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({salesReturnId = false, billItemId = false, productId = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (salesReturnId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.salesReturnId,
                            referencedTable: $$SalesReturnItemsTableReferences
                                ._salesReturnIdTable(db),
                            referencedColumn: $$SalesReturnItemsTableReferences
                                ._salesReturnIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (billItemId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.billItemId,
                            referencedTable: $$SalesReturnItemsTableReferences
                                ._billItemIdTable(db),
                            referencedColumn: $$SalesReturnItemsTableReferences
                                ._billItemIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (productId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.productId,
                            referencedTable: $$SalesReturnItemsTableReferences
                                ._productIdTable(db),
                            referencedColumn: $$SalesReturnItemsTableReferences
                                ._productIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$SalesReturnItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SalesReturnItemsTable,
      SalesReturnItemRow,
      $$SalesReturnItemsTableFilterComposer,
      $$SalesReturnItemsTableOrderingComposer,
      $$SalesReturnItemsTableAnnotationComposer,
      $$SalesReturnItemsTableCreateCompanionBuilder,
      $$SalesReturnItemsTableUpdateCompanionBuilder,
      (SalesReturnItemRow, $$SalesReturnItemsTableReferences),
      SalesReturnItemRow,
      PrefetchHooks Function({
        bool salesReturnId,
        bool billItemId,
        bool productId,
      })
    >;
typedef $$StockWriteoffsTableCreateCompanionBuilder =
    StockWriteoffsCompanion Function({
      Value<int> id,
      required String writeoffNo,
      required int productId,
      Value<int?> supplierId,
      Value<int?> purchaseEntryId,
      required String reasonCode,
      required int qty,
      required int unitCostPaise,
      required int costImpactPaise,
      Value<int> recoveredPaise,
      required int netLossPaise,
      Value<String?> notes,
      required String createdAt,
    });
typedef $$StockWriteoffsTableUpdateCompanionBuilder =
    StockWriteoffsCompanion Function({
      Value<int> id,
      Value<String> writeoffNo,
      Value<int> productId,
      Value<int?> supplierId,
      Value<int?> purchaseEntryId,
      Value<String> reasonCode,
      Value<int> qty,
      Value<int> unitCostPaise,
      Value<int> costImpactPaise,
      Value<int> recoveredPaise,
      Value<int> netLossPaise,
      Value<String?> notes,
      Value<String> createdAt,
    });

final class $$StockWriteoffsTableReferences
    extends
        BaseReferences<_$AppDatabase, $StockWriteoffsTable, StockWriteoffRow> {
  $$StockWriteoffsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ProductsTable _productIdTable(_$AppDatabase db) =>
      db.products.createAlias('stock_writeoffs__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $SuppliersTable _supplierIdTable(_$AppDatabase db) =>
      db.suppliers.createAlias('stock_writeoffs__supplier_id__suppliers__id');

  $$SuppliersTableProcessedTableManager? get supplierId {
    final $_column = $_itemColumn<int>('supplier_id');
    if ($_column == null) return null;
    final manager = $$SuppliersTableTableManager(
      $_db,
      $_db.suppliers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_supplierIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $PurchaseEntriesTable _purchaseEntryIdTable(_$AppDatabase db) => db
      .purchaseEntries
      .createAlias('stock_writeoffs__purchase_entry_id__purchase_entries__id');

  $$PurchaseEntriesTableProcessedTableManager? get purchaseEntryId {
    final $_column = $_itemColumn<int>('purchase_entry_id');
    if ($_column == null) return null;
    final manager = $$PurchaseEntriesTableTableManager(
      $_db,
      $_db.purchaseEntries,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_purchaseEntryIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$StockWriteoffsTableFilterComposer
    extends Composer<_$AppDatabase, $StockWriteoffsTable> {
  $$StockWriteoffsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get writeoffNo => $composableBuilder(
    column: $table.writeoffNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reasonCode => $composableBuilder(
    column: $table.reasonCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unitCostPaise => $composableBuilder(
    column: $table.unitCostPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get costImpactPaise => $composableBuilder(
    column: $table.costImpactPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get recoveredPaise => $composableBuilder(
    column: $table.recoveredPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get netLossPaise => $composableBuilder(
    column: $table.netLossPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$SuppliersTableFilterComposer get supplierId {
    final $$SuppliersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.supplierId,
      referencedTable: $db.suppliers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SuppliersTableFilterComposer(
            $db: $db,
            $table: $db.suppliers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$PurchaseEntriesTableFilterComposer get purchaseEntryId {
    final $$PurchaseEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.purchaseEntryId,
      referencedTable: $db.purchaseEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PurchaseEntriesTableFilterComposer(
            $db: $db,
            $table: $db.purchaseEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$StockWriteoffsTableOrderingComposer
    extends Composer<_$AppDatabase, $StockWriteoffsTable> {
  $$StockWriteoffsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get writeoffNo => $composableBuilder(
    column: $table.writeoffNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reasonCode => $composableBuilder(
    column: $table.reasonCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get qty => $composableBuilder(
    column: $table.qty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unitCostPaise => $composableBuilder(
    column: $table.unitCostPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get costImpactPaise => $composableBuilder(
    column: $table.costImpactPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get recoveredPaise => $composableBuilder(
    column: $table.recoveredPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get netLossPaise => $composableBuilder(
    column: $table.netLossPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$SuppliersTableOrderingComposer get supplierId {
    final $$SuppliersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.supplierId,
      referencedTable: $db.suppliers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SuppliersTableOrderingComposer(
            $db: $db,
            $table: $db.suppliers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$PurchaseEntriesTableOrderingComposer get purchaseEntryId {
    final $$PurchaseEntriesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.purchaseEntryId,
      referencedTable: $db.purchaseEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PurchaseEntriesTableOrderingComposer(
            $db: $db,
            $table: $db.purchaseEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$StockWriteoffsTableAnnotationComposer
    extends Composer<_$AppDatabase, $StockWriteoffsTable> {
  $$StockWriteoffsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get writeoffNo => $composableBuilder(
    column: $table.writeoffNo,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reasonCode => $composableBuilder(
    column: $table.reasonCode,
    builder: (column) => column,
  );

  GeneratedColumn<int> get qty =>
      $composableBuilder(column: $table.qty, builder: (column) => column);

  GeneratedColumn<int> get unitCostPaise => $composableBuilder(
    column: $table.unitCostPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get costImpactPaise => $composableBuilder(
    column: $table.costImpactPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get recoveredPaise => $composableBuilder(
    column: $table.recoveredPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get netLossPaise => $composableBuilder(
    column: $table.netLossPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$SuppliersTableAnnotationComposer get supplierId {
    final $$SuppliersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.supplierId,
      referencedTable: $db.suppliers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SuppliersTableAnnotationComposer(
            $db: $db,
            $table: $db.suppliers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$PurchaseEntriesTableAnnotationComposer get purchaseEntryId {
    final $$PurchaseEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.purchaseEntryId,
      referencedTable: $db.purchaseEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PurchaseEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.purchaseEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$StockWriteoffsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $StockWriteoffsTable,
          StockWriteoffRow,
          $$StockWriteoffsTableFilterComposer,
          $$StockWriteoffsTableOrderingComposer,
          $$StockWriteoffsTableAnnotationComposer,
          $$StockWriteoffsTableCreateCompanionBuilder,
          $$StockWriteoffsTableUpdateCompanionBuilder,
          (StockWriteoffRow, $$StockWriteoffsTableReferences),
          StockWriteoffRow,
          PrefetchHooks Function({
            bool productId,
            bool supplierId,
            bool purchaseEntryId,
          })
        > {
  $$StockWriteoffsTableTableManager(
    _$AppDatabase db,
    $StockWriteoffsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StockWriteoffsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StockWriteoffsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StockWriteoffsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> writeoffNo = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<int?> supplierId = const Value.absent(),
                Value<int?> purchaseEntryId = const Value.absent(),
                Value<String> reasonCode = const Value.absent(),
                Value<int> qty = const Value.absent(),
                Value<int> unitCostPaise = const Value.absent(),
                Value<int> costImpactPaise = const Value.absent(),
                Value<int> recoveredPaise = const Value.absent(),
                Value<int> netLossPaise = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
              }) => StockWriteoffsCompanion(
                id: id,
                writeoffNo: writeoffNo,
                productId: productId,
                supplierId: supplierId,
                purchaseEntryId: purchaseEntryId,
                reasonCode: reasonCode,
                qty: qty,
                unitCostPaise: unitCostPaise,
                costImpactPaise: costImpactPaise,
                recoveredPaise: recoveredPaise,
                netLossPaise: netLossPaise,
                notes: notes,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String writeoffNo,
                required int productId,
                Value<int?> supplierId = const Value.absent(),
                Value<int?> purchaseEntryId = const Value.absent(),
                required String reasonCode,
                required int qty,
                required int unitCostPaise,
                required int costImpactPaise,
                Value<int> recoveredPaise = const Value.absent(),
                required int netLossPaise,
                Value<String?> notes = const Value.absent(),
                required String createdAt,
              }) => StockWriteoffsCompanion.insert(
                id: id,
                writeoffNo: writeoffNo,
                productId: productId,
                supplierId: supplierId,
                purchaseEntryId: purchaseEntryId,
                reasonCode: reasonCode,
                qty: qty,
                unitCostPaise: unitCostPaise,
                costImpactPaise: costImpactPaise,
                recoveredPaise: recoveredPaise,
                netLossPaise: netLossPaise,
                notes: notes,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StockWriteoffsTable, StockWriteoffRow>(table),
                  $$StockWriteoffsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                productId = false,
                supplierId = false,
                purchaseEntryId = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (productId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.productId,
                            referencedTable: $$StockWriteoffsTableReferences
                                ._productIdTable(db),
                            referencedColumn: $$StockWriteoffsTableReferences
                                ._productIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (supplierId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.supplierId,
                            referencedTable: $$StockWriteoffsTableReferences
                                ._supplierIdTable(db),
                            referencedColumn: $$StockWriteoffsTableReferences
                                ._supplierIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (purchaseEntryId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.purchaseEntryId,
                            referencedTable: $$StockWriteoffsTableReferences
                                ._purchaseEntryIdTable(db),
                            referencedColumn: $$StockWriteoffsTableReferences
                                ._purchaseEntryIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$StockWriteoffsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $StockWriteoffsTable,
      StockWriteoffRow,
      $$StockWriteoffsTableFilterComposer,
      $$StockWriteoffsTableOrderingComposer,
      $$StockWriteoffsTableAnnotationComposer,
      $$StockWriteoffsTableCreateCompanionBuilder,
      $$StockWriteoffsTableUpdateCompanionBuilder,
      (StockWriteoffRow, $$StockWriteoffsTableReferences),
      StockWriteoffRow,
      PrefetchHooks Function({
        bool productId,
        bool supplierId,
        bool purchaseEntryId,
      })
    >;
typedef $$PriceHistoryTableCreateCompanionBuilder =
    PriceHistoryCompanion Function({
      Value<int> id,
      required int productId,
      Value<int?> oldPricePaise,
      required int newPricePaise,
      Value<int?> oldCostPaise,
      Value<int?> newCostPaise,
      required String changeSource,
      Value<String?> reason,
      required String changedAt,
    });
typedef $$PriceHistoryTableUpdateCompanionBuilder =
    PriceHistoryCompanion Function({
      Value<int> id,
      Value<int> productId,
      Value<int?> oldPricePaise,
      Value<int> newPricePaise,
      Value<int?> oldCostPaise,
      Value<int?> newCostPaise,
      Value<String> changeSource,
      Value<String?> reason,
      Value<String> changedAt,
    });

final class $$PriceHistoryTableReferences
    extends BaseReferences<_$AppDatabase, $PriceHistoryTable, PriceHistoryRow> {
  $$PriceHistoryTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ProductsTable _productIdTable(_$AppDatabase db) =>
      db.products.createAlias('price_history__product_id__products__id');

  $$ProductsTableProcessedTableManager get productId {
    final $_column = $_itemColumn<int>('product_id')!;

    final manager = $$ProductsTableTableManager(
      $_db,
      $_db.products,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_productIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PriceHistoryTableFilterComposer
    extends Composer<_$AppDatabase, $PriceHistoryTable> {
  $$PriceHistoryTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get oldPricePaise => $composableBuilder(
    column: $table.oldPricePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get newPricePaise => $composableBuilder(
    column: $table.newPricePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get oldCostPaise => $composableBuilder(
    column: $table.oldCostPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get newCostPaise => $composableBuilder(
    column: $table.newCostPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get changeSource => $composableBuilder(
    column: $table.changeSource,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get changedAt => $composableBuilder(
    column: $table.changedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ProductsTableFilterComposer get productId {
    final $$ProductsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableFilterComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PriceHistoryTableOrderingComposer
    extends Composer<_$AppDatabase, $PriceHistoryTable> {
  $$PriceHistoryTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get oldPricePaise => $composableBuilder(
    column: $table.oldPricePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get newPricePaise => $composableBuilder(
    column: $table.newPricePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get oldCostPaise => $composableBuilder(
    column: $table.oldCostPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get newCostPaise => $composableBuilder(
    column: $table.newCostPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get changeSource => $composableBuilder(
    column: $table.changeSource,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get changedAt => $composableBuilder(
    column: $table.changedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ProductsTableOrderingComposer get productId {
    final $$ProductsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableOrderingComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PriceHistoryTableAnnotationComposer
    extends Composer<_$AppDatabase, $PriceHistoryTable> {
  $$PriceHistoryTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get oldPricePaise => $composableBuilder(
    column: $table.oldPricePaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get newPricePaise => $composableBuilder(
    column: $table.newPricePaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get oldCostPaise => $composableBuilder(
    column: $table.oldCostPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get newCostPaise => $composableBuilder(
    column: $table.newCostPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get changeSource => $composableBuilder(
    column: $table.changeSource,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reason =>
      $composableBuilder(column: $table.reason, builder: (column) => column);

  GeneratedColumn<String> get changedAt =>
      $composableBuilder(column: $table.changedAt, builder: (column) => column);

  $$ProductsTableAnnotationComposer get productId {
    final $$ProductsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.productId,
      referencedTable: $db.products,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProductsTableAnnotationComposer(
            $db: $db,
            $table: $db.products,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PriceHistoryTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PriceHistoryTable,
          PriceHistoryRow,
          $$PriceHistoryTableFilterComposer,
          $$PriceHistoryTableOrderingComposer,
          $$PriceHistoryTableAnnotationComposer,
          $$PriceHistoryTableCreateCompanionBuilder,
          $$PriceHistoryTableUpdateCompanionBuilder,
          (PriceHistoryRow, $$PriceHistoryTableReferences),
          PriceHistoryRow,
          PrefetchHooks Function({bool productId})
        > {
  $$PriceHistoryTableTableManager(_$AppDatabase db, $PriceHistoryTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PriceHistoryTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PriceHistoryTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PriceHistoryTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<int?> oldPricePaise = const Value.absent(),
                Value<int> newPricePaise = const Value.absent(),
                Value<int?> oldCostPaise = const Value.absent(),
                Value<int?> newCostPaise = const Value.absent(),
                Value<String> changeSource = const Value.absent(),
                Value<String?> reason = const Value.absent(),
                Value<String> changedAt = const Value.absent(),
              }) => PriceHistoryCompanion(
                id: id,
                productId: productId,
                oldPricePaise: oldPricePaise,
                newPricePaise: newPricePaise,
                oldCostPaise: oldCostPaise,
                newCostPaise: newCostPaise,
                changeSource: changeSource,
                reason: reason,
                changedAt: changedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int productId,
                Value<int?> oldPricePaise = const Value.absent(),
                required int newPricePaise,
                Value<int?> oldCostPaise = const Value.absent(),
                Value<int?> newCostPaise = const Value.absent(),
                required String changeSource,
                Value<String?> reason = const Value.absent(),
                required String changedAt,
              }) => PriceHistoryCompanion.insert(
                id: id,
                productId: productId,
                oldPricePaise: oldPricePaise,
                newPricePaise: newPricePaise,
                oldCostPaise: oldCostPaise,
                newCostPaise: newCostPaise,
                changeSource: changeSource,
                reason: reason,
                changedAt: changedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PriceHistoryTable, PriceHistoryRow>(table),
                  $$PriceHistoryTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({productId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (productId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.productId,
                        referencedTable: $$PriceHistoryTableReferences
                            ._productIdTable(db),
                        referencedColumn: $$PriceHistoryTableReferences
                            ._productIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PriceHistoryTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PriceHistoryTable,
      PriceHistoryRow,
      $$PriceHistoryTableFilterComposer,
      $$PriceHistoryTableOrderingComposer,
      $$PriceHistoryTableAnnotationComposer,
      $$PriceHistoryTableCreateCompanionBuilder,
      $$PriceHistoryTableUpdateCompanionBuilder,
      (PriceHistoryRow, $$PriceHistoryTableReferences),
      PriceHistoryRow,
      PrefetchHooks Function({bool productId})
    >;
typedef $$StaffProfilesTableCreateCompanionBuilder =
    StaffProfilesCompanion Function({
      Value<int> id,
      required String name,
      required String role,
      required String pinHash,
      required int maxDiscountBps,
      Value<bool> canVoidBill,
      Value<bool> canViewKhata,
      Value<bool> canViewCost,
      Value<bool> canManageStaff,
      Value<bool> canEditPrices,
      Value<bool> active,
      required String createdAt,
      required String updatedAt,
    });
typedef $$StaffProfilesTableUpdateCompanionBuilder =
    StaffProfilesCompanion Function({
      Value<int> id,
      Value<String> name,
      Value<String> role,
      Value<String> pinHash,
      Value<int> maxDiscountBps,
      Value<bool> canVoidBill,
      Value<bool> canViewKhata,
      Value<bool> canViewCost,
      Value<bool> canManageStaff,
      Value<bool> canEditPrices,
      Value<bool> active,
      Value<String> createdAt,
      Value<String> updatedAt,
    });

class $$StaffProfilesTableFilterComposer
    extends Composer<_$AppDatabase, $StaffProfilesTable> {
  $$StaffProfilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pinHash => $composableBuilder(
    column: $table.pinHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get maxDiscountBps => $composableBuilder(
    column: $table.maxDiscountBps,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get canVoidBill => $composableBuilder(
    column: $table.canVoidBill,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get canViewKhata => $composableBuilder(
    column: $table.canViewKhata,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get canViewCost => $composableBuilder(
    column: $table.canViewCost,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get canManageStaff => $composableBuilder(
    column: $table.canManageStaff,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get canEditPrices => $composableBuilder(
    column: $table.canEditPrices,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StaffProfilesTableOrderingComposer
    extends Composer<_$AppDatabase, $StaffProfilesTable> {
  $$StaffProfilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pinHash => $composableBuilder(
    column: $table.pinHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get maxDiscountBps => $composableBuilder(
    column: $table.maxDiscountBps,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get canVoidBill => $composableBuilder(
    column: $table.canVoidBill,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get canViewKhata => $composableBuilder(
    column: $table.canViewKhata,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get canViewCost => $composableBuilder(
    column: $table.canViewCost,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get canManageStaff => $composableBuilder(
    column: $table.canManageStaff,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get canEditPrices => $composableBuilder(
    column: $table.canEditPrices,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StaffProfilesTableAnnotationComposer
    extends Composer<_$AppDatabase, $StaffProfilesTable> {
  $$StaffProfilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<String> get pinHash =>
      $composableBuilder(column: $table.pinHash, builder: (column) => column);

  GeneratedColumn<int> get maxDiscountBps => $composableBuilder(
    column: $table.maxDiscountBps,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get canVoidBill => $composableBuilder(
    column: $table.canVoidBill,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get canViewKhata => $composableBuilder(
    column: $table.canViewKhata,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get canViewCost => $composableBuilder(
    column: $table.canViewCost,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get canManageStaff => $composableBuilder(
    column: $table.canManageStaff,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get canEditPrices => $composableBuilder(
    column: $table.canEditPrices,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get active =>
      $composableBuilder(column: $table.active, builder: (column) => column);

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<String> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$StaffProfilesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $StaffProfilesTable,
          StaffProfileRow,
          $$StaffProfilesTableFilterComposer,
          $$StaffProfilesTableOrderingComposer,
          $$StaffProfilesTableAnnotationComposer,
          $$StaffProfilesTableCreateCompanionBuilder,
          $$StaffProfilesTableUpdateCompanionBuilder,
          (
            StaffProfileRow,
            BaseReferences<_$AppDatabase, $StaffProfilesTable, StaffProfileRow>,
          ),
          StaffProfileRow,
          PrefetchHooks Function()
        > {
  $$StaffProfilesTableTableManager(_$AppDatabase db, $StaffProfilesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StaffProfilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StaffProfilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StaffProfilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> role = const Value.absent(),
                Value<String> pinHash = const Value.absent(),
                Value<int> maxDiscountBps = const Value.absent(),
                Value<bool> canVoidBill = const Value.absent(),
                Value<bool> canViewKhata = const Value.absent(),
                Value<bool> canViewCost = const Value.absent(),
                Value<bool> canManageStaff = const Value.absent(),
                Value<bool> canEditPrices = const Value.absent(),
                Value<bool> active = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
                Value<String> updatedAt = const Value.absent(),
              }) => StaffProfilesCompanion(
                id: id,
                name: name,
                role: role,
                pinHash: pinHash,
                maxDiscountBps: maxDiscountBps,
                canVoidBill: canVoidBill,
                canViewKhata: canViewKhata,
                canViewCost: canViewCost,
                canManageStaff: canManageStaff,
                canEditPrices: canEditPrices,
                active: active,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                required String role,
                required String pinHash,
                required int maxDiscountBps,
                Value<bool> canVoidBill = const Value.absent(),
                Value<bool> canViewKhata = const Value.absent(),
                Value<bool> canViewCost = const Value.absent(),
                Value<bool> canManageStaff = const Value.absent(),
                Value<bool> canEditPrices = const Value.absent(),
                Value<bool> active = const Value.absent(),
                required String createdAt,
                required String updatedAt,
              }) => StaffProfilesCompanion.insert(
                id: id,
                name: name,
                role: role,
                pinHash: pinHash,
                maxDiscountBps: maxDiscountBps,
                canVoidBill: canVoidBill,
                canViewKhata: canViewKhata,
                canViewCost: canViewCost,
                canManageStaff: canManageStaff,
                canEditPrices: canEditPrices,
                active: active,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StaffProfilesTable, StaffProfileRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $StaffProfilesTable,
                    StaffProfileRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StaffProfilesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $StaffProfilesTable,
      StaffProfileRow,
      $$StaffProfilesTableFilterComposer,
      $$StaffProfilesTableOrderingComposer,
      $$StaffProfilesTableAnnotationComposer,
      $$StaffProfilesTableCreateCompanionBuilder,
      $$StaffProfilesTableUpdateCompanionBuilder,
      (
        StaffProfileRow,
        BaseReferences<_$AppDatabase, $StaffProfilesTable, StaffProfileRow>,
      ),
      StaffProfileRow,
      PrefetchHooks Function()
    >;
typedef $$CashShiftsTableCreateCompanionBuilder = CashShiftsCompanion Function({
  Value<int> id,
  required String shiftNo,
  Value<int?> staffId,
  required String staffNameSnapshot,
  required String status,
  required String openedAt,
  Value<String?> closedAt,
  required int openingCashPaise,
  Value<String?> openingDenomJson,
  Value<int> cashOutPaise,
  Value<int?> expectedCashPaise,
  Value<int?> countedCashPaise,
  Value<String?> countedDenomJson,
  Value<int?> variancePaise,
  Value<int?> handoverToStaffId,
  Value<String?> handoverToNameSnapshot,
  Value<String?> notes,
});
typedef $$CashShiftsTableUpdateCompanionBuilder = CashShiftsCompanion Function({
  Value<int> id,
  Value<String> shiftNo,
  Value<int?> staffId,
  Value<String> staffNameSnapshot,
  Value<String> status,
  Value<String> openedAt,
  Value<String?> closedAt,
  Value<int> openingCashPaise,
  Value<String?> openingDenomJson,
  Value<int> cashOutPaise,
  Value<int?> expectedCashPaise,
  Value<int?> countedCashPaise,
  Value<String?> countedDenomJson,
  Value<int?> variancePaise,
  Value<int?> handoverToStaffId,
  Value<String?> handoverToNameSnapshot,
  Value<String?> notes,
});

final class $$CashShiftsTableReferences
    extends BaseReferences<_$AppDatabase, $CashShiftsTable, CashShiftRow> {
  $$CashShiftsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $StaffProfilesTable _staffIdTable(_$AppDatabase db) =>
      db.staffProfiles.createAlias('cash_shifts__staff_id__staff_profiles__id');

  $$StaffProfilesTableProcessedTableManager? get staffId {
    final $_column = $_itemColumn<int>('staff_id');
    if ($_column == null) return null;
    final manager = $$StaffProfilesTableTableManager(
      $_db,
      $_db.staffProfiles,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_staffIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $StaffProfilesTable _handoverToStaffIdTable(_$AppDatabase db) => db
      .staffProfiles
      .createAlias('cash_shifts__handover_to_staff_id__staff_profiles__id');

  $$StaffProfilesTableProcessedTableManager? get handoverToStaffId {
    final $_column = $_itemColumn<int>('handover_to_staff_id');
    if ($_column == null) return null;
    final manager = $$StaffProfilesTableTableManager(
      $_db,
      $_db.staffProfiles,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_handoverToStaffIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$CashShiftsTableFilterComposer
    extends Composer<_$AppDatabase, $CashShiftsTable> {
  $$CashShiftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get shiftNo => $composableBuilder(
    column: $table.shiftNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get staffNameSnapshot => $composableBuilder(
    column: $table.staffNameSnapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get openedAt => $composableBuilder(
    column: $table.openedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get closedAt => $composableBuilder(
    column: $table.closedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get openingCashPaise => $composableBuilder(
    column: $table.openingCashPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get openingDenomJson => $composableBuilder(
    column: $table.openingDenomJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cashOutPaise => $composableBuilder(
    column: $table.cashOutPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get expectedCashPaise => $composableBuilder(
    column: $table.expectedCashPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get countedCashPaise => $composableBuilder(
    column: $table.countedCashPaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get countedDenomJson => $composableBuilder(
    column: $table.countedDenomJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get variancePaise => $composableBuilder(
    column: $table.variancePaise,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get handoverToNameSnapshot => $composableBuilder(
    column: $table.handoverToNameSnapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  $$StaffProfilesTableFilterComposer get staffId {
    final $$StaffProfilesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.staffId,
      referencedTable: $db.staffProfiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StaffProfilesTableFilterComposer(
            $db: $db,
            $table: $db.staffProfiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$StaffProfilesTableFilterComposer get handoverToStaffId {
    final $$StaffProfilesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.handoverToStaffId,
      referencedTable: $db.staffProfiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StaffProfilesTableFilterComposer(
            $db: $db,
            $table: $db.staffProfiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CashShiftsTableOrderingComposer
    extends Composer<_$AppDatabase, $CashShiftsTable> {
  $$CashShiftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get shiftNo => $composableBuilder(
    column: $table.shiftNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get staffNameSnapshot => $composableBuilder(
    column: $table.staffNameSnapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get openedAt => $composableBuilder(
    column: $table.openedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get closedAt => $composableBuilder(
    column: $table.closedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get openingCashPaise => $composableBuilder(
    column: $table.openingCashPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get openingDenomJson => $composableBuilder(
    column: $table.openingDenomJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cashOutPaise => $composableBuilder(
    column: $table.cashOutPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get expectedCashPaise => $composableBuilder(
    column: $table.expectedCashPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get countedCashPaise => $composableBuilder(
    column: $table.countedCashPaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get countedDenomJson => $composableBuilder(
    column: $table.countedDenomJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get variancePaise => $composableBuilder(
    column: $table.variancePaise,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get handoverToNameSnapshot => $composableBuilder(
    column: $table.handoverToNameSnapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  $$StaffProfilesTableOrderingComposer get staffId {
    final $$StaffProfilesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.staffId,
      referencedTable: $db.staffProfiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StaffProfilesTableOrderingComposer(
            $db: $db,
            $table: $db.staffProfiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$StaffProfilesTableOrderingComposer get handoverToStaffId {
    final $$StaffProfilesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.handoverToStaffId,
      referencedTable: $db.staffProfiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StaffProfilesTableOrderingComposer(
            $db: $db,
            $table: $db.staffProfiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CashShiftsTableAnnotationComposer
    extends Composer<_$AppDatabase, $CashShiftsTable> {
  $$CashShiftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get shiftNo =>
      $composableBuilder(column: $table.shiftNo, builder: (column) => column);

  GeneratedColumn<String> get staffNameSnapshot => $composableBuilder(
    column: $table.staffNameSnapshot,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get openedAt =>
      $composableBuilder(column: $table.openedAt, builder: (column) => column);

  GeneratedColumn<String> get closedAt =>
      $composableBuilder(column: $table.closedAt, builder: (column) => column);

  GeneratedColumn<int> get openingCashPaise => $composableBuilder(
    column: $table.openingCashPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get openingDenomJson => $composableBuilder(
    column: $table.openingDenomJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get cashOutPaise => $composableBuilder(
    column: $table.cashOutPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get expectedCashPaise => $composableBuilder(
    column: $table.expectedCashPaise,
    builder: (column) => column,
  );

  GeneratedColumn<int> get countedCashPaise => $composableBuilder(
    column: $table.countedCashPaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get countedDenomJson => $composableBuilder(
    column: $table.countedDenomJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get variancePaise => $composableBuilder(
    column: $table.variancePaise,
    builder: (column) => column,
  );

  GeneratedColumn<String> get handoverToNameSnapshot => $composableBuilder(
    column: $table.handoverToNameSnapshot,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  $$StaffProfilesTableAnnotationComposer get staffId {
    final $$StaffProfilesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.staffId,
      referencedTable: $db.staffProfiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StaffProfilesTableAnnotationComposer(
            $db: $db,
            $table: $db.staffProfiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$StaffProfilesTableAnnotationComposer get handoverToStaffId {
    final $$StaffProfilesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.handoverToStaffId,
      referencedTable: $db.staffProfiles,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$StaffProfilesTableAnnotationComposer(
            $db: $db,
            $table: $db.staffProfiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CashShiftsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CashShiftsTable,
          CashShiftRow,
          $$CashShiftsTableFilterComposer,
          $$CashShiftsTableOrderingComposer,
          $$CashShiftsTableAnnotationComposer,
          $$CashShiftsTableCreateCompanionBuilder,
          $$CashShiftsTableUpdateCompanionBuilder,
          (CashShiftRow, $$CashShiftsTableReferences),
          CashShiftRow,
          PrefetchHooks Function({bool staffId, bool handoverToStaffId})
        > {
  $$CashShiftsTableTableManager(_$AppDatabase db, $CashShiftsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CashShiftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CashShiftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CashShiftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> shiftNo = const Value.absent(),
                Value<int?> staffId = const Value.absent(),
                Value<String> staffNameSnapshot = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> openedAt = const Value.absent(),
                Value<String?> closedAt = const Value.absent(),
                Value<int> openingCashPaise = const Value.absent(),
                Value<String?> openingDenomJson = const Value.absent(),
                Value<int> cashOutPaise = const Value.absent(),
                Value<int?> expectedCashPaise = const Value.absent(),
                Value<int?> countedCashPaise = const Value.absent(),
                Value<String?> countedDenomJson = const Value.absent(),
                Value<int?> variancePaise = const Value.absent(),
                Value<int?> handoverToStaffId = const Value.absent(),
                Value<String?> handoverToNameSnapshot = const Value.absent(),
                Value<String?> notes = const Value.absent(),
              }) => CashShiftsCompanion(
                id: id,
                shiftNo: shiftNo,
                staffId: staffId,
                staffNameSnapshot: staffNameSnapshot,
                status: status,
                openedAt: openedAt,
                closedAt: closedAt,
                openingCashPaise: openingCashPaise,
                openingDenomJson: openingDenomJson,
                cashOutPaise: cashOutPaise,
                expectedCashPaise: expectedCashPaise,
                countedCashPaise: countedCashPaise,
                countedDenomJson: countedDenomJson,
                variancePaise: variancePaise,
                handoverToStaffId: handoverToStaffId,
                handoverToNameSnapshot: handoverToNameSnapshot,
                notes: notes,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String shiftNo,
                Value<int?> staffId = const Value.absent(),
                required String staffNameSnapshot,
                required String status,
                required String openedAt,
                Value<String?> closedAt = const Value.absent(),
                required int openingCashPaise,
                Value<String?> openingDenomJson = const Value.absent(),
                Value<int> cashOutPaise = const Value.absent(),
                Value<int?> expectedCashPaise = const Value.absent(),
                Value<int?> countedCashPaise = const Value.absent(),
                Value<String?> countedDenomJson = const Value.absent(),
                Value<int?> variancePaise = const Value.absent(),
                Value<int?> handoverToStaffId = const Value.absent(),
                Value<String?> handoverToNameSnapshot = const Value.absent(),
                Value<String?> notes = const Value.absent(),
              }) => CashShiftsCompanion.insert(
                id: id,
                shiftNo: shiftNo,
                staffId: staffId,
                staffNameSnapshot: staffNameSnapshot,
                status: status,
                openedAt: openedAt,
                closedAt: closedAt,
                openingCashPaise: openingCashPaise,
                openingDenomJson: openingDenomJson,
                cashOutPaise: cashOutPaise,
                expectedCashPaise: expectedCashPaise,
                countedCashPaise: countedCashPaise,
                countedDenomJson: countedDenomJson,
                variancePaise: variancePaise,
                handoverToStaffId: handoverToStaffId,
                handoverToNameSnapshot: handoverToNameSnapshot,
                notes: notes,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CashShiftsTable, CashShiftRow>(table),
                  $$CashShiftsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({staffId = false, handoverToStaffId = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (staffId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.staffId,
                            referencedTable: $$CashShiftsTableReferences
                                ._staffIdTable(db),
                            referencedColumn: $$CashShiftsTableReferences
                                ._staffIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (handoverToStaffId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.handoverToStaffId,
                            referencedTable: $$CashShiftsTableReferences
                                ._handoverToStaffIdTable(db),
                            referencedColumn: $$CashShiftsTableReferences
                                ._handoverToStaffIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$CashShiftsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CashShiftsTable,
      CashShiftRow,
      $$CashShiftsTableFilterComposer,
      $$CashShiftsTableOrderingComposer,
      $$CashShiftsTableAnnotationComposer,
      $$CashShiftsTableCreateCompanionBuilder,
      $$CashShiftsTableUpdateCompanionBuilder,
      (CashShiftRow, $$CashShiftsTableReferences),
      CashShiftRow,
      PrefetchHooks Function({bool staffId, bool handoverToStaffId})
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ShopsTableTableManager get shops =>
      $$ShopsTableTableManager(_db, _db.shops);
  $$ProductsTableTableManager get products =>
      $$ProductsTableTableManager(_db, _db.products);
  $$ProductAliasesTableTableManager get productAliases =>
      $$ProductAliasesTableTableManager(_db, _db.productAliases);
  $$CustomersTableTableManager get customers =>
      $$CustomersTableTableManager(_db, _db.customers);
  $$BillsTableTableManager get bills =>
      $$BillsTableTableManager(_db, _db.bills);
  $$LabelsTableTableManager get labels =>
      $$LabelsTableTableManager(_db, _db.labels);
  $$BillItemsTableTableManager get billItems =>
      $$BillItemsTableTableManager(_db, _db.billItems);
  $$PaymentsTableTableManager get payments =>
      $$PaymentsTableTableManager(_db, _db.payments);
  $$KhataEntriesTableTableManager get khataEntries =>
      $$KhataEntriesTableTableManager(_db, _db.khataEntries);
  $$StockMovementsTableTableManager get stockMovements =>
      $$StockMovementsTableTableManager(_db, _db.stockMovements);
  $$DayClosingsTableTableManager get dayClosings =>
      $$DayClosingsTableTableManager(_db, _db.dayClosings);
  $$SuppliersTableTableManager get suppliers =>
      $$SuppliersTableTableManager(_db, _db.suppliers);
  $$PurchaseEntriesTableTableManager get purchaseEntries =>
      $$PurchaseEntriesTableTableManager(_db, _db.purchaseEntries);
  $$EventLogTableTableManager get eventLog =>
      $$EventLogTableTableManager(_db, _db.eventLog);
  $$ActiveCartHeadersTableTableManager get activeCartHeaders =>
      $$ActiveCartHeadersTableTableManager(_db, _db.activeCartHeaders);
  $$ActiveCartLinesTableTableManager get activeCartLines =>
      $$ActiveCartLinesTableTableManager(_db, _db.activeCartLines);
  $$ParkedCartRecordsTableTableManager get parkedCartRecords =>
      $$ParkedCartRecordsTableTableManager(_db, _db.parkedCartRecords);
  $$PriceListsTableTableManager get priceLists =>
      $$PriceListsTableTableManager(_db, _db.priceLists);
  $$PriceTierRulesTableTableManager get priceTierRules =>
      $$PriceTierRulesTableTableManager(_db, _db.priceTierRules);
  $$CustomerPriceListsTableTableManager get customerPriceLists =>
      $$CustomerPriceListsTableTableManager(_db, _db.customerPriceLists);
  $$PromoSchemesTableTableManager get promoSchemes =>
      $$PromoSchemesTableTableManager(_db, _db.promoSchemes);
  $$PromoSchemeComponentsTableTableManager get promoSchemeComponents =>
      $$PromoSchemeComponentsTableTableManager(_db, _db.promoSchemeComponents);
  $$SalesReturnsTableTableManager get salesReturns =>
      $$SalesReturnsTableTableManager(_db, _db.salesReturns);
  $$SalesReturnItemsTableTableManager get salesReturnItems =>
      $$SalesReturnItemsTableTableManager(_db, _db.salesReturnItems);
  $$StockWriteoffsTableTableManager get stockWriteoffs =>
      $$StockWriteoffsTableTableManager(_db, _db.stockWriteoffs);
  $$PriceHistoryTableTableManager get priceHistory =>
      $$PriceHistoryTableTableManager(_db, _db.priceHistory);
  $$StaffProfilesTableTableManager get staffProfiles =>
      $$StaffProfilesTableTableManager(_db, _db.staffProfiles);
  $$CashShiftsTableTableManager get cashShifts =>
      $$CashShiftsTableTableManager(_db, _db.cashShifts);
}
