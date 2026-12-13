import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'data/app_database.dart';
import 'data/seed_repository.dart';
import 'engine/pricing_engine.dart';
import 'screens/home_and_aux_screens.dart';
import 'screens/theme_tokens.dart';
import 'services/cloud_sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ),
  );
  await SeedRepository.instance.ensureLoaded();
  await AppDatabase.instance.hydrateUserHardwareImages();
  await AppDatabase.instance.hydrateUserPatternImages();
  final shopDefs = await AppDatabase.instance.getShopSelectionDefaults();
  PricingEngine.activeBrandProfileDiscounts = shopDefs.brandProfileDiscounts;
  await CloudSyncService.instance.refreshStateFromLocal();
  if (CloudSyncService.instance.state.value.loggedIn) {
    // Non-blocking background cloud sync (app boots instantly even offline)
    CloudSyncService.instance.syncNow();
  }
  runApp(const AkkaraphonToolkitApp());
}

class AkkaraphonToolkitApp extends StatelessWidget {
  const AkkaraphonToolkitApp({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: ToolkitColors.royalBlue,
      primary: ToolkitColors.royalBlue,
      surface: Colors.white,
    );

    return MaterialApp(
      title: 'อัครพลกระจกอลูมิเนียม',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Sarabun',
        colorScheme: colorScheme,
        scaffoldBackgroundColor: ToolkitColors.bgScaffold,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: ToolkitColors.slateDark,
          elevation: 0,
          scrolledUnderElevation: 0.5,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontFamily: 'Sarabun',
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: ToolkitColors.slateDark,
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: ToolkitColors.cardBorder,
          thickness: 1,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
