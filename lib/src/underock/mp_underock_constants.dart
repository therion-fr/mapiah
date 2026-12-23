// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
/// The constants of the file system of Underock, apart from
/// `mp_constants.dart`, which is upstream's.
library;

/// How long a request waits for its whole answer.
const Duration mpUnderockRequestTimeout = Duration(seconds: 30);

/// How long the list of the files and an image wait for their whole answer:
/// they can weigh tens of megabytes.
const Duration mpUnderockLargeAnswerTimeout = Duration(minutes: 3);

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

/// How long `MPUnderockDraftSaver.saveAll` takes at most by default.
const Duration mpUnderockSaveTimeout = Duration(seconds: 25);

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
