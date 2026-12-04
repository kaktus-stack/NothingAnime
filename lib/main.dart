import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/home_screen.dart';
import 'screens/player_screen.dart';
import 'services/shader_manager.dart';
import 'theme/nothing_theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await ShaderManager.instance.init();

  final launchSource = args.where((a) => !a.startsWith('-')).firstOrNull;
  runApp(NothingAnimeApp(initialSource: launchSource));
}

class NothingAnimeApp extends StatelessWidget {
  final String? initialSource;

  const NothingAnimeApp({super.key, this.initialSource});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NothingAnime',
      debugShowCheckedModeBanner: false,
      theme: NothingTheme.dark(),
      home: initialSource != null
          ? PlayerScreen(title: initialSource!, source: initialSource!)
          : const HomeScreen(),
    );
  }
}
