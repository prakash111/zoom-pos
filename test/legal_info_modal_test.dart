import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:zoom_pos_mobile/core/api/api_client.dart';
import 'package:zoom_pos_mobile/core/config/platform_branding_provider.dart';
import 'package:zoom_pos_mobile/core/storage/app_preferences.dart';
import 'package:zoom_pos_mobile/core/storage/secure_storage_service.dart';
import 'package:zoom_pos_mobile/features/legal/models/app_page_model.dart';
import 'package:zoom_pos_mobile/features/legal/screens/dynamic_page_viewer_screen.dart';
import 'package:zoom_pos_mobile/features/legal/screens/legal_info_modal.dart';

class _RecordingLauncher extends UrlLauncherPlatform {
  @override
  LinkDelegate? get linkDelegate => null;

  final calls = <({String url, LaunchOptions options})>[];
  final outcomes = <Object>[];

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    calls.add((url: url, options: options));
    final outcome = outcomes.isEmpty ? true : outcomes.removeAt(0);
    if (outcome is Exception) throw outcome;
    return outcome as bool;
  }
}

class _StubApiClient extends ApiClient {
  _StubApiClient()
      : super(
          secureStorage: SecureStorageService(),
          preferences: AppPreferences(),
        );

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    if (path == '/app-pages') {
      return {
        'success': true,
        'modal_title': 'Legal & App Information',
        'modal_subtitle': 'Terms, policies & regulatory disclosures',
        'show_app_version': false,
        'footer_visible': false,
        'data': [
          {
            'id': 1,
            'title': 'Privacy Policy',
            'slug': 'privacy-policy',
            'content': '<p>Privacy policy body</p>',
            'url': 'https://tenant.example/page/privacy-policy',
          },
          {
            'id': 2,
            'title': 'Terms of Service',
            'slug': 'terms-of-service',
            'content': '<p>Terms of service body</p>',
            'url': 'https://tenant.example/page/terms-of-service',
          },
          {
            'id': 3,
            'title': 'Refund Policy',
            'slug': 'refund-policy',
            'content': '<p>Refund policy body</p>',
            'url': 'https://tenant.example/page/refund-policy',
          },
        ],
      };
    }
    return <String, dynamic>{};
  }
}

void main() {
  late _RecordingLauncher launcher;
  late UrlLauncherPlatform originalLauncher;

  setUp(() {
    originalLauncher = UrlLauncherPlatform.instance;
    launcher = _RecordingLauncher();
    UrlLauncherPlatform.instance = launcher;
  });

  tearDown(() => UrlLauncherPlatform.instance = originalLauncher);

  Future<void> openLegalModal(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: _StubApiClient()),
          ChangeNotifierProvider<PlatformBrandingProvider>(
            create: (_) => PlatformBrandingProvider(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => LegalInfoModal.show(context),
                child: const Text('Open Legal Info'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Legal Info'));
    await tester.pumpAndSettle();
  }

  testWidgets('tapping each policy row opens DynamicPageViewerScreen',
      (tester) async {
    await openLegalModal(tester);
    expect(find.text('Legal & App Information'), findsOneWidget);

    const titles = [
      'Privacy Policy',
      'Terms of Service',
      'Refund Policy',
    ];
    for (final title in titles) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();

      expect(find.byType(DynamicPageViewerScreen), findsOneWidget);
      expect(find.text(title), findsWidgets);

      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('external browser button launches URL with fallback and errors',
      (tester) async {
    const page = AppPageModel(
      id: 1,
      title: 'Privacy Policy',
      slug: 'privacy-policy',
      content: '<p>Policy</p>',
      url: 'https://tenant.example/page/privacy-policy',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: DynamicPageViewerScreen(page: page),
      ),
    );

    launcher.outcomes.addAll([false, true]);
    await tester.tap(find.byTooltip('Open in browser'));
    await tester.pumpAndSettle();

    expect(launcher.calls.length, 2);
    expect(launcher.calls.first.options.mode,
        PreferredLaunchMode.externalApplication);
    expect(launcher.calls.last.options.mode,
        PreferredLaunchMode.platformDefault);
    expect(launcher.calls.last.options.webOnlyWindowName, '_self');

    launcher.outcomes.addAll([
      PlatformException(code: 'no_browser'),
      false,
    ]);
    await tester.tap(find.byTooltip('Open in browser'));
    await tester.pumpAndSettle();

    expect(find.text('Could not open link in browser. Please try again.'),
        findsOneWidget);
  });

  testWidgets('rejects invalid URL scheme without calling launcher',
      (tester) async {
    const page = AppPageModel(
      id: 1,
      title: 'Privacy Policy',
      slug: 'privacy-policy',
      content: '<p>Policy</p>',
      url: 'file:///etc/passwd',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: DynamicPageViewerScreen(page: page),
      ),
    );

    await tester.tap(find.byTooltip('Open in browser'));
    await tester.pumpAndSettle();

    expect(launcher.calls, isEmpty);
    expect(find.text('Invalid or unsupported link URL.'), findsOneWidget);
  });
}
