import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nothing_anime/main.dart';
import 'package:nothing_anime/services/shader_manager.dart';

void main() {
  test('UpscalePreset and AsciiMode cycle through all states', () {
    expect(UpscalePreset.off.next(), UpscalePreset.eco);
    expect(UpscalePreset.eco.next(), UpscalePreset.balanced);
    expect(UpscalePreset.balanced.next(), UpscalePreset.ultra);
    expect(UpscalePreset.ultra.next(), UpscalePreset.off);

    expect(AsciiMode.off.next(), AsciiMode.nothingMono);
    expect(AsciiMode.nothingMono.next(), AsciiMode.color);
    expect(AsciiMode.color.next(), AsciiMode.off);
  });

  testWidgets('NothingAnimeApp renders Nothing OS header and tabs',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const NothingAnimeApp());
    await tester.pump();

    expect(find.text('NOTHING//ANIME'), findsOneWidget);
    expect(find.text('LIBRARY'), findsOneWidget);
    expect(find.text('CATALOG'), findsOneWidget);
    expect(find.text('SHADERS'), findsOneWidget);
  });
}
