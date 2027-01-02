// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/elements/th_project/th_project_parse_error.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_compilation.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_image_upload.dart';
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

/// Why an image is not in the draft.
enum MPUnderockImageProblemKind {
  /// The drawing has no file yet: nobody knows where its images go.
  unnamedDrawing,

  /// The browser can't read the file on the computer of the person.
  fileUnreadable,

  /// Underock takes no file with this extension.
  wrongFormat,

  /// Therion does not draw a sketch of its own under a scrap.
  xviUnderScrap,

  /// The content has another format than the name says.
  wrongContent,

  /// The content is not an image, or is damaged.
  unreadable,

  /// The content is not a sketch, or is damaged.
  sketchUnreadable,

  /// The image is too heavy or has too many points.
  tooBig,

  sketchTooBig,

  /// Another image of the draft has the name.
  nameTaken,

  /// Another person changes the file with this name.
  reserved,

  /// The draft does not take a new file in this folder.
  placeRefused,

  /// The update of the draft waits for choices.
  updating,

  /// The person must log in again.
  sessionExpired,

  /// The person has no right on the repository, or not any more.
  noRight,

  /// The draft is not there any more.
  noDraft,

  /// Nobody knows whether the server got the image.
  noAnswer,

  /// The server answers that something is wrong.
  serverTrouble,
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

  static const String retry = 'Réessayer';

  static const String copyRefused =
      "Le navigateur n'a pas laissé Mapiah copier le texte. Sélectionnez le "
      'texte, puis appuyez sur Ctrl+C. Si le texte coupé a disparu, appuyez '
      "d'abord sur Ctrl+Z.";

  static String copyPathsRefused(List<String> paths) =>
      "Le navigateur n'a pas laissé Mapiah copier "
      '${(paths.length == 1) ? 'ce chemin' : 'ces chemins'} :\n'
      '${paths.join('\n')}\n'
      'Autorisez le presse-papiers pour ce site dans les réglages du '
      'navigateur, puis recommencez.';

  static const String pasteRefused =
      "Le navigateur n'a pas laissé Mapiah lire le texte à coller. Cliquez à "
      "l'endroit voulu, puis appuyez sur Ctrl+V.";

  static const String manageFile = 'Déplacer ou supprimer…';

  static const String renameFile = 'Renommer…';

  static const String renameField = 'Nouveau nom';

  static const String renameButton = 'Renommer';

  static const String undoRename = 'Annuler';

  static const String renaming = 'Changement du nom…';

  static const String renameNoName = 'Écrivez un nom.';

  static const String renameHiddenName =
      'Un nom ne peut pas commencer par un point.';

  static const String renameWrongCharacter =
      r'Un nom ne peut pas contenir « / » ni « \ ».';

  static const String renameNameTooLong =
      'Ce nom est trop long. Choisissez un nom plus court.';

  static const String renameBusy =
      'Un autre fichier change de nom. Attendez quelques secondes, puis '
      'recommencez.';

  /// The server renamed the file, but its files can't be read again.
  static const String renameNotShown =
      'Le fichier a peut-être changé de nom, mais Mapiah ne peut pas montrer '
      "le résultat. Rechargez la page d'Underock.";

  static String renameNameTaken(String name) =>
      'Un autre fichier de ce dossier porte déjà le nom « $name ». Choisissez '
      'un autre nom.';

  /// What a rename did.
  static String renamed({
    required String from,
    required String to,
    required int fixedLines,
  }) => <String>[
    "« $from » s'appelle maintenant « $to ».",
    if (fixedLines == 1)
      'Underock a corrigé la ligne qui nomme ce fichier.'
    else if (fixedLines > 1)
      'Underock a corrigé les $fixedLines lignes qui nomment ce fichier.',
  ].join(' ');

  /// Why the file does not get the name [name], and what to do.
  static String renameRefused(
    MPUnderockResult<int> result, {
    required String name,
  }) {
    if (result is! MPUnderockRefusal<int>) {
      return "Le serveur n'a pas répondu : le nom n'a pas changé. Vérifiez "
          'votre connexion à Internet, puis recommencez.';
    }

    if (result.status == MPUnderockRefusal.unauthorized) {
      return _stopped(MPUnderockStopReason.sessionExpired);
    }

    if (result.status == MPUnderockRefusal.notFound) {
      return "Ce fichier n'existe plus dans le brouillon.";
    }

    return switch (result.code) {
      MPUnderockRefusal.noRightCode => _stopped(MPUnderockStopReason.noRight),
      MPUnderockRefusal.updatingCode => _stopped(MPUnderockStopReason.updating),
      MPUnderockRefusal.fileExistsCode => renameNameTaken(name),
      MPUnderockRefusal.fileChangedCode =>
        "Quelqu'un d'autre vient de modifier ce fichier. Mapiah montre "
            'maintenant son nouveau texte. Vérifiez-le, puis recommencez.',
      MPUnderockRefusal.fileReservedCode =>
        '${result.holder ?? 'Une autre personne'} modifie en ce moment ce '
            'fichier, ou un fichier qui le nomme. Attendez que cette personne '
            'ait fini, puis recommencez.',
      MPUnderockRefusal.fixImpossibleCode =>
        'Underock ne peut pas corriger toutes les lignes qui nomment ce '
            "fichier : le nom n'a pas changé. Choisissez « $manageFile » dans "
            'le menu du fichier pour voir ces lignes.',
      MPUnderockRefusal.fileProtectedCode =>
        'Underock ne peut pas modifier ce fichier, ou un fichier qui le '
            "nomme : le nom n'a pas changé.",
      MPUnderockRefusal.fileIgnoredCode =>
        "Underock n'accepte pas ce nom dans ce projet. Choisissez un autre "
            'nom.',
      _ => <String>[
        "Le serveur n'a pas pu changer le nom. Recommencez dans quelques "
            'minutes. Si le problème continue, prévenez un responsable.',
        '$detailLabel ${detailOf(result)}',
      ].join('\n'),
    };
  }

  static String _stopped(MPUnderockStopReason reason) =>
      '${_causeOfStop(reason)} ${_adviceOfStop(reason)}';

  /// Why the file is not renamed, with [files], those whose text is not on the
  /// server.
  static String renameUnsaved(
    List<MPUnderockUnsavedFile> files, {
    MPUnderockStopReason? stopReason,
  }) => _unsaved(
    "Le nom n'a pas changé : le serveur n'a pas toutes vos modifications.",
    files,
    stopReason: stopReason,
  );

  static const String sendingImageTitle = "Envoi de l'image";

  static const String imageNotAddedTitle = "L'image n'est pas ajoutée";

  static const String cancelSending = "Annuler l'envoi";

  static const String _draftFilesPage = '« Fichiers du brouillon »';

  static String sendingImage({required String name, required int size}) =>
      "Envoi de l'image $name (${_megabytes(size)} Mo) dans le brouillon. Sur "
      "une connexion lente, l'envoi peut durer plusieurs minutes. Gardez cette "
      'page ouverte.';

  /// With one decimal, rounded up: 0 would say that nothing is sent.
  static String _megabytes(int size) =>
      ((size * 10 / (1024 * 1024)).ceil() / 10)
          .toStringAsFixed(1)
          .replaceFirst('.', ',');

  static const String sendingCancelled =
      "L'envoi est annulé. Le dessin n'a pas changé. Si l'image était déjà "
      'arrivée sur le serveur, vous la trouverez dans $_draftFilesPage.';

  /// The image [name] is in the draft, but its drawing left meanwhile.
  static String drawingClosed(String name) =>
      "L'image $name est dans le brouillon, mais pas dans le dessin : il a été "
      "fermé ou relu pendant l'envoi. Ouvrez le dessin, puis ajoutez de "
      'nouveau la même image. Elle ne sera pas en double.';

  /// The image [name] left the draft as soon as it was there.
  static String imageGone(String name) =>
      "L'image $name n'est plus dans le brouillon : il a changé pendant "
      "l'envoi. Le dessin n'a pas changé. Ajoutez de nouveau l'image.";

  /// What the button that sends the image again says, `null` when sending it
  /// again can't help.
  static String? retryLabelOf(MPUnderockImageProblemKind kind) =>
      switch (kind) {
        MPUnderockImageProblemKind.nameTaken => _otherName,
        MPUnderockImageProblemKind.reserved ||
        MPUnderockImageProblemKind.updating ||
        MPUnderockImageProblemKind.sessionExpired ||
        MPUnderockImageProblemKind.noAnswer ||
        MPUnderockImageProblemKind.serverTrouble => retry,
        _ => null,
      };

  static const String _otherName = 'Ajouter sous un autre nom';

  /// What happened to an image, what to do, then the detail for the person who
  /// repairs, when it can help.
  static String imageProblem(MPUnderockImageProblem problem) {
    final String? detail = problem.detail;
    final bool isForRepair = switch (problem.kind) {
      MPUnderockImageProblemKind.fileUnreadable ||
      MPUnderockImageProblemKind.sketchUnreadable ||
      MPUnderockImageProblemKind.placeRefused ||
      MPUnderockImageProblemKind.noAnswer ||
      MPUnderockImageProblemKind.serverTrouble => true,
      _ => false,
    };

    return <String>[
      _causeOfImage(problem),
      _adviceOfImage(problem.kind),
      if (isForRepair && (detail != null)) '$detailLabel $detail',
    ].join('\n');
  }

  static String _causeOfImage(MPUnderockImageProblem problem) {
    final String name = problem.fileName ?? "l'image";

    return switch (problem.kind) {
      MPUnderockImageProblemKind.unnamedDrawing =>
        "Ce dessin n'a pas encore de fichier dans le brouillon.",
      MPUnderockImageProblemKind.fileUnreadable =>
        "Le navigateur n'arrive pas à lire ce fichier sur votre ordinateur.",
      MPUnderockImageProblemKind.wrongFormat =>
        "Underock n'accepte pas les fichiers comme $name.",
      MPUnderockImageProblemKind.xviUnderScrap =>
        'Therion ne dessine pas un croquis XVI sous un scrap.',
      MPUnderockImageProblemKind.wrongContent =>
        "Le contenu de $name n'a pas le format que son nom annonce.",
      MPUnderockImageProblemKind.unreadable =>
        "Ce fichier n'est pas une image, ou il est abîmé.",
      MPUnderockImageProblemKind.sketchUnreadable =>
        "Mapiah n'arrive pas à lire ce croquis XVI.",
      MPUnderockImageProblemKind.tooBig =>
        'Cette image est trop grosse. Une image pèse 15 Mo au plus et a 64 '
            'millions de points au plus.',
      MPUnderockImageProblemKind.sketchTooBig =>
        'Ce croquis est trop gros. Un croquis XVI pèse 5 Mo au plus et a '
            '200 000 lignes au plus.',
      MPUnderockImageProblemKind.nameTaken =>
        'Un autre fichier du brouillon porte déjà le nom $name.',
      MPUnderockImageProblemKind.reserved =>
        '${problem.holder ?? 'Une autre personne'} modifie en ce moment le '
            'fichier $name.',
      MPUnderockImageProblemKind.placeRefused =>
        "Le brouillon n'accepte pas de nouvelle image dans le dossier de ce "
            'dessin.',
      MPUnderockImageProblemKind.updating => _causeOfStop(
        MPUnderockStopReason.updating,
      ),
      MPUnderockImageProblemKind.sessionExpired => _causeOfStop(
        MPUnderockStopReason.sessionExpired,
      ),
      MPUnderockImageProblemKind.noRight => _causeOfStop(
        MPUnderockStopReason.noRight,
      ),
      MPUnderockImageProblemKind.noDraft => "Ce brouillon n'existe plus.",
      MPUnderockImageProblemKind.noAnswer =>
        "Le serveur n'a pas confirmé l'arrivée de l'image.",
      MPUnderockImageProblemKind.serverTrouble =>
        "Le serveur n'a pas pu ajouter l'image.",
    };
  }

  static String _adviceOfImage(MPUnderockImageProblemKind kind) =>
      switch (kind) {
        MPUnderockImageProblemKind.unnamedDrawing =>
          "Créez un dessin depuis l'arbre du projet, puis ajoutez l'image à ce "
              'dessin.',
        MPUnderockImageProblemKind.fileUnreadable =>
          "Vérifiez que le fichier est toujours à sa place et qu'il s'ouvre, "
              'puis recommencez.',
        MPUnderockImageProblemKind.wrongFormat =>
          "Enregistrez l'image au format PNG ou JPEG avec un logiciel de "
              'dessin, puis choisissez ce nouveau fichier.',
        MPUnderockImageProblemKind.xviUnderScrap =>
          'Choisissez une image PNG ou JPEG.',
        MPUnderockImageProblemKind.wrongContent ||
        MPUnderockImageProblemKind.unreadable =>
          "Ouvrez l'image avec un logiciel de dessin, enregistrez-la au format "
              'PNG ou JPEG, puis choisissez ce nouveau fichier.',
        MPUnderockImageProblemKind.sketchUnreadable =>
          'Produisez de nouveau ce croquis avec Therion, puis recommencez.',
        MPUnderockImageProblemKind.tooBig =>
          "Réduisez l'image avec un logiciel de dessin, puis choisissez ce "
              'nouveau fichier.',
        MPUnderockImageProblemKind.sketchTooBig =>
          'Produisez un croquis plus petit avec Therion, puis recommencez.',
        MPUnderockImageProblemKind.nameTaken =>
          'Pour garder les deux, choisissez « $_otherName » : un numéro '
              "s'ajoute au nom. Pour remplacer l'ancien, allez dans "
              "$_draftFilesPage d'Underock.",
        MPUnderockImageProblemKind.reserved =>
          'Attendez que cette personne ait fini, puis choisissez « $retry ».',
        MPUnderockImageProblemKind.placeRefused =>
          'Prévenez un responsable du projet.',
        MPUnderockImageProblemKind.updating =>
          'Terminez la mise à jour du brouillon dans Underock, puis choisissez '
              '« $retry ».',
        MPUnderockImageProblemKind.sessionExpired =>
          'Connectez-vous à Underock dans un autre onglet, puis choisissez ici '
              '« $retry ».',
        MPUnderockImageProblemKind.noRight => _askRight,
        MPUnderockImageProblemKind.noDraft =>
          "Revenez à l'accueil d'Underock, puis choisissez un autre brouillon.",
        MPUnderockImageProblemKind.noAnswer =>
          'Vérifiez votre connexion à Internet, puis choisissez « $retry ». '
              "L'image ne sera pas en double.",
        MPUnderockImageProblemKind.serverTrouble =>
          'Attendez quelques minutes, puis choisissez « $retry ». Si le '
              'problème continue, prévenez un responsable.',
      };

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
  }) => _unsaved(_notLaunched, files, stopReason: stopReason);

  static String _unsaved(
    String consequence,
    List<MPUnderockUnsavedFile> files, {
    MPUnderockStopReason? stopReason,
  }) => <String>[
    consequence,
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
