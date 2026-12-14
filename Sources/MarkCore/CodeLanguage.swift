import Foundation

/// Beschreibung einer Programmier- oder Auszeichnungssprache für `CodeSyntax`.
/// `name` entspricht dem Namen in highlight.js, damit die Vorschau dieselbe Sprache einfärbt.
public struct CodeLanguage: Sendable, Equatable {
    /// Eigene Zeilenlogik für Formate, die keine Programmiersprachen sind.
    enum Mode: Sendable { case generic, yaml, ini, markup, css, diff }

    struct StringRule: Sendable {
        var open: [UInt16]
        var close: [UInt16]
        var escape: UInt16?
        var multiline: Bool
        /// Öffnende Zeichen eines eingebetteten Ausdrucks, z. B. `${` – die letzte Klammer zählt.
        var interpolation: [UInt16]?
        /// `$name` im String eigens einfärben.
        var showsVariables: Bool

        init(_ open: String, _ close: String? = nil, escape: Character? = "\\", multiline: Bool = false,
             interpolation: String? = nil, variables: Bool = false) {
            self.open = Array(open.utf16)
            self.close = Array((close ?? open).utf16)
            self.escape = escape?.utf16.first
            self.multiline = multiline
            self.interpolation = interpolation.map { Array($0.utf16) }
            self.showsVariables = variables
        }
    }

    enum Heredoc: Sendable { case none, shell, strict, php }

    public let name: String
    var mode: Mode = .generic
    var lineComments: [[UInt16]] = []
    var blockComments: [(open: [UInt16], close: [UInt16])] = []
    var nestedComments = false
    /// `#` beginnt nur am Wortanfang einen Kommentar (Shell).
    var commentNeedsBoundary = false
    var strings: [StringRule] = []
    var keywords: Set<String> = []
    var constants: Set<String> = []
    var types: Set<String> = []
    var caseInsensitive = false
    /// Bezeichner mit großem Anfangsbuchstaben sind Typen.
    var capitalizedTypes = false
    /// `$name`, `${…}` und Ähnliches.
    var dollarVariables = false
    /// `$(NAME)` ist eine Variable (Make), kein Unterbefehl.
    var parenVariables = false
    /// `@name` ist ein Attribut bzw. eine Annotation.
    var annotations = false
    /// `#include`, `#if` … am Zeilenanfang.
    var preprocessor = false
    var regexLiterals = false
    /// `'x'` nur als einzelnes Zeichen (Rust: `'a` ist eine Lebensdauer).
    var charLiterals = false
    var heredoc: Heredoc = .none
    /// Zeichenkette vor `:` ist ein Schlüssel (JSON).
    var stringKeys = false
    /// `ziel:` am Zeilenanfang (Make).
    var lineStartKeys = false
    /// Wörter hängen wie in der Shell mit `-`, `/`, `.` und `=` zusammen.
    var shellWords = false

    public static func == (a: CodeLanguage, b: CodeLanguage) -> Bool { a.name == b.name }

    private init(_ name: String, _ configure: (inout CodeLanguage) -> Void) {
        self.name = name
        configure(&self)
    }

    // MARK: - Zuordnung

    /// Sprache anhand von Dateiname bzw. Endung, `nil` wenn unbekannt.
    public static func named(forFile fileName: String) -> CodeLanguage? {
        let lower = fileName.lowercased()
        if let language = byFileName[lower] { return language }
        if lower.hasPrefix("dockerfile.") { return dockerfile }
        if lower.hasPrefix(".env.") { return ini }
        guard let dot = lower.lastIndex(of: "."), dot != lower.startIndex else { return nil }
        return byExtension[String(lower[lower.index(after: dot)...])]
    }

    /// Sprache anhand des Inhalts: Shebang, XML-Deklaration oder gültiges JSON.
    public static func detected(in text: String) -> CodeLanguage? {
        if text.hasPrefix("#!") {
            let line = text.prefix { !$0.isNewline }.dropFirst(2)
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            // `/usr/bin/env -S python3 …`: das erste Wort nach env, das weder Option noch Zuweisung ist.
            var program = parts.first?.split(separator: "/").last.map(String.init) ?? ""
            if program == "env" {
                program = parts.dropFirst().first { !$0.hasPrefix("-") && !$0.contains("=") }.map(String.init) ?? ""
            }
            let base = String(program.prefix { !$0.isNumber && $0 != "." })
            return byInterpreter[base]
        }
        let head = text.prefix(200).drop(while: \.isWhitespace)
        if head.hasPrefix("<?xml") { return xml }
        if head.hasPrefix("{") || head.hasPrefix("["), text.utf8.count < 1_000_000,
           (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil {
            return json
        }
        return nil
    }

    private static let byInterpreter: [String: CodeLanguage] = [
        "sh": shell, "bash": shell, "zsh": shell, "dash": shell, "ksh": shell, "fish": shell,
        "python": python, "ruby": ruby, "perl": perl, "php": php, "lua": lua, "swift": swift,
        "node": javascript, "deno": typescript, "bun": typescript, "make": makefile, "pwsh": powershell,
    ]

    private static let byFileName: [String: CodeLanguage] = [
        "makefile": makefile, "gnumakefile": makefile,
        "dockerfile": dockerfile, "containerfile": dockerfile,
        "gemfile": ruby, "rakefile": ruby, "podfile": ruby, "brewfile": ruby, "vagrantfile": ruby,
        ".zshrc": shell, ".zprofile": shell, ".zshenv": shell, ".zlogin": shell, ".profile": shell,
        ".bashrc": shell, ".bash_profile": shell, ".bash_aliases": shell,
        ".gitignore": ini, ".gitattributes": ini, ".gitconfig": ini, ".gitmodules": ini, ".dockerignore": ini,
        ".npmignore": ini, ".editorconfig": ini, ".npmrc": ini, ".env": ini, "requirements.txt": ini,
        "hosts": ini, ".prettierrc": json, ".eslintrc": json, ".swift-format": json,
        "package.resolved": json,
    ]

    private static let byExtension: [String: CodeLanguage] = {
        let table: [(CodeLanguage, [String])] = [
            (shell, ["sh", "bash", "zsh", "ksh", "fish", "command", "bats"]),
            (powershell, ["ps1", "psm1", "psd1"]),
            (sql, ["sql", "ddl", "dml", "psql", "pgsql", "mysql"]),
            (typescript, ["ts", "tsx", "mts", "cts"]),
            (javascript, ["js", "jsx", "mjs", "cjs"]),
            (json, ["json", "jsonc", "json5", "geojson", "webmanifest", "ipynb"]),
            (python, ["py", "pyw", "pyi"]),
            (ruby, ["rb", "rake", "gemspec"]),
            (perl, ["pl", "pm"]),
            (php, ["php", "phtml"]),
            (lua, ["lua"]),
            (swift, ["swift"]),
            (c, ["c"]),
            (cpp, ["h", "cc", "cpp", "cxx", "hh", "hpp", "hxx", "ino"]),
            (objectivec, ["m", "mm"]),
            (csharp, ["cs", "csx"]),
            (java, ["java"]),
            (kotlin, ["kt", "kts", "gradle", "groovy", "scala"]),
            (go, ["go"]),
            (rust, ["rs"]),
            (css, ["css"]),
            (scss, ["scss", "less"]),
            (yaml, ["yaml", "yml"]),
            (ini, ["ini", "toml", "cfg", "conf", "config", "properties", "env", "service", "desktop", "tf", "tfvars"]),
            (xml, ["xml", "svg", "plist", "xsd", "xsl", "xslt", "rss", "atom", "opml", "gpx", "kml",
                   "entitlements", "storyboard", "xib", "vue", "svelte"]),
            (makefile, ["mk", "mak"]),
            (dockerfile, ["dockerfile"]),
            (diff, ["diff", "patch"]),
        ]
        return Dictionary(uniqueKeysWithValues: table.flatMap { language, extensions in
            extensions.map { ($0, language) }
        })
    }()

    // MARK: - Sprachen

    private static func words(_ s: String) -> Set<String> {
        Set(s.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static func cComments(_ l: inout CodeLanguage) {
        l.lineComments = [Array("//".utf16)]
        l.blockComments = [(Array("/*".utf16), Array("*/".utf16))]
    }

    private static let hash: [[UInt16]] = [Array("#".utf16)]

    static let shell = CodeLanguage("bash") { l in
        l.lineComments = hash
        l.commentNeedsBoundary = true
        l.strings = [
            .init("$'", "'", multiline: true),
            .init("\"", multiline: true, interpolation: "$(", variables: true),
            .init("'", escape: nil, multiline: true),
        ]
        l.keywords = words("""
        if then elif else fi for while until do done case esac in function select time return exit break continue
        local export readonly declare typeset unset shift set source alias eval exec trap
        """)
        l.constants = words("true false")
        l.dollarVariables = true
        l.heredoc = .shell
        l.shellWords = true
    }

    static let powershell = CodeLanguage("powershell") { l in
        l.lineComments = hash
        l.blockComments = [(Array("<#".utf16), Array("#>".utf16))]
        l.strings = [
            .init("@\"", "\"@", escape: nil, multiline: true, variables: true), .init("@'", "'@", escape: nil, multiline: true),
            .init("\"", escape: "`", variables: true), .init("'", escape: nil),
        ]
        l.keywords = words("""
        begin break catch class continue data do dynamicparam else elseif end enum exit filter finally for foreach
        from function if in param process return switch throw trap try until using while
        """)
        l.caseInsensitive = true
        l.dollarVariables = true
    }

    static let sql = CodeLanguage("sql") { l in
        l.lineComments = [Array("--".utf16)]
        l.blockComments = [(Array("/*".utf16), Array("*/".utf16))]
        l.strings = [.init("'", escape: nil, multiline: true), .init("\"", escape: nil), .init("`", escape: nil)]
        l.caseInsensitive = true
        l.keywords = words("""
        add all alter analyze and any as asc attach auto_increment begin between by cascade case cast check collate column
        commit constraint create cross current_date current_time current_timestamp cursor database declare default
        deferrable delete delimiter desc describe detach distinct do drop each else elseif end engine escape except exec
        execute exists explain explicit fetch filter first following for foreign from full function glob grant group
        having if ignore ilike in index inner insert instead intersect into is isnull join key language last left
        like limit loop materialized merge natural no not notnull nulls of offset on only or order outer over
        partition pragma preceding primary procedure range recursive references regexp release rename replace restrict
        return returning returns revoke right rollback row rows savepoint schema select set show some start table
        temp temporary then to transaction trigger truncate unbounded union unique unlock update use using vacuum
        values view virtual when where while window with without
        """)
        l.constants = words("null true false unknown")
        l.types = words("""
        bigint binary bit blob bool boolean bytea char character clob date datetime decimal double enum float int
        integer interval json jsonb longtext mediumint mediumtext money nchar number numeric nvarchar precision real
        serial bigserial smallint text time timestamp timestamptz tinyint uuid varbinary varchar varchar2 xml year
        """)
    }

    private static let javascriptKeywords = """
    as async await break case catch class const continue debugger default delete do else export extends finally for
    from function get if import in instanceof let new of return set static super switch this throw try typeof var
    void while with yield
    """

    private static func javascriptBase(_ l: inout CodeLanguage) {
        cComments(&l)
        l.strings = [.init("\""), .init("'"), .init("`", multiline: true, interpolation: "${")]
        l.keywords = words(javascriptKeywords)
        l.constants = words("true false null undefined NaN Infinity")
        l.capitalizedTypes = true
        l.annotations = true
        l.regexLiterals = true
    }

    static let javascript = CodeLanguage("javascript") { javascriptBase(&$0) }

    static let typescript = CodeLanguage("typescript") { l in
        javascriptBase(&l)
        l.keywords.formUnion(words("""
        abstract asserts declare enum implements infer interface is keyof module namespace override private protected
        public readonly satisfies type unique
        """))
        l.types = words("any bigint boolean never number object string symbol unknown")
    }

    static let json = CodeLanguage("json") { l in
        cComments(&l)
        l.strings = [.init("\"")]
        l.constants = words("true false null")
        l.stringKeys = true
    }

    static let python = CodeLanguage("python") { l in
        l.lineComments = hash
        l.strings = [.init("\"\"\"", multiline: true), .init("'''", multiline: true), .init("\""), .init("'")]
        l.keywords = words("""
        and as assert async await break case class continue def del elif else except finally for from global if import
        in is lambda match nonlocal not or pass raise return try while with yield self
        """)
        l.constants = words("True False None")
        l.types = words("bool bytes dict float frozenset int list object set str tuple")
        l.capitalizedTypes = true
        l.annotations = true
    }

    static let ruby = CodeLanguage("ruby") { l in
        l.lineComments = hash
        l.strings = [.init("\"", multiline: true, interpolation: "#{"), .init("'", multiline: true), .init("`")]
        l.keywords = words("""
        alias and begin break case class def defined? do else elsif end ensure extend for if in include module next not
        or private protected public raise redo require require_relative rescue retry return self super then undef unless
        until when while yield attr_accessor attr_reader attr_writer
        """)
        l.constants = words("true false nil")
        l.capitalizedTypes = true
        l.annotations = true
        l.regexLiterals = true
        l.heredoc = .strict
    }

    static let perl = CodeLanguage("perl") { l in
        l.lineComments = hash
        l.commentNeedsBoundary = true
        l.strings = [.init("\"", multiline: true, variables: true), .init("'", multiline: true)]
        l.keywords = words("""
        and cmp continue die do else elsif eq for foreach ge gt if last le local lt my ne next no not or our package
        print printf redo require return say sub unless until use while xor
        """)
        l.dollarVariables = true
        l.heredoc = .strict
    }

    static let php = CodeLanguage("php") { l in
        cComments(&l)
        l.lineComments.append(Array("#".utf16))
        l.strings = [.init("\"", multiline: true, variables: true), .init("'", multiline: true)]
        l.keywords = words("""
        abstract and as break case catch class clone const continue declare default do echo else elseif enum extends
        final finally fn for foreach function global if implements include include_once instanceof interface match
        namespace new or print private protected public readonly require require_once return static switch throw trait
        try use var while xor yield php
        """)
        l.constants = words("true false null TRUE FALSE NULL")
        l.types = words("array bool callable float int iterable mixed object string void")
        l.capitalizedTypes = true
        l.dollarVariables = true
        l.heredoc = .php
    }

    static let lua = CodeLanguage("lua") { l in
        l.lineComments = [Array("--".utf16)]
        l.blockComments = [(Array("--[[".utf16), Array("]]".utf16))]
        l.strings = [.init("[[", "]]", escape: nil, multiline: true), .init("\""), .init("'")]
        l.keywords = words("and break do else elseif end for function goto if in local not or repeat return then until while")
        l.constants = words("true false nil")
    }

    static let swift = CodeLanguage("swift") { l in
        cComments(&l)
        l.nestedComments = true
        l.strings = [
            .init("#\"\"\"", "\"\"\"#", escape: nil, multiline: true), .init("#\"", "\"#", escape: nil),
            .init("\"\"\"", multiline: true, interpolation: "\\("), .init("\"", interpolation: "\\("),
        ]
        l.keywords = words("""
        actor any as associatedtype async await borrowing break case catch class consuming continue convenience default
        defer deinit do dynamic else enum extension fallthrough fileprivate final for func get guard if import in indirect
        infix init inout internal is isolated lazy let mutating nonisolated nonmutating open operator optional override
        package postfix precedencegroup prefix private protocol public repeat required rethrows return self set some
        static struct subscript super switch throw throws try typealias unowned var weak where while willSet didSet
        """)
        l.constants = words("true false nil")
        l.capitalizedTypes = true
        l.annotations = true
        l.preprocessor = true
    }

    private static let cKeywords = """
    auto break case const continue default do else enum extern for goto if inline register restrict return sizeof
    static struct switch typedef union volatile while
    """
    private static let cTypes = """
    bool char double float int long short signed unsigned void size_t ssize_t ptrdiff_t wchar_t
    int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t intptr_t uintptr_t
    """

    private static func cBase(_ l: inout CodeLanguage) {
        cComments(&l)
        l.strings = [.init("\""), .init("'")]
        l.keywords = words(cKeywords)
        l.types = words(cTypes)
        l.constants = words("true false NULL")
        l.preprocessor = true
    }

    static let c = CodeLanguage("c") { cBase(&$0) }

    static let cpp = CodeLanguage("cpp") { l in
        cBase(&l)
        l.keywords.formUnion(words("""
        catch class concept consteval constexpr constinit const_cast co_await co_return co_yield decltype delete
        dynamic_cast explicit export final friend import module mutable namespace new noexcept operator override private
        protected public reinterpret_cast requires static_assert static_cast template this throw try typeid typename
        using virtual
        """))
        l.constants.insert("nullptr")
        l.capitalizedTypes = true
    }

    static let objectivec = CodeLanguage("objectivec") { l in
        cBase(&l)
        l.strings = [.init("@\"", "\""), .init("\""), .init("'")]
        l.keywords.formUnion(words("self super in nonatomic strong weak copy assign readonly readwrite atomic"))
        l.types.formUnion(words("id instancetype BOOL SEL Class"))
        l.constants.formUnion(words("YES NO nil Nil"))
        l.capitalizedTypes = true
        l.annotations = true
    }

    static let csharp = CodeLanguage("csharp") { l in
        cComments(&l)
        l.strings = [
            .init("\"\"\"", escape: nil, multiline: true), .init("@\"", "\"", escape: nil, multiline: true),
            .init("\""), .init("'"),
        ]
        l.keywords = words("""
        abstract as async await base break case catch checked class const continue default delegate do else enum event
        explicit extern finally fixed for foreach get goto if implicit in init interface internal is lock namespace new
        operator out override params partial private protected public readonly record ref required return sealed set sizeof
        stackalloc static struct switch this throw try typeof unchecked unsafe using var virtual volatile when where while
        with yield
        """)
        l.types = words("bool byte char decimal double dynamic float int long nint object sbyte short string uint ulong ushort void")
        l.constants = words("true false null")
        l.capitalizedTypes = true
        l.preprocessor = true
    }

    static let java = CodeLanguage("java") { l in
        cComments(&l)
        l.strings = [.init("\"\"\"", multiline: true), .init("\""), .init("'")]
        l.keywords = words("""
        abstract assert break case catch class const continue default do else enum extends final finally for goto if
        implements import instanceof interface native new package permits private protected public record return sealed
        static strictfp super switch synchronized this throw throws transient try var volatile while yield
        """)
        l.types = words("boolean byte char double float int long short void")
        l.constants = words("true false null")
        l.capitalizedTypes = true
        l.annotations = true
    }

    static let kotlin = CodeLanguage("kotlin") { l in
        cComments(&l)
        l.nestedComments = true
        l.strings = [
            .init("\"\"\"", escape: nil, multiline: true, interpolation: "${"),
            .init("\"", interpolation: "${"), .init("'"),
        ]
        l.keywords = words("""
        abstract actual annotation as break by catch class companion const constructor continue crossinline data def do
        else enum expect extends external final finally for fun given if implicit import in infix init inline inner
        interface internal is lateinit match new noinline object open operator out override package private protected
        public reified return sealed suspend tailrec this throw trait try typealias val var vararg when where while with
        """)
        l.constants = words("true false null")
        l.capitalizedTypes = true
        l.annotations = true
    }

    static let go = CodeLanguage("go") { l in
        cComments(&l)
        l.strings = [.init("`", escape: nil, multiline: true), .init("\""), .init("'")]
        l.keywords = words("""
        break case chan const continue default defer else fallthrough for func go goto if import interface map package
        range return select struct switch type var
        """)
        l.types = words("""
        any bool byte comparable complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune string uint
        uint8 uint16 uint32 uint64 uintptr
        """)
        l.constants = words("true false nil iota")
    }

    static let rust = CodeLanguage("rust") { l in
        cComments(&l)
        l.nestedComments = true
        l.strings = [.init("r#\"", "\"#", escape: nil, multiline: true), .init("\"", multiline: true)]
        l.keywords = words("""
        as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub
        ref return self static struct super trait type unsafe use where while
        """)
        l.types = words("bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize")
        l.constants = words("true false")
        l.capitalizedTypes = true
        l.charLiterals = true
    }

    static let makefile = CodeLanguage("makefile") { l in
        l.lineComments = hash
        l.strings = [.init("\"", variables: true), .init("'")]
        l.keywords = words("define endef else endif export ifdef ifeq ifndef ifneq include override unexport vpath")
        l.dollarVariables = true
        l.parenVariables = true
        l.lineStartKeys = true
        l.shellWords = true
    }

    static let dockerfile = CodeLanguage("dockerfile") { l in
        l.lineComments = hash
        l.commentNeedsBoundary = true
        l.strings = [.init("\"", interpolation: "$(", variables: true), .init("'", escape: nil)]
        l.keywords = words("""
        FROM AS RUN CMD LABEL MAINTAINER EXPOSE ENV ADD COPY ENTRYPOINT VOLUME USER WORKDIR ARG ONBUILD STOPSIGNAL
        HEALTHCHECK SHELL
        """)
        l.dollarVariables = true
        l.shellWords = true
    }

    static let css = CodeLanguage("css") { l in
        l.mode = .css
        l.blockComments = [(Array("/*".utf16), Array("*/".utf16))]
        l.strings = [.init("\""), .init("'")]
    }

    static let scss = CodeLanguage("scss") { l in
        l.mode = .css
        cComments(&l)
        l.strings = [.init("\""), .init("'")]
        l.dollarVariables = true
    }

    static let yaml = CodeLanguage("yaml") { l in
        l.mode = .yaml
        l.strings = [.init("\""), .init("'", escape: nil)]
        l.constants = words("true false null yes no on off ~ True False Null Yes No On Off TRUE FALSE NULL")
    }

    static let ini = CodeLanguage("ini") { l in
        l.mode = .ini
        l.strings = [
            .init("\"\"\"", multiline: true), .init("'''", escape: nil, multiline: true),
            .init("\""), .init("'", escape: nil),
        ]
        l.constants = words("true false null yes no on off True False Yes No On Off")
    }

    static let xml = CodeLanguage("xml") { $0.mode = .markup }
    static let diff = CodeLanguage("diff") { $0.mode = .diff }
}
