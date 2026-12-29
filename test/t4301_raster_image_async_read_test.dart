// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io' show FileSystemException;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/auxiliary/mp_element_edit_aux.dart';
import 'package:mapiah/src/auxiliary/mp_local_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_memory_file_system.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:path/path.dart' as p;

/// A PNG image of one pixel.
const String _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
    'WjR9awAAAABJRU5ErkJggg==';

/// A file system that, as a server's, only reads `.png` files
/// asynchronously.
class _AsyncImagesFileSystem extends MPMemoryFileSystem {
  bool failsToRead = false;

  @override
  bool get canAlwaysReadSync => false;

  @override
  Uint8List readAsBytesSync(String path) {
    if (p.extension(path) == '.png') {
      throw FileSystemException('Not loaded', path);
    }

    return super.readAsBytesSync(path);
  }

  @override
  Future<Uint8List> readAsBytes(String path) async {
    if (failsToRead) {
      throw FileSystemException('No answer', path);
    }

    return super.readAsBytesSync(path);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final String folder = p.absolute('drawings');
  late _AsyncImagesFileSystem fileSystem;
  late TH2FileEditController controller;

  setUp(() {
    mpLocator.appLocalizations = AppLocalizationsEn();
    mpLocator.mpGeneralController.reset();
    fileSystem = _AsyncImagesFileSystem();
    fileSystem.createDirectorySync(folder, recursive: true);
    fileSystem.writeAsStringSync(
      p.join(folder, 'drawing.th2'),
      'encoding utf-8\n',
    );
    fileSystem.writeAsBytesSync(
      p.join(folder, 'image.png'),
      base64Decode(_pngBase64),
    );
    controller = TH2FileEditControllerBase.create(
      p.join(folder, 'drawing.th2'),
      fileSystem: fileSystem,
    );
  });

  tearDown(() {
    controller.dispose();
    mpLocator.mpGeneralController.reset();
  });

  Future<ui.Image> read(String name) =>
      MPElementEditAux.getRasterImageFrameInfo(
        controller,
        name,
        fileSystem: fileSystem,
      );

  test('the disk and the memory can always read synchronously', () {
    expect(const MPLocalFileSystem().canAlwaysReadSync, isTrue);
    expect(MPMemoryFileSystem().canAlwaysReadSync, isTrue);
  });

  test('an image that can only be read asynchronously is read', () async {
    final ui.Image image = await read('image.png');

    expect((image.width, image.height), (1, 1));
  });

  test('a missing image shows the "not found" picture', () async {
    expect((await read('missing.png')).width, greaterThan(1));
  });

  test(
    'an image that fails to be read shows the "not found" picture',
    () async {
      fileSystem.failsToRead = true;

      expect((await read('image.png')).width, greaterThan(1));
    },
  );
}
