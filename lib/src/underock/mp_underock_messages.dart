// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/underock/mp_underock_client.dart';

/// Why Mapiah can't open a draft.
enum MPUnderockStartProblem {
  /// The address of the page misses something, or is damaged.
  wrongAddress,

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
    MPUnderockStartProblem.sessionExpired => 'Votre connexion a expiré.',
    MPUnderockStartProblem.noRight =>
      "Vous n'avez pas le droit de modifier ce projet.",
    MPUnderockStartProblem.noDraft => "Ce brouillon n'existe plus.",
    MPUnderockStartProblem.noRootFile =>
      'Le fichier principal du projet est absent de ce brouillon.',
    MPUnderockStartProblem.noAnswer => 'Le serveur ne répond pas.',
    MPUnderockStartProblem.serverTrouble => 'Le serveur a un problème.',
  };

  /// What to do.
  static String adviceOf(MPUnderockStartProblem problem) => switch (problem) {
    MPUnderockStartProblem.wrongAddress =>
      "Revenez à l'accueil d'Underock, puis ouvrez le projet depuis la "
          'liste.',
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
      'Vérifiez votre connexion à Internet, puis rechargez cette page.',
    MPUnderockStartProblem.serverTrouble =>
      'Attendez quelques minutes, puis rechargez cette page. Si le problème '
          'continue, prévenez un responsable.',
  };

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
}
