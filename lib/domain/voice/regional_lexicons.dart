// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';

/// Spoken regional dialect/accent bucket covered by [RegionalLexicons] (`Phase 153`).
enum RegionalAccentTag {
  hindi('Hindi'),
  hinglish('Hinglish'),
  marathi('Marathi'),
  tamil('Tamil'),
  telugu('Telugu');

  const RegionalAccentTag(this.label);

  final String label;
}

/// Loose regional weight/measure shortcut resolved in exact integer base units (`g` / `ml`).
class RegionalMeasureSpec {
  const RegionalMeasureSpec({
    required this.token,
    required this.milliUnits,
    required this.unitKind,
    required this.accent,
  });

  final String token;

  /// Exact integer magnitude scaled by `1000` (e.g. `125` = `125 g`, `250` = `250 g/ml`).
  final int milliUnits;
  final VoiceUnitKind unitKind;
  final RegionalAccentTag accent;
}

/// Multilingual synonym cluster anchoring a common Indian kirana SKU (`Phase 153`).
class RegionalStapleCluster {
  const RegionalStapleCluster({
    required this.clusterId,
    required this.canonicalTerm,
    required this.defaultUnit,
    required this.terms,
  });

  final String clusterId;
  final String canonicalTerm;
  final ProductUnit defaultUnit;
  final Map<RegionalAccentTag, List<String>> terms;

  List<String> get allNormalizedTerms {
    final seen = <String>{};
    final out = <String>[canonicalTerm.toLowerCase()];
    seen.add(canonicalTerm.toLowerCase());
    for (final list in terms.values) {
      for (final raw in list) {
        final norm = VoiceNumberLexicon.normalizeText(raw);
        if (norm.isNotEmpty && seen.add(norm)) {
          out.add(norm);
        }
      }
    }
    return out;
  }
}

/// Deterministic match metadata returned when resolving a regional kirana term.
class RegionalStapleMatch {
  const RegionalStapleMatch({
    required this.cluster,
    required this.matchedVariant,
    required this.accent,
  });

  final RegionalStapleCluster cluster;
  final String matchedVariant;
  final RegionalAccentTag accent;
}

/// Pure-Dart multi-accent lexicon pack for Hinglish, Marathi, Tamil & Telugu (`Phase 153`).
abstract final class RegionalLexicons {
  /// Expanded regional fraction, unit, container, and suffix shortcuts normalized into
  /// canonical BillBench token sequences consumable by [UnitNormalizer] & [MultilingualNlu].
  static const Map<String, String> unitAndFractionRewrites = <String, String>{
    // Marathi units & fractions (Devanagari & Romanized)
    'पावशेर': 'pav',
    'pavsher': 'pav',
    'paavsher': 'pav',
    'अधपाव': 'adhpao',
    'अर्धापाव': 'adhpao',
    'adpav': 'adhpao',
    'ardhapav': 'adhpao',
    'अच्छेर': 'achher',
    'achher': 'achher',
    'सव्वा': 'sava',
    'savva': 'sava',
    'saava': 'sava',
    'दीड': 'dedh',
    'diid': 'dedh',
    'deed': 'dedh',
    'अडीच': 'dhai',
    'adich': 'dhai',
    'adeech': 'dhai',
    'पाऊण': 'pauna',
    'paoon': 'pauna',
    'paaun': 'pauna',
    'साडे': 'sadhe',
    'sade': 'sadhe',
    'साडेतीन': 'sadhe 3',
    'साडेचार': 'sadhe 4',
    'नग': 'piece',
    'nag': 'piece',
    'जुडी': 'piece',
    'judi': 'piece',
    'गड्डी': 'piece',
    'gaddi': 'piece',
    'पुडी': 'packet',
    'pudi': 'packet',
    'डबा': 'piece',
    'daba': 'piece',
    'dabba': 'piece',
    'डझन': 'darjan',
    'dazan': 'darjan',
    'dazhan': 'darjan',

    // Hindi / Marwari traditional measures & containers
    'छटांक': 'chhatank',
    'chhatank': 'chhatank',
    'chatank': 'chhatank',
    'adhpao': 'adhpao',
    'adhpaav': 'adhpao',
    'सवाया': 'sava',
    'सवा': 'sava',
    'पौना': 'pauna',
    'शीशी': 'bottle',
    'shishi': 'bottle',
    'बोतल': 'bottle',
    'बोटल': 'bottle',
    'पैकेट': 'packet',
    'पॅकेट': 'packet',
    'पाउच': 'packet',
    'pungi': 'packet',
    'पोंगी': 'packet',
    'पेटी': 'piece',
    'peti': 'piece',
    'कट्टा': 'piece',
    'katta': 'piece',

    // Tamil units, fractions & measures (Script & Romanized)
    'கால்': 'pav',
    'kaal': 'pav',
    'kaall': 'pav',
    'அரை': 'aadha',
    'arai': 'aadha',
    'araa': 'aadha',
    'முக்கால்': 'pauna',
    'mukkaal': 'pauna',
    'mukkal': 'pauna',
    'ஒன்றரை': 'dedh',
    'ondrai': 'dedh',
    'onnarai': 'dedh',
    'ரெண்டரை': 'dhai',
    'rendarai': 'dhai',
    'rendrai': 'dhai',
    'கட்டு': 'piece',
    'kattu': 'piece',
    'பாக்கெட்': 'packet',
    'paaket': 'packet',
    'pocket': 'packet',
    'பீஸ்': 'piece',
    'pees': 'piece',
    'பாட்டில்': 'bottle',
    'baatil': 'bottle',
    'டஜன்': 'darjan',
    'dajan': 'darjan',
    'படி': 'ser',
    'padi': 'ser',
    'லிட்டர்': 'litre',
    'litar': 'litre',
    'littar': 'litre',
    'கிராம்': 'gram',
    'graam': 'gram',
    'கிலோ': 'kg',
    'kelo': 'kg',

    // Telugu units, fractions & measures (Script & Romanized)
    'పావు': 'pav',
    'paavu': 'pav',
    'pavu': 'pav',
    'అర': 'aadha',
    'ara': 'aadha',
    'ముప్పావు': 'pauna',
    'muppaavu': 'pauna',
    'muppavu': 'pauna',
    'ఒకటిన్నర': 'dedh',
    'okatinara': 'dedh',
    'okatinarra': 'dedh',
    'ఒకటినర': 'dedh',
    'రెండున్నర': 'dhai',
    'rendunnara': 'dhai',
    'rendunara': 'dhai',
    'మూడున్నర': 'sadhe 3',
    'moodunnara': 'sadhe 3',
    'కట్టు': 'piece',
    'పొట్లం': 'packet',
    'pottlam': 'packet',
    'potlam': 'packet',
    'డబ్బా': 'piece',
    'సీసా': 'bottle',
    'seesa': 'bottle',
    'ప్యాకెట్': 'packet',
    'pyaket': 'packet',
    'డజను': 'darjan',
    'dajanu': 'darjan',
    'కిలో': 'kg',
    'కిలోలు': 'kg',
    'గ్రాము': 'gram',
    'గ్రాములు': 'gram',
    'gramu': 'gram',
    'gramulu': 'gram',
    'లీటరు': 'litre',
    'లీటర్లు': 'litre',
    'litaru': 'litre',
    'leteru': 'litre',
    'లీటర్': 'litre',
  };

  /// Traditional small loose weights mapped to exact integer milli-units (`g` / `ml`).
  static const Map<String, RegionalMeasureSpec> looseMeasures =
      <String, RegionalMeasureSpec>{
    'adhpao': RegionalMeasureSpec(
      token: 'adhpao',
      milliUnits: 125,
      unitKind: VoiceUnitKind.kilogram,
      accent: RegionalAccentTag.hindi,
    ),
    'chhatank': RegionalMeasureSpec(
      token: 'chhatank',
      milliUnits: 50,
      unitKind: VoiceUnitKind.kilogram,
      accent: RegionalAccentTag.hindi,
    ),
    'achher': RegionalMeasureSpec(
      token: 'achher',
      milliUnits: 500,
      unitKind: VoiceUnitKind.kilogram,
      accent: RegionalAccentTag.marathi,
    ),
    'pavsher': RegionalMeasureSpec(
      token: 'pavsher',
      milliUnits: 250,
      unitKind: VoiceUnitKind.kilogram,
      accent: RegionalAccentTag.marathi,
    ),
  };

  /// Expanded 45+ core Indian kirana SKU clusters spanning Hinglish, Hindi, Marathi,
  /// Tamil, and Telugu spellings & STT homophone variations.
  static const List<RegionalStapleCluster> stapleClusters =
      <RegionalStapleCluster>[
    RegionalStapleCluster(
      clusterId: 'sugar',
      canonicalTerm: 'sugar',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['चीनी', 'शक्कर', 'सकर'],
        RegionalAccentTag.hinglish: <String>['cheeni', 'chini', 'cheeny', 'shakkar', 'shakar'],
        RegionalAccentTag.marathi: <String>['साखर', 'sakhar', 'saakhar', 'sakar'],
        RegionalAccentTag.tamil: <String>['சர்க்கரை', 'சக்கரை', 'sakkarai', 'sarkkarai', 'sakara', 'sakkara'],
        RegionalAccentTag.telugu: <String>['పంచదార', 'చక్కెర', 'panchadara', 'chekkera', 'chakkara', 'panchedara'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'jaggery',
      canonicalTerm: 'jaggery',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['गुड़', 'गुड'],
        RegionalAccentTag.hinglish: <String>['gud', 'gur', 'gudd'],
        RegionalAccentTag.marathi: <String>['गूळ', 'gul', 'gool'],
        RegionalAccentTag.tamil: <String>['வெல்லம்', 'vellam', 'bellam'],
        RegionalAccentTag.telugu: <String>['బెల్లం', 'bellam'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'salt',
      canonicalTerm: 'salt',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['नमक', 'टाटा नमक'],
        RegionalAccentTag.hinglish: <String>['namak', 'tata salt', 'tata namak', 'namuk'],
        RegionalAccentTag.marathi: <String>['मीठ', 'meeth', 'mith'],
        RegionalAccentTag.tamil: <String>['உப்பு', 'uppu', 'upu'],
        RegionalAccentTag.telugu: <String>['ఉప్పు', 'uppu', 'upu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'rock_salt',
      canonicalTerm: 'rock salt',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['सेंधा नमक', 'काला नमक'],
        RegionalAccentTag.hinglish: <String>['sendha namak', 'kala namak'],
        RegionalAccentTag.marathi: <String>['सैंधव मीठ', 'saindhav meeth'],
        RegionalAccentTag.tamil: <String>['இந்துப்பு', 'induppu'],
        RegionalAccentTag.telugu: <String>['సైంధవ లవణం', 'kalluppu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'wheat_flour',
      canonicalTerm: 'wheat flour',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['आटा', 'गेहूं आटा', 'चक्की आटा'],
        RegionalAccentTag.hinglish: <String>['atta', 'aata', 'aatta', 'gehu atta', 'wheat atta', 'aashirvaad'],
        RegionalAccentTag.marathi: <String>['गव्हाचे पीठ', 'कणिक', 'kanik', 'gahu pith', 'gavhache peeth'],
        RegionalAccentTag.tamil: <String>['கோதுமை மாவு', 'kothumai maavu', 'godhumai maavu', 'godhumai'],
        RegionalAccentTag.telugu: <String>['గోధుమ పిండి', 'godhuma pindi', 'godhumapindi'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'rice',
      canonicalTerm: 'rice',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['चावल', 'बासमती चावल', 'बासमती'],
        RegionalAccentTag.hinglish: <String>['chawal', 'chaval', 'chaawal', 'basmati', 'basmati rice'],
        RegionalAccentTag.marathi: <String>['तांदूळ', 'tandul', 'tandool'],
        RegionalAccentTag.tamil: <String>['அரிசி', 'பச்சரிசி', 'arisi', 'pacharisi', 'ponni arisi'],
        RegionalAccentTag.telugu: <String>['బియ్యం', 'సోనా మసూరి', 'biyyam', 'sona masoori'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'toor_dal',
      canonicalTerm: 'toor dal',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['तूर दाल', 'अरहर दाल', 'अरहर'],
        RegionalAccentTag.hinglish: <String>['toor dal', 'tur dal', 'tuar dal', 'arhar dal', 'arhar', 'tuvar dal'],
        RegionalAccentTag.marathi: <String>['तूर डाळ', 'tur dal', 'turichi dal'],
        RegionalAccentTag.tamil: <String>['துவரம் பருப்பு', 'துவரை பருப்பு', 'thuvaram paruppu', 'tuvaram paruppu', 'thuvaram'],
        RegionalAccentTag.telugu: <String>['కందిపప్పు', 'కంది పప్పు', 'kandi pappu', 'kandipappu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'moong_dal',
      canonicalTerm: 'moong dal',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['मूंग दाल', 'मूंग'],
        RegionalAccentTag.hinglish: <String>['moong dal', 'mung dal', 'mung', 'moong'],
        RegionalAccentTag.marathi: <String>['मूग डाळ', 'mug dal', 'moog dal'],
        RegionalAccentTag.tamil: <String>['பாசிப்பருப்பு', 'pasi paruppu', 'paasi paruppu'],
        RegionalAccentTag.telugu: <String>['పెసరపప్పు', 'పెసర పప్పు', 'pesara pappu', 'pesarapappu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'chana_dal',
      canonicalTerm: 'chana dal',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['चना दाल'],
        RegionalAccentTag.hinglish: <String>['chana dal', 'channa dal'],
        RegionalAccentTag.marathi: <String>['हरभरा डाळ', 'chana dal', 'harbhara dal'],
        RegionalAccentTag.tamil: <String>['கடலைப் பருப்பு', 'kadalai paruppu'],
        RegionalAccentTag.telugu: <String>['శనగపప్పు', 'senaga pappu', 'shanaga pappu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'urad_dal',
      canonicalTerm: 'urad dal',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['उड़द दाल'],
        RegionalAccentTag.hinglish: <String>['urad dal', 'udad dal'],
        RegionalAccentTag.marathi: <String>['उडीद डाळ', 'udid dal'],
        RegionalAccentTag.tamil: <String>['உளுத்தம் பருப்பு', 'ulundhu', 'ulutham paruppu'],
        RegionalAccentTag.telugu: <String>['మినప్పప్పు', 'minapappu', 'minapa pappu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'besan',
      canonicalTerm: 'besan',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['बेसन', 'चना बेसन'],
        RegionalAccentTag.hinglish: <String>['besan', 'baisan', 'gram flour', 'chana besan', 'besan flour'],
        RegionalAccentTag.marathi: <String>['बेसन', 'डाळीचे पीठ', 'besan pith'],
        RegionalAccentTag.tamil: <String>['கடலை மாவு', 'kadalai maavu'],
        RegionalAccentTag.telugu: <String>['శనగపిండి', 'senaga pindi', 'shanagapindi'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'sooji_rava',
      canonicalTerm: 'sooji',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['सूजी', 'रवा'],
        RegionalAccentTag.hinglish: <String>['sooji', 'suji', 'rava', 'semolina', 'bombay rava'],
        RegionalAccentTag.marathi: <String>['रवा', 'rava', 'suji'],
        RegionalAccentTag.tamil: <String>['ரவை', 'ravai', 'rava'],
        RegionalAccentTag.telugu: <String>['బొంబాయి రవ్వ', 'రవ్వ', 'ravva', 'suji ravva'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'maida',
      canonicalTerm: 'maida',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['मैदा'],
        RegionalAccentTag.hinglish: <String>['maida', 'mayda', 'maida flour'],
        RegionalAccentTag.marathi: <String>['मैदा', 'maida'],
        RegionalAccentTag.tamil: <String>['மைதா', 'மைதா மாவு', 'maida maavu', 'maidha'],
        RegionalAccentTag.telugu: <String>['మైదా', 'మైదా పిండి', 'maida pindi'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'poha',
      canonicalTerm: 'poha',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['पोहा', 'चिवड़ा', 'चूड़ा'],
        RegionalAccentTag.hinglish: <String>['poha', 'chiwda', 'chivda', 'flattened rice'],
        RegionalAccentTag.marathi: <String>['पोहे', 'कांदे पोहे', 'pohe', 'poha'],
        RegionalAccentTag.tamil: <String>['அவல்', 'aval'],
        RegionalAccentTag.telugu: <String>['అటుకులు', 'atukulu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'mustard_oil',
      canonicalTerm: 'mustard oil',
      defaultUnit: ProductUnit.litre,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['सरसों तेल', 'सरसों का तेल', 'कड़वा तेल'],
        RegionalAccentTag.hinglish: <String>['sarson tel', 'sarso tel', 'mustard oil', 'kachi ghani'],
        RegionalAccentTag.marathi: <String>['मोहरी तेल', 'mohari tel'],
        RegionalAccentTag.tamil: <String>['கடுகு எண்ணெய்', 'kadugu ennai'],
        RegionalAccentTag.telugu: <String>['ఆవాల నూనె', 'avala noone'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'groundnut_oil',
      canonicalTerm: 'groundnut oil',
      defaultUnit: ProductUnit.litre,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['मूंगफली तेल'],
        RegionalAccentTag.hinglish: <String>['groundnut oil', 'peanut oil', 'moongfali tel'],
        RegionalAccentTag.marathi: <String>['शेंगदाणा तेल', 'गोडतेल', 'shengdana tel', 'godtel'],
        RegionalAccentTag.tamil: <String>['கடலை எண்ணெய்', 'kadalai ennai'],
        RegionalAccentTag.telugu: <String>['వేరుశనగ నూనె', 'పల్లీ నూనె', 'palli noone', 'palli nune'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'sesame_oil',
      canonicalTerm: 'sesame oil',
      defaultUnit: ProductUnit.litre,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['तिल तेल'],
        RegionalAccentTag.hinglish: <String>['til oil', 'gingelly oil', 'sesame oil'],
        RegionalAccentTag.marathi: <String>['तीळ तेल', 'til tel'],
        RegionalAccentTag.tamil: <String>['நல்லெண்ணெய்', 'nallennai', 'nalla ennai'],
        RegionalAccentTag.telugu: <String>['నువ్వుల నూనె', 'nuvvula noone', 'nuvvula nune'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'cooking_oil',
      canonicalTerm: 'cooking oil',
      defaultUnit: ProductUnit.litre,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['तेल', 'रिफाइंड तेल'],
        RegionalAccentTag.hinglish: <String>['tel', 'oil', 'refined oil', 'sunflower oil', 'fortune oil'],
        RegionalAccentTag.marathi: <String>['तेल', 'tel'],
        RegionalAccentTag.tamil: <String>['எண்ணெய்', 'ennai', 'samayal ennai'],
        RegionalAccentTag.telugu: <String>['నూనె', 'వంట నూనె', 'noone', 'nune'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'ghee',
      canonicalTerm: 'ghee',
      defaultUnit: ProductUnit.litre,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['घी', 'देसी घी'],
        RegionalAccentTag.hinglish: <String>['ghee', 'ghi', 'desi ghee', 'cooking ghee'],
        RegionalAccentTag.marathi: <String>['तूप', 'गावरान तूप', 'tup', 'toop'],
        RegionalAccentTag.tamil: <String>['நெய்', 'ney', 'nei'],
        RegionalAccentTag.telugu: <String>['నెయ్యి', 'neyyi'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'milk',
      canonicalTerm: 'milk',
      defaultUnit: ProductUnit.litre,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['दूध'],
        RegionalAccentTag.hinglish: <String>['doodh', 'dudh', 'milk', 'milk pouch', 'amul milk'],
        RegionalAccentTag.marathi: <String>['दूध', 'doodh', 'dudh'],
        RegionalAccentTag.tamil: <String>['பால்', 'paal', 'pal'],
        RegionalAccentTag.telugu: <String>['పాలు', 'paalu', 'palu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'curd',
      canonicalTerm: 'curd',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['दही'],
        RegionalAccentTag.hinglish: <String>['dahi', 'curd', 'yogurt'],
        RegionalAccentTag.marathi: <String>['दही', 'dahi'],
        RegionalAccentTag.tamil: <String>['தயிர்', 'thayir', 'tayir'],
        RegionalAccentTag.telugu: <String>['పెరుగు', 'perugu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'turmeric',
      canonicalTerm: 'turmeric',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['हल्दी', 'हल्दी पाउडर'],
        RegionalAccentTag.hinglish: <String>['haldi', 'haldee', 'haldy', 'haldi powder', 'turmeric powder'],
        RegionalAccentTag.marathi: <String>['हळद', 'halad'],
        RegionalAccentTag.tamil: <String>['மஞ்சள்', 'மஞ்சள் தூள்', 'manjal', 'manjal thool'],
        RegionalAccentTag.telugu: <String>['పసుపు', 'pasupu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'chilli_powder',
      canonicalTerm: 'chilli powder',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['मिर्च', 'लाल मिर्च'],
        RegionalAccentTag.hinglish: <String>['mirch', 'mirchi', 'lal mirch', 'red chilli', 'red chilli powder'],
        RegionalAccentTag.marathi: <String>['तिखट', 'मिरची', 'tikhat', 'mirchi'],
        RegionalAccentTag.tamil: <String>['மிளகாய் தூள்', 'milagai thool', 'milagai'],
        RegionalAccentTag.telugu: <String>['కారం', 'మిరపపొడి', 'karam', 'kaaram'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'coriander',
      canonicalTerm: 'coriander',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['धनिया', 'धनिया पाउडर'],
        RegionalAccentTag.hinglish: <String>['dhaniya', 'dhania', 'dhaniya powder', 'coriander powder'],
        RegionalAccentTag.marathi: <String>['धने', 'धने पूड', 'dhane'],
        RegionalAccentTag.tamil: <String>['கொத்தமல்லி', 'மல்லி தூள்', 'kothamalli', 'malli thool'],
        RegionalAccentTag.telugu: <String>['ధనియాలు', 'ధనియాల పొడి', 'dhaniyalu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'cumin',
      canonicalTerm: 'cumin',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['जीरा'],
        RegionalAccentTag.hinglish: <String>['jeera', 'zeera', 'jira', 'cumin seeds'],
        RegionalAccentTag.marathi: <String>['जिरे', 'jire', 'jeere'],
        RegionalAccentTag.tamil: <String>['சீரகம்', 'jeeragam', 'seeragam'],
        RegionalAccentTag.telugu: <String>['జీలకర్ర', 'jeelakarra', 'jilakarra'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'tamarind',
      canonicalTerm: 'tamarind',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['इमली'],
        RegionalAccentTag.hinglish: <String>['imli', 'tamarind'],
        RegionalAccentTag.marathi: <String>['चिंच', 'chinch'],
        RegionalAccentTag.tamil: <String>['புளி', 'puli'],
        RegionalAccentTag.telugu: <String>['చింతపండు', 'chintapandu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'tea',
      canonicalTerm: 'tea powder',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['चाय पत्ती', 'चाय'],
        RegionalAccentTag.hinglish: <String>['chai', 'chai patti', 'chay patti', 'tea patti', 'tea', 'tata tea'],
        RegionalAccentTag.marathi: <String>['चहा', 'चहा पावडर', 'chaha', 'chaha patti'],
        RegionalAccentTag.tamil: <String>['தேயிலை', 'டீ தூள்', 'theeyilai', 'tea thool', 'tea powder'],
        RegionalAccentTag.telugu: <String>['టీ పొడి', 'తేయాకు', 'tea podi', 'theyaku'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'coffee',
      canonicalTerm: 'coffee powder',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['कॉफी'],
        RegionalAccentTag.hinglish: <String>['coffee', 'koffee', 'bru coffee', 'nescafe'],
        RegionalAccentTag.marathi: <String>['कॉफी', 'kafi'],
        RegionalAccentTag.tamil: <String>['காபி தூள்', 'kaapi', 'coffee thool'],
        RegionalAccentTag.telugu: <String>['కాఫీ పొడి', 'kaapi podi', 'coffee podi'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'onion',
      canonicalTerm: 'onion',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['प्याज'],
        RegionalAccentTag.hinglish: <String>['pyaz', 'pyaj', 'onion', 'pyaaz'],
        RegionalAccentTag.marathi: <String>['कांदा', 'kanda', 'kaanda'],
        RegionalAccentTag.tamil: <String>['வெங்காயம்', 'vengayam', 'chinna vengayam'],
        RegionalAccentTag.telugu: <String>['ఉల్లిపాయ', 'ఉల్లిపాయలు', 'ullipaya', 'ullipayalu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'potato',
      canonicalTerm: 'potato',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['आलू'],
        RegionalAccentTag.hinglish: <String>['aloo', 'alu', 'aaloo', 'potato'],
        RegionalAccentTag.marathi: <String>['बटाटा', 'बटाटे', 'batata', 'batate'],
        RegionalAccentTag.tamil: <String>['உருளைக்கிழங்கு', 'urulaikizhangu', 'urulakkizhangu'],
        RegionalAccentTag.telugu: <String>['బంగాళదుంప', 'ఆలుగడ్డ', 'bangala dumpa', 'alugadda'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'tomato',
      canonicalTerm: 'tomato',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['टमाटर'],
        RegionalAccentTag.hinglish: <String>['tamatar', 'tamaatar', 'tomato'],
        RegionalAccentTag.marathi: <String>['टोमॅटो', 'टमाटा', 'tomato', 'tamata'],
        RegionalAccentTag.tamil: <String>['தக்காளி', 'thakkali', 'takkali'],
        RegionalAccentTag.telugu: <String>['టమాటా', 'టమోటా', 'tamata', 'tomato'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'banana',
      canonicalTerm: 'banana',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['केला', 'केले'],
        RegionalAccentTag.hinglish: <String>['kela', 'kele', 'banana'],
        RegionalAccentTag.marathi: <String>['केळी', 'केळे', 'keli'],
        RegionalAccentTag.tamil: <String>['வாழைப்பழம்', 'vazhaipazham', 'valaipazham'],
        RegionalAccentTag.telugu: <String>['అరటిపండు', 'అరటి', 'arati', 'aratipandu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'soap',
      canonicalTerm: 'soap',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['साबुन', 'नहाने का साबुन'],
        RegionalAccentTag.hinglish: <String>['sabun', 'saabun', 'saboon', 'soap', 'dettol soap'],
        RegionalAccentTag.marathi: <String>['साबण', 'saban', 'saaban'],
        RegionalAccentTag.tamil: <String>['சோப்பு', 'soppu', 'soappu'],
        RegionalAccentTag.telugu: <String>['సబ్బు', 'sabbu'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'detergent',
      canonicalTerm: 'detergent',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['सर्फ', 'कपड़े धोने का पाउडर'],
        RegionalAccentTag.hinglish: <String>['surf', 'surf excel', 'detergent', 'washing powder', 'tide'],
        RegionalAccentTag.marathi: <String>['निरमा', 'सर्फ', 'detergent', 'nirma'],
        RegionalAccentTag.tamil: <String>['சலவை தூள்', 'surf powder', 'detergent'],
        RegionalAccentTag.telugu: <String>['సర్ఫ్', 'సబ్బు పొడి', 'surf', 'washing powder'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'biscuit',
      canonicalTerm: 'biscuit',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['बिस्कुट', 'पारले जी'],
        RegionalAccentTag.hinglish: <String>['biscuit', 'biskut', 'biskit', 'parle g', 'parle'],
        RegionalAccentTag.marathi: <String>['बिस्कीट', 'biskit', 'parle'],
        RegionalAccentTag.tamil: <String>['பிஸ்கட்', 'biskat', 'bisket'],
        RegionalAccentTag.telugu: <String>['బిస్కెట్', 'bisket', 'biscuit'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'toothpaste',
      canonicalTerm: 'toothpaste',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['मंजन', 'कोलगेट', 'पेस्ट'],
        RegionalAccentTag.hinglish: <String>['toothpaste', 'colgate', 'paste', 'manjan'],
        RegionalAccentTag.marathi: <String>['टूथपेस्ट', 'दंतमंजन', 'colgate'],
        RegionalAccentTag.tamil: <String>['பற்பசை', 'paste', 'colgate'],
        RegionalAccentTag.telugu: <String>['పేస్ట్', 'కోల్గేట్', 'paste', 'colgate'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'peanut',
      canonicalTerm: 'groundnut',
      defaultUnit: ProductUnit.kg,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['मूंगफली', 'दाना'],
        RegionalAccentTag.hinglish: <String>['moongfali', 'mungfali', 'peanut', 'peanuts', 'singdana'],
        RegionalAccentTag.marathi: <String>['शेंगदाणे', 'shengdane', 'singdana'],
        RegionalAccentTag.tamil: <String>['வேர்க்கடலை', 'nilakadalai', 'verkadalai'],
        RegionalAccentTag.telugu: <String>['వేరుశనగ', 'పల్లీలు', 'pallilu', 'palli'],
      },
    ),
    RegionalStapleCluster(
      clusterId: 'egg',
      canonicalTerm: 'egg',
      defaultUnit: ProductUnit.piece,
      terms: <RegionalAccentTag, List<String>>{
        RegionalAccentTag.hindi: <String>['अंडा', 'अंडे'],
        RegionalAccentTag.hinglish: <String>['anda', 'ande', 'egg', 'eggs'],
        RegionalAccentTag.marathi: <String>['अंडी', 'अंडे', 'andi', 'ande'],
        RegionalAccentTag.tamil: <String>['முட்டை', 'muttai', 'mutai'],
        RegionalAccentTag.telugu: <String>['గుడ్డు', 'గుడ్లు', 'guddu', 'gudlu'],
      },
    ),
  ];

  static final Map<String, List<RegionalStapleMatch>> _exactTermIndex =
      _buildExactTermIndex();

  static Map<String, List<RegionalStapleMatch>> _buildExactTermIndex() {
    final index = <String, List<RegionalStapleMatch>>{};

    void addKey(
      String key,
      RegionalStapleCluster cluster,
      String matchedVariant,
      RegionalAccentTag accent,
    ) {
      if (key.isEmpty) return;
      index
          .putIfAbsent(key, () => <RegionalStapleMatch>[])
          .add(
            RegionalStapleMatch(
              cluster: cluster,
              matchedVariant: matchedVariant,
              accent: accent,
            ),
          );
    }

    for (final cluster in stapleClusters) {
      addKey(
        VoiceNumberLexicon.normalizeText(cluster.canonicalTerm),
        cluster,
        cluster.canonicalTerm,
        RegionalAccentTag.hinglish,
      );
      for (final entry in cluster.terms.entries) {
        for (final variant in entry.value) {
          final norm = VoiceNumberLexicon.normalizeText(variant);
          addKey(norm, cluster, variant, entry.key);
        }
      }
    }
    return index;
  }

  /// Normalizes accent-specific regional unit/fraction spellings before token extraction.
  static String rewriteRegionalUnitToken(String token) {
    final norm = VoiceNumberLexicon.normalizeText(token);
    if (norm.isEmpty) return '';
    return unitAndFractionRewrites[norm] ?? norm;
  }

  /// Strips safe Dravidian epenthetic `-u` / `-am` / plural `-gal` / `-lu` endings
  /// on multi-character Romanized words without distorting short Hindi words.
  static String normalizeAccentSuffix(String word) {
    final norm = word.toLowerCase().trim();
    if (!RegExp(r'^[a-z]+$').hasMatch(norm) || norm.length < 5) {
      return norm;
    }
    if (norm.endsWith('galu') && norm.length >= 7) {
      return norm.substring(0, norm.length - 4);
    }
    if (norm.endsWith('lu') && norm.length >= 6 && norm != 'aalu') {
      return norm.substring(0, norm.length - 2);
    }
    return norm;
  }

  /// Looks up matching kirana staple cluster(s) for [rawTerm] directly or via stem fallback.
  static List<RegionalStapleMatch> lookupStapleMatches(String rawTerm) {
    final normalized = VoiceNumberLexicon.normalizeText(rawTerm);
    if (normalized.isEmpty) return const <RegionalStapleMatch>[];

    final direct = _exactTermIndex[normalized];
    if (direct != null && direct.isNotEmpty) {
      return direct;
    }

    // Try stripping safe Dravidian plural/epenthetic tails per token.
    final strippedWords = normalized
        .split(RegExp(r'[\s\-_/]+'))
        .where((String w) => w.isNotEmpty)
        .map(normalizeAccentSuffix)
        .join(' ');
    if (strippedWords != normalized) {
      final viaStem = _exactTermIndex[strippedWords];
      if (viaStem != null && viaStem.isNotEmpty) {
        return viaStem;
      }
    }

    // Check individual words inside multi-word phrases (e.g. `"taaza sakkarai"`).
    final words = normalized.split(' ').where((String w) => w.isNotEmpty);
    final collected = <RegionalStapleMatch>[];
    final seenIds = <String>{};
    for (final w in words) {
      if (w.length < 3) continue;
      final hits = _exactTermIndex[w] ?? _exactTermIndex[normalizeAccentSuffix(w)];
      if (hits == null) continue;
      for (final hit in hits) {
        if (seenIds.add(hit.cluster.clusterId)) {
          collected.add(hit);
        }
      }
    }
    return collected;
  }

  /// Returns `true` when [queryTerm] and [candidateTerm] share at least one canonical
  /// kirana staple cluster across Hindi, Hinglish, Marathi, Tamil, or Telugu.
  static bool areStapleEquivalents(String queryTerm, String candidateTerm) =>
      stapleEquivalenceScore(queryTerm, candidateTerm) > 0;

  /// Scores cross-dialect staple equivalence between [queryTerm] and [candidateTerm].
  ///
  /// Returns:
  /// - `95` when both whole phrases belong directly to the same [RegionalStapleCluster]
  ///   (high confidence; still below exact-term `100+` so custom aliases win).
  /// - `91` when only an unpinned sub-word fallback matched (prevents `"kolam chawal"`
  ///   from tying `"basmati chawal"` at auto-accept confidence).
  /// - `0` when no staple cluster is shared.
  static int stapleEquivalenceScore(String queryTerm, String candidateTerm) {
    final qNorm = VoiceNumberLexicon.normalizeText(queryTerm);
    final cNorm = VoiceNumberLexicon.normalizeText(candidateTerm);
    if (qNorm.isEmpty || cNorm.isEmpty) return 0;

    final qDirect = _directClusterIds(qNorm);
    final cDirect = _directClusterIds(cNorm);
    if (qDirect.isNotEmpty && cDirect.isNotEmpty) {
      for (final id in cDirect) {
        if (qDirect.contains(id)) return 95;
      }
    }

    final qHits = lookupStapleMatches(qNorm);
    if (qHits.isEmpty) return 0;
    final cHits = lookupStapleMatches(cNorm);
    if (cHits.isEmpty) return 0;

    final qIds = qHits.map((RegionalStapleMatch m) => m.cluster.clusterId).toSet();
    for (final cHit in cHits) {
      if (qIds.contains(cHit.cluster.clusterId)) {
        return 91;
      }
    }
    return 0;
  }

  static Set<String> _directClusterIds(String normalizedPhrase) {
    final direct = _exactTermIndex[normalizedPhrase];
    if (direct != null && direct.isNotEmpty) {
      return direct
          .map((RegionalStapleMatch m) => m.cluster.clusterId)
          .toSet();
    }
    final stemmed = normalizedPhrase
        .split(RegExp(r'[\s\-_/]+'))
        .where((String w) => w.isNotEmpty)
        .map(normalizeAccentSuffix)
        .join(' ');
    if (stemmed != normalizedPhrase) {
      final stemHits = _exactTermIndex[stemmed];
      if (stemHits != null && stemHits.isNotEmpty) {
        return stemHits
            .map((RegionalStapleMatch m) => m.cluster.clusterId)
            .toSet();
      }
    }
    return const <String>{};
  }

  /// Expands all normalized regional variants belonging to any staple matched by [rawTerm].
  static Set<String> expandEquivalentsFor(String rawTerm) {
    final hits = lookupStapleMatches(rawTerm);
    if (hits.isEmpty) return const <String>{};
    final variants = <String>{};
    for (final hit in hits) {
      variants.addAll(hit.cluster.allNormalizedTerms);
    }
    return variants;
  }
}
