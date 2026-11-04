import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:invoicesnap/providers/auth_provider.dart';
import 'package:invoicesnap/screens/auth/login_screen.dart';
import 'package:invoicesnap/screens/auth/register_screen.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    required Size size,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: screen,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
  }

  testWidgets('login fits a compact phone without layout overflow', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const LoginScreen(),
      size: const Size(360, 640),
    );

    expect(find.text('Sign In to Workspace'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
  });

  testWidgets('login backdrop keeps the full image visible on phones', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const LoginScreen(),
      size: const Size(390, 844),
    );

    final backdrop = find.byWidgetPredicate((widget) {
      if (widget is! Image) return false;
      final provider = widget.image;
      return provider is AssetImage &&
          provider.assetName == 'assets/images/auth_office_backdrop.jpg';
    });

    expect(backdrop, findsOneWidget);
    expect(tester.widget<Image>(backdrop).fit, BoxFit.contain);
  });

  testWidgets('registration backdrop keeps the full image visible on phones', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const RegisterScreen(),
      size: const Size(390, 844),
    );

    final backdrop = find.byWidgetPredicate((widget) {
      if (widget is! Image) return false;
      final provider = widget.image;
      return provider is AssetImage &&
          provider.assetName == 'assets/images/auth_office_backdrop.jpg';
    });

    expect(backdrop, findsOneWidget);
    expect(tester.widget<Image>(backdrop).fit, BoxFit.contain);
  });

  testWidgets('registration uses two columns on phone screens', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const RegisterScreen(),
      size: const Size(360, 800),
    );

    final name = tester.getCenter(find.text('Full Name'));
    final username = tester.getCenter(find.text('Username'));
    final email = tester.getCenter(find.text('Work Email'));
    final phone = tester.getCenter(find.text('Phone Number'));

    expect(name.dy, closeTo(username.dy, 1));
    expect(email.dy, closeTo(phone.dy, 1));
    expect(name.dx, lessThan(username.dx));
    expect(email.dx, lessThan(phone.dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('registration remains scroll-safe on a small handset', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const RegisterScreen(),
      size: const Size(320, 568),
    );

    expect(find.text('Create Workspace'), findsNWidgets(2));
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -500),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
