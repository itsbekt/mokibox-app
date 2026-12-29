import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mokibox/app/app.dart';
import 'package:mokibox/core/config/app_config.dart';
import 'package:mokibox/core/network/api_client.dart';
import 'package:mokibox/core/storage/session_manager.dart';
import 'package:mokibox/features/auth/providers/auth_controller.dart';
import 'package:mokibox/features/dm/providers/dm_controller.dart';

final _session = SessionTokens(
  accessToken: 'token-1',
  refreshToken: 'refresh-1',
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
);

class _FakeAuth extends AuthController {
  _FakeAuth({this.restored, this.failSignIn = false});

  final Future<SessionTokens?>? restored;
  final bool failSignIn;
  int signIns = 0;

  @override
  Future<SessionTokens?> build() => restored ?? Future.value(null);

  @override
  Future<void> signIn() async {
    signIns++;
    state = const AsyncLoading();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    state = failSignIn
        ? AsyncError(Exception('gagal'), StackTrace.empty)
        : AsyncData(_session);
  }

  @override
  Future<void> signOut() async {
    state = const AsyncLoading();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    state = const AsyncData(null);
  }
}

class _StubDm extends DmController {
  @override
  DmState build() => const DmState.unauthenticated();
}

Map<String, dynamic> _video(int n) => {
  'id': 'video-$n',
  'user_id': 'user-$n',
  'title': 'Judul $n',
  'duration_seconds': 15,
  'status': 'READY',
  'retry_count': 0,
  'likes_count': 5,
  'views_count': 100,
  'comments_count': 3,
  'created_at': '2026-12-17T00:00:00Z',
  'thumbnail_url': null,
  'hls_playlist_url': null,
  'hashtags': <String>['lucu'],
  'user': {'id': 'user-$n', 'username': 'user$n', 'display_name': 'User $n'},
};

Map<String, dynamic> _page(List<dynamic> data) => {
  'data': data,
  'pagination': {'next_cursor': null, 'has_more': false},
};

/// Backend tiruan yang menolak tamu persis seperti server: hanya GET publik
/// yang boleh tanpa token.
ApiClient _client(List<String> log) {
  final client = ApiClient(
    const AppConfig(
      apiBaseUrl: 'https://api.example.test',
      zitadelIssuerUrl: 'https://auth.example.test',
      zitadelNativeClientId: 'native-client',
      zitadelApplicationId: 'application',
      zitadelApiClientId: 'api-client',
      oidcApiProjectId: 'project',
      zitadelRedirectUri: 'mokibox:/callback',
    ),
  );
  client.dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final guest = !options.headers.containsKey('Authorization');
        log.add('${guest ? 'tamu' : 'user'} ${options.method} ${options.path}');
        final path = options.path;
        final Object? body = switch (path) {
          '/api/feed/home' => _page([_video(1), _video(2), _video(3)]),
          '/api/videos/video-2' => {'data': _video(2)},
          '/api/hashtags/trending' => _page([]),
          '/api/hashtags/search' => _page([]),
          '/api/live/streams' => {
            'data': {'streams': <dynamic>[]},
          },
          '/api/search' => {
            'data': {
              'users': <dynamic>[],
              'videos': [_video(9)],
            },
            'pagination': <String, dynamic>{},
          },
          _ => null,
        };
        if (body != null || (!guest && options.method != 'GET')) {
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: body),
          );
        } else {
          handler.reject(
            DioException.badResponse(
              statusCode: guest ? 401 : 404,
              requestOptions: options,
              response: Response(
                requestOptions: options,
                statusCode: guest ? 401 : 404,
                data: <String, dynamic>{},
              ),
            ),
          );
        }
      },
    ),
  );
  return client;
}

Future<void> _pumpApp(
  WidgetTester tester,
  _FakeAuth auth,
  List<String> log,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(() => auth),
        dmControllerProvider.overrideWith(_StubDm.new),
        apiClientProvider.overrideWithValue(_client(log)),
      ],
      child: const MokiBoxApp(),
    ),
  );
  await _settle(tester);
}

// Bukan pumpAndSettle: halaman notifikasi/indikator loading beranimasi terus.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('tamu langsung menonton feed tanpa request berizin', (
    tester,
  ) async {
    final log = <String>[];
    await _pumpApp(tester, _FakeAuth(), log);

    expect(find.text('Beranda'), findsOneWidget);
    expect(find.text('Judul 1'), findsOneWidget);
    expect(log, contains('tamu GET /api/feed/home'));
    expect(log.where((e) => e.contains('/view')), isEmpty);
  });

  testWidgets('aksi tamu memunculkan ajakan masuk, bukan request', (
    tester,
  ) async {
    final auth = _FakeAuth();
    final log = <String>[];
    await _pumpApp(tester, auth, log);
    log.clear();

    for (final icon in [
      Icons.favorite_border_rounded,
      Icons.chat_bubble_outline_rounded,
    ]) {
      await tester.tap(find.byIcon(icon).first);
      await _settle(tester);
      expect(find.text('Masuk ke MokiBox'), findsWidgets, reason: '$icon');
      await tester.tap(find.text('Nanti saja'));
      await _settle(tester);
      expect(find.text('Nanti saja'), findsNothing);
    }
    expect(auth.signIns, 0);
    expect(log, isEmpty);
  });

  testWidgets('setelah login kembali ke video yang sedang ditonton', (
    tester,
  ) async {
    final auth = _FakeAuth();
    final log = <String>[];
    await _pumpApp(tester, auth, log);
    await tester.drag(find.byType(PageView), const Offset(0, -500));
    await _settle(tester);
    expect(find.text('Judul 2'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
    await _settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.widgetWithText(FilledButton, 'Masuk'),
      ),
    );
    await _settle(tester);

    expect(auth.signIns, 1);
    expect(find.text('Judul 2'), findsOneWidget);
    expect(log, contains('user GET /api/feed/home'));
    // Like tidak dijalankan diam-diam.
    expect(log.where((e) => e.contains('/like')), isEmpty);

    // Video yang dilanjutkan tidak muncul dua kali di feed.
    await tester.drag(find.byType(PageView), const Offset(0, -500));
    await _settle(tester);
    expect(find.text('Judul 1'), findsOneWidget);
  });

  testWidgets('login gagal memberi tahu dan tamu tetap bisa menonton', (
    tester,
  ) async {
    await _pumpApp(tester, _FakeAuth(failSignIn: true), []);
    await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
    await _settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.widgetWithText(FilledButton, 'Masuk'),
      ),
    );
    await _settle(tester);
    expect(find.text('Login gagal. Silakan coba lagi.'), findsWidgets);
    expect(find.text('Judul 1'), findsOneWidget);
  });

  testWidgets('tamu bisa mencari dan membuka hasil video', (tester) async {
    final log = <String>[];
    await _pumpApp(tester, _FakeAuth(), log);
    await tester.tap(find.byTooltip('Cari video'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField).last, 'kucing');
    await _settle(tester);
    expect(log, contains('tamu GET /api/search'));
    await tester.tap(find.text('Judul 9'));
    await _settle(tester);
    expect(find.text('Judul 9'), findsOneWidget);
    expect(find.text('Untuk Kamu'), findsOneWidget);
  });

  testWidgets('sesi tersimpan dipulihkan dulu, feed tidak dimuat sebagai tamu', (
    tester,
  ) async {
    final restored = Completer<SessionTokens?>();
    final log = <String>[];
    await _pumpApp(tester, _FakeAuth(restored: restored.future), log);
    expect(log.where((e) => e.contains('/feed/home')), isEmpty);
    restored.complete(_session);
    await _settle(tester);
    expect(log.where((e) => e.contains('/feed/home')), [
      'user GET /api/feed/home',
    ]);
    expect(find.text('Judul 1'), findsOneWidget);
  });

  testWidgets('logout melanjutkan feed sebagai tamu', (tester) async {
    final auth = _FakeAuth(restored: Future.value(_session));
    final log = <String>[];
    await _pumpApp(tester, auth, log);
    log.clear();
    unawaited(auth.signOut());
    await _settle(tester);
    expect(log.where((e) => e.contains('/feed/home')), [
      'tamu GET /api/feed/home',
    ]);
    expect(find.text('Judul 1'), findsOneWidget);
  });

  testWidgets('tab yang butuh akun dan Go Live menawarkan login', (
    tester,
  ) async {
    await _pumpApp(tester, _FakeAuth(), []);
    for (final (tab, message) in [
      ('Pasar', 'Masuk untuk melihat pasar.'),
      ('Notifikasi', 'Masuk untuk melihat notifikasi.'),
    ]) {
      await tester.tap(find.text(tab).last);
      await _settle(tester);
      expect(find.text(message), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Masuk'), findsOneWidget);
    }
    await tester.tap(find.text('Live').last);
    await _settle(tester);
    await tester.tap(find.text('Go Live'));
    await _settle(tester);
    expect(find.text('Masuk untuk memulai siaran langsung.'), findsOneWidget);
  });
}
