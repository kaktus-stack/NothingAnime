import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/home_screen.dart';
import 'services/shader_manager.dart';
import 'theme/nothing_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await ShaderManager.instance.init();

  runApp(const NothingAnimeApp());
}

class NothingAnimeApp extends StatelessWidget {
  const NothingAnimeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NothingAnime',
      debugShowCheckedModeBanner: false,
      theme: NothingTheme.dark(),
      home: const HomeScreen(),
    );
  }
}
