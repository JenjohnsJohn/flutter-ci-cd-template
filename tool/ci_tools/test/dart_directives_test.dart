import 'package:ci_tools/coverage.dart';
import 'package:test/test.dart';

void main() {
  group('hasOnlyDirectives says yes to', () {
    test('a file of exports', () {
      expect(
        hasOnlyDirectives("export 'src/a.dart';\nexport 'src/b.dart';\n"),
        isTrue,
      );
    });

    test('an empty file and a file of comments', () {
      expect(hasOnlyDirectives(''), isTrue);
      expect(hasOnlyDirectives('\n  \n'), isTrue);
      expect(hasOnlyDirectives('// nothing yet'), isTrue);
      expect(
        hasOnlyDirectives('/// Docs.\n/* a /* nested */ one */\n'),
        isTrue,
      );
    });

    test('a library with a name, without one and with a doc comment', () {
      expect(hasOnlyDirectives('library;'), isTrue);
      expect(hasOnlyDirectives('library my.app ;'), isTrue);
      expect(
        hasOnlyDirectives("/// Reads reports.\nlibrary;\n\nexport 'a.dart';"),
        isTrue,
      );
    });

    test('a library that is only its parts', () {
      expect(
        hasOnlyDirectives("import 'dart:io';\npart 'a.dart';\npart\"b.dart\";"),
        isTrue,
      );
    });

    test('part of, with a path and with a name', () {
      expect(hasOnlyDirectives("part of 'app.dart';"), isTrue);
      expect(hasOnlyDirectives('part of my.app;'), isTrue);
    });

    test('show, hide, as and deferred', () {
      expect(hasOnlyDirectives("export 'a.dart' show A, B hide C;"), isTrue);
      expect(hasOnlyDirectives("import 'a.dart' as a show A;"), isTrue);
      expect(hasOnlyDirectives("import 'a.dart' deferred as a;"), isTrue);
      expect(
        hasOnlyDirectives("export 'a.dart'\n    show\n    A,\n    B;"),
        isTrue,
      );
    });

    test('an export that depends on the platform', () {
      expect(
        hasOnlyDirectives(
          "export 'stub.dart'\n"
          "    if (dart.library.io) 'io.dart'\n"
          "    if (dart.library.js_interop == 'true') 'web.dart';\n",
        ),
        isTrue,
      );
    });

    test('directives with comments in and between them', () {
      expect(
        hasOnlyDirectives(
          "export 'a.dart'; // the model\n"
          "export /* only one */ 'b.dart' show B; /* c is private */\n"
          "// export 'c.dart';\n",
        ),
        isTrue,
      );
    });

    test('a comment where a space would be', () {
      expect(hasOnlyDirectives('library/* old name */my.app;'), isTrue);
      expect(hasOnlyDirectives("import 'a.dart' as/**/a;"), isTrue);
      expect(hasOnlyDirectives("part/**/of/**/'app.dart';"), isTrue);
    });

    test('a path with a comment sign or a semicolon in it', () {
      expect(hasOnlyDirectives("export 'a//b.dart';"), isTrue);
      expect(hasOnlyDirectives("export 'a;b.dart';"), isTrue);
      expect(
        hasOnlyDirectives("export 'a/*b.dart'; export 'c*/d.dart';"),
        isTrue,
      );
    });

    test('Windows line ends', () {
      expect(
        hasOnlyDirectives("export 'a.dart';\r\nexport 'b.dart';\r\n"),
        isTrue,
      );
    });
  });

  group('hasOnlyDirectives says no to', () {
    test('a function, a class, a variable, a typedef', () {
      expect(hasOnlyDirectives("export 'a.dart';\nvoid main() {}\n"), isFalse);
      expect(hasOnlyDirectives('abstract interface class A {}'), isFalse);
      expect(hasOnlyDirectives('const answer = 42;'), isFalse);
      expect(hasOnlyDirectives('typedef Id = String;'), isFalse);
    });

    test('code in front of, between and after directives', () {
      expect(hasOnlyDirectives("int a = 1; export 'a.dart';"), isFalse);
      expect(
        hasOnlyDirectives("export 'a.dart'; int a = 1; export 'b.dart';"),
        isFalse,
      );
      expect(hasOnlyDirectives("export 'a.dart'; int get a => 1"), isFalse);
    });

    test('a word that only starts like a directive', () {
      expect(hasOnlyDirectives('exported;'), isFalse);
      expect(hasOnlyDirectives("imports 'a.dart';"), isFalse);
      expect(hasOnlyDirectives('part;'), isFalse);
      expect(hasOnlyDirectives('partof a;'), isFalse);
      expect(hasOnlyDirectives('library = 1;'), isFalse);
      expect(hasOnlyDirectives("export 'a.dart' showing A;"), isFalse);
    });

    test('code hidden behind something that looks like a comment', () {
      expect(hasOnlyDirectives("export 'a//'; int a = 1;"), isFalse);
      expect(hasOnlyDirectives("export 'a/*'; int a = 1; // */"), isFalse);
    });

    test('a directive with an annotation', () {
      expect(hasOnlyDirectives("@TestOn('vm')\nlibrary;"), isFalse);
    });

    test('a string it does not expect in a directive', () {
      expect(hasOnlyDirectives("export '''a.dart''';"), isFalse);
      expect(hasOnlyDirectives(r"export 'a$b.dart';"), isFalse);
      expect(hasOnlyDirectives(r"export 'a\'b.dart';"), isFalse);
      expect(hasOnlyDirectives("export r'a.dart';"), isFalse);
      expect(hasOnlyDirectives("export 'a' 'b.dart';"), isFalse);
    });

    test('a text that ends inside a string or a comment', () {
      expect(hasOnlyDirectives("export 'a.dart"), isFalse);
      expect(hasOnlyDirectives("export 'a\n.dart';"), isFalse);
      expect(hasOnlyDirectives("export 'a.dart'; /* open"), isFalse);
      expect(hasOnlyDirectives("export 'a.dart'; /* /* */"), isFalse);
    });

    test('a directive without its semicolon', () {
      expect(hasOnlyDirectives("export 'a.dart'"), isFalse);
    });

    test('an empty statement and a zero byte', () {
      expect(hasOnlyDirectives("export 'a.dart';;"), isFalse);
      expect(hasOnlyDirectives('export \u0000;'), isFalse);
    });
  });
}
