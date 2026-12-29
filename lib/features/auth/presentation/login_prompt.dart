import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_controller.dart';

bool _hasToken(String? token) => token != null && token.isNotEmpty;

/// Token sesi saat ini. Halaman yang dibuka saat masih tamu menyimpan
/// [accessToken] kosong, jadi setelah login token diambil dari sesi.
String? currentAccessToken(BuildContext context, String? accessToken) {
  if (_hasToken(accessToken)) return accessToken;
  return ProviderScope.containerOf(
    context,
    listen: false,
  ).read(authControllerProvider).asData?.value?.accessToken;
}

/// Mengembalikan token bila user sudah login. Untuk tamu, menampilkan ajakan
/// masuk dan mengembalikan `null`: aksi tidak dijalankan otomatis setelah
/// login, karena status like/follow yang tampil masih milik tamu.
Future<String?> requireLogin(
  BuildContext context, {
  required String? accessToken,
  required String message,
}) async {
  final token = currentAccessToken(context, accessToken);
  if (_hasToken(token)) return token;

  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final wantsLogin = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    backgroundColor: const Color(0xFF121212),
    builder: (context) => _LoginPromptSheet(message: message),
  );
  if (wantsLogin != true) return null;

  await container.read(authControllerProvider.notifier).signIn();
  if (container.read(authControllerProvider).hasError) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Login gagal. Silakan coba lagi.')),
    );
  }
  return null;
}

class _LoginPromptSheet extends StatelessWidget {
  const _LoginPromptSheet({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Masuk ke MokiBox',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Masuk'),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Nanti saja'),
          ),
        ],
      ),
    ),
  );
}

/// Isi halaman yang hanya tersedia setelah login.
class LoginGate extends ConsumerWidget {
  const LoginGate({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline, size: 52, color: Colors.white70),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            if (auth.hasError) ...[
              Text(
                'Login gagal. Silakan coba lagi.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton.icon(
              onPressed: auth.isLoading
                  ? null
                  : () => ref.read(authControllerProvider.notifier).signIn(),
              icon: const Icon(Icons.login_rounded, size: 20),
              label: Text(auth.isLoading ? 'Menghubungkan...' : 'Masuk'),
            ),
          ],
        ),
      ),
    );
  }
}
