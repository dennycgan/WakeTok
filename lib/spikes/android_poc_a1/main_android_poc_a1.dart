import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:waketok/spikes/android_poc_a1/poc_home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  runApp(const PocA1App());
}

class PocA1App extends StatelessWidget {
  const PocA1App({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PocHomePage(),
    );
  }
}
