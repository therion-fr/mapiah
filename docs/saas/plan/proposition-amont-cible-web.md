<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Proposition à l'amont

Ce fichier garde le texte du ticket publié chez l'amont le 18 décembre 2026 :
<https://github.com/rsevero/mapiah/issues/60>. Il est en anglais, comme tout ce qui part vers
l'amont. Les chiffres viennent d'une mesure sur le `main` de l'amont, au commit `70ea2876`. Elle
donne les mêmes résultats que l'[étude du prototype A](../etudes/prototype-a-flutter-web.md).

---

**Title:** Proposal: make Mapiah's system access replaceable, as a first step to a web build

Hello Rodrigo,

I am one of the main developers of the CDS74 (Comité Départemental de Spéléologie de
Haute-Savoie, <https://www.cds74.org/>), the caving committee of Haute-Savoie, in France. We keep
our Therion projects in git repositories, and we want our surveyors to edit them from a browser,
with no installation. We would like to use Mapiah as the editor. This issue asks if you agree with
the idea, before we write any code.

**What we know**

- `release-targets.md` says that web is not supported, and commit `ed4ba903` removed the web
  scaffolding. We do not ask you to support or release a web build.
- We tried `flutter build web` on `main` (commit `70ea2876`, Flutter 3.50.3). One thing stops the
  compilation: `mpMinimumInt` and `mpMaximumInt` in `mp_constants.dart` are 64-bit literals that
  JavaScript cannot represent. With these two values changed, the build succeeds.
- At run time, the page stays blank: the app stops at startup on a `dart:io` call that the
  browser does not support (`Platform`). 43 files of `lib/` import `dart:io`, 18 of
  them use `Platform.`, and 2 use `Isolate.run`.

**What we propose**

Small pull requests, each useful to the desktop app by itself, each with no behavior change:

1. A file system interface. The parsers and the controllers read and write files through it. The
   desktop implementation uses `dart:io`. Tests can use an in-memory implementation.
2. A platform interface in place of the direct uses of `Platform.`, on the model of
   `mp_url_launcher.dart` and its `_io` and `_stub` files.
3. A Therion runner that can be replaced, behind `MPTherionRunner`.
4. A variant without isolate for the two uses of `Isolate.run`.

Our web code (remote file system, remote Therion runner) stays in our fork. Nothing of it enters
your repository unless you want it.

**What does not change**

- The desktop app keeps its behavior. The existing tests pass unchanged.
- No global mutable state: the interfaces are passed as parameters or held by `MPLocator`.
- Each pull request has its tests, its `CHANGELOG.md` entry, and a clean `flutter analyze`.

**Questions**

- Do you agree with the principle?
- Do you prefer another form for these interfaces?
- Which pull request do you want first?

Thank you Rodrigo for Mapiah.
