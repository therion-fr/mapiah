// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/elements/th_project/th_project_parse_error.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_compilation.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';

/// Why Mapiah can't open a draft.
enum MPUnderockStartProblem {
  /// The address of the page misses something, or is damaged.
  wrongAddress,

  /// The shell and Mapiah don't understand each other.
  noLink,

  /// The person must log in again.
  sessionExpired,

  /// The person has no right on the repository.
  noRight,

  /// The draft is not there any more.
  noDraft,

  /// The draft does not have the root file of the address.
  noRootFile,

  /// The server does not answer.
  noAnswer,

  /// The server answers that something is wrong.
  serverTrouble,
}

/// Why a compilation gives no result.
enum MPUnderockCompilationProblem {
  /// The person must log in again.
  sessionExpired,

  /// The person has no right on the repository.
  noRight,

  /// This server does not compile.
  unavailable,

  /// The draft or the file to compile is not there any more.
  noRootFile,

  /// The server does not know the compilation any more.
  forgotten,

  /// Too many compilations of the person wait already.
  tooMany,

  /// Nobody knows whether the server got the request.
  launchCut,

  /// The server does not say any more where the compilation is.
  followLost,

  /// The server refuses the request for another reason.
  requestRefused,

  /// The compilation service refuses the project.
  projectRefused,

  /// The compilation service does not answer the server.
  executorSilent,

  /// The files could not be given to the compilation service.
  copyFailed,

  /// The compilation service misses its Therion.
  imageUnavailable,

  /// The compilation service lost the compilation.
  lost,

  /// Therion did not run, for a reason Mapiah doesn't know.
  notRun,

  /// Therion was killed: too long, or too much memory.
  killed,

  /// Therion ended with an error.
  therionFailed,

  /// Somebody stopped the compilation.
  stopped,

  /// The server deleted the outputs.
  outputsDeleted;

  /// The problem behind the code [reason] of a failed compilation.
  static MPUnderockCompilationProblem ofReason(String reason) =>
      switch (reason) {
        'refus' => projectRefused,
        'executeur_muet' => executorSilent,
        'copie_impossible' => copyFailed,
        'image_indisponible' => imageUnavailable,
        'oubliee' => lost,
        _ => notRun,
      };
}

/// The texts of Mapiah for Underock, apart from the `.arb` files, which are
/// upstream's. Underock is in French only.
class MPUnderockMessages {
  MPUnderockMessages._();

  static const String startFailureTitle = "Le projet ne s'ouvre pas";

  static const String detailLabel = 'Détail pour le dépannage :';

  /// What happened.
  static String causeOf(MPUnderockStartProblem problem) => switch (problem) {
    MPUnderockStartProblem.wrongAddress =>
      "L'adresse de cette page est incomplète.",
    MPUnderockStartProblem.noLink =>
      "L'éditeur ne comprend pas la page d'Underock qui le contient.",
    MPUnderockStartProblem.sessionExpired => 'Votre connexion a expiré.',
    MPUnderockStartProblem.noRight =>
      "Vous n'avez pas le droit de modifier ce projet.",
    MPUnderockStartProblem.noDraft => "Ce brouillon n'existe plus.",
    MPUnderockStartProblem.noRootFile =>
      'Le fichier principal du projet est absent de ce brouillon.',
    MPUnderockStartProblem.noAnswer => 'Le serveur ne répond pas.',
    MPUnderockStartProblem.serverTrouble => 'Le serveur a un problème.',
  };

  /// What to do. [isInFrame] says whether the page of Underock is around
  /// Mapiah: it is then the page to load again.
  static String adviceOf(
    MPUnderockStartProblem problem, {
    bool isInFrame = false,
  }) => switch (problem) {
    MPUnderockStartProblem.wrongAddress =>
      "Revenez à l'accueil d'Underock, puis ouvrez le projet depuis la "
          'liste.',
    MPUnderockStartProblem.noLink =>
      "Rechargez la page d'Underock. Si le problème continue, prévenez un "
          'responsable.',
    MPUnderockStartProblem.sessionExpired when isInFrame =>
      'Connectez-vous de nouveau à Underock dans un autre onglet. Revenez '
          "ensuite ici, puis rechargez la page d'Underock si le projet ne "
          "s'ouvre pas tout seul.",
    MPUnderockStartProblem.sessionExpired =>
      "Revenez à l'accueil d'Underock, connectez-vous, puis ouvrez de "
          'nouveau le projet.',
    MPUnderockStartProblem.noRight =>
      'Demandez ce droit à un responsable du projet.',
    MPUnderockStartProblem.noDraft =>
      "Revenez à l'accueil d'Underock, puis choisissez un autre brouillon.",
    MPUnderockStartProblem.noRootFile =>
      "Revenez à l'accueil d'Underock, puis vérifiez les fichiers du "
          'brouillon.',
    MPUnderockStartProblem.noAnswer =>
      'Vérifiez votre connexion à Internet, puis rechargez '
          '${_pageName(isInFrame: isInFrame)}.',
    MPUnderockStartProblem.serverTrouble =>
      'Attendez quelques minutes, puis rechargez '
          '${_pageName(isInFrame: isInFrame)}. Si le problème continue, '
          'prévenez un responsable.',
  };

  /// Why Mapiah has its first settings, and what to do.
  static String settingsNotRead({required bool isInFrame}) =>
      "Vos réglages de Mapiah n'ont pas pu être lus sur le serveur. Si vous "
      'les changez maintenant, vos changements ne seront pas gardés. Pour '
      'retrouver vos réglages, rechargez '
      '${_pageName(isInFrame: isInFrame)}.';

  static String _pageName({required bool isInFrame}) =>
      isInFrame ? "la page d'Underock" : 'cette page';

  /// The detail of [result], for the person who repairs. `null` when there
  /// is nothing to add.
  static String? detailOf(MPUnderockResult<void>? result) => switch (result) {
    MPUnderockRefusal<void>(
      status: final int status,
      code: final String? code,
    ) =>
      (code == null) ? '$status' : '$status $code',
    MPUnderockCut<void>(reason: final Object reason) => '$reason',
    _ => null,
  };

  static const String saving = 'Enregistrement du projet…';

  static const String followRetried =
      'Le serveur ne répond pas. Mapiah essaie de nouveau.';

  static const String _notLaunched =
      "La compilation n'est pas lancée : le serveur n'a pas toutes vos "
      'modifications.';

  /// Where a compilation is.
  static String stateOf(MPUnderockCompilation compilation) {
    final int? rank = compilation.rank;

    return switch (compilation.state) {
      MPUnderockCompilationState.waiting =>
        (rank == null) ? 'En attente' : 'En attente : rang $rank',
      MPUnderockCompilationState.running => 'Compilation en cours',
      MPUnderockCompilationState.succeeded => 'Compilation réussie',
      MPUnderockCompilationState.failed => 'Compilation en échec',
      MPUnderockCompilationState.stopped => 'Compilation arrêtée',
    };
  }

  /// The advice of the server about a problem, with its place, on one line.
  /// `null` when there is none.
  static String? adviceLineOf(MPUnderockDiagnostic diagnostic) {
    final String advice = (diagnostic.advice ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (advice.isEmpty) {
      return null;
    }

    final String? path = diagnostic.path;

    return <String>[
      _advice,
      if (path != null) place(path, diagnostic.line),
      advice,
    ].join(' : ');
  }

  static const String close = 'Fermer';

  static const String readOnlyTitle = 'Lecture seule';

  /// Why the person can't change the files, when the shell does not say it.
  static const String readOnlyReason =
      'Les fichiers du brouillon ne peuvent pas être modifiés pour le moment.';

  static String closedTabsTitle(int count) => (count == 1)
      ? 'Fichier absent du brouillon'
      : 'Fichiers absents du brouillon';

  /// Why the tabs of the files at [paths] are closed.
  static String closedTabs(List<String> paths) => (paths.length == 1)
      ? "Le fichier ${paths.single} n'existe plus dans ce brouillon. Son onglet "
            'est fermé.'
      : <String>[
          "Ces fichiers n'existent plus dans ce brouillon. Leurs onglets sont "
              'fermés.',
          for (final String path in paths) '- $path',
        ].join('\n');

  static const String _advice = 'Conseil';

  static String place(String path, int? line) =>
      (line == null) ? path : '$path, ligne $line';

  /// What a problem of the last compilation says: how bad it is, its [place]
  /// if it must be named, the message of Therion as it is, then the advice.
  static String diagnostic({
    required THProjectParseErrorSeverity severity,
    required String message,
    String? advice,
    String? place,
  }) => <String>[
    withSeverity(severity, <String>[?place, message].join(' : ')),
    if (advice?.trim().isNotEmpty ?? false) '$_advice : $advice',
  ].join('\n');

  /// [message] after the word for [severity], once: a color does not say it
  /// to everybody.
  static String withSeverity(
    THProjectParseErrorSeverity severity,
    String message,
  ) {
    final String start = switch (severity) {
      THProjectParseErrorSeverity.error => 'Erreur : ',
      THProjectParseErrorSeverity.warning => 'Avertissement : ',
    };

    return message.startsWith(start) ? message : '$start$message';
  }

  /// What happened to a compilation, what to do, then the detail for the
  /// person who repairs.
  static String compilationProblem(
    MPUnderockCompilationProblem problem, {
    String? detail,
  }) => <String>[
    _causeOfCompilation(problem),
    _adviceOfCompilation(problem),
    if (detail != null) '$detailLabel $detail',
  ].join('\n');

  static String _causeOfCompilation(MPUnderockCompilationProblem problem) =>
      switch (problem) {
        MPUnderockCompilationProblem.sessionExpired =>
          'Votre connexion a expiré.',
        MPUnderockCompilationProblem.noRight =>
          "Vous n'avez pas le droit de compiler ce projet.",
        MPUnderockCompilationProblem.unavailable =>
          'Ce serveur ne compile pas les topos.',
        MPUnderockCompilationProblem.noRootFile =>
          "Cette topo ou ce brouillon n'existe plus sur le serveur.",
        MPUnderockCompilationProblem.forgotten =>
          'Le serveur ne retrouve plus cette compilation.',
        MPUnderockCompilationProblem.tooMany =>
          'Vous avez déjà deux compilations en attente.',
        MPUnderockCompilationProblem.launchCut =>
          "Le serveur n'a pas confirmé la demande de compilation.",
        MPUnderockCompilationProblem.followLost =>
          'Le serveur ne répond plus. La compilation continue peut-être.',
        MPUnderockCompilationProblem.requestRefused =>
          'Le serveur a refusé la demande de compilation.',
        MPUnderockCompilationProblem.projectRefused =>
          'Le service de compilation a refusé ce projet.',
        MPUnderockCompilationProblem.executorSilent =>
          'Le service de compilation ne répond pas.',
        MPUnderockCompilationProblem.copyFailed =>
          "Le serveur n'a pas pu préparer les fichiers à compiler.",
        MPUnderockCompilationProblem.imageUnavailable =>
          "Therion n'est pas disponible sur le serveur.",
        MPUnderockCompilationProblem.lost =>
          'Le service de compilation a perdu cette compilation.',
        MPUnderockCompilationProblem.notRun =>
          "La compilation n'a pas pu se faire.",
        MPUnderockCompilationProblem.killed =>
          'La compilation a été interrompue : elle a duré plus de 10 minutes '
              'ou a demandé trop de mémoire.',
        MPUnderockCompilationProblem.therionFailed =>
          "Therion s'est arrêté sur un problème.",
        MPUnderockCompilationProblem.stopped => 'La compilation a été arrêtée.',
        MPUnderockCompilationProblem.outputsDeleted =>
          'Le serveur a effacé les fichiers produits par cette compilation.',
      };

  static String _adviceOfCompilation(MPUnderockCompilationProblem problem) =>
      switch (problem) {
        MPUnderockCompilationProblem.sessionExpired => _logInAgain,
        MPUnderockCompilationProblem.noRight => _askRight,
        MPUnderockCompilationProblem.unavailable =>
          'Demandez à un responsable où compiler ce projet.',
        MPUnderockCompilationProblem.noRootFile =>
          "Revenez à l'accueil d'Underock, puis ouvrez de nouveau le projet.",
        MPUnderockCompilationProblem.forgotten ||
        MPUnderockCompilationProblem.lost ||
        MPUnderockCompilationProblem.outputsDeleted ||
        MPUnderockCompilationProblem.stopped =>
          'Lancez de nouveau la compilation pour avoir un résultat.',
        MPUnderockCompilationProblem.tooMany =>
          "Attendez la fin de l'une d'elles, puis recommencez.",
        MPUnderockCompilationProblem.launchCut ||
        MPUnderockCompilationProblem.followLost =>
          'Vérifiez votre connexion à Internet, attendez une minute, puis '
              'lancez de nouveau la compilation.',
        MPUnderockCompilationProblem.requestRefused ||
        MPUnderockCompilationProblem.executorSilent ||
        MPUnderockCompilationProblem.copyFailed ||
        MPUnderockCompilationProblem.imageUnavailable ||
        MPUnderockCompilationProblem.notRun =>
          'Recommencez dans quelques minutes. Si le problème continue, '
              'prévenez un responsable.',
        MPUnderockCompilationProblem.projectRefused =>
          'Prévenez un responsable du projet.',
        MPUnderockCompilationProblem.killed =>
          'Compilez une topo plus petite, ou moins de fichiers à la fois.',
        MPUnderockCompilationProblem.therionFailed =>
          'Lisez les messages de Therion dans le journal, corrigez les '
              'fichiers, puis recommencez.',
      };

  static const String _logInAgain =
      'Connectez-vous à Underock dans un autre onglet, puis recommencez ici : '
      'votre texte est gardé.';

  static const String _askRight =
      'Demandez ce droit à un responsable du projet.';

  /// Why the draft is not compiled, with [files], those whose text is not on
  /// the server, and what to do. [stopReason] is why nothing goes to the
  /// server any more, if so.
  static String unsavedDraft(
    List<MPUnderockUnsavedFile> files, {
    MPUnderockStopReason? stopReason,
  }) => <String>[
    _notLaunched,
    if (stopReason != null) _causeOfStop(stopReason),
    for (final MPUnderockUnsavedFile file in files)
      '- ${file.path ?? file.name} : ${_unsavedStateOf(file)}',
    if (stopReason != null) _adviceOfStop(stopReason),
    ...files
        .where(
          (MPUnderockUnsavedFile file) =>
              (stopReason == null) ||
              (file.reason != MPUnderockUnsavedReason.stopped),
        )
        .map(_adviceOfUnsaved)
        .toSet(),
    ..._refusalDetail(files),
  ].join('\n');

  static String _causeOfStop(MPUnderockStopReason reason) => switch (reason) {
    MPUnderockStopReason.sessionExpired => 'Votre connexion a expiré.',
    MPUnderockStopReason.noRight =>
      "Vous n'avez pas le droit de modifier ce projet.",
    MPUnderockStopReason.updating =>
      'La mise à jour du brouillon attend vos choix.',
  };

  static String _adviceOfStop(MPUnderockStopReason reason) => switch (reason) {
    MPUnderockStopReason.sessionExpired => _logInAgain,
    MPUnderockStopReason.noRight => _askRight,
    MPUnderockStopReason.updating =>
      'Terminez la mise à jour du brouillon dans Underock, puis recommencez.',
  };

  static String _unsavedStateOf(MPUnderockUnsavedFile file) =>
      switch (file.reason) {
        MPUnderockUnsavedReason.modified ||
        MPUnderockUnsavedReason.unnamed => 'pas encore enregistré',
        MPUnderockUnsavedReason.invalidText => 'texte à corriger',
        MPUnderockUnsavedReason.saveFailed => 'enregistrement impossible',
        MPUnderockUnsavedReason.queued ||
        MPUnderockUnsavedReason.stopped => "en attente d'envoi",
        MPUnderockUnsavedReason.refused => switch (file.code) {
          MPUnderockRefusal.fileChangedCode =>
            "modifié par quelqu'un d'autre entre-temps",
          MPUnderockRefusal.fileExistsCode =>
            'un autre fichier porte déjà ce nom',
          _ => 'refusé par le serveur',
        },
      };

  static String _adviceOfUnsaved(MPUnderockUnsavedFile file) =>
      switch (file.reason) {
        MPUnderockUnsavedReason.modified || MPUnderockUnsavedReason.unnamed =>
          'Attendez quelques secondes, puis recommencez.',
        MPUnderockUnsavedReason.invalidText =>
          'Ouvrez le fichier à corriger, corrigez son texte, puis '
              'recommencez.',
        MPUnderockUnsavedReason.saveFailed =>
          'Enregistrez le fichier depuis son onglet pour voir le problème. '
              "S'il continue, prévenez un responsable.",
        MPUnderockUnsavedReason.queued || MPUnderockUnsavedReason.stopped =>
          'Vérifiez votre connexion à Internet, puis recommencez.',
        MPUnderockUnsavedReason.refused =>
          'Copiez votre texte pour le garder, puis rechargez la page pour '
              'reprendre le fichier du serveur.',
      };

  static List<String> _refusalDetail(List<MPUnderockUnsavedFile> files) {
    final Set<String> codes = files
        .map((MPUnderockUnsavedFile file) => file.code)
        .nonNulls
        .toSet();

    return codes.isEmpty
        ? const <String>[]
        : <String>['$detailLabel ${codes.join(', ')}'];
  }
}
