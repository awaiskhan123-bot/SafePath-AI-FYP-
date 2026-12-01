import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/theme_controller.dart';
import '../features/navigation/navigation_screen.dart';
import '../features/voice/voice_test_screen.dart';
import 'ai_camera_screen.dart';
import 'feature_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _pagePadding = EdgeInsets.fromLTRB(20, 12, 20, 32);

  int _index = 0;

  // ── navigation helpers ─────────────────────────────────────

  Future<void> _push(Widget page) {
    HapticFeedback.selectionClick();
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  void _openCamera() => _push(const AiCameraScreen());

  void _openNavigation() => _push(const NavigationScreen());

  void _openVoice() => _push(
    VoiceTestScreen(
      onOpenCamera: () async {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(builder: (_) => const AiCameraScreen()),
        );
      },
    ),
  );

  void _comingSoon(
      String title,
      String description,
      IconData icon, [
        List<String> highlights = const [],
      ]) =>
      _push(FeatureScreen(
        title: title,
        description: description,
        icon: icon,
        highlights: highlights,
      ));

  void _openSos() => _comingSoon(
    'Emergency SOS',
    'One press alerts your trusted contacts with your live location.',
    Icons.emergency_share_rounded,
    const [
      'Hold the button or shake the phone to trigger',
      'Sends an SMS with a map link to saved contacts',
      'Speaks confirmation so you know help is on the way',
    ],
  );

  void _openReadText() => _comingSoon(
    'Read Text',
    'Point the camera at signs, labels or documents and hear them read aloud.',
    Icons.text_snippet_rounded,
    const [
      'Reads text out loud in English and Urdu',
      'Guides you to centre the page in the frame',
    ],
  );

  void _openSavedPlaces() => _comingSoon(
    'Saved Places',
    'Save places like Home or University and navigate to them by voice.',
    Icons.bookmark_rounded,
    const [
      'Say “Take me home” to start a route',
      'Add the place you are standing at with one tap',
    ],
  );

  // ── build ──────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final pages = <Widget>[
      _dashboardTab(context),
      _navigateTab(context),
      _assistTab(context),
      _settingsTab(context),
    ];

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.assistant_navigation,
                color: theme.colorScheme.onPrimary,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            const Text('SafePath AI'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
            onPressed: () {
              HapticFeedback.selectionClick();
              ThemeController.toggle();
            },
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: IndexedStack(index: _index, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          HapticFeedback.selectionClick();
          setState(() => _index = i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.route_outlined),
            selectedIcon: Icon(Icons.route_rounded),
            label: 'Navigate',
          ),
          NavigationDestination(
            icon: Icon(Icons.support_agent_outlined),
            selectedIcon: Icon(Icons.support_agent_rounded),
            label: 'Assist',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }

  // ── tabs ───────────────────────────────────────────────────

  Widget _dashboardTab(BuildContext context) {
    final theme = Theme.of(context);

    return ListView(
      padding: _pagePadding,
      children: [
        Text(
          '${_greeting()},',
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Semantics(
          header: true,
          child: Text(
            'How can I help you today?',
            style: theme.textTheme.headlineMedium,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _hero(context),
        const SizedBox(height: AppSpacing.lg),
        const _SectionLabel('Quick actions'),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _ActionTile(
                  icon: Icons.directions_walk_rounded,
                  title: 'Navigate',
                  subtitle: 'Voice-guided routes',
                  onTap: _openNavigation,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _ActionTile(
                  icon: Icons.record_voice_over_rounded,
                  title: 'Voice assistant',
                  subtitle: 'Hands-free help',
                  onTap: _openVoice,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _ActionTile(
                  icon: Icons.text_snippet_rounded,
                  title: 'Read text',
                  subtitle: 'Signs and labels',
                  onTap: _openReadText,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _ActionTile(
                  icon: Icons.bookmark_rounded,
                  title: 'Saved places',
                  subtitle: 'Home, work, more',
                  onTap: _openSavedPlaces,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _sosCard(context),
        const SizedBox(height: AppSpacing.lg),
        const _SafetyNote(),
      ],
    );
  }

  Widget _navigateTab(BuildContext context) {
    return ListView(
      padding: _pagePadding,
      children: [
        const _PageHeader(
          title: 'Smart Navigation',
          subtitle: 'Get spoken directions to where you want to go.',
        ),
        _FeatureCard(
          icon: Icons.navigation_rounded,
          title: 'Start navigation',
          description: 'Search a place and follow voice guidance.',
          tag: 'ROUTE',
          onTap: _openNavigation,
        ),
        const SizedBox(height: AppSpacing.sm),
        _FeatureCard(
          icon: Icons.my_location_rounded,
          title: 'Where am I?',
          description: 'Hear your current street and nearby landmarks.',
          tag: 'SOON',
          onTap: () => _comingSoon(
            'Where am I?',
            'Hear your current address and nearby landmarks in one tap.',
            Icons.my_location_rounded,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _FeatureCard(
          icon: Icons.bookmark_rounded,
          title: 'Saved places',
          description: 'Jump to Home, University or any place you save.',
          tag: 'SOON',
          onTap: _openSavedPlaces,
        ),
      ],
    );
  }

  Widget _assistTab(BuildContext context) {
    return ListView(
      padding: _pagePadding,
      children: [
        const _PageHeader(
          title: 'Assistance Center',
          subtitle: 'Tools that describe and explain your surroundings.',
        ),
        _FeatureCard(
          icon: Icons.videocam_rounded,
          title: 'Live detection',
          description: 'Full-screen camera that names people and objects.',
          tag: 'VISION',
          onTap: _openCamera,
        ),
        const SizedBox(height: AppSpacing.sm),
        _FeatureCard(
          icon: Icons.mic_rounded,
          title: 'Voice assistant',
          description: 'Hands-free commands and spoken feedback.',
          tag: 'VOICE',
          onTap: _openVoice,
        ),
        const SizedBox(height: AppSpacing.sm),
        _FeatureCard(
          icon: Icons.text_snippet_rounded,
          title: 'Read text',
          description: 'Hear signs, labels and documents read aloud.',
          tag: 'SOON',
          onTap: _openReadText,
        ),
        const SizedBox(height: AppSpacing.sm),
        _FeatureCard(
          icon: Icons.payments_rounded,
          title: 'Currency reader',
          description: 'Identify banknotes by pointing the camera.',
          tag: 'SOON',
          onTap: () => _comingSoon(
            'Currency Reader',
            'Point the camera at a banknote and hear its value.',
            Icons.payments_rounded,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _FeatureCard(
          icon: Icons.palette_rounded,
          title: 'Colour detector',
          description: 'Hear the colour of clothes and objects.',
          tag: 'SOON',
          onTap: () => _comingSoon(
            'Colour Detector',
            'Point the camera at an item and hear its colour.',
            Icons.palette_rounded,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _FeatureCard(
          icon: Icons.vibration_rounded,
          title: 'Haptic feedback',
          description: 'Vibration patterns for warnings and guidance.',
          tag: 'SOON',
          onTap: () => _comingSoon(
            'Haptic Feedback',
            'Feel the direction and distance of obstacles through vibration.',
            Icons.vibration_rounded,
          ),
        ),
      ],
    );
  }

  Widget _settingsTab(BuildContext context) {
    final theme = Theme.of(context);

    return ListView(
      padding: _pagePadding,
      children: [
        const _PageHeader(
          title: 'Settings',
          subtitle: 'Make SafePath AI comfortable for your eyes.',
        ),
        const _SectionLabel('Appearance'),
        Card(
          child: Column(
            children: [
              ValueListenableBuilder<ThemeMode>(
                valueListenable: ThemeController.mode,
                builder: (_, mode, __) => SwitchListTile(
                  secondary: Icon(
                    mode == ThemeMode.dark
                        ? Icons.dark_mode_rounded
                        : Icons.light_mode_rounded,
                  ),
                  title: const Text('Dark mode'),
                  subtitle: Text(
                    mode == ThemeMode.dark
                        ? 'Easier in low light'
                        : 'Easier in bright light',
                  ),
                  value: mode == ThemeMode.dark,
                  onChanged: (_) => ThemeController.toggle(),
                ),
              ),
              const Divider(height: 1),
              ValueListenableBuilder<bool>(
                valueListenable: ThemeController.highContrast,
                builder: (_, on, __) => SwitchListTile(
                  secondary: const Icon(Icons.contrast_rounded),
                  title: const Text('High contrast'),
                  subtitle: const Text('Black and yellow for low vision'),
                  value: on,
                  onChanged: (_) => ThemeController.toggleHighContrast(),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: ValueListenableBuilder<double>(
              valueListenable: ThemeController.textScale,
              builder: (_, scale, __) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.text_fields_rounded,
                          color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text('Text size',
                            style: theme.textTheme.titleMedium),
                      ),
                      Text('${(scale * 100).round()}%',
                          style: theme.textTheme.titleMedium),
                    ],
                  ),
                  Slider(
                    value: scale,
                    min: ThemeController.minScale,
                    max: ThemeController.maxScale,
                    divisions: 8,
                    label: '${(scale * 100).round()}%',
                    semanticFormatterCallback: (v) =>
                    'Text size ${(v * 100).round()} percent',
                    onChanged: ThemeController.setTextScale,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const _SectionLabel('About'),
        const Card(
          child: ListTile(
            contentPadding:
            EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: Icon(Icons.info_outline_rounded),
            title: Text('SafePath AI'),
            subtitle: Text(
              'An AI-assisted navigation project designed to support '
                  'people with visual impairments.',
            ),
          ),
        ),
      ],
    );
  }

  // ── dashboard cards ────────────────────────────────────────

  Widget _hero(BuildContext context) {
    final hc = ThemeController.highContrast.value;
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final fg = hc ? scheme.primary : Colors.white;

    return _PressableCard(
      semanticLabel:
      'Start live detection. Opens a full-screen camera that tells you '
          'what is around you.',
      onTap: _openCamera,
      radius: AppRadius.xl,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: hc ? null : AppColors.brandGradient,
        color: hc ? Colors.black : null,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: hc ? Border.all(color: scheme.primary, width: 3) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.visibility_rounded, color: fg, size: 28),
              ),
              const SizedBox(width: 12),
              Text(
                'LIVE ASSISTANT',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Start live detection',
            style: theme.textTheme.headlineMedium?.copyWith(color: fg),
          ),
          const SizedBox(height: 6),
          Text(
            'A full-screen camera that tells you, out loud, which people and '
                'objects are around you.',
            style: theme.textTheme.bodyLarge?.copyWith(color: fg),
          ),
          const SizedBox(height: 20),
          Container(
            height: 56,
            decoration: BoxDecoration(
              color: fg,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Start now',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: hc ? Colors.black : AppColors.purpleDark,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.arrow_forward_rounded,
                  color: hc ? Colors.black : AppColors.purpleDark,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sosCard(BuildContext context) {
    final theme = Theme.of(context);

    return _PressableCard(
      semanticLabel: 'Emergency SOS. Alert your trusted contacts.',
      onTap: _openSos,
      decoration: BoxDecoration(
        gradient: AppColors.sosGradient,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: Colors.white24,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.sos_rounded, color: Colors.white, size: 32),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Emergency SOS',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 2),
                Text(
                  'Alert your trusted contacts',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: Colors.white),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Colors.white),
        ],
      ),
    );
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }
}

// ─────────────────────────────────────────────────────────────
//  SHARED WIDGETS
// ─────────────────────────────────────────────────────────────

/// Large, accessible tap surface used by every card on this screen.
class _PressableCard extends StatelessWidget {
  const _PressableCard({
    required this.semanticLabel,
    required this.onTap,
    required this.child,
    this.decoration,
    this.radius = AppRadius.lg,
    this.padding = const EdgeInsets.all(AppSpacing.md),
  });

  final String semanticLabel;
  final VoidCallback onTap;
  final Widget child;
  final BoxDecoration? decoration;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plain = decoration == null;
    final borderWidth = ThemeController.highContrast.value ? 2.5 : 1.2;

    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        color: plain ? theme.cardColor : Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: plain
              ? BorderSide(color: theme.colorScheme.outline, width: borderWidth)
              : BorderSide.none,
        ),
        child: Ink(
          decoration: decoration,
          child: InkWell(
            onTap: () {
              HapticFeedback.mediumImpact();
              onTap();
            },
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Icon(icon, color: scheme.onPrimary, size: 28),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _PressableCard(
      semanticLabel: '$title. $subtitle',
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _IconBadge(icon),
          const SizedBox(height: 14),
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(subtitle, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    this.tag,
  });

  final IconData icon;
  final String title;
  final String description;
  final String? tag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final soon = tag == 'SOON';

    return _PressableCard(
      semanticLabel: '$title. $description${soon ? " Coming soon." : ""}',
      onTap: onTap,
      child: Row(
        children: [
          _IconBadge(icon),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (tag != null) ...[
                  Text(
                    tag!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: soon
                          ? theme.colorScheme.onSurfaceVariant
                          : theme.colorScheme.secondary,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(description, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.headlineMedium),
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Semantics(
        header: true,
        child: Text(
          text.toUpperCase(),
          style: theme.textTheme.labelMedium?.copyWith(
            letterSpacing: 1.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _SafetyNote extends StatelessWidget {
  const _SafetyNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.health_and_safety_rounded,
                color: theme.colorScheme.primary, size: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'SafePath AI is an assistant. Please keep using your cane or '
                    'guide dog for safe mobility.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}