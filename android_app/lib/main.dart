import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'features/games/mola_hub_screen.dart';
import 'features/prayer/mersin_daily_prayer_refresh_service.dart';
import 'features/tools/module_flags_service.dart';
import 'screens/decoy_screen.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/stats_screen.dart';
import 'services/quick_bridge_service.dart';
import 'state/kaza_controller.dart';
import 'theme/app_theme.dart';
import 'widgets/gift_welcome_sheet.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('tr_TR', null);
  await ModuleFlagsService.instance.load();

  final controller = KazaController();
  await controller.initialize();

  runApp(
    ChangeNotifierProvider<KazaController>.value(
      value: controller,
      child: const KazaTakipApp(),
    ),
  );
}

class KazaTakipApp extends StatefulWidget {
  const KazaTakipApp({super.key});

  @override
  State<KazaTakipApp> createState() => _KazaTakipAppState();
}

class _KazaTakipAppState extends State<KazaTakipApp> with WidgetsBindingObserver {
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = context.read<KazaController>();
    final settings = controller.settings;
    final hasLock = settings.pinLockEnabled || settings.biometricEnabled;

    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _backgroundedAt ??= DateTime.now();
      if (hasLock && settings.secureScreenEnabled) {
        QuickBridgeService.instance.setSecureWindow(true);
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      final backgroundedAt = _backgroundedAt;
      _backgroundedAt = null;
      if (hasLock && backgroundedAt != null) {
        final elapsed = DateTime.now().difference(backgroundedAt);
        final timeout = Duration(seconds: settings.autoLockTimeoutSeconds);
        if (elapsed >= timeout) {
          controller.lockAppNow();
        }
      }
      final shouldKeepSecure = controller.isLocked ||
          controller.isDecoyActive ||
          (hasLock && settings.secureScreenEnabled);
      QuickBridgeService.instance.setSecureWindow(shouldKeepSecure);
      MersinDailyPrayerRefreshService.instance.checkAndRefreshIfNeeded(
        hideIdentity: settings.hideIdentityInPrivacy && hasLock,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<KazaController>(
      builder: (context, controller, _) {
        final settings = controller.settings;
        return MaterialApp(
          title: settings.hideIdentityInPrivacy && controller.isLocked
              ? 'Günlük Notlar'
              : settings.customAppTitle,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(
            settings.theme,
            customAccentHex: settings.customAccentHex,
          ),
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            final scale = settings.largeTextMode ? 1.16 : 1.0;
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(scale)),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: controller.isLoading
              ? const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                )
              : controller.isLocked
                  ? (controller.isDecoyActive
                      ? DecoyScreen(onRevealRealLock: controller.exitDecoyToLockScreen)
                      : LockScreen(controller: controller))
                  : _RootShell(controller: controller),
        );
      },
    );
  }
}

class _RootShell extends StatefulWidget {
  const _RootShell({required this.controller});

  final KazaController controller;

  @override
  State<_RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<_RootShell> {
  int _selectedIndex = 0;
  bool _welcomeDialogOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeShowWelcome();
  }

  @override
  void didUpdateWidget(covariant _RootShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeShowWelcome();
  }

  void _maybeShowWelcome() {
    if (widget.controller.shouldShowWelcomeCard && !_welcomeDialogOpen) {
      _welcomeDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: true,
          builder: (ctx) => GiftWelcomeSheet(
            settings: widget.controller.settings,
            onStart: () => Navigator.of(ctx).pop(),
          ),
        );
        widget.controller.dismissWelcomeCard();
        _welcomeDialogOpen = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    ModuleFlagsService.instance.addListener(_onFlagsChanged);
  }

  @override
  void dispose() {
    ModuleFlagsService.instance.removeListener(_onFlagsChanged);
    super.dispose();
  }

  void _onFlagsChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final showMola = ModuleFlagsService.instance.flags.molaGamesEnabled;
    final pages = [
      HomeScreen(controller: widget.controller),
      StatsScreen(controller: widget.controller),
      if (showMola) MolaHubScreen(controller: widget.controller),
      MessagesScreen(controller: widget.controller),
      SettingsScreen(controller: widget.controller),
    ];
    final safeIndex = _selectedIndex.clamp(0, pages.length - 1);

    return Scaffold(
      body: IndexedStack(index: safeIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIndex,
        onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
        destinations: [
          NavigationDestination(
            icon: Semantics(
              label: 'Çizelge sekmesi',
              child: const Icon(Icons.grid_view_outlined),
            ),
            selectedIcon: Semantics(
              label: 'Çizelge sekmesi seçili',
              child: const Icon(Icons.grid_view),
            ),
            label: 'Çizelge',
          ),
          NavigationDestination(
            icon: Semantics(
              label: 'İstatistik sekmesi',
              child: const Icon(Icons.bar_chart_outlined),
            ),
            selectedIcon: Semantics(
              label: 'İstatistik sekmesi seçili',
              child: const Icon(Icons.bar_chart),
            ),
            label: 'İstatistik',
          ),
          if (showMola)
            NavigationDestination(
              icon: Semantics(
                label: 'Mola oyunları sekmesi',
                child: const Icon(Icons.extension_outlined),
              ),
              selectedIcon: Semantics(
                label: 'Mola oyunları sekmesi seçili',
                child: const Icon(Icons.extension),
              ),
              label: 'Mola',
            ),
          NavigationDestination(
            icon: Semantics(
              label: 'Mesajlar sekmesi',
              child: const Icon(Icons.forum_outlined),
            ),
            selectedIcon: Semantics(
              label: 'Mesajlar sekmesi seçili',
              child: const Icon(Icons.forum),
            ),
            label: 'Mesajlar',
          ),
          NavigationDestination(
            icon: Semantics(
              label: 'Ayarlar sekmesi',
              child: const Icon(Icons.settings_outlined),
            ),
            selectedIcon: Semantics(
              label: 'Ayarlar sekmesi seçili',
              child: const Icon(Icons.settings),
            ),
            label: 'Ayarlar',
          ),
        ],
      ),
    );
  }
}
