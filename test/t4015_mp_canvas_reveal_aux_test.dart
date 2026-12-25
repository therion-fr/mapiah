// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_canvas_reveal_aux.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:material_ui/material_ui.dart';

/// A 100 x 100 screen at scale 1, showing canvas x 0..100 and y 0..100. Its
/// inner area, without the margin, is 5..95 on both axes.
const Size _screen = Size(100, 100);
const Rect _visible = Rect.fromLTRB(0, 0, 100, 100);

MPCanvasRevealResult? _reveal(Rect target, {double scale = 1}) =>
    MPCanvasRevealAux.reveal(
      visible: _visible,
      target: target,
      scale: scale,
      screenSize: _screen,
    );

void main() {
  test('a fully visible target needs no change', () {
    expect(_reveal(const Rect.fromLTRB(1, 1, 99, 99)), isNull);
    expect(_reveal(const Rect.fromLTRB(0, 0, 100, 100)), isNull);
  });

  test('a target sticking out on the right pans left just enough', () {
    final MPCanvasRevealResult result = _reveal(
      const Rect.fromLTRB(90, 40, 110, 60),
    )!;

    expect(result.scale, 1);
    expect(result.center.dx, closeTo(65, 1e-9));
    expect(result.center.dy, closeTo(50, 1e-9));
  });

  test('a target sticking out on the left pans just enough', () {
    final MPCanvasRevealResult result = _reveal(
      const Rect.fromLTRB(-30, 40, -10, 60),
    )!;

    expect(result.scale, 1);
    expect(result.center.dx, closeTo(15, 1e-9));
    expect(result.center.dy, closeTo(50, 1e-9));
  });

  test('targets above and below the view pan on the Y axis only', () {
    final MPCanvasRevealResult above = _reveal(
      const Rect.fromLTRB(40, 150, 60, 170),
    )!;
    final MPCanvasRevealResult below = _reveal(
      const Rect.fromLTRB(40, -70, 60, -50),
    )!;

    expect(above.center.dx, closeTo(50, 1e-9));
    expect(above.center.dy, closeTo(125, 1e-9));
    expect(below.center.dx, closeTo(50, 1e-9));
    expect(below.center.dy, closeTo(-25, 1e-9));
  });

  test('a target outside on both axes pans on both', () {
    final MPCanvasRevealResult result = _reveal(
      const Rect.fromLTRB(200, 300, 210, 310),
    )!;

    expect(result.scale, 1);
    expect(result.center.dx, closeTo(165, 1e-9));
    expect(result.center.dy, closeTo(265, 1e-9));
  });

  test('a target larger than the inner area zooms out, centered', () {
    final Rect target = const Rect.fromLTRB(0, 0, 400, 50);
    final MPCanvasRevealResult result = _reveal(target)!;

    expect(result.scale, lessThan(1));
    expect(result.center, target.center);
    expect(
      target.width * result.scale,
      lessThanOrEqualTo(_screen.width * (1 - mpCanvasVisibleMargin)),
    );
  });

  test('a target taller than the inner area zooms out too', () {
    final MPCanvasRevealResult result = _reveal(
      const Rect.fromLTRB(10, 50, 20, 145),
    )!;

    expect(result.scale, lessThan(1));
  });

  test('a tiny target outside the view never zooms in', () {
    final MPCanvasRevealResult result = _reveal(
      const Rect.fromLTRB(500, 500, 500.001, 500.001),
      scale: 0.5,
    )!;

    expect(result.scale, 0.5);
  });

  test('a zero-size target only pans', () {
    final MPCanvasRevealResult result = _reveal(
      Rect.fromCenter(center: const Offset(300, 50), width: 0, height: 0),
    )!;

    expect(result.scale, 1);
    expect(result.center.dx, closeTo(255, 1e-9));
    expect(result.center.dy, closeTo(50, 1e-9));
  });

  test('a zoomed view uses the canvas size of the visible rect', () {
    // Scale 2: the 100 px screen shows 50 canvas units.
    final MPCanvasRevealResult result = MPCanvasRevealAux.reveal(
      visible: const Rect.fromLTRB(0, 0, 50, 50),
      target: const Rect.fromLTRB(60, 20, 70, 30),
      scale: 2,
      screenSize: _screen,
    )!;

    expect(result.scale, 2);
    expect(result.center.dx, closeTo(47.5, 1e-9));
    expect(result.center.dy, closeTo(25, 1e-9));
  });

  group('with obstacles', () {
    /// An 800 x 600 screen at scale 1, showing canvas x 0..800 and y 0..600,
    /// covered as by the buttons of the drawing area. The Y axis of the canvas
    /// points up, so the top of the screen is at y 600.
    const Size screen = Size(800, 600);
    const Rect visible = Rect.fromLTRB(0, 0, 800, 600);
    const Rect topLeft = Rect.fromLTRB(16, 256, 352, 584);
    const Rect topRight = Rect.fromLTRB(552, 496, 784, 584);
    const Rect bottomRight = Rect.fromLTRB(728, 16, 784, 328);
    const List<Rect> buttons = <Rect>[topLeft, topRight, bottomRight];

    /// The same view and buttons at [scale], in canvas coordinates.
    Rect atScale(Rect rect, double scale, Offset center) => Rect.fromLTRB(
      center.dx + (rect.left - 400) / scale,
      center.dy + (rect.top - 300) / scale,
      center.dx + (rect.right - 400) / scale,
      center.dy + (rect.bottom - 300) / scale,
    );

    MPCanvasRevealResult? reveal(
      Rect target, {
      double scale = 1,
      Offset center = const Offset(400, 300),
      List<Rect> obstacles = buttons,
    }) => MPCanvasRevealAux.reveal(
      visible: atScale(visible, scale, center),
      target: target,
      scale: scale,
      screenSize: screen,
      obstacles: <Rect>[
        for (final Rect obstacle in obstacles) atScale(obstacle, scale, center),
      ],
    );

    /// Checks that [result] shows [target] whole and clear of the buttons,
    /// and that showing it again changes nothing.
    void expectClear(MPCanvasRevealResult result, Rect target) {
      final Rect view = atScale(visible, result.scale, result.center);

      expect(view.expandToInclude(target), view);

      for (final Rect button in buttons) {
        expect(
          atScale(button, result.scale, result.center).overlaps(target),
          isFalse,
        );
      }

      expect(
        reveal(target, scale: result.scale, center: result.center),
        isNull,
      );
    }

    test('a target clear of them needs no change', () {
      expect(reveal(const Rect.fromLTRB(400, 200, 500, 300)), isNull);
      // Between the buttons and the edge of the view.
      expect(reveal(const Rect.fromLTRB(2, 300, 12, 310)), isNull);
    });

    test('a target under each one moves the shortest way out', () {
      final Rect underTopLeft = Rect.fromCenter(
        center: const Offset(340, 450),
        width: 10,
        height: 10,
      );
      final Rect underTopRight = Rect.fromCenter(
        center: const Offset(650, 510),
        width: 10,
        height: 10,
      );
      final Rect underBottomRight = Rect.fromCenter(
        center: const Offset(740, 100),
        width: 10,
        height: 10,
      );

      for (final (Rect target, Offset center) in <(Rect, Offset)>[
        // Right of the group, 8 px away: 335 goes to 360.
        (underTopLeft, const Offset(375, 300)),
        // Below the group: 515 goes to 488.
        (underTopRight, const Offset(400, 327)),
        // Left of the group: 745 goes to 720.
        (underBottomRight, const Offset(425, 300)),
      ]) {
        final MPCanvasRevealResult result = reveal(target)!;

        expect(result.scale, 1);
        expect(result.center.dx, closeTo(center.dx, 1e-9));
        expect(result.center.dy, closeTo(center.dy, 1e-9));
        expectClear(result, target);
      }
    });

    test('a zero-size target moves out too', () {
      final Rect target = Rect.fromCenter(
        center: const Offset(100, 400),
        width: 0,
        height: 0,
      );

      expectClear(reveal(target)!, target);
    });

    test('a target that covers two of them goes where it fits', () {
      const Rect target = Rect.fromLTRB(300, 480, 600, 560);
      final MPCanvasRevealResult result = reveal(target)!;

      expect(result.scale, 1);
      expectClear(result, target);
    });

    test('a target outside the view comes in clear of them', () {
      for (final Rect target in const <Rect>[
        Rect.fromLTRB(-500, 400, -480, 420),
        Rect.fromLTRB(900, 100, 1000, 200),
        Rect.fromLTRB(300, 2000, 310, 2010),
        Rect.fromLTRB(-900, -900, -800, -800),
      ]) {
        final MPCanvasRevealResult result = reveal(target)!;

        expect(result.scale, 1);
        expectClear(result, target);
      }
    });

    test('the space they take on the canvas follows the scale', () {
      const Offset center = Offset(-70, 30);

      for (final double scale in const <double>[0.01, 0.5, 4, 250]) {
        final Rect target = Rect.fromCenter(
          center: atScale(topLeft, scale, center).center,
          width: 20 / scale,
          height: 20 / scale,
        );
        final MPCanvasRevealResult result = reveal(
          target,
          scale: scale,
          center: center,
        )!;

        expect(result.scale, scale);
        expectClear(result, target);
      }
    });

    test('a target in the view but too large for the free areas stays', () {
      expect(reveal(const Rect.fromLTRB(20, 20, 780, 580)), isNull);
      expect(reveal(const Rect.fromLTRB(100, 100, 700, 500)), isNull);
    });

    test('a target outside that fits only the whole view pans as before', () {
      const Rect target = Rect.fromLTRB(500, 50, 1100, 550);
      final MPCanvasRevealResult result = reveal(target)!;

      expect(result.scale, 1);
      expect(result.center, reveal(target, obstacles: <Rect>[])!.center);
    });

    test('a target larger than the view zooms out into a free area', () {
      for (final Rect target in const <Rect>[
        Rect.fromLTRB(-1000, -1000, 1000, 1000),
        Rect.fromLTRB(-5000, 0, 5000, 10),
        Rect.fromLTRB(0, -5000, 0, 5000),
      ]) {
        final MPCanvasRevealResult result = reveal(target)!;

        expect(result.scale, lessThan(1));
        expectClear(result, target);
      }
    });

    test('a very small view zooms out as without them', () {
      const Rect target = Rect.fromLTRB(0, 0, 400, 400);

      MPCanvasRevealResult small(List<Rect> obstacles) =>
          MPCanvasRevealAux.reveal(
            visible: _visible,
            target: target,
            scale: 1,
            screenSize: _screen,
            obstacles: obstacles,
          )!;

      for (final List<Rect> obstacles in const <List<Rect>>[
        // A thin strip is left free, then nothing.
        <Rect>[Rect.fromLTRB(0, 0, 70, 100)],
        <Rect>[Rect.fromLTRB(-10, -10, 110, 110)],
      ]) {
        final MPCanvasRevealResult result = small(obstacles);

        expect(result.center, small(const <Rect>[]).center);
        expect(result.scale, small(const <Rect>[]).scale);
      }
    });
  });
}
