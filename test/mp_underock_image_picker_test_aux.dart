// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'mp_fake_platform_file.dart';

/// A PNG of one point.
final Uint8List mpTestPNG = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

const String mpTestXVI =
    'set XVIgrids {1.0 m}\n'
    'set XVIstations {\n}\n'
    'set XVIshots {\n}\n'
    'set XVIsketchlines {\n}\n'
    'set XVIgrid {0.0 0.0 10.0 0.0 0.0 10.0 4 5}\n';

/// A file of the computer of the person, as a browser gives it: with its name
/// and its bytes, without its path.
final class MPFakeBrowserFile extends MPFakePlatformFile {
  final Uint8List bytes;

  final int? size;

  MPFakeBrowserFile(super.path, this.bytes, {this.size});

  @override
  String? get path => null;

  @override
  Future<int> length() async => size ?? bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}

/// A file picker where the person chooses [file].
class MPFakeFilePicker extends FilePickerPlatform {
  PlatformFile? file;

  /// What the picker throws instead of opening, `null` for nothing.
  Exception? error;

  FileType? offeredType;

  List<String>? offered;

  /// The person takes the time it takes to choose, `null` for none.
  Future<void>? choice;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    offeredType = type;
    offered = allowedExtensions;
    await choice;

    if (error != null) {
      throw error!;
    }

    return file;
  }
}
