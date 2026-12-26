// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/auxiliary/mp_directory_aux.dart';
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
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';
import 'package:path/path.dart' as p;

/// A `source`, `input` or `import` command of a file, and where it is.
typedef _THPathDirective = ({
  String keyword,
  String rawPath,

  /// The extension Therion adds to a path without one, if any.
  String? defaultExtension,

  /// Its first and last physical lines in the file, from 1. It has more than
  /// one when it is continued with a trailing backslash.
  int firstLineNumber,
  int lastLineNumber,

  /// Writes the whole command anew with another path.
  String Function(String newPath) writeAnew,
});

/// The path to write in place of the one of a directive, or null to leave
/// the directive as it is.
typedef _THNewPathOf = String? Function(_THPathDirective directive);

/// Changes the directive paths in the text of Therion config (`thconfig`)
/// and data (`.th`) files so they keep resolving to the same targets across
/// a Save As move (Phase 10). Two independent operations:
///
/// - "own outgoing": the containing file itself moved; each of its
///   *relative* `source`/`input`/`import` directives that no longer reaches
///   its target from the new directory is recomputed against that directory.
///   An absolute directive is unaffected by the containing file's own move
///   and is left untouched.
/// - "incoming": some other file the containing file references moved;
///   every directive (relative or absolute) whose *resolved* target equals
///   the old canonical path is rewritten to reach the new one. An absolute
///   directive stays absolute (mirrors `MPDirectoryAux.rebaseRelativePath`'s
///   existing absolute-stays-absolute precedent); a relative directive
///   becomes a new relative path.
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

  static const String _dataExtension = '.th';

  /// [text], the content of [configFile], with its own relative
  /// `source`/`input` directives rewritten after the file itself moves from
  /// [oldAbsolutePath] to [newAbsolutePath].
  static String rewriteOwnOutgoingConfigDirectives({
    required String text,
    required THConfigFile configFile,
    required String oldAbsolutePath,
    required String newAbsolutePath,
  }) {
    return _replacePaths(
      text: text,
      directives: _configDirectives(configFile, text),
      newPathOf: (_THPathDirective directive) => _ownOutgoingPath(
        directive: directive,
        oldAbsolutePath: oldAbsolutePath,
        newAbsolutePath: newAbsolutePath,
      ),
    );
  }

  /// [text], the content of [dependentConfigFile] (located at
  /// [dependentAbsolutePath], unmoved), with every directive whose resolved
  /// target equals [oldTargetCanonicalPath] retargeted to
  /// [newTargetCanonicalPath].
  static String rewriteIncomingConfigDirectives({
    required String text,
    required THConfigFile dependentConfigFile,
    required String dependentAbsolutePath,
    required String oldTargetCanonicalPath,
    required String newTargetCanonicalPath,
  }) {
    return _replacePaths(
      text: text,
      directives: _configDirectives(dependentConfigFile, text),
      newPathOf: (_THPathDirective directive) => _incomingPath(
        directive: directive,
        dependentAbsolutePath: dependentAbsolutePath,
        oldTargetCanonicalPath: oldTargetCanonicalPath,
        newTargetCanonicalPath: newTargetCanonicalPath,
      ),
    );
  }

  /// [text], the content of [dataFile], with its own relative
  /// `input`/`import` directives (including any nested inside
  /// `survey ... endsurvey` blocks) rewritten after the file itself moves
  /// from [oldAbsolutePath] to [newAbsolutePath].
  static String rewriteOwnOutgoingDataDirectives({
    required String text,
    required THDataFile dataFile,
    required String oldAbsolutePath,
    required String newAbsolutePath,
  }) {
    return _replacePaths(
      text: text,
      directives: _dataDirectives(dataFile.elements),
      newPathOf: (_THPathDirective directive) => _ownOutgoingPath(
        directive: directive,
        oldAbsolutePath: oldAbsolutePath,
        newAbsolutePath: newAbsolutePath,
      ),
    );
  }

  /// [text], the content of [dependentDataFile] (located at
  /// [dependentAbsolutePath], unmoved), with every directive (including any
  /// nested inside `survey` blocks) whose resolved target equals
  /// [oldTargetCanonicalPath] retargeted to [newTargetCanonicalPath].
  static String rewriteIncomingDataDirectives({
    required String text,
    required THDataFile dependentDataFile,
    required String dependentAbsolutePath,
    required String oldTargetCanonicalPath,
    required String newTargetCanonicalPath,
  }) {
    return _replacePaths(
      text: text,
      directives: _dataDirectives(dependentDataFile.elements),
      newPathOf: (_THPathDirective directive) => _incomingPath(
        directive: directive,
        dependentAbsolutePath: dependentAbsolutePath,
        oldTargetCanonicalPath: oldTargetCanonicalPath,
        newTargetCanonicalPath: newTargetCanonicalPath,
      ),
    );
  }

  /// The new path of a [directive] of the file that moves, or null when the
  /// path still reaches the same file from the new place.
  static String? _ownOutgoingPath({
    required _THPathDirective directive,
    required String oldAbsolutePath,
    required String newAbsolutePath,
  }) {
    if (p.isAbsolute(directive.rawPath)) {
      return null;
    }

    final String target = _targetFrom(directive, oldAbsolutePath);

    if (_targetFrom(directive, newAbsolutePath) == target) {
      return null;
    }

    return _relativeRawPath(targetPath: target, referencePath: newAbsolutePath);
  }

  /// The new path of a [directive] of a file that stays, or null when the
  /// directive doesn't lead to the file that moves.
  static String? _incomingPath({
    required _THPathDirective directive,
    required String dependentAbsolutePath,
    required String oldTargetCanonicalPath,
    required String newTargetCanonicalPath,
  }) {
    if (_targetFrom(directive, dependentAbsolutePath) !=
        oldTargetCanonicalPath) {
      return null;
    }

    return _rebasedRawPath(
      oldRawPath: directive.rawPath,
      dependentAbsolutePath: dependentAbsolutePath,
      newTargetCanonicalPath: newTargetCanonicalPath,
    );
  }

  /// The file [directive] leads to from a file at [includingFilePath].
  static String _targetFrom(
    _THPathDirective directive,
    String includingFilePath,
  ) {
    return THProjectPathResolver.resolve(
      rawPath: directive.rawPath,
      includingFileAbsolutePath: includingFilePath,
      defaultExtension: directive.defaultExtension,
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
          keyword: 'source',
          rawPath: element.filePath,
          defaultExtension: _dataExtension,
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
          keyword: 'input',
          rawPath: element.filePath,
          defaultExtension: null,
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
          keyword: 'input',
          rawPath: element.rawPath,
          defaultExtension: _dataExtension,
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
          keyword: 'import',
          rawPath: element.filePath,
          defaultExtension: null,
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
  /// their lines, replaced by the one [newPathOf] gives, if any.
  static String _replacePaths({
    required String text,
    required List<_THPathDirective> directives,
    required _THNewPathOf newPathOf,
  }) {
    // Split at the line feeds only, so each line keeps its carriage return.
    final List<String> lines = text.split(_lineFeed);

    // From the last directive up, so one written anew on fewer lines doesn't
    // move those still to be replaced.
    for (final _THPathDirective directive in directives.reversed) {
      final String? newPath = newPathOf(directive);

      if (newPath == null) {
        continue;
      }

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
      keyword: directive.keyword,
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

  /// An absolute directive stays absolute (canonicalized); a relative one
  /// is recomputed relative to the unmoved referencing file. Either is
  /// written with `/` separators (see [MPDirectoryAux.forwardSlashPath]).
  static String _rebasedRawPath({
    required String oldRawPath,
    required String dependentAbsolutePath,
    required String newTargetCanonicalPath,
  }) {
    if (p.isAbsolute(oldRawPath)) {
      return MPDirectoryAux.forwardSlashPath(
        THProjectPathResolver.canonicalize(newTargetCanonicalPath),
      );
    }

    return _relativeRawPath(
      targetPath: newTargetCanonicalPath,
      referencePath: dependentAbsolutePath,
    );
  }

  /// [targetPath] relative to the directory of [referencePath], or
  /// [targetPath] itself on another Windows drive, written with `/`
  /// separators.
  static String _relativeRawPath({
    required String targetPath,
    required String referencePath,
  }) {
    return MPDirectoryAux.forwardSlashPath(
      MPDirectoryAux.relativePathFromReferencePath(
        targetPath: targetPath,
        referencePath: referencePath,
      ),
    );
  }
}
