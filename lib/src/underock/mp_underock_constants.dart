// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
/// The constants of the file system of Underock, apart from
/// `mp_constants.dart`, which is upstream's.
library;

import 'package:mapiah/src/controllers/types/mp_setting_type.dart';

/// The size of the text of the text editors, in pixels, until the person
/// chooses another one: the smallest size F-ACC-02 allows.
const double mpUnderockTextEditorFontSize = 16;

/// The default values of the settings that are not those of Mapiah.
const Map<MPSettingID, double> mpUnderockDoubleSettingDefaults =
    <MPSettingID, double>{
      MPSettingID.TextEditor_FontSize: mpUnderockTextEditorFontSize,
    };

/// The same for the settings that are on or off. The files of a draft are in
/// git, so a drawing keeps the lines nobody touched.
const Map<MPSettingID, bool> mpUnderockBoolSettingDefaults =
    <MPSettingID, bool>{MPSettingID.TH2Edit_KeepJunkLines: true};

/// How long a request waits for its whole answer.
const Duration mpUnderockRequestTimeout = Duration(seconds: 30);

/// How long the list of the files and an image wait for their whole answer:
/// they can weigh tens of megabytes.
const Duration mpUnderockLargeAnswerTimeout = Duration(minutes: 3);

/// How long the server may take to get an image and answer: 15 MB take about
/// 10 minutes at 0.2 Mbit/s. The person can give up before.
const Duration mpUnderockUploadTimeout = Duration(minutes: 15);

/// The biggest image and the biggest text the server takes, in bytes
/// (T-IMG-07, T-FIC-08).
const int mpUnderockMaxImageBytes = 15 * 1024 * 1024;
const int mpUnderockMaxTextBytes = 5 * 1024 * 1024;

/// The folder of a new image, beside its drawing, as the shell does.
const String mpUnderockImageFolder = 'img';

/// The longest name of an image, in characters (T-IMG-06).
const int mpUnderockMaxImageNameLength = 100;

/// The extension of the sketches, which are texts for the server.
const String mpUnderockSketchExtension = 'xvi';

/// How many requests of the same kind (reads at startup, writes) are sent at
/// the same time.
const int mpUnderockMaxParallelRequests = 4;

/// The waits before a request is sent again after a cut, the last one for
/// every later attempt.
const List<Duration> mpUnderockRetryDelays = <Duration>[
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
  Duration(seconds: 8),
  Duration(seconds: 16),
  Duration(seconds: 30),
];

/// How long `MPUnderockWriteQueue.flush` waits by default.
const Duration mpUnderockFlushTimeout = Duration(seconds: 30);

/// How long `MPUnderockDraftSaver.saveAll` takes at most by default, and the
/// answer to `document/flush` since it came (T-PMW-19).
const Duration mpUnderockSaveTimeout = Duration(seconds: 25);

/// How long Mapiah waits after the last change before it saves by itself.
const Duration mpUnderockAutosavePause = Duration(seconds: 1);

/// How long a change waits at most when the person goes on.
const Duration mpUnderockAutosaveLimit = Duration(seconds: 10);

/// The waits before the settings of the account are read again after a cut.
const List<Duration> mpUnderockSettingsReadRetryDelays = <Duration>[
  Duration(seconds: 1),
  Duration(seconds: 2),
];

/// How long the changes of the settings gather before they are sent.
const Duration mpUnderockSettingsPause = Duration(seconds: 1);

/// How long the read-only state waits at most for the end of a gesture.
const Duration mpUnderockGestureEndTimeout = Duration(seconds: 3);

/// The wait before the state of a compilation is read for the first time,
/// then before each other time.
const Duration mpUnderockFirstCompilationReadDelay = Duration(seconds: 1);
const Duration mpUnderockCompilationReadDelay = Duration(seconds: 2);

/// How many times in a row reading the state of a compilation can fail
/// before Mapiah gives up following it.
const int mpUnderockMaxCompilationReadFailures = 8;

/// How much of the log of Therion Mapiah shows, in bytes: its end, when it
/// is longer.
const int mpUnderockMaxLogBytes = 1024 * 1024;

/// The exit code of Therion when it is killed: it ran for too long or used
/// too much memory.
const int mpUnderockKilledExitCode = 137;

/// The extension of the log files, which are not outputs for the person.
const String mpUnderockLogExtension = '.log';

/// The longest path the server accepts, in UTF-8 bytes.
const int mpUnderockMaxPathBytes = 4000;

/// The extensions of the images, which the server gives by a route of their
/// own, without their dot and in lower case.
const Set<String> mpUnderockImageExtensions = <String>{
  'png',
  'jpg',
  'jpeg',
  'gif',
  'pnm',
  'ppm',
  'pgm',
  'pbm',
};

/// Those of [mpUnderockImageExtensions] no browser shows: the server gives
/// such an image as a PNG.
const Set<String> mpUnderockConvertedImageExtensions = <String>{
  'pnm',
  'ppm',
  'pgm',
  'pbm',
};

/// The longest message between Mapiah and the shell, in characters
/// (T-PMW-06).
const int mpUnderockMaxMessageLength = 16 * 1024 * 1024;

/// The most items of a list in a message of the shell (T-PMW-17, T-PMW-20).
const int mpUnderockMaxItemsPerMessage = 10000;

/// The bounds of the text size the shell gives (T-PMW-21).
const double mpUnderockMinTextScale = 0.5;
const double mpUnderockMaxTextScale = 4;

/// How long a control asked by the shell takes the focus again when the
/// browser gives it to another one (T-PMW-33). Then it is checked each time
/// this delay is over, and a frame is drawn.
const Duration mpUnderockFocusHoldTime = Duration(milliseconds: 100);

/// How many checks in a row must find the focus at its place.
const int mpUnderockFocusGoodChecks = 2;

/// How many checks are made at most.
const int mpUnderockFocusMaxChecks = 20;
