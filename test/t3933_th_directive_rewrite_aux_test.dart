// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/mp_file_read_write/th_config_file_parser.dart';
import 'package:mapiah/src/mp_file_read_write/th_directive_rewrite_aux.dart';
import 'package:mapiah/src/mp_file_read_write/th_file_parser.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';

/// [path] as the project controller would canonicalize it: unchanged on
/// Linux and macOS, with '\' separators on Windows.
String _canonical(String path) => THProjectPathResolver.canonicalize(path);

/// The configuration file [text] after it moves from [from] to [to].
String _movedConfig(
  String text, {
  String from = '/project/thconfig',
  String to = '/project/sub/thconfig',
}) => THDirectiveRewriteAux.rewriteOwnOutgoingConfigDirectives(
  text: text,
  configFile: THConfigFileParser().parseString(text),
  oldAbsolutePath: from,
  newAbsolutePath: to,
);

/// The .th file [text] after it moves from [from] to [to].
String _movedData(
  String text, {
  String from = '/project/cave.th',
  String to = '/project/sub/cave.th',
}) => THDirectiveRewriteAux.rewriteOwnOutgoingDataDirectives(
  text: text,
  dataFile: THFileParser().parseString(text),
  oldAbsolutePath: from,
  newAbsolutePath: to,
);

/// The configuration file [text], at `/project/thconfig`, after the file
/// [from] moves to [to].
String _retargetedConfig(
  String text, {
  required String from,
  required String to,
}) => THDirectiveRewriteAux.rewriteIncomingConfigDirectives(
  text: text,
  dependentConfigFile: THConfigFileParser().parseString(text),
  dependentAbsolutePath: '/project/thconfig',
  oldTargetCanonicalPath: _canonical(from),
  newTargetCanonicalPath: _canonical(to),
);

/// The .th file [text], at `/project/root.th`, after the file [from] moves
/// to [to].
String _retargetedData(
  String text, {
  required String from,
  required String to,
}) => THDirectiveRewriteAux.rewriteIncomingDataDirectives(
  text: text,
  dependentDataFile: THFileParser().parseString(text),
  dependentAbsolutePath: '/project/root.th',
  oldTargetCanonicalPath: _canonical(from),
  newTargetCanonicalPath: _canonical(to),
);

void main() {
  group('THDirectiveRewriteAux own-outgoing (config)', () {
    test('rewrites a relative source/input when the file moves directory', () {
      expect(
        _movedConfig(
          '# header\n'
          'source mammoth.th\n'
          '\n'
          'input shared.thconfig',
        ),
        '# header\n'
        'source ../mammoth.th\n'
        '\n'
        'input ../shared.thconfig',
      );
    });

    test('leaves absolute directive paths untouched', () {
      const String text =
          'source /elsewhere/mammoth.th\n'
          'source\n'
          '  input /elsewhere/mammoth.th\n'
          'endsource\n';

      expect(_movedConfig(text), text);
    });

    test('leaves the paths that still lead to their file untouched', () {
      const String text =
          'source mammoth.th\n'
          'source "./mammoth.th"\n'
          'input sub/../shared.thconfig\n'
          'source\n'
          '  input mammoth\n'
          'endsource\n';

      expect(_movedConfig(text, to: '/project/renamed.thconfig'), text);
    });
  });

  group('THDirectiveRewriteAux multi-line source blocks', () {
    test('rewrites the relative paths in a block when the file moves', () {
      expect(
        _movedConfig(
          '# header\n'
          'source # inline data\n'
          '  input cave.th # main cave\n'
          '  survey deep\n'
          '    input "deep/one.th"\n'
          '    input \\\n'
          '      deep/two.th\n'
          '  endsurvey\n'
          '  import plan.th2 -surveys use\n'
          '  input /elsewhere/fixed.th\n'
          'endsource\n'
          'input other.thconfig\n',
        ),
        '# header\n'
        'source # inline data\n'
        '  input ../cave.th # main cave\n'
        '  survey deep\n'
        '    input ../deep/one.th\n'
        '    input \\\n'
        '      ../deep/two.th\n'
        '  endsurvey\n'
        '  import ../plan.th2 -surveys use\n'
        '  input /elsewhere/fixed.th\n'
        'endsource\n'
        'input ../other.thconfig\n',
      );
    });

    test('rewrites a block path that points at a moved file', () {
      expect(
        _retargetedConfig(
          'source\r\n'
          '\tinput cave.th\r\n'
          '\tinput other.th\r\n'
          'endsource\r\n',
          from: '/project/cave.th',
          to: '/project/new folder/cave.th',
        ),
        'source\r\n'
        '\tinput "./new folder/cave.th"\r\n'
        '\tinput other.th\r\n'
        'endsource\r\n',
      );
    });

    test('rewrites a block without endsource', () {
      expect(
        _movedConfig(
          'source\n'
          'input cave.th',
        ),
        'source\n'
        'input ../cave.th',
      );
      expect(
        _movedConfig(
          'source\n'
          'input cave.th\n'
          '\n',
        ),
        'source\n'
        'input ../cave.th\n'
        '\n',
      );
    });

    test('finds the lines of a block whose source line is continued', () {
      expect(
        _movedConfig(
          'source \\\n'
          '  # inline data\n'
          'input cave.th\n'
          'endsource\n',
        ),
        'source \\\n'
        '  # inline data\n'
        'input ../cave.th\n'
        'endsource\n',
      );
    });

    test('keeps the survey left open in a block and the empty block', () {
      expect(
        _movedConfig(
          'source\n'
          'endsource\n'
          'source\n'
          'survey open\n'
          'input cave.th\n'
          'endsource\n',
        ),
        'source\n'
        'endsource\n'
        'source\n'
        'survey open\n'
        'input ../cave.th\n'
        'endsource\n',
      );
    });
  });

  group('THDirectiveRewriteAux incoming (config)', () {
    test('rewrites every directive referencing the moved target, whatever '
        'its spelling, and ignores the others', () {
      expect(
        _retargetedConfig(
          'input cave.thconfig\n'
          'input unrelated.thconfig\n'
          'input ./cave.thconfig\n',
          from: '/project/cave.thconfig',
          to: '/project/moved/cave.thconfig',
        ),
        'input ./moved/cave.thconfig\n'
        'input unrelated.thconfig\n'
        'input ./moved/cave.thconfig\n',
      );
    });

    test('keeps an absolute reference to the moved target absolute', () {
      // Written with '/' on every platform: Therion finds the directory of
      // an included file, against which its own relative paths resolve,
      // only up to the last '/'.
      expect(
        _retargetedConfig(
          'input /project/cave.thconfig',
          from: '/project/cave.thconfig',
          to: '/project/moved/cave.thconfig',
        ),
        'input /project/moved/cave.thconfig',
      );
    });
  });

  group('THDirectiveRewriteAux own-outgoing (data)', () {
    test('rewrites a relative input/import, including inside nested '
        'surveys', () {
      expect(
        _movedData(
          'input extra.th\n'
          'survey cave\n'
          'survey deep\n'
          'import scraps/plan.th2\n'
          'endsurvey\n'
          'endsurvey',
        ),
        'input ../extra.th\n'
        'survey cave\n'
        'survey deep\n'
        'import ../scraps/plan.th2\n'
        'endsurvey\n'
        'endsurvey',
      );
    });

    test('changes nothing when the file stays in its directory', () {
      const String text =
          'input extra.th\n'
          'import "scraps/plan.th2"\n'
          'input pass\\\n'
          'age.th\n';

      expect(_movedData(text, to: '/project/copy.th'), text);
    });

    test('keeps a path that leads to the same file from both places', () {
      const String text = 'input ../shared/extra.th\n';

      expect(
        _movedData(text, from: '/project/a/cave.th', to: '/project/b/cave.th'),
        text,
      );
    });
  });

  group('THDirectiveRewriteAux incoming (data)', () {
    test('rewrites a nested input referencing the moved target', () {
      expect(
        _retargetedData(
          'survey cave\n'
          'input annex.th\n'
          '# unrelated\n'
          'input other.th\n'
          'endsurvey',
          from: '/project/annex.th',
          to: '/project/moved/annex.th',
        ),
        'survey cave\n'
        'input ./moved/annex.th\n'
        '# unrelated\n'
        'input other.th\n'
        'endsurvey',
      );
    });

    test('rewrites an import and keeps its options', () {
      expect(
        _retargetedData(
          'import plan.th2 -surveys use',
          from: '/project/plan.th2',
          to: '/project/my plans/plan.th2',
        ),
        'import "./my plans/plan.th2" -surveys use',
      );
    });
  });

  group('THDirectiveRewriteAux keeps the rest of a rewritten line', () {
    test('in a config file moved to a folder with a space in its name', () {
      expect(
        _movedConfig(
          '# header\n'
          '  source   "sub dir/cave.th"   # main cave\n'
          'input \\\n'
          '    shared.thconfig  # layouts\n'
          'source [annex.th]\n',
          to: '/project/new folder/thconfig',
        ),
        '# header\n'
        '  source   "../sub dir/cave.th"   # main cave\n'
        'input \\\n'
        '    ../shared.thconfig  # layouts\n'
        'source ../annex.th\n',
      );
    });

    test('in a data file, for nested inputs and imports with options', () {
      expect(
        _movedData(
          'survey cave\n'
          '\tinput  passage.th   # the main passage\n'
          '\timport  plan.th2  -surveys  use  # plan\n'
          'endsurvey\n',
        ),
        'survey cave\n'
        '\tinput  ../passage.th   # the main passage\n'
        '\timport  ../plan.th2  -surveys  use  # plan\n'
        'endsurvey\n',
      );
    });

    test('quotes a path that gains a space when its target moves', () {
      expect(
        _retargetedData(
          'input annex.th # annex\n',
          from: '/project/annex.th',
          to: '/project/new folder/annex.th',
        ),
        'input "./new folder/annex.th" # annex\n',
      );
    });

    test('and writes a command anew when a continuation splits its path', () {
      expect(
        _movedData(
          'survey s\n'
          '\tinput pass\\\n'
          'age.th   # main passage\n'
          '\timport pl\\\r\n'
          'an.th2 -surveys use\r\n'
          'input last.th\n'
          'endsurvey\n',
        ),
        'survey s\n'
        '\tinput ../passage.th   # main passage\n'
        '\timport ../plan.th2 -surveys use\r\n'
        'input ../last.th\n'
        'endsurvey\n',
      );
      expect(
        _movedConfig(
          'source ca\\\n'
          've.th # main\n'
          'input sha\\\n'
          'red.thconfig',
        ),
        'source ../cave.th # main\n'
        'input ../shared.thconfig',
      );
    });
  });

  group('THDirectiveRewriteAux keeps the rest of the text', () {
    test('with mixed line endings', () {
      expect(
        _movedData(
          'survey cave\r\n'
          'input a.th\n'
          'input b.th\r\n'
          'input \\\r\n'
          '  "c.th"\n'
          'input "d.th\r\n'
          'endsurvey\n'
          '\r\n',
        ),
        'survey cave\r\n'
        'input ../a.th\n'
        'input ../b.th\r\n'
        'input \\\r\n'
        '  ../c.th\n'
        'input ../d.th\r\n'
        'endsurvey\n'
        '\r\n',
      );
    });

    test('with surveys that do not match and lines that are not parsed', () {
      expect(
        _movedData(
          'endsurvey\n'
          'survey open\n'
          '"not a command\n'
          'input a.th',
        ),
        'endsurvey\n'
        'survey open\n'
        '"not a command\n'
        'input ../a.th',
      );
    });
  });
}
