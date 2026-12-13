import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_farm/data/crop_profile_catalog.dart';
import 'package:smart_farm/models/crop_profile_draft.dart';
import 'package:smart_farm/services/crop_draft_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('unmodified original displays plain crop name in Thai/English', () {
    final crop = CropProfileCatalog.byId('water_spinach')!;
    final draft = CropProfileDraft.fromRecommendation(crop);
    expect(draft.isCustomized(crop), false);
    expect(draft.displayName(crop, isThai: true), 'ผักบุ้งจีน');
    expect(draft.displayName(crop, isThai: false), 'Water spinach');
  });

  test('changed values show customized label without changing source', () {
    final crop = CropProfileCatalog.byId('water_spinach')!;
    const changed = CropProfileDraft(
      cropId: 'water_spinach',
      temperatureMinC: 24,
      humidityMaxPercent: 75,
    );
    expect(changed.isCustomized(crop), true);
    expect(
      changed.displayName(crop, isThai: true),
      'ผักบุ้งจีน (มีการปรับแต่ง)',
    );
    expect(
      changed.displayName(crop, isThai: false),
      'Water spinach (Customized)',
    );
    expect(crop.targets.isUnconfigured, isTrue);
    expect(crop.canApplyToController, isFalse);
  });

  test('reset removes customization suffix and stays preview-only', () {
    final crop = CropProfileCatalog.byId('water_spinach')!;
    const changed = CropProfileDraft(cropId: 'water_spinach', note: 'ระเบียง');
    final reset = CropProfileDraft.fromRecommendation(crop);
    expect(changed.isCustomized(crop), true);
    expect(reset.isCustomized(crop), false);
    expect(reset.displayName(crop, isThai: true), 'ผักบุ้งจีน');
  });

  test('drafts persist locally, without modifying original catalog', () async {
    final store = CropDraftRepository();
    const changed = CropProfileDraft(
      cropId: 'water_spinach',
      temperatureMaxC: 29.5,
      note: 'ปลูกในกระถาง',
    );
    expect(await store.save(<String, CropProfileDraft>{
      'water_spinach': changed,
    }), isTrue);
    final fromDisk = (await CropDraftRepository().load())['water_spinach'];
    expect(fromDisk, isNotNull);
    expect(fromDisk!.displayName(
      CropProfileCatalog.byId('water_spinach')!,
      isThai: true,
    ), 'ผักบุ้งจีน (มีการปรับแต่ง)');
    expect(fromDisk.temperatureMaxC, 29.5);
    expect(CropProfileCatalog.byId('water_spinach')!.targets.isUnconfigured,
        isTrue);
  });

  test('old phone drafts inherit new recommendations without losing notes', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      CropDraftRepository.storageKey:
          '{"water_spinach":{"cropId":"water_spinach","temperatureMinC":null,"temperatureMaxC":null,"note":"ปลูกในกระถาง"}}',
    });
    final old = (await CropDraftRepository().load())['water_spinach']!;
    expect(old.temperatureMinC, 25);
    expect(old.temperatureMaxC, 30);
    expect(old.note, 'ปลูกในกระถาง');
    final crop = CropProfileCatalog.byId('water_spinach')!;
    expect(old.displayName(crop, isThai: true),
        'ผักบุ้งจีน (มีการปรับแต่ง)');

    const cleared = CropProfileDraft(
      cropId: 'water_spinach',
      temperatureMinC: null,
      temperatureMaxC: 30,
    );
    expect(await CropDraftRepository().save(<String, CropProfileDraft>{
      'water_spinach': cleared,
    }), isTrue);
    final newer = (await CropDraftRepository().load())['water_spinach']!;
    expect(newer.temperatureMinC, isNull);
    expect(newer.temperatureMaxC, 30);
  });
}
