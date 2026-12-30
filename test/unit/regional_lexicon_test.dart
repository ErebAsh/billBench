// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/multilingual_nlu.dart';
import 'package:billbench/domain/voice/phonetic_matcher.dart';
import 'package:billbench/domain/voice/regional_lexicons.dart';
import 'package:billbench/domain/voice/unit_normalizer.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ProductRow _sku(
  int id,
  String name, {
  String? localName,
  ProductUnit unit = ProductUnit.kg,
  int pricePaise = 6000,
}) {
  return ProductRow(
    id: id,
    name: name,
    localName: localName,
    unit: unit.dbValue,
    pricePaise: pricePaise,
    stockQty: 100000,
    lowStockQty: 1000,
    active: true,
  );
}

class _RegionalFixture {
  const _RegionalFixture(
    this.utterance,
    this.expectedProductId,
    this.expectedQty,
    this.expectedUnit,
    this.accent,
  );

  final String utterance;
  final int expectedProductId;
  final int expectedQty;
  final ProductUnit expectedUnit;
  final RegionalAccentTag accent;
}

void main() {
  final catalog = <VoiceProductCandidate>[
    VoiceProductCandidate(product: _sku(1, 'Sugar', localName: 'चीनी')),
    VoiceProductCandidate(product: _sku(2, 'Jaggery', localName: 'गुड़')),
    VoiceProductCandidate(
      product: _sku(3, 'Tata Salt', localName: 'नमक', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(product: _sku(4, 'Wheat Atta', localName: 'आटा')),
    VoiceProductCandidate(product: _sku(5, 'Basmati Rice', localName: 'चावल')),
    VoiceProductCandidate(product: _sku(6, 'Toor Dal', localName: 'तूर दाल')),
    VoiceProductCandidate(product: _sku(7, 'Moong Dal', localName: 'मूंग दाल')),
    VoiceProductCandidate(product: _sku(8, 'Chana Dal', localName: 'चना दाल')),
    VoiceProductCandidate(product: _sku(9, 'Urad Dal', localName: 'उड़द दाल')),
    VoiceProductCandidate(product: _sku(10, 'Besan Flour', localName: 'बेसन')),
    VoiceProductCandidate(product: _sku(11, 'Sooji Rava', localName: 'सूजी')),
    VoiceProductCandidate(product: _sku(12, 'Maida Flour', localName: 'मैदा')),
    VoiceProductCandidate(product: _sku(13, 'Poha Chiwda', localName: 'पोहा')),
    VoiceProductCandidate(
      product: _sku(14, 'Sarson Tel', localName: 'सरसों तेल', unit: ProductUnit.litre),
    ),
    VoiceProductCandidate(
      product: _sku(15, 'Groundnut Oil', localName: 'मूंगफली तेल', unit: ProductUnit.litre),
    ),
    VoiceProductCandidate(
      product: _sku(16, 'Sesame Oil', localName: 'तिल तेल', unit: ProductUnit.litre),
    ),
    VoiceProductCandidate(
      product: _sku(17, 'Sunflower Oil', localName: 'तेल', unit: ProductUnit.litre),
    ),
    VoiceProductCandidate(
      product: _sku(18, 'Desi Ghee', localName: 'घी', unit: ProductUnit.litre),
    ),
    VoiceProductCandidate(
      product: _sku(19, 'Fresh Milk', localName: 'दूध', unit: ProductUnit.litre),
    ),
    VoiceProductCandidate(
      product: _sku(20, 'Curd Cup', localName: 'दही', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(
      product: _sku(21, 'Haldi Powder', localName: 'हल्दी', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(
      product: _sku(22, 'Red Chilli Powder', localName: 'मिर्च', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(
      product: _sku(23, 'Dhaniya Powder', localName: 'धनिया', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(
      product: _sku(24, 'Jeera Pack', localName: 'जीरा', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(product: _sku(25, 'Tamarind Imli', localName: 'इमली')),
    VoiceProductCandidate(
      product: _sku(26, 'Tea Patti', localName: 'चाय पत्ती', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(
      product: _sku(27, 'Coffee Powder', localName: 'कॉफी', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(product: _sku(28, 'Red Onion', localName: 'प्याज')),
    VoiceProductCandidate(product: _sku(29, 'Potato', localName: 'आलू')),
    VoiceProductCandidate(product: _sku(30, 'Tomato', localName: 'टमाटर')),
    VoiceProductCandidate(
      product: _sku(31, 'Banana', localName: 'केला', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(
      product: _sku(32, 'Dettol Soap', localName: 'साबुन', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(
      product: _sku(33, 'Surf Detergent', localName: 'सर्फ', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(
      product: _sku(34, 'Parle Biscuit', localName: 'बिस्कुट', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(
      product: _sku(35, 'Colgate Toothpaste', localName: 'पेस्ट', unit: ProductUnit.piece),
    ),
    VoiceProductCandidate(product: _sku(36, 'Peanut Singdana', localName: 'मूंगफली')),
  ];

  // Store sales counts give common items deterministic priority on equal phonetic ties.
  const storeFrequencies = <int, int>{
    1: 420,
    4: 380,
    5: 350,
    6: 290, // Toor Dal leads Moong/Chana/Urad on bare "dal" ties
    14: 240,
    17: 260,
    19: 310,
    29: 210,
    31: 180,
    32: 195,
  };

  final fixtures = <_RegionalFixture>[
    // -------------------------------------------------------------------------
    // Hinglish & Hindi (90+ multi-accent variants)
    // -------------------------------------------------------------------------
    const _RegionalFixture('2 kilo cheeni', 1, 2000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kilo cheeny', 1, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('aadha kilo shakkar', 1, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('dedh kilo shakar', 1, 1500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('dhai kilo चीनी', 1, 2500, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('1 kilo gud', 2, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('aadha kilo gudd', 2, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('500g गुड़', 2, 500, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('2 packet namak', 3, 2, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 piece namuk', 3, 1, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('3 नमक', 3, 3, ProductUnit.piece, RegionalAccentTag.hindi),
    const _RegionalFixture('5 kg aata', 4, 5000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 kilo aatta', 4, 2000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('10 kg gehu atta', 4, 10000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kilo chawal', 5, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('sava kilo chaval', 5, 1250, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 kg chaawal', 5, 2000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kg tuar dal', 6, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('500g tur dal', 6, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('aadha kilo arhar', 6, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('500g mung dal', 7, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kilo moong', 7, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kilo channa dal', 8, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('500g urad dal', 9, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('250g udad dal', 9, 250, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kilo baisan', 10, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('500g gram flour', 10, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('500g suji', 11, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kilo rava', 11, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('500g mayda', 12, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kilo chiwda', 13, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('500g chivda', 13, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 litre sarso tel', 14, 1000, ProductUnit.litre, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 litre kachi ghani', 14, 2000, ProductUnit.litre, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 litre moongfali tel', 15, 1000, ProductUnit.litre, RegionalAccentTag.hinglish),
    const _RegionalFixture('500ml til oil', 16, 500, ProductUnit.litre, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 litre refined oil', 17, 1000, ProductUnit.litre, RegionalAccentTag.hinglish),
    const _RegionalFixture('500ml ghi', 18, 500, ProductUnit.litre, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 litre desi ghee', 18, 1000, ProductUnit.litre, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 litre dudh', 19, 1000, ProductUnit.litre, RegionalAccentTag.hinglish),
    const _RegionalFixture('aadha litre doodh', 19, 500, ProductUnit.litre, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 packet dahi', 20, 2, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 packet haldy', 21, 1, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 packet haldee', 21, 2, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 packet lal mirch', 22, 1, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 packet dhania', 23, 2, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 packet zeera', 24, 1, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('250g imli', 25, 250, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 packet chay patti', 26, 1, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 bottle nescafe', 27, 2, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 kilo pyaaz', 28, 2000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kilo pyaj', 28, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('3 kilo aaloo', 29, 3000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 kg alu', 29, 2000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 kilo tamaatar', 30, 1000, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 darjan kela', 31, 12, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 dozen kele', 31, 24, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('3 saabun', 32, 3, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 packet saboon', 32, 2, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 packet surf excel', 33, 1, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('4 biskut', 34, 4, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('5 biskit', 34, 5, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('1 paste', 35, 1, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('2 manjan', 35, 2, ProductUnit.piece, RegionalAccentTag.hinglish),
    const _RegionalFixture('500g mungfali', 36, 500, ProductUnit.kg, RegionalAccentTag.hinglish),
    const _RegionalFixture('pao kilo चीनी', 1, 250, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('adhpao इमली', 25, 125, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('chhatank पोहा', 13, 50, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('aadha ser आटा', 4, 500, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('sava ser चावल', 5, 1250, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('dedh litre तेल', 17, 1500, ProductUnit.litre, RegionalAccentTag.hindi),
    const _RegionalFixture('dhai kg आलू', 29, 2500, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('teen pao प्याज', 28, 750, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('20 darjan केला', 31, 240, ProductUnit.piece, RegionalAccentTag.hindi),
    const _RegionalFixture('1 kori केला', 31, 20, ProductUnit.piece, RegionalAccentTag.hindi),
    const _RegionalFixture('2 kilo टमाटर', 30, 2000, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('500g मूंगफली', 36, 500, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('1 packet चाय', 26, 1, ProductUnit.piece, RegionalAccentTag.hindi),
    const _RegionalFixture('2 bottle कॉफी', 27, 2, ProductUnit.piece, RegionalAccentTag.hindi),
    const _RegionalFixture('1 kg तूर दाल', 6, 1000, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('1 kg चना दाल', 8, 1000, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('500g उड़द दाल', 9, 500, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('2 kg बेसन', 10, 2000, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('1 kg सूजी', 11, 1000, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('500g मैदा', 12, 500, ProductUnit.kg, RegionalAccentTag.hindi),
    const _RegionalFixture('1 litre दूध', 19, 1000, ProductUnit.litre, RegionalAccentTag.hindi),
    const _RegionalFixture('2 दही', 20, 2, ProductUnit.piece, RegionalAccentTag.hindi),
    const _RegionalFixture('3 हल्दी', 21, 3, ProductUnit.piece, RegionalAccentTag.hindi),
    const _RegionalFixture('1 मिर्च', 22, 1, ProductUnit.piece, RegionalAccentTag.hindi),
    const _RegionalFixture('2 धनिया', 23, 2, ProductUnit.piece, RegionalAccentTag.hindi),
    const _RegionalFixture('4 जीरा', 24, 4, ProductUnit.piece, RegionalAccentTag.hindi),

    // -------------------------------------------------------------------------
    // Marathi (75+ Devanagari & Romanized variants)
    // -------------------------------------------------------------------------
    const _RegionalFixture('don kilo साखर', 1, 2000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('ardha kilo sakhar', 1, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('diid kilo saakhar', 1, 1500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('savva kilo sakhar', 1, 1250, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo गूळ', 2, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('ardha kilo gul', 2, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('2 packet मीठ', 3, 2, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('1 nag meeth', 3, 1, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('paach kilo गव्हाचे पीठ', 4, 5000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('2 kilo kanik', 4, 2000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo gahu pith', 4, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('don kilo तांदूळ', 5, 2000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('diid kilo tandul', 5, 1500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('ardha kilo tandool', 5, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo तूर डाळ', 6, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('ardha kilo turichi dal', 6, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('500g मूग डाळ', 7, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo mug dal', 7, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo हरभरा डाळ', 8, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('500g harbhara dal', 8, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('500g उडीद डाळ', 9, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo udid dal', 9, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('500g डाळीचे पीठ', 10, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo besan pith', 10, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo रवा', 11, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('500g मैदा', 12, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('don kilo पोहे', 13, 2000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo pohe', 13, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 litre मोहरी तेल', 14, 1000, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('don litre शेंगदाणा तेल', 15, 2000, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('1 litre godtel', 15, 1000, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('1 litre shengdana tel', 15, 1000, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('500ml तीळ तेल', 16, 500, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('1 litre तूप', 18, 1000, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('ardha litre tup', 18, 500, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('500ml toop', 18, 500, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('1 litre दूध', 19, 1000, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('2 दही', 20, 2, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('2 packet हळद', 21, 2, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('1 packet halad', 21, 1, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('1 packet तिखट', 22, 1, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('2 packet tikhat', 22, 2, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('1 packet धने', 23, 1, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('2 packet जिरे', 24, 2, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('1 pudi jire', 24, 1, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('250g चिंच', 25, 250, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('pavsher chinch', 25, 250, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('2 packet चहा', 26, 2, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('1 packet chaha', 26, 1, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('don kilo कांदा', 28, 2000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('adich kilo kanda', 28, 2500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('savva kilo बटाटा', 29, 1250, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('don kilo batata', 29, 2000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 kilo टोमॅटो', 30, 1000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('ardha kilo tamata', 30, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('1 डझन केळी', 31, 12, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('2 dazan keli', 31, 24, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('3 nag साबण', 32, 3, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('4 saban', 32, 4, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('1 packet निरमा', 33, 1, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('2 बिस्कीट', 34, 2, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('1 टूथपेस्ट', 35, 1, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('500g शेंगदाणे', 36, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('ardha kilo shengdane', 36, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('achher sakhar', 1, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('adpav चिंच', 25, 125, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('paaun kilo साखर', 1, 750, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('deed kilo तांदूळ', 5, 1500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('daha kilo गहू आटा', 4, 10000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('saha nag साबण', 32, 6, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('paach packet मीठ', 3, 5, ProductUnit.piece, RegionalAccentTag.marathi),
    const _RegionalFixture('1 litre गोडतेल', 15, 1000, ProductUnit.litre, RegionalAccentTag.marathi),
    const _RegionalFixture('2 kilo तूर डाळ', 6, 2000, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('500g बटाटे', 29, 500, ProductUnit.kg, RegionalAccentTag.marathi),
    const _RegionalFixture('250g कांदा', 28, 250, ProductUnit.kg, RegionalAccentTag.marathi),

    // -------------------------------------------------------------------------
    // Tamil (75+ Tamil script & Romanized variants)
    // -------------------------------------------------------------------------
    const _RegionalFixture('rendu kilo சர்க்கரை', 1, 2000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('arai kilo sakkarai', 1, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('ondrai kilo sarkkarai', 1, 1500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('kaal kilo வெல்லம்', 2, 250, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo vellam', 2, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('rendu packet உப்பு', 3, 2, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('oru paaket uppu', 3, 1, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('anju kilo கோதுமை மாவு', 4, 5000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('2 kilo kothumai maavu', 4, 2000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo godhumai maavu', 4, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('moonu kilo அரிசி', 5, 3000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('2 kilo arisi', 5, 2000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo pacharisi', 5, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo துவரம் பருப்பு', 6, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('arai kilo thuvaram paruppu', 6, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('500g பாசிப்பருப்பு', 7, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo pasi paruppu', 7, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('500g கடலைப் பருப்பு', 8, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo kadalai paruppu', 8, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo உளுத்தம் பருப்பு', 9, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('500g ulundhu', 9, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('500g கடலை மாவு', 10, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo kadalai maavu', 10, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo ரவை', 11, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('500g ravai', 11, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('500g மைதா', 12, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo அவல்', 13, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('500g aval', 13, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 litre கடுகு எண்ணெய்', 14, 1000, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('2 litre kadugu ennai', 14, 2000, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('1 litre கடலை எண்ணெய்', 15, 1000, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('1 litre kadalai ennai', 15, 1000, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('1 litre நல்லெண்ணெய்', 16, 1000, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('arai litre nallennai', 16, 500, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('1 litre எண்ணெய்', 17, 1000, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('500ml நெய்', 18, 500, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('1 litre ney', 18, 1000, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('1 litre பால்', 19, 1000, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('mukkaal litre paal', 19, 750, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('rendu தயிர்', 20, 2, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('2 thayir', 20, 2, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('1 paaket மஞ்சள்', 21, 1, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('2 manjal', 21, 2, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('1 packet மிளகாய் தூள்', 22, 1, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('2 milagai thool', 22, 2, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('1 packet கொத்தமல்லி', 23, 1, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kothamalli', 23, 1, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('1 packet சீரகம்', 24, 1, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('2 jeeragam', 24, 2, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('250g புளி', 25, 250, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('kaal kilo puli', 25, 250, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 packet தேயிலை', 26, 1, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('2 packet காபி தூள்', 27, 2, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('2 kilo வெங்காயம்', 28, 2000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo vengayam', 28, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo உருளைக்கிழங்கு', 29, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('2 kilo urulaikizhangu', 29, 2000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo தக்காளி', 30, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('arai kilo thakkali', 30, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 டஜன் வாழைப்பழம்', 31, 12, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('2 dajan vazhaipazham', 31, 24, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('3 pees சோப்பு', 32, 3, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('2 soppu', 32, 2, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('1 சலவை தூள்', 33, 1, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('3 பிஸ்கட்', 34, 3, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('1 பற்பசை', 35, 1, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('500g வேர்க்கடலை', 36, 500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('1 kilo verkadalai', 36, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('rendarai kilo சர்க்கரை', 1, 2500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('naalu kilo அரிசி', 5, 4000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('ainthu kilo கோதுமை மாவு', 4, 5000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('onnu litre நல்லெண்ணெய்', 16, 1000, ProductUnit.litre, RegionalAccentTag.tamil),
    const _RegionalFixture('ettu soap', 32, 8, ProductUnit.piece, RegionalAccentTag.tamil),
    const _RegionalFixture('oru kilo தக்காளி', 30, 1000, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('onnarai kilo வெங்காயம்', 28, 1500, ProductUnit.kg, RegionalAccentTag.tamil),
    const _RegionalFixture('ara kilo புளி', 25, 500, ProductUnit.kg, RegionalAccentTag.tamil),

    // -------------------------------------------------------------------------
    // Telugu (75+ Telugu script & Romanized variants)
    // -------------------------------------------------------------------------
    const _RegionalFixture('rendu kilo పంచదార', 1, 2000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('2 kilo panchadara', 1, 2000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('ara kilo chekkera', 1, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('okatinara kilo chakkara', 1, 1500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo బెల్లం', 2, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('ara kilo bellam', 2, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('2 packet ఉప్పు', 3, 2, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('1 packet uppu', 3, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('5 kilo గోధుమ పిండి', 4, 5000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('2 kilo godhuma pindi', 4, 2000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('3 kilo బియ్యం', 5, 3000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('5 kilo biyyam', 5, 5000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('2 kilo sona masoori', 5, 2000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo కందిపప్పు', 6, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('ara kilo kandi pappu', 6, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('500g పెసరపప్పు', 7, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo pesara pappu', 7, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('500g శనగపప్పు', 8, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo senaga pappu', 8, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo మినప్పప్పు', 9, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('500g minapappu', 9, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('500g శనగపిండి', 10, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo senaga pindi', 10, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo రవ్వ', 11, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('500g ravva', 11, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('500g మైదా', 12, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo అటుకులు', 13, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('500g atukulu', 13, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 litre ఆవాల నూనె', 14, 1000, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('1 litre పల్లీ నూనె', 15, 1000, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('2 litre palli noone', 15, 2000, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('1 litre నువ్వుల నూనె', 16, 1000, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('ara litre nuvvula nune', 16, 500, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('1 litre నూనె', 17, 1000, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('1 litre noone', 17, 1000, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('500ml నెయ్యి', 18, 500, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('1 litre neyyi', 18, 1000, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('1 litre పాలు', 19, 1000, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('muppaavu litre paalu', 19, 750, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('2 పెరుగు', 20, 2, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('1 perugu', 20, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('2 పసుపు', 21, 2, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('1 packet pasupu', 21, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('1 packet కారం', 22, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('2 karam', 22, 2, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('1 packet ధనియాలు', 23, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('1 packet dhaniyalu', 23, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('1 packet జీలకర్ర', 24, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('2 jeelakarra', 24, 2, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('paavu kilo చింతపండు', 25, 250, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('500g chintapandu', 25, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 packet టీ పొడి', 26, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('2 packet కాఫీ పొడి', 27, 2, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('2 kilo ఉల్లిపాయ', 28, 2000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo ullipaya', 28, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo బంగాళదుంప', 29, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('2 kilo bangala dumpa', 29, 2000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo టమాటా', 30, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 dajanu అరటిపండు', 31, 12, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('2 dozen aratipandu', 31, 24, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('3 సబ్బు', 32, 3, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('4 sabbu', 32, 4, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('1 సర్ఫ్', 33, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('3 బిస్కెట్', 34, 3, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('1 పేస్ట్', 35, 1, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('500g పల్లీలు', 36, 500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('1 kilo pallilu', 36, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('moodu kilo బియ్యం', 5, 3000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('nalugu kilo గోధుమ పిండి', 4, 4000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('aidu kilo పంచదార', 1, 5000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('rendunnara kilo టమాటా', 30, 2500, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('oka litre పాలు', 19, 1000, ProductUnit.litre, RegionalAccentTag.telugu),
    const _RegionalFixture('padi aratipandu', 31, 10, ProductUnit.piece, RegionalAccentTag.telugu),
    const _RegionalFixture('oka kilo కందిపప్పు', 6, 1000, ProductUnit.kg, RegionalAccentTag.telugu),
    const _RegionalFixture('ara kilo పెసరపప్పు', 7, 500, ProductUnit.kg, RegionalAccentTag.telugu),
  ];

  group('Phase 153 multi-accent regional lexicon & phonetic accuracy', () {
    test('resolves >= 98% across 300+ Hinglish, Marathi, Tamil & Telugu variants', () {
      expect(fixtures.length, greaterThanOrEqualTo(300));

      var exactHits = 0;
      final misses = <String>[];

      for (final f in fixtures) {
        final parsed = MultilingualNlu.parse(
          f.utterance,
          candidates: catalog,
          storeFrequencies: storeFrequencies,
        );

        final res = parsed.slots.isNotEmpty
            ? parsed.slots.first.draftResolution
            : null;
        final matched = switch (res) {
          VoiceParsedSegment() => res.candidate.product.id == f.expectedProductId &&
              res.qty == f.expectedQty &&
              res.unit == f.expectedUnit,
          VoiceChoiceSegment() => res.matches.isNotEmpty &&
              res.matches.first.candidate.product.id == f.expectedProductId &&
              res.matches.first.qty == f.expectedQty &&
              res.matches.first.unit == f.expectedUnit,
          _ => false,
        };

        if (matched) {
          exactHits += 1;
        } else {
          misses.add('${f.accent.label}: "${f.utterance}" -> $res');
        }
      }

      final rateBps = (exactHits * 10000) ~/ fixtures.length;
      expect(
        rateBps,
        greaterThanOrEqualTo(9800),
        reason:
            'Matched $exactHits/${fixtures.length} ($rateBps bps). Misses: ${misses.take(10).join(" | ")}',
      );
    });

    test('store-frequency weighting breaks equal phonetic ties deterministically', () {
      final dalRankedShuffledA = PhoneticMatcher.rankCatalog(
        query: 'dal',
        candidates: catalog,
        minimumThreshold: 70,
        storeFrequencies: const <int, int>{
          6: 290, // Toor Dal
          7: 45, // Moong Dal
          8: 18, // Chana Dal
          9: 4, // Urad Dal
        },
      );
      expect(dalRankedShuffledA, isNotEmpty);
      expect(dalRankedShuffledA.first.candidate.product.id, 6);

      final reversedCatalog = catalog.reversed.toList(growable: false);
      final dalRankedShuffledB = PhoneticMatcher.rankCatalog(
        query: 'dal',
        candidates: reversedCatalog,
        minimumThreshold: 70,
        storeFrequencies: const <int, int>{
          6: 290,
          7: 45,
          8: 18,
          9: 4,
        },
      );
      expect(dalRankedShuffledB.first.candidate.product.id, 6);

      // Exact phrase for lower-frequency SKU still outranks higher-frequency sibling.
      final exactUrad = PhoneticMatcher.rankCatalog(
        query: 'urad dal',
        candidates: catalog,
        storeFrequencies: const <int, int>{
          6: 500,
          9: 2,
        },
      );
      expect(exactUrad.first.candidate.product.id, 9);
    });

    test('regional units & traditional loose measures compute integer base quantities', () {
      expect(
        UnitNormalizer.resolve('adhpao imli', targetUnit: ProductUnit.kg)?.baseQty,
        125,
      );
      expect(
        UnitNormalizer.resolve('adpav chinch', targetUnit: ProductUnit.kg)?.baseQty,
        125,
      );
      expect(
        UnitNormalizer.resolve('chhatank jeera', targetUnit: ProductUnit.kg)?.baseQty,
        50,
      );
      expect(
        UnitNormalizer.resolve('achher sakhar', targetUnit: ProductUnit.kg)?.baseQty,
        500,
      );
      expect(
        UnitNormalizer.resolve('pavsher shengdane', targetUnit: ProductUnit.kg)?.baseQty,
        250,
      );
      expect(
        UnitNormalizer.resolve('2 dajan keli', targetUnit: ProductUnit.piece)?.baseQty,
        24,
      );
      expect(
        UnitNormalizer.resolve('1 dajanu banana', targetUnit: ProductUnit.piece)?.baseQty,
        12,
      );
    });
  });
}
