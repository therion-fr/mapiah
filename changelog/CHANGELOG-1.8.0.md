<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
<!-- Copyright (C) 2023- Mapiah Ltda -->
# Changelog

## 1.8.0 - not yet released

* New features:
  * In _About Mapiah_, the name of the release is now the link to its page, instead of being followed by the URL.
  * Help: _Equate stations_ and _Autocomplete_ are rewritten to be easier to read, with steps and shorter paragraphs, in English and Portuguese.
  * Help: the main page is rewritten in the same way, in English and Portuguese, with an index and a heading for each subject. It now says that Ctrl+O also opens `.th2` files, and that files given on the command line without an option are ignored when `--th2` is used.
  * Help: the first half of the drawing editor's page, from _Top bar_ to _Text mode_, is rewritten in the same way, in English and Portuguese, and the Portuguese page now has its sections in the order of the English one.
  * Help: the second half of the drawing editor's page, from _Edit window_ to _Zoom and panning_, is rewritten in the same way, in English and Portuguese. It also corrects what the page said about the selection window, clicks on area borders, the tolerance of _Simplify lines_ and the visibility of image grids, and explains how to finish a line.
  * Help: the settings page and the _Run Therion_ dialog's page are rewritten in the same way, in English and Portuguese. The settings page now has every setting, such as _Nudge factor_ and _Share anonymous usage data_, with its default value.
  * Help: the keyboard shortcuts of the drawing editor are grouped by subject, and include some that were missing, such as Enter to finish a line. The pages on telemetry, on Therion not found and on Flathub are shorter and clearer, in English and Portuguese.
  * _Help_ (F1) and _Keyboard Shortcuts_ (Ctrl+K) show the pages of the main page when no file is open, and those of the drawing editor otherwise. Until now, the main page's help couldn't be opened in Mapiah.
  * Fields for numbers with decimals accept a comma or a point, as in `0,5` and `0.5`: in the settings, _Fix station…_, the options of the elements and the size of an SVG image. The comma becomes a point as you type, since Therion needs a point in its files.
  * The project tree now also marks a `.th2` file with a red dot when the last Therion run found a problem in it, as it does for `.th` and `thconfig` files. A click on the dot opens the drawing. Changed a test of `t3915`.
* Fixes:
  * With a drawing open, Ctrl+K opened _Keyboard Shortcuts_ twice, one over the other. On macOS, Command+K now opens it everywhere, not only from the drawing area. Added `t4176`.
  * Portuguese: the canvas is now always called _área de desenho_, in the interface and in the help pages, which used both that and _canvas_.
  * `.th` and `thconfig` files are now saved exactly as typed. Mapiah rebuilt the text from the lines it had read, so saving added a missing `endsurvey`, removed one too many and made mixed line endings the same. A file with an `encoding` line below its first command is now written in the encoding it was read in. Added tests to `t3920`.
  * _Save_ now saves a `.th` or `thconfig` file that isn't in the project, which it left unsaved without a message. _Save_ and _Save as…_ write such a file in the encoding its `encoding` line names; _Save as…_ always used UTF-8. When the file joined the project after its tab was opened, _Save_ also updates the project's copy; if the project has other changes to it, Mapiah says so and saves nothing. _Save as…_ of a file outside the project no longer replaces a file of the project or one open in another tab. Added tests to `t3920`.
  * Moving through the window with _Tab_ no longer stops twice on nothing visible: once on the whole window, and once on the whole text editor before its text. Added a test to `t4057`.
  * The zoom percentage of the status bar has a magnifying glass icon instead of the 🔍 character, which some fonts don't have. Added a test to `t3254`.
  * Adding an image bigger than the screen now zooms to the whole file. Only the image's top left corner showed, which was often blank, as if the image were missing. Added a test to `t4195`.
  * Removing an image while its edit mode was on no longer shows an error at each move of the mouse. Added a test to `t4195`.
  * macOS: a click with the _Control_ key on a row of the project tree opens its menu, as a right click does. Added `t4198`.
* Infrastructure maintenance:
  * The macOS DMGs are made again. `scripts/create_dmg.sh` wrote relative paths in appdmg's layout file, which appdmg resolves from that file's folder, `build/`, so it never found the app: the _Build MacOS_ workflow of Codemagic failed for the `v1.7.0` tag. The paths are now absolute. Its check of the app icon no longer fails when the app has many assets, and `scripts/verify_dmg.sh` now also finds volumes with spaces in their names, such as _Mapiah Multiwindow_.
  * The Codemagic workflows _Test MacOS_ and _Test MacOS app_ run the tests with `scripts/test_fast.sh`, in parallel shards, one per processor, instead of a plain `flutter test`. The durations of the test files are kept in Codemagic's cache. The workflows that build keep the plain `flutter test`.
  * The macOS builds of Codemagic and GitHub ask Flutter for a universal app, since a future Flutter release will build only for Apple silicon by default. `scripts/create_dmg.sh` now fails when the app lacks the code for Intel or for Apple silicon Macs.
  * Removed the `open_file` package, which Mapiah no longer used. Its macOS plugin also gave deprecation warnings in each macOS build.
  * The _Build MacOS_ workflow of Codemagic publishes nothing when any of its steps failed. Codemagic runs the publishing script even then, so a DMG that failed its check would still have been published. The Multiwindow DMG, whose failure doesn't hold back Mapiah's, is now also published only when it passed its check.
  * Added a study of deb, rpm and AUR packages for Mapiah, `docs/studies/2026-12-24-deb-rpm-aur-packages.md`: what they need, the problems found in the current Linux build, and the work involved. Its first phase, deb and rpm files on the release page, has a plan: `docs/plans/2026-12-24-deb-rpm-packages.md`.
  * English glossary (`docs/english_glossary.md`), with one term for each concept in the English texts, and a plan to make all the help pages easier to read (`docs/plans/2026-12-23-help-pages-readability.md`).
  * `MPFileSystem.canAlwaysReadSync` says whether every file can be read synchronously, true for the disk and the memory. When it is false, as for a future file system on a server, Mapiah reads the raster images of a drawing asynchronously, and shows the "not found" picture for one it fails to read. Added `t4186`.
  * Web build: the characters the default font lacks, such as `→`, are drawn with the bundled Noto Sans Mono font instead of a downloaded one, and _About Mapiah_ no longer looks for a newer version: the server the page comes from chooses it.
  * `MPLocator` has three new places for a program around Mapiah, such as a web page: `mpImagePicker` picks the image added to a drawing, `mpFileManager` adds an entry to the menu of a file in the project tree, and `mpErrorReporter` tells the user about an error it expects. By default, nothing changes. Added `t4195`, `t4196` and `t4197`.
