import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_app/src/tools/changes.dart';
import 'package:platform_app/src/tools/models.dart';
import 'package:platform_app/src/widgets/peripherals_form.dart';

import 'support.dart';

void main() {
  final description = BaseDescription(fixtureData('describe'));
  final board = description.board('de2-115')!;

  Future<void> show(WidgetTester tester, PendingDocument pending) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: PeripheralsForm(
                pending: pending,
                onChanged: () => setState(() {}),
                offers: board.peripherals,
                kinds: description.kinds,
                board: board,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> choose(WidgetTester tester, String item) async {
    await tester.tap(find.byKey(const ValueKey('video-mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  PendingDocument document({Map<String, dynamic>? video}) => PendingDocument({
    'peripherals': {
      if (video != null) 'VIDEO': {'kind': 'video', 'base': '0x80100000'},
    },
    if (video != null) 'io': {'video': video},
  });

  Future<void> addVideo(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('add-offer-video')));
    await tester.pumpAndSettle();
  }

  testWidgets('um periférico novo leva o modo e o framebuffer', (tester) async {
    final pending = document();
    await show(tester, pending);
    await addVideo(tester);
    await choose(tester, '800x600@60');
    expect(valueAt(pending.current, ['io', 'video']), {
      'pixel_format': 'indexed',
      'fb_width': 320,
      'fb_height': 200,
      'width': 800,
      'height': 600,
      'refresh_hz': 60,
    });
    await choose(tester, 'Padrão da placa (640x480@60)');
    expect(valueAt(pending.current, ['io', 'video']), isNull);
    await choose(tester, '800x600@60');
    await tester.tap(find.byTooltip('Remover VIDEO'));
    await tester.pumpAndSettle();
    expect(valueAt(pending.current, ['io', 'video']), isNull);
  });

  testWidgets('com `io.video` salvo só o modo muda', (tester) async {
    final pending = document(video: {'fb_width': 400, 'fb_height': 300});
    await show(tester, pending);
    await choose(tester, '800x600@60');
    expect(
      [for (final c in pending.changes) c.path.join('.')],
      ['io.video.width', 'io.video.height', 'io.video.refresh_hz'],
    );
    await choose(tester, 'Padrão da placa (640x480@60)');
    expect(pending.dirty, isFalse);
  });
}
