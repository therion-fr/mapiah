// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/auxiliary/mp_directory_aux.dart';
import 'package:mapiah/src/auxiliary/th_include_lines_aux.dart';
import 'package:mapiah/src/elements/th_config/th_config_element.dart';
import 'package:mapiah/src/elements/th_config/th_config_file.dart';
import 'package:mapiah/src/elements/th_config/th_config_input.dart';
import 'package:mapiah/src/elements/th_config/th_config_source.dart';
import 'package:mapiah/src/elements/th_data/th_data_element.dart';
import 'package:mapiah/src/elements/th_data/th_data_file.dart';
import 'package:mapiah/src/elements/th_data/th_data_input.dart';
import 'package:mapiah/src/elements/th_data/th_import.dart';
import 'package:mapiah/src/elements/th_data/th_survey.dart';
import 'package:mapiah/src/mp_file_read_write/th_config_file_writer.dart';
import 'package:mapiah/src/mp_file_read_write/th_directive_line_aux.dart';
import 'package:mapiah/src/mp_file_read_write/th_file_parser.dart';
import 'package:mapiah/src/mp_file_read_write/th_file_writer.dart';
import 'package:mapiah/src/mp_file_read_write/th_include_path_resolver.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';
import 'package:path/path.dart' as p;

/// A file that _Save as_ moves from [oldPath] to [newPath], and how the lines
/// of the project find their files before and after it. All the paths are
/// canonical ones.
class THDirectiveMove {
  /// The only folder separator Therion knows, on every platform.
  static const String _folderSeparator = '/';

  static const String _currentFolderPrefix = './';

  final String oldPath;
  final String newPath;

  /// The project's root file once the file is moved: a `source` line is
  /// written from its folder, where Therion runs, whatever file it is in.
  final String newRootPath;

  final THIncludePathResolver oldResolver;
  final THIncludePathResolver newResolver;

  const THDirectiveMove({
    required this.oldPath,
    required this.newPath,
    required this.newRootPath,
    required this.oldResolver,
    required this.newResolver,
  });

  /// The path the [command] line of the file at [includingPath] must have to
  /// go on reading the same file, the moved one in its new place. Null when
  /// [rawPath] already does, and when Therion couldn't read it before the move
  /// either. An absolute path stays absolute as long as Therion reads it.
  ///
  /// [newResolver] records the file the line reads, so ask for the lines of a
  /// file before those of the files it reads.
  String? newRawPathOf({
    required THIncludeCommand command,
    required String rawPath,
    required String includingPath,
  }) {
    final String newIncludingPath = _movedPath(includingPath);

    String targetAfterMove(String path, THIncludePathResolver resolver) =>
        THIncludeLinesAux.targetPathOf(
          command: command,
          rawPath: path,
          includingPath: newIncludingPath,
          resolver: resolver,
        );

    final String? newRawPath = _newRawPath(
      rawPath: rawPath,
      target: THIncludeLinesAux.targetPathOf(
        command: command,
        rawPath: rawPath,
        includingPath: includingPath,
        resolver: oldResolver,
      ),
      targetAfterMove: (String path) =>
          targetAfterMove(path, _copyOfNewResolver()),
      referencePath: (command == THIncludeCommand.source)
          ? newRootPath
          : newIncludingPath,
      wasAbsolutePathRead: () =>
          (command == THIncludeCommand.source) ||
          !oldResolver.namesWithDirectory.contains(includingPath),
    );

    targetAfterMove(newRawPath ?? rawPath, newResolver);

    return newRawPath;
  }

  /// Like [newRawPathOf], for an `import` line, which is read from the
  /// folder of its file, or by its absolute path.
  String? newImportPathOf({
    required String rawPath,
    required String includingPath,
  }) {
    final String newIncludingPath = _movedPath(includingPath);

    return _newRawPath(
      rawPath: rawPath,
      target: _importTarget(rawPath, includingPath),
      targetAfterMove: (String path) => _importTarget(path, newIncludingPath),
      referencePath: newIncludingPath,
      wasAbsolutePathRead: () => true,
    );
  }

  /// A copy of [newResolver] to try a path with: resolving one records the
  /// file it leads to, even when the line gets another path in the end.
  THIncludePathResolver _copyOfNewResolver() => newResolver.afterMove(
    oldPath: newPath,
    newPath: newPath,
    isConfig: false,
    newProjectRootDirectory: newResolver.projectRootDirectory,
  );

  String _movedPath(String path) => (path == oldPath) ? newPath : path;

  static String _importTarget(String rawPath, String includingPath) =>
      THProjectPathResolver.canonicalize(
        THProjectPathResolver.resolve(
          rawPath: rawPath,
          includingFileAbsolutePath: includingPath,
        ),
      );

  /// The path to write in the place of [rawPath], which led to [target], or
  /// null to keep it. [wasAbsolutePathRead] tells whether Therion read an
  /// absolute path in this line before the move.
  String? _newRawPath({
    required String rawPath,
    required String target,
    required String Function(String path) targetAfterMove,
    required String referencePath,
    required bool Function() wasAbsolutePathRead,
  }) {
    final String newTarget = _movedPath(target);

    if (targetAfterMove(rawPath) == newTarget) {
      return null;
    }

    if (p.isAbsolute(rawPath)) {
      if ((newTarget == target) && !wasAbsolutePathRead()) {
        return null;
      }

      final String newAbsolutePath = MPDirectoryAux.forwardSlashPath(newTarget);

      if (targetAfterMove(newAbsolutePath) == newTarget) {
        return newAbsolutePath;
      }
    }

    return _relativePath(
      rawPath: rawPath,
      newTarget: newTarget,
      referencePath: referencePath,
    );
  }

  /// The path of [newTarget] from the folder of [referencePath]. A file of
  /// that folder gets a leading `./` only when [rawPath] has a folder: with
  /// one, Therion would no longer read the absolute `input` paths of the file
  /// (see [THIncludePathResolver.namesWithDirectory]).
  static String _relativePath({
    required String rawPath,
    required String newTarget,
    required String referencePath,
  }) {
    final String relativePath = MPDirectoryAux.forwardSlashPath(
      MPDirectoryAux.relativePathFromReferencePath(
        targetPath: newTarget,
        referencePath: referencePath,
      ),
    );

    if (rawPath.contains(_folderSeparator) ||
        !relativePath.startsWith(_currentFolderPrefix)) {
      return relativePath;
    }

    final String pathInFolder = relativePath.substring(
      _currentFolderPrefix.length,
    );

    return pathInFolder.contains(_folderSeparator)
        ? relativePath
        : pathInFolder;
  }
}

/// A `source`, `input` or `import` command of a file, and where it is.
typedef _THPathDirective = ({
  /// How Therion finds the file, or null for an `import`.
  THIncludeCommand? command,
  String rawPath,

  /// Its first and last physical lines in the file, from 1. It has more than
  /// one when it is continued with a trailing backslash.
  int firstLineNumber,
  int lastLineNumber,

  /// Writes the whole command anew with another path.
  String Function(String newPath) writeAnew,
});

/// Changes the directive paths in the text of Therion config (`thconfig`)
/// and data (`.th`) files so they keep reading the same files across a Save
/// As move (Phase 10): the lines of the moved file, those that read it, and
/// those that would find another file, or none, once it has moved. The other
/// lines stay as they are. See [THDirectiveMove].
///
/// The functions take the text of a file and the elements parsed from that
/// same text, and return the new text. The elements only say where the
/// directives are: they are not changed, and the text is never rebuilt from
/// them, as that would add or drop lines.
///
/// Only the path changes in the lines of a rewritten directive. It is quoted
/// when Therion needs it (see [THDirectiveLineAux.replaceFirstArgument]).
/// When a line continuation splits the path, the command is written anew, on
/// one line. Everything else keeps its characters, line endings included.
///
/// The lines of a multi-line `source ... endsource` block are .th data
/// whose paths are relative to the configuration file. They are parsed as
/// a .th file.
class THDirectiveRewriteAux {
  const THDirectiveRewriteAux._();

  static const String _lineFeed = '\n';

  static const String _carriageReturn = '\r';

  static const String _importKeyword = 'import';

  /// [text], the content of [configFile], at [canonicalPath] before [move],
  /// with the paths of its `source` and `input` directives that [move]
  /// changes.
  static String rewriteConfigDirectives({
    required String text,
    required THConfigFile configFile,
    required String canonicalPath,
    required THDirectiveMove move,
  }) => _replacePaths(
    text: text,
    directives: _configDirectives(configFile, text),
    canonicalPath: canonicalPath,
    move: move,
  );

  /// [text], the content of [dataFile], at [canonicalPath] before [move], with
  /// the paths of its `input` and `import` directives that [move] changes,
  /// those nested inside `survey ... endsurvey` blocks included.
  static String rewriteDataDirectives({
    required String text,
    required THDataFile dataFile,
    required String canonicalPath,
    required THDirectiveMove move,
  }) => _replacePaths(
    text: text,
    directives: _dataDirectives(dataFile.elements),
    canonicalPath: canonicalPath,
    move: move,
  );

  /// The new path of [directive], in the file at [canonicalPath] before
  /// [move], or null when it must stay as it is.
  static String? _newPathOf({
    required _THPathDirective directive,
    required String canonicalPath,
    required THDirectiveMove move,
  }) {
    final THIncludeCommand? command = directive.command;

    return (command == null)
        ? move.newImportPathOf(
            rawPath: directive.rawPath,
            includingPath: canonicalPath,
          )
        : move.newRawPathOf(
            command: command,
            rawPath: directive.rawPath,
            includingPath: canonicalPath,
          );
  }

  /// The directives of [configFile], parsed from [text], in the order of
  /// their lines.
  static List<_THPathDirective> _configDirectives(
    THConfigFile configFile,
    String text,
  ) {
    final List<_THPathDirective> directives = <_THPathDirective>[];
    final int lineCount = _lineFeed.allMatches(text).length + 1;

    for (final THConfigElement element in configFile.elements) {
      if ((element is THConfigSource) && element.isMultiLine) {
        directives.addAll(_blockDirectives(element, lineCount));
      } else if ((element is THConfigSource) && element.filePath.isNotEmpty) {
        directives.add((
          command: THIncludeCommand.source,
          rawPath: element.filePath,
          firstLineNumber: element.lineNumber,
          lastLineNumber: element.endLineNumber,
          writeAnew: (String newPath) => _writeConfigElement(
            THConfigSource(
              filePath: newPath,
              trailingComment: element.trailingComment,
              indentation: element.indentation,
            ),
          ),
        ));
      } else if ((element is THConfigInput) && element.filePath.isNotEmpty) {
        directives.add((
          command: THIncludeCommand.configInput,
          rawPath: element.filePath,
          firstLineNumber: element.lineNumber,
          lastLineNumber: element.endLineNumber,
          writeAnew: (String newPath) => _writeConfigElement(
            THConfigInput(
              filePath: newPath,
              trailingComment: element.trailingComment,
              indentation: element.indentation,
            ),
          ),
        ));
      }
    }

    return directives;
  }

  /// The directives inside [block], a `source ... endsource` block of a file
  /// of [fileLineCount] lines, with their line numbers in that file.
  static List<_THPathDirective> _blockDirectives(
    THConfigSource block,
    int fileLineCount,
  ) {
    // Counted from the end of the block, as its `source` line may be
    // continued on several lines. A block without `endsource` ends with the
    // file.
    final int lastInlineLineNumber = (block.endLineNumber == 0)
        ? fileLineCount
        : (block.endLineNumber - 1);
    final int lineCountBefore =
        lastInlineLineNumber - block.inlineCommands.length;
    // Leading empty lines make the parsed elements carry their line numbers
    // in the configuration file.
    final THDataFile blockDataFile = THFileParser().parseString(
      '${_lineFeed * lineCountBefore}${block.inlineCommands.join(_lineFeed)}',
    );

    return _dataDirectives(blockDataFile.elements);
  }

  /// The directives in [elements], including those nested in `survey`
  /// blocks, in the order of their lines.
  static List<_THPathDirective> _dataDirectives(List<THDataElement> elements) {
    final List<_THPathDirective> directives = <_THPathDirective>[];

    for (final THDataElement element in elements) {
      if (element is THSurvey) {
        directives.addAll(_dataDirectives(element.children));
      } else if ((element is THDataInput) && element.rawPath.isNotEmpty) {
        directives.add((
          command: THIncludeCommand.dataInput,
          rawPath: element.rawPath,
          firstLineNumber: element.lineNumber,
          lastLineNumber: element.endLineNumber,
          writeAnew: (String newPath) => _writeDataElement(
            THDataInput(
              rawPath: newPath,
              trailingComment: element.trailingComment,
              indentation: element.indentation,
            ),
          ),
        ));
      } else if ((element is THImport) && element.filePath.isNotEmpty) {
        directives.add((
          command: null,
          rawPath: element.filePath,
          firstLineNumber: element.lineNumber,
          lastLineNumber: element.endLineNumber,
          writeAnew: (String newPath) => _writeDataElement(
            THImport(
              filePath: newPath,
              rawOptions: element.rawOptions,
              parsedOptions: element.parsedOptions,
              trailingComment: element.trailingComment,
              indentation: element.indentation,
            ),
          ),
        ));
      }
    }

    return directives;
  }

  static String _writeConfigElement(THConfigElement element) =>
      THConfigFileWriter().serialize(
        THConfigFile(elements: <THConfigElement>[element]),
      );

  static String _writeDataElement(THDataElement element) =>
      THFileWriter().serialize(THDataFile(elements: <THDataElement>[element]));

  /// [text] with the path of each of [directives], given in the order of
  /// their lines, replaced by its new one, if any.
  static String _replacePaths({
    required String text,
    required List<_THPathDirective> directives,
    required String canonicalPath,
    required THDirectiveMove move,
  }) {
    // In the order of the lines, which [THIncludePathResolver] needs.
    final List<({_THPathDirective directive, String newPath})> replacements =
        <({_THPathDirective directive, String newPath})>[];

    for (final _THPathDirective directive in directives) {
      final String? newPath = _newPathOf(
        directive: directive,
        canonicalPath: canonicalPath,
        move: move,
      );

      if (newPath != null) {
        replacements.add((directive: directive, newPath: newPath));
      }
    }

    // Split at the line feeds only, so each line keeps its carriage return.
    final List<String> lines = text.split(_lineFeed);

    // From the last directive up, so one written anew on fewer lines doesn't
    // move those still to be replaced.
    for (final (:_THPathDirective directive, :String newPath)
        in replacements.reversed) {
      final int start = directive.firstLineNumber - 1;
      final int end = directive.lastLineNumber;
      final String command = lines.sublist(start, end).join(_lineFeed);

      lines.replaceRange(start, end, <String>[
        _withPath(command: command, directive: directive, newPath: newPath),
      ]);
    }

    return lines.join(_lineFeed);
  }

  /// [command], the lines of [directive] as written, with [newPath].
  static String _withPath({
    required String command,
    required _THPathDirective directive,
    required String newPath,
  }) {
    final String? replaced = THDirectiveLineAux.replaceFirstArgument(
      line: command,
      keyword: directive.command?.keyword ?? _importKeyword,
      newPath: newPath,
    );

    if (replaced != null) {
      return replaced;
    }

    final String lineEnd = command.endsWith(_carriageReturn)
        ? _carriageReturn
        : '';

    return '${directive.writeAnew(newPath)}$lineEnd';
  }
}
