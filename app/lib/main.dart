import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'account.dart';
import 'home.dart';
import 'setup.dart';

const ground = Color(0xff000000),
    panel = Color(0xff1c1c1e),
    raised = Color(0xff2a2a2d),
    ink = Color(0xfff7f7f7),
    dim = Color(0xffa8a8ad),
    night = Color(0xff0b0b0c);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: ground,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Pretendard'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  runApp(const App());
}

final appTheme = ThemeData(
  fontFamily: 'Pretendard',
  colorScheme: ColorScheme.fromSeed(
    seedColor: Colors.grey,
    brightness: Brightness.dark,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  ).copyWith(primary: ink, onPrimary: night, surface: panel, onSurface: ink),
  scaffoldBackgroundColor: ground,
  splashFactory: NoSplash.splashFactory,
  highlightColor: const Color(0x14ffffff),
  textSelectionTheme: const TextSelectionThemeData(cursorColor: ink, selectionColor: Color(0x55ffffff), selectionHandleColor: ink),
  dialogTheme: DialogThemeData(
    backgroundColor: panel,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    titleTextStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 20, fontWeight: FontWeight.w700, color: ink),
    contentTextStyle: const TextStyle(fontFamily: 'Pretendard', fontSize: 15, height: 1.5, color: dim),
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: panel,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
  ),
  snackBarTheme: SnackBarThemeData(
    backgroundColor: ink,
    contentTextStyle: const TextStyle(fontFamily: 'Pretendard', color: night, fontSize: 15, fontWeight: FontWeight.w500),
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(color: ink, linearTrackColor: raised),
);

class App extends StatefulWidget {
  const App({super.key});
  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> with WidgetsBindingObserver {
  final account = Account();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    account.load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // 화면에 떠 있을 때만 '접속 중'으로 보인다
    if (s == AppLifecycleState.resumed) account.connect();
    if (s == AppLifecycleState.paused) account.disconnect();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    account.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pairtone',
    debugShowCheckedModeBanner: false,
    theme: appTheme,
    home: ListenableBuilder(
      listenable: account,
      builder: (_, _) => !account.loaded
          ? const Scaffold()
          : account.token == null
          ? Setup(account)
          : Home(account),
    ),
  );
}
