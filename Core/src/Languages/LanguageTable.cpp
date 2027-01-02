// Made from Languages/ by Scripts/embed-languages.py.
// clang-format off
// NOLINTBEGIN(modernize-raw-string-literal): an escape in a short string is as easy to read.
#include "LanguageTable.h"

#include <TransomGrammars.h>

namespace transom {

namespace {

constexpr std::string_view kList0[] = {"bash", "bats", "ebuild"};
constexpr std::string_view kList1[] = {".bashrc", ".bash_profile", ".bash_aliases", ".bash_logout", "PKGBUILD", ".bash_login", ".envrc", "APKBUILD"};
constexpr std::string_view kList2[] = {"bash"};
constexpr std::string_view kList3[] = {"shell", "console"};
constexpr Pair kList4[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList5[] = {"'", "\"", "`"};
constexpr std::string_view kList6[] = {"then", "do", "else", "in"};
constexpr std::string_view kList7[] = {"done", "elif", "else", "esac", "fi"};
constexpr std::string_view kList8[] = {"c", "h"};
constexpr Pair kList9[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList10[] = {"'", "\""};
constexpr std::string_view kList11[] = {":"};
constexpr std::string_view kList12[] = {"case", "default"};
constexpr std::string_view kList13[] = {"cmake"};
constexpr std::string_view kList14[] = {"CMakeLists.txt"};
constexpr Pair kList15[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList16[] = {"\""};
constexpr std::string_view kList17[] = {"block", "else", "elseif", "foreach", "function", "if", "macro", "while"};
constexpr std::string_view kList18[] = {"else", "elseif", "endblock", "endforeach", "endfunction", "endif", "endmacro", "endwhile"};
constexpr std::string_view kList19[] = {"cpp", "cc", "cxx", "hpp", "hh", "hxx", "ipp", "ixx", "cppm", "inl", "tpp", "ino", "c++", "h++"};
constexpr std::string_view kList20[] = {"c++"};
constexpr Pair kList21[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList22[] = {"'", "\""};
constexpr std::string_view kList23[] = {":"};
constexpr std::string_view kList24[] = {"case", "default", "private", "protected", "public"};
constexpr std::string_view kList25[] = {"css"};
constexpr Pair kList26[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList27[] = {"'", "\""};
constexpr std::string_view kList28[] = {"dockerfile"};
constexpr std::string_view kList29[] = {"Dockerfile", "Containerfile"};
constexpr std::string_view kList30[] = {"docker"};
constexpr Pair kList31[] = {{"[", "]"}, {"{", "}"}, {"(", ")"}};
constexpr std::string_view kList32[] = {"'", "\""};
constexpr std::string_view kList33[] = {"env"};
constexpr std::string_view kList34[] = {".env"};
constexpr std::string_view kList35[] = {"'", "\""};
constexpr std::string_view kList36[] = {"fish"};
constexpr std::string_view kList37[] = {"fish"};
constexpr Pair kList38[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList39[] = {"'", "\""};
constexpr std::string_view kList40[] = {"else"};
constexpr std::string_view kList41[] = {"begin", "case", "else", "for", "function", "if", "switch", "while"};
constexpr std::string_view kList42[] = {"case", "else", "end"};
constexpr std::string_view kList43[] = {"go"};
constexpr std::string_view kList44[] = {"golang"};
constexpr Pair kList45[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList46[] = {"'", "\"", "`"};
constexpr std::string_view kList47[] = {":"};
constexpr std::string_view kList48[] = {"case", "default"};
constexpr std::string_view kList49[] = {"html", "htm", "xhtml"};
constexpr Pair kList50[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList51[] = {"'", "\""};
constexpr std::string_view kList52[] = {"ini", "conf", "cfg", "properties", "desktop", "service", "cnf", "timer", "socket", "mount", "target", "netdev", "network"};
constexpr std::string_view kList53[] = {".editorconfig", ".gitconfig", ".npmrc", ".gitmodules", ".pylintrc", ".flake8", ".coveragerc", ".pypirc"};
constexpr Pair kList54[] = {{"[", "]"}};
constexpr std::string_view kList55[] = {"\""};
constexpr std::string_view kList56[] = {"js", "mjs", "cjs", "es6"};
constexpr std::string_view kList57[] = {"node", "bun"};
constexpr Pair kList58[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList59[] = {"'", "\"", "`"};
constexpr std::string_view kList60[] = {"=>"};
constexpr std::string_view kList61[] = {"case", "default"};
constexpr std::string_view kList62[] = {"json", "jsonc", "json5", "webmanifest", "geojson", "xcstrings", "code-workspace", "har", "ipynb", "jsonl", "ndjson", "topojson"};
constexpr std::string_view kList63[] = {".prettierrc", ".eslintrc", "composer.lock", "Package.resolved", ".babelrc", ".stylelintrc", ".swcrc", ".jshintrc", ".swift-format", "bun.lock", "flake.lock", "Pipfile.lock"};
constexpr Pair kList64[] = {{"[", "]"}, {"{", "}"}};
constexpr std::string_view kList65[] = {"\""};
constexpr std::string_view kList66[] = {"jsx"};
constexpr Pair kList67[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList68[] = {"'", "\"", "`"};
constexpr std::string_view kList69[] = {"=>"};
constexpr std::string_view kList70[] = {"case", "default"};
constexpr std::string_view kList71[] = {"less"};
constexpr Pair kList72[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList73[] = {"'", "\""};
constexpr std::string_view kList74[] = {"lua", "wlua", "rockspec", "nse"};
constexpr std::string_view kList75[] = {".luacheckrc", ".luacov", ".busted"};
constexpr std::string_view kList76[] = {"lua", "luajit", "texlua"};
constexpr Pair kList77[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList78[] = {"'", "\""};
constexpr std::string_view kList79[] = {"do", "else", "elseif", "end", "then", "until"};
constexpr std::string_view kList80[] = {"do", "else", "function", "repeat", "then"};
constexpr std::string_view kList81[] = {"else", "elseif", "end", "until"};
constexpr std::string_view kList82[] = {"md", "markdown", "mdown", "mkd", "mdwn", "mdx"};
constexpr Pair kList83[] = {{"(", ")"}, {"[", "]"}};
constexpr std::string_view kList84[] = {"`"};
constexpr std::string_view kList85[] = {"m", "mm"};
constexpr std::string_view kList86[] = {"objc", "objectivec"};
constexpr Pair kList87[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList88[] = {"'", "\""};
constexpr std::string_view kList89[] = {":"};
constexpr std::string_view kList90[] = {"case", "default"};
constexpr std::string_view kList91[] = {"php", "phtml", "inc", "php3", "php4", "php5", "php7", "php8", "phps", "ctp"};
constexpr std::string_view kList92[] = {".php_cs"};
constexpr std::string_view kList93[] = {"php"};
constexpr Pair kList94[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList95[] = {"'", "\"", "`"};
constexpr std::string_view kList96[] = {":"};
constexpr std::string_view kList97[] = {"case", "default", "else", "elseif", "endfor", "endforeach", "endif", "endswitch", "endwhile"};
constexpr std::string_view kList98[] = {"pcss", "postcss"};
constexpr Pair kList99[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList100[] = {"'", "\""};
constexpr std::string_view kList101[] = {"py", "pyi", "pyw"};
constexpr std::string_view kList102[] = {"python"};
constexpr Pair kList103[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList104[] = {"'", "\"", "\"\"\"", "'''"};
constexpr std::string_view kList105[] = {":"};
constexpr std::string_view kList106[] = {"elif", "else", "except", "finally"};
constexpr std::string_view kList107[] = {"qml", "qmltypes"};
constexpr Pair kList108[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList109[] = {"'", "\"", "`"};
constexpr std::string_view kList110[] = {"=>"};
constexpr std::string_view kList111[] = {"case", "default"};
constexpr std::string_view kList112[] = {"scss"};
constexpr Pair kList113[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList114[] = {"'", "\""};
constexpr std::string_view kList115[] = {"sh", "ksh"};
constexpr std::string_view kList116[] = {".profile", ".xinitrc", ".xprofile"};
constexpr std::string_view kList117[] = {"sh", "dash"};
constexpr Pair kList118[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList119[] = {"'", "\"", "`"};
constexpr std::string_view kList120[] = {"then", "do", "else", "in"};
constexpr std::string_view kList121[] = {"done", "elif", "else", "esac", "fi"};
constexpr std::string_view kList122[] = {"sql", "pgsql", "psql", "mysql", "ddl", "dml"};
constexpr std::string_view kList123[] = {"mysql", "postgresql", "postgres", "sqlite", "mariadb"};
constexpr Pair kList124[] = {{"(", ")"}, {"[", "]"}};
constexpr std::string_view kList125[] = {"'", "\"", "`"};
constexpr std::string_view kList126[] = {"swift", "swiftinterface"};
constexpr std::string_view kList127[] = {"swift"};
constexpr Pair kList128[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList129[] = {"\"", "\"\"\""};
constexpr std::string_view kList130[] = {":"};
constexpr std::string_view kList131[] = {"case", "default"};
constexpr std::string_view kList132[] = {"toml"};
constexpr std::string_view kList133[] = {"Cargo.lock", "poetry.lock", "uv.lock", "Pipfile", "pdm.lock"};
constexpr Pair kList134[] = {{"[", "]"}, {"{", "}"}};
constexpr std::string_view kList135[] = {"\"", "'", "\"\"\"", "'''"};
constexpr std::string_view kList136[] = {"tsx"};
constexpr Pair kList137[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList138[] = {"'", "\"", "`"};
constexpr std::string_view kList139[] = {"=>"};
constexpr std::string_view kList140[] = {"case", "default"};
constexpr std::string_view kList141[] = {"twig"};
constexpr Pair kList142[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList143[] = {"'", "\""};
constexpr std::string_view kList144[] = {"apply", "autoescape", "block", "else", "elseif", "embed", "for", "if", "macro", "sandbox", "verbatim", "with"};
constexpr std::string_view kList145[] = {"else", "elseif", "endapply", "endautoescape", "endblock", "endembed", "endfor", "endif", "endmacro", "endsandbox", "endverbatim", "endwith"};
constexpr std::string_view kList146[] = {"ts", "mts", "cts"};
constexpr std::string_view kList147[] = {"ts-node", "tsx", "deno"};
constexpr Pair kList148[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList149[] = {"'", "\"", "`"};
constexpr std::string_view kList150[] = {"=>"};
constexpr std::string_view kList151[] = {"case", "default"};
constexpr std::string_view kList152[] = {"xml", "xsd", "xsl", "xslt", "svg", "plist", "rss", "atom", "qrc", "storyboard", "xib", "entitlements", "csproj", "iml", "xcscheme", "xcworkspacedata", "xcprivacy", "stringsdict", "wsdl", "xaml", "resx", "vcxproj", "props", "targets", "nuspec", "kml", "gpx", "opml", "xliff", "xlf"};
constexpr std::string_view kList153[] = {"\"", "'"};
constexpr std::string_view kList154[] = {"yml", "yaml", "neon", "sublime-syntax"};
constexpr std::string_view kList155[] = {".clang-format", ".clang-tidy", ".clangd", ".yamllint", "pubspec.lock"};
constexpr Pair kList156[] = {{"[", "]"}, {"{", "}"}};
constexpr std::string_view kList157[] = {"\"", "'"};
constexpr std::string_view kList158[] = {":", "|", ">", "|-", ">-"};
constexpr std::string_view kList159[] = {"zsh", "zsh-theme"};
constexpr std::string_view kList160[] = {".zshrc", ".zshenv", ".zprofile", ".zlogin", ".zlogout"};
constexpr std::string_view kList161[] = {"zsh"};
constexpr Pair kList162[] = {{"(", ")"}, {"[", "]"}, {"{", "}"}};
constexpr std::string_view kList163[] = {"'", "\"", "`"};
constexpr std::string_view kList164[] = {"then", "do", "else", "in"};
constexpr std::string_view kList165[] = {"done", "elif", "else", "end", "esac", "fi"};

constexpr GrammarSource kGrammars[] = {
    {"bash",
     tree_sitter_bash,
     R"scm((string [(expansion) (command_substitution) (arithmetic_expansion)] @plain)
(heredoc_body [(expansion) (command_substitution)] @plain)
[(variable_name) (special_variable_name)] @variable
(simple_expansion) @variable
(function_definition name: (word) @function)
(command_name (word) @function)
((command_name (word) @keyword)
  (#any-of? @keyword "break" "continue" "exit" "return"))
["case" "do" "done" "elif" "else" "esac" "fi" "for" "function" "if" "in" "select" "then" "until" "while"] @keyword
["declare" "export" "local" "readonly" "typeset" "unset" "unsetenv"] @function
(number) @number
((variable_assignment value: (word) @number)
  (#match? @number "^-?[0-9]+\\.[0-9]*([eE][-+]?[0-9]+)?$"))
(file_descriptor) @number
[(string) (raw_string) (ansi_c_string) (translated_string)] @string
(comment) @comment
(heredoc_body) @string
[(heredoc_start) (heredoc_end)] @keyword
(binary_expression operator: "=~" right: (regex) @string)
(test_operator) @operator
[
  "=" "==" "=~" "!=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>="
  "+" "-" "*" "/" "%" "**" "++" "--" "<" ">" "<=" ">=" "&&" "||" "!" "&" "|" "|&" "^" "~" "?"
  "<<" ">>" "<<-" "<<<" "&>" "&>>" "<&" ">&" ">|" "<&-" ">&-"
  "#" "##" "%%" "//" "/#" "/%" ":-" ":=" ":+" ":?" ",," "^^" "@" "U" "u" "L" "Q" "E" "P" "A" "K" "a" "k"
] @operator
["," ";" ";;" ";&" ";;&" ":" "(" ")" "((" "))" "[" "]" "[[" "]]" "{" "}" "$(" "$((" "$[" "`" "$`" "<(" ">("] @punctuation
(expansion ["${" "}"] @punctuation)
(expansion operator: "," @operator)
(ternary_expression ":" @operator))scm",
     R"scm((heredoc_redirect
  (heredoc_start) @injection.language
  (heredoc_body [(heredoc_content) @injection.content _]*) @injection.content))scm",
     R"scm([
  (compound_statement) (subshell) (do_group) (if_statement) (case_statement) (case_item) (array)
  (command_substitution) (heredoc_redirect)
] @fold)scm"},
    {"c",
     tree_sitter_c,
     R"scm((identifier) @variable
(field_identifier) @property
(statement_identifier) @namespace
((identifier) @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))
(type_identifier) @type
(primitive_type) @keyword
(enumerator name: (identifier) @constant)
(function_declarator declarator: (identifier) @function)
(call_expression function: (identifier) @function)
(call_expression function: (field_expression field: (field_identifier) @function))
((call_expression function: (identifier) @keyword)
  (#any-of? @keyword "_Static_assert" "static_assert"))
(parameter_declaration declarator: (identifier) @parameter)
(parameter_declaration declarator: (pointer_declarator declarator: (identifier) @parameter))
(parameter_declaration
  declarator: (pointer_declarator declarator: (pointer_declarator declarator: (identifier) @parameter)))
(parameter_declaration declarator: (array_declarator declarator: (identifier) @parameter))
(parameter_declaration
  declarator: (pointer_declarator declarator: (array_declarator declarator: (identifier) @parameter)))
(parameter_declaration
  declarator: (function_declarator
    declarator: (parenthesized_declarator (pointer_declarator declarator: (identifier) @parameter))))
[
  "#include" "#define" "#if" "#ifdef" "#ifndef" "#elif" "#elifdef" "#elifndef" "#else" "#endif" "defined"
  (preproc_directive)
] @annotation
(preproc_call argument: (preproc_arg) @annotation)
(preproc_def name: (identifier) @function)
(preproc_function_def name: (identifier) @function)
(preproc_ifdef name: (identifier) @function)
(preproc_defined (identifier) @function)
((preproc_def name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_function_def name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_ifdef name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_defined (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
(preproc_params (identifier) @parameter)
(system_lib_string) @string
["__attribute__" "__attribute" "__declspec"] @annotation
(attribute name: (identifier) @annotation)
(attribute prefix: (identifier) @annotation)
(attribute_specifier (argument_list (identifier) @annotation))
(attribute_specifier (argument_list (call_expression function: (identifier) @annotation)))
(attribute_specifier (argument_list (call_expression arguments: (argument_list (identifier) @annotation))))
(ms_declspec_modifier (identifier) @annotation)
[
  "break" "case" "const" "continue" "default" "do" "else" "enum" "extern" "for" "goto" "if" "inline" "register"
  "restrict" "return" "sizeof" "static" "struct" "switch" "typedef" "union" "volatile" "while"
  "alignas" "alignof" "constexpr" "noreturn" "offsetof" "thread_local" "long" "short" "signed" "unsigned"
  "_Alignas" "_Alignof" "_Atomic" "_Generic" "_Nonnull" "_Noreturn" "_alignof" "__alignof" "__alignof__" "_unaligned"
  "asm" "__asm" "__asm__" "__based" "__cdecl" "__clrcall" "__extension__" "__fastcall" "__finally"
  "__forceinline" "__inline" "__inline__" "__restrict__" "__stdcall" "__thiscall" "__thread" "__try" "__unaligned"
  "__vectorcall" "__volatile__"
] @keyword
[(true) (false) (null)] @keyword
(number_literal) @number
[(string_literal) (char_literal)] @string
(escape_sequence) @escape
(comment) @comment
[
  "=" "+=" "-=" "*=" "/=" "%=" "&=" "|=" "^=" "<<=" ">>=" "+" "-" "*" "/" "%" "++" "--" "==" "!=" "<" ">" "<="
  ">=" "&&" "||" "!" "&" "|" "^" "~" "<<" ">>" "?" "." "->" "..." "::"
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
["__except" "__leave" "auto"] @keyword
["[[" "]]"] @annotation
(macro_type_specifier name: (identifier) @function))scm",
     R"scm((preproc_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "c")
  (#set! injection.include-children))
(preproc_function_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "c")
  (#set! injection.include-children)))scm",
     R"scm([
  (compound_statement) (field_declaration_list) (enumerator_list) (initializer_list) (parameter_list)
  (argument_list) (comment) (preproc_if) (preproc_ifdef)
] @fold)scm"},
    {"cmake",
     tree_sitter_cmake,
     R"scm((normal_command (identifier) @function)
[(if) (elseif) (else) (endif) (foreach) (endforeach) (while) (endwhile) (function) (endfunction) (macro) (endmacro)
  (block) (endblock)] @keyword
((normal_command (identifier) @keyword)
  (#any-of-ignoring-case? @keyword "break" "continue" "return"))
((unquoted_argument) @constant
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))
((unquoted_argument) @number
  (#match? @number "^[0-9]+([.][0-9]+)*([.][.][.][0-9]+([.][0-9]+)*)?$"))
((unquoted_argument) @keyword
  (#any-of-ignoring-case? @keyword "on" "off" "true" "false" "yes" "no"))
((normal_command (identifier) @_command (argument_list . (argument (unquoted_argument) @variable)))
  (#any-of-ignoring-case? @_command "set" "unset" "option"))
((normal_command
  (identifier) @_command
  (argument_list . (argument) @_action . (argument (unquoted_argument) @variable)))
  (#any-of-ignoring-case? @_command "list")
  (#any-of? @_action "APPEND" "PREPEND" "INSERT" "REMOVE_ITEM" "REMOVE_DUPLICATES" "SORT" "LENGTH" "GET" "FILTER"))
(foreach_command (argument_list . (argument (unquoted_argument) @variable)))
(function_command (argument_list (argument (unquoted_argument) @parameter)))
(macro_command (argument_list (argument (unquoted_argument) @parameter)))
(function_command (argument_list . (argument (unquoted_argument) @function)))
(macro_command (argument_list . (argument (unquoted_argument) @function)))
[(quoted_argument) (bracket_argument)] @string
(escape_sequence) @escape
[(line_comment) (bracket_comment)] @comment
(variable_ref) @plain
(variable) @variable
(normal_var ["$" "{" "}"] @punctuation)
(env_var ["$" "{" "}"] @punctuation)
(cache_var ["$" "{" "}"] @punctuation)
["ENV" "CACHE"] @keyword
["(" ")"] @punctuation)scm",
     "",
     R"scm([
  (if_condition) (foreach_loop) (while_loop) (function_def) (macro_def) (block_def) (normal_command) (bracket_argument)
  (bracket_comment)
] @fold)scm"},
    {"cpp",
     tree_sitter_cpp,
     R"scm((identifier) @variable
(field_identifier) @property
(statement_identifier) @namespace
((identifier) @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))
(type_identifier) @type
(primitive_type) @keyword
(enumerator name: (identifier) @constant)
(function_declarator declarator: (identifier) @function)
(call_expression function: (identifier) @function)
(call_expression function: (field_expression field: (field_identifier) @function))
((call_expression function: (identifier) @keyword)
  (#any-of? @keyword "_Static_assert" "static_assert"))
(parameter_declaration declarator: (identifier) @parameter)
(parameter_declaration declarator: (pointer_declarator declarator: (identifier) @parameter))
(parameter_declaration
  declarator: (pointer_declarator declarator: (pointer_declarator declarator: (identifier) @parameter)))
(parameter_declaration declarator: (array_declarator declarator: (identifier) @parameter))
(parameter_declaration
  declarator: (pointer_declarator declarator: (array_declarator declarator: (identifier) @parameter)))
(parameter_declaration
  declarator: (function_declarator
    declarator: (parenthesized_declarator (pointer_declarator declarator: (identifier) @parameter))))
[
  "#include" "#define" "#if" "#ifdef" "#ifndef" "#elif" "#elifdef" "#elifndef" "#else" "#endif" "defined"
  (preproc_directive)
] @annotation
(preproc_call argument: (preproc_arg) @annotation)
(preproc_def name: (identifier) @function)
(preproc_function_def name: (identifier) @function)
(preproc_ifdef name: (identifier) @function)
(preproc_defined (identifier) @function)
((preproc_def name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_function_def name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_ifdef name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_defined (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
(preproc_params (identifier) @parameter)
(system_lib_string) @string
["__attribute__" "__attribute" "__declspec"] @annotation
(attribute name: (identifier) @annotation)
(attribute prefix: (identifier) @annotation)
(attribute_specifier (argument_list (identifier) @annotation))
(attribute_specifier (argument_list (call_expression function: (identifier) @annotation)))
(attribute_specifier (argument_list (call_expression arguments: (argument_list (identifier) @annotation))))
(ms_declspec_modifier (identifier) @annotation)
[
  "break" "case" "const" "continue" "default" "do" "else" "enum" "extern" "for" "goto" "if" "inline" "register"
  "restrict" "return" "sizeof" "static" "struct" "switch" "typedef" "union" "volatile" "while"
  "alignas" "alignof" "constexpr" "noreturn" "offsetof" "thread_local" "long" "short" "signed" "unsigned"
  "_Alignas" "_Alignof" "_Atomic" "_Generic" "_Nonnull" "_Noreturn" "_alignof" "__alignof" "__alignof__" "_unaligned"
  "asm" "__asm" "__asm__" "__based" "__cdecl" "__clrcall" "__extension__" "__fastcall" "__finally"
  "__forceinline" "__inline" "__inline__" "__restrict__" "__stdcall" "__thiscall" "__thread" "__try" "__unaligned"
  "__vectorcall" "__volatile__"
] @keyword
[(true) (false) (null)] @keyword
(number_literal) @number
[(string_literal) (char_literal)] @string
(escape_sequence) @escape
(comment) @comment
[
  "=" "+=" "-=" "*=" "/=" "%=" "&=" "|=" "^=" "<<=" ">>=" "+" "-" "*" "/" "%" "++" "--" "==" "!=" "<" ">" "<="
  ">=" "&&" "||" "!" "&" "|" "^" "~" "<<" ">>" "?" "." "->" "..." "::"
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
(namespace_identifier) @namespace
((namespace_identifier) @type
  (#match? @type "^[A-Z]"))
(namespace_definition name: (namespace_identifier) @namespace)
(namespace_definition name: (nested_namespace_specifier (namespace_identifier) @namespace))
(using_declaration "namespace" (identifier) @namespace)
(using_declaration "namespace" (qualified_identifier name: (identifier) @namespace))
(module_name (identifier) @namespace)
((qualified_identifier
  scope: (namespace_identifier) @_scope
  name: (identifier) @constant)
  (#match? @_scope "^[A-Z]")
  (#match? @constant "^[A-Z]"))
(auto) @keyword
(this) @keyword
(concept_definition name: (identifier) @type)
(template_parameter_list
  (parameter_declaration type: (type_identifier) declarator: (identifier) @type))
(call_expression function: (qualified_identifier name: (identifier) @function))
(call_expression function: (qualified_identifier name: (qualified_identifier name: (identifier) @function)))
(function_declarator declarator: (qualified_identifier name: (identifier) @function))
(function_declarator
  declarator: (qualified_identifier name: (qualified_identifier name: (identifier) @function)))
(function_declarator declarator: (field_identifier) @function)
(template_function name: (identifier) @function)
(template_method name: (field_identifier) @function)
(destructor_name (identifier) @function)
(operator_name) @function
(operator_name (identifier) @function)
(parameter_declaration declarator: (reference_declarator (identifier) @parameter))
(optional_parameter_declaration declarator: (identifier) @parameter)
(optional_parameter_declaration declarator: (reference_declarator (identifier) @parameter))
(optional_parameter_declaration declarator: (pointer_declarator declarator: (identifier) @parameter))
(variadic_parameter_declaration declarator: (variadic_declarator (identifier) @parameter))
(variadic_parameter_declaration
  declarator: (reference_declarator (variadic_declarator (identifier) @parameter)))
(attribute namespace: (identifier) @annotation)
["[[" "]]"] @annotation
[
  "__except" "__leave" "and" "and_eq" "bitand" "bitor" "catch" "class" "co_await" "co_return" "co_yield" "compl"
  "concept" "consteval" "constinit" "decltype" "delete" "explicit" "export" "final" "friend" "import" "module"
  "mutable" "namespace" "new" "noexcept" "not" "not_eq" "operator" "or" "or_eq" "override" "private" "protected"
  "public" "requires" "static_assert" "template" "throw" "try" "typename" "using" "virtual" "xor" "xor_eq"
] @keyword
(raw_string_literal) @string
(user_defined_literal (number_literal)) @number
(user_defined_literal [(string_literal) (raw_string_literal) (char_literal)]) @string
["<=>" "->*" ".*"] @operator
(template_argument_list ["<" ">"] @punctuation)
(template_parameter_list ["<" ">"] @punctuation))scm",
     R"scm((preproc_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "cpp")
  (#set! injection.include-children))
(preproc_function_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "cpp")
  (#set! injection.include-children))
(raw_string_literal
  delimiter: (raw_string_delimiter) @injection.language
  (raw_string_content) @injection.content))scm",
     R"scm([
  (compound_statement) (field_declaration_list) (declaration_list) (enumerator_list) (initializer_list)
  (parameter_list) (argument_list) (template_parameter_list) (requirement_seq) (raw_string_literal) (comment)
  (preproc_if) (preproc_ifdef)
] @fold)scm"},
    {"css",
     tree_sitter_css,
     R"scm((comment) @comment
["~" ">" "+" "-" "*" "/" "=" "<" "<=" ">" ">=" "^=" "|=" "~=" "$=" "*=" "|"] @operator
["," ":" "::" ";" "." "{" "}" "(" ")" "[" "]"] @punctuation
(id_selector "#" @punctuation)
[(tag_name) (nesting_selector) (universal_selector)] @tag
[(class_name) (id_name)] @type
(pseudo_class_selector (class_name) @attribute)
(pseudo_element_selector "::" . (tag_name) @attribute)
(attribute_name) @attribute
(namespace_name) @namespace
["@media" "@import" "@charset" "@namespace" "@supports" (at_keyword)] @keyword
["and" "or" "not" "only"] @keyword
(keyframes_name) @constant
(keyword_query) @constant
((keyword_query) @variable
  (#match? @variable "^--"))
(feature_name) @property
(selector_query "selector" @function)
(property_name) @property
((property_name) @variable
  (#match? @variable "^--"))
(important) @keyword
(plain_value) @constant
((plain_value) @variable
  (#match? @variable "^--"))
(attribute_selector (plain_value) @string)
(function_name) @function
((call_expression
  (function_name) @_name
  (arguments (plain_value) @string))
  (#any-of? @_name "url" "url("))
(string_value) @string
[(integer_value) (float_value) (color_value)] @number
(color_value "#" @number)
((plain_value) @number
  (#match? @number "^[-+]?[0-9]*n([-+][0-9]+)?$"))
((pseudo_class_selector
  (arguments (tag_name) @constant))
  (#any-of? @constant "even" "odd"))
((plain_value) @number
  (#match? @number "^([a-z]+/[0-9.]|[Uu]\\+)"))
(js_comment) @comment
"@keyframes" @keyword
[(from) (to)] @keyword
(attribute_flag) @keyword
(range_operator) @operator
(plain_url) @string
(url_expression "url(" @function)
(url_expression (plain_value) @string)
["if(" "returns"] @keyword
(escape_sequence) @escape
(important_value) @keyword
"@scope" @keyword
(scope_statement "to" @keyword))scm",
     "",
     R"scm([(block) (keyframe_block_list) (comment)] @fold)scm"},
    {"dockerfile",
     tree_sitter_dockerfile,
     R"scm((stopsignal_instruction) @constant
[
  "ADD" "ARG" "AS" "CMD" "COPY" "CROSS_BUILD" "ENTRYPOINT" "ENV" "EXPOSE" "FROM" "HEALTHCHECK" "LABEL" "MAINTAINER"
  "NONE" "ONBUILD" "RUN" "SHELL" "STOPSIGNAL" "USER" "VOLUME" "WORKDIR"
] @keyword
(param) @attribute
(mount_param ["--" "mount"] @attribute)
(mount_param_param) @string
[(image_name) (image_alias)] @type
[(image_tag) (image_digest)] @constant
(env_pair name: (unquoted_string) @property)
(label_pair key: (_) @property)
(arg_instruction name: (unquoted_string) @property)
(env_pair value: (_) @string)
(label_pair value: (_) @string)
(arg_instruction default: (_) @string)
[(json_string) (double_quoted_string) (single_quoted_string)] @string
(label_pair key: (_) @property)
(escape_sequence) @escape
(expose_port) @number
["/tcp" "/udp"] @keyword
[(heredoc_marker) (heredoc_end)] @keyword
(heredoc_line) @string
(comment) @comment
(expansion) @variable
["=" "@"] @operator
(image_digest "@" @constant)
["," ":" "[" "]" "{" "}"] @punctuation
(image_tag ":" @constant)
(expansion ["$" "{" "}"] @variable))scm",
     R"scm(((shell_command) @injection.content
  (#not-match? @injection.content "^<<")
  (#set! injection.language "bash")
  (#set! injection.include-children))
(run_instruction
  (heredoc_block [(heredoc_line) "\n"]+ @injection.content)
  (#set! injection.language "bash")
  (#set! injection.include-children)))scm",
     R"scm([
  (run_instruction) (cmd_instruction) (entrypoint_instruction) (env_instruction) (label_instruction)
  (healthcheck_instruction) (copy_instruction) (add_instruction) (volume_instruction) (expose_instruction)
] @fold.all
(heredoc_block) @fold)scm"},
    {"dotenv",
     tree_sitter_dotenv,
     R"scm((assignment key: (identifier) @property)
"export" @keyword
"=" @operator
[(value) (string)] @string
(number) @number
(boolean) @keyword
(variable) @variable
(comment) @comment)scm",
     "",
     R"scm((string) @fold)scm"},
    {"fish",
     tree_sitter_fish,
     R"scm((variable_name) @variable
(command name: (word) @function)
(function_definition name: [(word) (concatenation)] @function)
((command name: (word) @keyword)
  (#eq? @keyword "exit"))
((command name: (word) @punctuation)
  (#eq? @punctuation "["))
((command name: (word) @_name argument: (word) @punctuation)
  (#eq? @_name "[")
  (#eq? @punctuation "]"))
((command name: (word) @_name argument: (word) @operator)
  (#any-of? @_name "test" "[")
  (#match? @operator "^(!|!=|=|-[a-zA-Z]+)$"))
((command name: (word) @_set . argument: (word) @variable)
  (#eq? @_set "set")
  (#match? @variable "^[a-zA-Z_]"))
((command name: (word) @_set . argument: (word) @_flag . argument: (word) @variable)
  (#eq? @_set "set")
  (#match? @_flag "^-")
  (#match? @variable "^[a-zA-Z_]"))
((command name: (word) @_set . argument: (word) @_flag . argument: (word) @_other . argument: (word) @variable)
  (#eq? @_set "set")
  (#match? @_flag "^-")
  (#match? @_other "^-")
  (#match? @variable "^[a-zA-Z_]"))
((command name: (word) @_read argument: (word) @variable)
  (#eq? @_read "read")
  (#match? @variable "^[a-zA-Z_][a-zA-Z0-9_]*$"))
((function_definition option: (word) @_flag option: (word) @parameter)
  (#any-of? @_flag "-a" "--argument-names")
  (#match? @parameter "^[a-zA-Z_]"))
[(integer) (float)] @number
[(double_quote_string) (single_quote_string)] @string
(comment) @comment
(double_quote_string [(variable_expansion) (command_substitution)] @plain)
(variable_expansion) @variable
(escape_sequence) @escape
[
  "and" "begin" "case" "else" "end" "for" "function" "if" "in" "not" "or" "return" "switch" "while"
  (break) (continue)
] @keyword
["!" "&&" "||" "|" "&|" "2>|" "&" ".." "=" "!=" (direction) (stream_redirect)] @operator
[";" "," "(" ")" "{" "}"] @punctuation
(command_substitution "$" @punctuation)
(list_element_access ["[" "]"] @punctuation))scm",
     "",
     R"scm([
  (function_definition) (if_statement) (for_statement) (while_statement) (switch_statement) (begin_statement)
  (command_substitution)
] @fold)scm"},
    {"go",
     tree_sitter_go,
     R"scm((identifier) @variable
((identifier) @constant
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))
(field_identifier) @property
(type_identifier) @type
[(package_identifier) (label_name)] @namespace
(const_spec name: (identifier) @constant)
(keyed_element . (literal_element (identifier) @property))
(composite_literal
  type: (map_type)
  body: (literal_value (keyed_element . (literal_element (identifier) @variable))))
(function_declaration name: (identifier) @function)
(method_declaration name: (field_identifier) @function)
(method_elem name: (field_identifier) @function)
(call_expression function: (identifier) @function)
(call_expression function: (selector_expression field: (field_identifier) @function))
(short_var_declaration
  left: (expression_list . (identifier) @function .)
  right: (expression_list . (func_literal) .))
(parameter_declaration name: (identifier) @parameter)
(variadic_parameter_declaration name: (identifier) @parameter)
(type_parameter_declaration name: (identifier) @type)
((type_identifier) @keyword
  (#any-of? @keyword
    "any" "bool" "byte" "comparable" "complex64" "complex128" "error" "float32" "float64" "int" "int8" "int16" "int32"
    "int64" "nil" "rune" "string" "uint" "uint8" "uint16" "uint32" "uint64" "uintptr"))
((call_expression function: (identifier) @keyword)
  (#any-of? @keyword
    "any" "bool" "byte" "complex64" "complex128" "error" "float32" "float64" "int" "int8" "int16" "int32" "int64" "rune"
    "string" "uint" "uint8" "uint16" "uint32" "uint64" "uintptr"))
[(true) (false) (nil) (iota)] @keyword
[(int_literal) (float_literal) (imaginary_literal)] @number
[(interpreted_string_literal) (raw_string_literal) (rune_literal)] @string
(escape_sequence) @escape
(comment) @comment
((comment) @annotation
  (#match? @annotation "^//go:"))
[
  "break" "case" "chan" "const" "continue" "default" "defer" "else" "fallthrough" "for" "func" "go" "goto" "if" "import"
  "interface" "map" "package" "range" "return" "select" "struct" "switch" "type" "var"
] @keyword
[
  "!" "!=" "%" "%=" "&" "&&" "&=" "&^" "&^=" "*" "*=" "+" "++" "+=" "-" "--" "-=" "." "..." "/" "/=" ":=" "<" "<-" "<<"
  "<<=" "<=" "=" "==" ">" ">=" ">>" ">>=" "^" "^=" "|" "|=" "||" "~"
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation)scm",
     R"scm(((comment) @injection.language
  .
  (short_var_declaration right: (expression_list (raw_string_literal) @injection.content))
  (#match? @injection.language "language=")
  (#set! injection.only "raw_string_literal_content"))
((comment) @injection.language
  .
  (short_var_declaration right: (expression_list (interpreted_string_literal) @injection.content))
  (#match? @injection.language "language=")
  (#set! injection.only "interpreted_string_literal_content"))
((comment) @injection.language
  .
  (raw_string_literal) @injection.content
  (#match? @injection.language "language=")
  (#set! injection.only "raw_string_literal_content"))
((comment) @injection.language
  .
  (interpreted_string_literal) @injection.content
  (#match? @injection.language "language=")
  (#set! injection.only "interpreted_string_literal_content")))scm",
     R"scm([
  (block) (field_declaration_list) (interface_type) (literal_value) (import_spec_list) (var_spec_list)
  (const_declaration) (type_declaration) (parameter_list) (argument_list) (expression_switch_statement)
  (type_switch_statement) (select_statement) (raw_string_literal) (comment)
] @fold)scm"},
    {"html",
     tree_sitter_html,
     R"scm((tag_name) @tag
(erroneous_end_tag_name) @tag
(doctype) @keyword
(attribute_name) @attribute
[(attribute_value) (quoted_attribute_value)] @string
(entity) @escape
(comment) @comment
["<" ">" "</" "/>" "<!"] @punctuation
"=" @operator
(doctype [">" "<!"] @punctuation))scm",
     R"scm(((style_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#not-match? @_tag "\\slang *= *[\"']?(scss|less|postcss)\\b")
  (#set! injection.language "css"))
((style_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?scss\\b")
  (#set! injection.language "scss"))
((style_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?less\\b")
  (#set! injection.language "less"))
((style_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?postcss\\b")
  (#set! injection.language "postcss"))
((script_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#not-match? @_tag "\\stype *=(?! *[\"']?(module|(text|application)/javascript)\\b)")
  (#not-match? @_tag "\\slang *= *[\"']?(ts|typescript|tsx)\\b")
  (#set! injection.language "javascript"))
((script_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\stype *= *[\"']?(application/(ld\\+)?json|importmap|speculationrules)\\b")
  (#set! injection.language "json"))
((script_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?(ts|typescript)\\b")
  (#set! injection.language "typescript"))
((script_element
  (start_tag) @_tag
  (raw_text) @injection.content)
  (#match? @_tag "\\slang *= *[\"']?tsx\\b")
  (#set! injection.language "tsx"))
((attribute
  (attribute_name) @_name
  [(attribute_value) @injection.content
   (quoted_attribute_value (attribute_value) @injection.content)])
  (#match? @_name "^[Oo][Nn][A-Za-z]+$")
  (#set! injection.language "javascript")))scm",
     R"scm([(element) (script_element) (style_element) (self_closing_tag) (comment)] @fold)scm"},
    {"ini",
     tree_sitter_ini,
     R"scm((section_name (text) @type)
(setting_name) @property
(setting_value) @string
(comment) @comment
"=" @operator
["[" "]"] @punctuation)scm",
     "",
     R"scm((section) @fold.all)scm"},
    {"javascript",
     tree_sitter_javascript,
     R"scm((identifier) @variable
[(property_identifier) (private_property_identifier)] @property
[(shorthand_property_identifier) (shorthand_property_identifier_pattern)] @variable
(statement_identifier) @namespace
((identifier) @type
  (#match? @type "^[A-Z]"))
([(identifier) (shorthand_property_identifier) (shorthand_property_identifier_pattern)] @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))
(function_expression name: (identifier) @function)
(function_declaration name: (identifier) @function)
(generator_function name: (identifier) @function)
(generator_function_declaration name: (identifier) @function)
(method_definition name: [(property_identifier) (private_property_identifier)] @function)
((method_definition name: (property_identifier) @keyword)
  (#eq? @keyword "constructor"))
(pair
  key: (property_identifier) @function
  value: [(function_expression) (arrow_function)])
(variable_declarator
  name: (identifier) @function
  value: [(function_expression) (arrow_function)])
(assignment_expression
  left: [(identifier) @function (member_expression property: (property_identifier) @function)]
  right: [(function_expression) (arrow_function)])
(call_expression function: (identifier) @function)
(call_expression function: (member_expression property: [(property_identifier) (private_property_identifier)] @function))
(new_expression constructor: (identifier) @type)
(new_expression constructor: (member_expression property: (property_identifier) @type))
(arrow_function parameter: (identifier) @parameter)
(catch_clause parameter: (identifier) @parameter)
[(this) (super)] @keyword
[(true) (false) (null) (undefined)] @keyword
(number) @number
((identifier) @number
  (#any-of? @number "NaN" "Infinity"))
[(string) (template_string)] @string
(escape_sequence) @escape
(regex) @string
(regex_flags) @keyword
[(comment) (html_comment)] @comment
(hash_bang_line) @comment
(template_substitution) @plain
(template_substitution ["${" "}"] @punctuation)
(decorator "@" @annotation)
(decorator (identifier) @annotation)
(decorator (call_expression function: (identifier) @annotation))
(decorator (member_expression property: (property_identifier) @annotation))
(decorator (call_expression function: (member_expression property: (property_identifier) @annotation)))
[
  "as" "async" "await" "break" "case" "catch" "class" "const" "continue" "debugger" "default" "delete" "do" "else"
  "export" "extends" "finally" "for" "from" "function" "get" "if" "import" "in" "instanceof" "let" "new" "of"
  "return" "set" "static" "switch" "target" "throw" "try" "typeof" "var" "void" "while" "with" "yield"
] @keyword
(import) @keyword
(meta_property) @keyword
[
  "=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>=" ">>>=" "&&=" "||=" "??="
  "+" "-" "*" "/" "%" "**" "++" "--" "==" "===" "!=" "!==" "<" ">" "<=" ">=" "&&" "||" "!" "??"
  "&" "|" "^" "~" "<<" ">>" ">>>" "=>" "..." "?" "." (optional_chain)
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
(jsx_opening_element name: (_) @tag)
(jsx_closing_element name: (_) @tag)
(jsx_self_closing_element name: (_) @tag)
(jsx_namespace_name (identifier) @tag)
(jsx_opening_element name: (member_expression [(identifier) (property_identifier)] @type))
(jsx_closing_element name: (member_expression [(identifier) (property_identifier)] @type))
(jsx_self_closing_element name: (member_expression [(identifier) (property_identifier)] @type))
((jsx_opening_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
((jsx_closing_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
((jsx_self_closing_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
(jsx_opening_element ["<" ">"] @punctuation)
(jsx_closing_element ["</" ">"] @punctuation)
(jsx_self_closing_element ["<" "/>"] @punctuation)
(jsx_attribute (property_identifier) @attribute)
(jsx_attribute (jsx_namespace_name (identifier) @attribute))
(jsx_text) @plain
(html_character_reference) @escape
(formal_parameters (identifier) @parameter)
(formal_parameters (assignment_pattern left: (identifier) @parameter))
(formal_parameters (rest_pattern (identifier) @parameter))
(formal_parameters (object_pattern (shorthand_property_identifier_pattern) @parameter))
(formal_parameters (object_pattern (object_assignment_pattern left: (shorthand_property_identifier_pattern) @parameter)))
(formal_parameters (object_pattern (rest_pattern (identifier) @parameter)))
(formal_parameters (object_pattern (pair_pattern value: (identifier) @parameter)))
(formal_parameters (array_pattern (identifier) @parameter))
["using" "meta"] @keyword)scm",
     R"scm(((call_expression
  function: (identifier) @injection.language
  arguments: (template_string) @injection.content)
  (#any-of? @injection.language "css" "html" "sql" "json" "markdown" "md")
  (#set! injection.only "string_fragment"))
((call_expression
  function: [
    (member_expression object: (identifier) @_name)
    (call_expression function: (identifier) @_name)
    (identifier) @_name
  ]
  arguments: (template_string) @injection.content)
  (#any-of? @_name "styled" "keyframes" "createGlobalStyle")
  (#set! injection.language "scss")
  (#set! injection.only "string_fragment"))
((comment) @injection.language
  .
  [(string) (template_string)] @injection.content
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_fragment"))
((regex_pattern) @injection.content
  (#set! injection.language "javascript-regex")
  (#set! injection.keeps-styles)))scm",
     R"scm([
  (statement_block) (class_body) (switch_body) (object) (array) (object_pattern) (array_pattern) (arguments)
  (formal_parameters) (named_imports) (export_clause) (template_string) (comment)
  (jsx_element) (jsx_opening_element) (jsx_self_closing_element)
] @fold)scm"},
    {"javascript-regex",
     tree_sitter_regex,
     R"scm([
  (identity_escape) (control_letter_escape) (character_class_escape) (control_escape) (unicode_character_escape)
  (decimal_escape) (backreference_escape) (named_group_backreference) (any_character)
  (start_assertion) (end_assertion) (boundary_assertion) (non_boundary_assertion) (posix_character_class)
] @escape
["|" "(" ")" "(?" "(?:" "(?<" "(?P<" "[" "]" "=" "!" "<"] @operator
(class_range "-" @operator)
(character_class "^" @operator)
[(zero_or_more) (one_or_more) (optional) (count_quantifier) (lazy)] @operator
(group_name) @property)scm",
     "",
     ""},
    {"json",
     tree_sitter_json,
     R"scm((string) @string
(escape_sequence) @escape
(pair key: (string) @property)
(number) @number
[(true) (false) (null)] @keyword
(comment) @comment
["," ":" "[" "]" "{" "}"] @punctuation)scm",
     "",
     R"scm([(object) (array) (comment)] @fold)scm"},
    {"jsx",
     tree_sitter_javascript,
     R"scm((identifier) @variable
[(property_identifier) (private_property_identifier)] @property
[(shorthand_property_identifier) (shorthand_property_identifier_pattern)] @variable
(statement_identifier) @namespace
((identifier) @type
  (#match? @type "^[A-Z]"))
([(identifier) (shorthand_property_identifier) (shorthand_property_identifier_pattern)] @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))
(function_expression name: (identifier) @function)
(function_declaration name: (identifier) @function)
(generator_function name: (identifier) @function)
(generator_function_declaration name: (identifier) @function)
(method_definition name: [(property_identifier) (private_property_identifier)] @function)
((method_definition name: (property_identifier) @keyword)
  (#eq? @keyword "constructor"))
(pair
  key: (property_identifier) @function
  value: [(function_expression) (arrow_function)])
(variable_declarator
  name: (identifier) @function
  value: [(function_expression) (arrow_function)])
(assignment_expression
  left: [(identifier) @function (member_expression property: (property_identifier) @function)]
  right: [(function_expression) (arrow_function)])
(call_expression function: (identifier) @function)
(call_expression function: (member_expression property: [(property_identifier) (private_property_identifier)] @function))
(new_expression constructor: (identifier) @type)
(new_expression constructor: (member_expression property: (property_identifier) @type))
(arrow_function parameter: (identifier) @parameter)
(catch_clause parameter: (identifier) @parameter)
[(this) (super)] @keyword
[(true) (false) (null) (undefined)] @keyword
(number) @number
((identifier) @number
  (#any-of? @number "NaN" "Infinity"))
[(string) (template_string)] @string
(escape_sequence) @escape
(regex) @string
(regex_flags) @keyword
[(comment) (html_comment)] @comment
(hash_bang_line) @comment
(template_substitution) @plain
(template_substitution ["${" "}"] @punctuation)
(decorator "@" @annotation)
(decorator (identifier) @annotation)
(decorator (call_expression function: (identifier) @annotation))
(decorator (member_expression property: (property_identifier) @annotation))
(decorator (call_expression function: (member_expression property: (property_identifier) @annotation)))
[
  "as" "async" "await" "break" "case" "catch" "class" "const" "continue" "debugger" "default" "delete" "do" "else"
  "export" "extends" "finally" "for" "from" "function" "get" "if" "import" "in" "instanceof" "let" "new" "of"
  "return" "set" "static" "switch" "target" "throw" "try" "typeof" "var" "void" "while" "with" "yield"
] @keyword
(import) @keyword
(meta_property) @keyword
[
  "=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>=" ">>>=" "&&=" "||=" "??="
  "+" "-" "*" "/" "%" "**" "++" "--" "==" "===" "!=" "!==" "<" ">" "<=" ">=" "&&" "||" "!" "??"
  "&" "|" "^" "~" "<<" ">>" ">>>" "=>" "..." "?" "." (optional_chain)
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
(jsx_opening_element name: (_) @tag)
(jsx_closing_element name: (_) @tag)
(jsx_self_closing_element name: (_) @tag)
(jsx_namespace_name (identifier) @tag)
(jsx_opening_element name: (member_expression [(identifier) (property_identifier)] @type))
(jsx_closing_element name: (member_expression [(identifier) (property_identifier)] @type))
(jsx_self_closing_element name: (member_expression [(identifier) (property_identifier)] @type))
((jsx_opening_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
((jsx_closing_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
((jsx_self_closing_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
(jsx_opening_element ["<" ">"] @punctuation)
(jsx_closing_element ["</" ">"] @punctuation)
(jsx_self_closing_element ["<" "/>"] @punctuation)
(jsx_attribute (property_identifier) @attribute)
(jsx_attribute (jsx_namespace_name (identifier) @attribute))
(jsx_text) @plain
(html_character_reference) @escape
(formal_parameters (identifier) @parameter)
(formal_parameters (assignment_pattern left: (identifier) @parameter))
(formal_parameters (rest_pattern (identifier) @parameter))
(formal_parameters (object_pattern (shorthand_property_identifier_pattern) @parameter))
(formal_parameters (object_pattern (object_assignment_pattern left: (shorthand_property_identifier_pattern) @parameter)))
(formal_parameters (object_pattern (rest_pattern (identifier) @parameter)))
(formal_parameters (object_pattern (pair_pattern value: (identifier) @parameter)))
(formal_parameters (array_pattern (identifier) @parameter))
["using" "meta"] @keyword)scm",
     R"scm(((call_expression
  function: (identifier) @injection.language
  arguments: (template_string) @injection.content)
  (#any-of? @injection.language "css" "html" "sql" "json" "markdown" "md")
  (#set! injection.only "string_fragment"))
((call_expression
  function: [
    (member_expression object: (identifier) @_name)
    (call_expression function: (identifier) @_name)
    (identifier) @_name
  ]
  arguments: (template_string) @injection.content)
  (#any-of? @_name "styled" "keyframes" "createGlobalStyle")
  (#set! injection.language "scss")
  (#set! injection.only "string_fragment"))
((comment) @injection.language
  .
  [(string) (template_string)] @injection.content
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_fragment"))
((regex_pattern) @injection.content
  (#set! injection.language "javascript-regex")
  (#set! injection.keeps-styles)))scm",
     R"scm([
  (statement_block) (class_body) (switch_body) (object) (array) (object_pattern) (array_pattern) (arguments)
  (formal_parameters) (named_imports) (export_clause) (template_string) (comment)
  (jsx_element) (jsx_opening_element) (jsx_self_closing_element)
] @fold)scm"},
    {"less",
     tree_sitter_less,
     R"scm((comment) @comment
["~" ">" "+" "-" "*" "/" "=" "<" "<=" ">" ">=" "^=" "|=" "~=" "$=" "*=" "|"] @operator
["," ":" "::" ";" "." "{" "}" "(" ")" "[" "]"] @punctuation
(id_selector "#" @punctuation)
[(tag_name) (nesting_selector) (universal_selector)] @tag
[(class_name) (id_name)] @type
(pseudo_class_selector (class_name) @attribute)
(pseudo_element_selector "::" . (tag_name) @attribute)
(attribute_name) @attribute
(namespace_name) @namespace
["@media" "@import" "@charset" "@namespace" "@supports" (at_keyword)] @keyword
["and" "or" "not" "only"] @keyword
(keyframes_name) @constant
(keyword_query) @constant
((keyword_query) @variable
  (#match? @variable "^--"))
(feature_name) @property
(selector_query "selector" @function)
(property_name) @property
((property_name) @variable
  (#match? @variable "^--"))
(important) @keyword
(plain_value) @constant
((plain_value) @variable
  (#match? @variable "^--"))
(attribute_selector (plain_value) @string)
(function_name) @function
((call_expression
  (function_name) @_name
  (arguments (plain_value) @string))
  (#any-of? @_name "url" "url("))
(string_value) @string
[(integer_value) (float_value) (color_value)] @number
(color_value "#" @number)
((plain_value) @number
  (#match? @number "^[-+]?[0-9]*n([-+][0-9]+)?$"))
((pseudo_class_selector
  (arguments (tag_name) @constant))
  (#any-of? @constant "even" "odd"))
((plain_value) @number
  (#match? @number "^([a-z]+/[0-9.]|[Uu]\\+)"))
[(variable) (interpolated_variable) (expand_variable) (property_variable)] @variable
(interpolated_variable ["@{" "${" "}"] @punctuation)
(interpolated_variable (variable_name) @variable)
(suffix) @type
(mixin_def name: (class_selector (class_name) @function))
(mixin_def name: (id_selector (id_name) @namespace))
(mixin name: (class_selector (class_name) @function))
(mixin name: (id_selector (id_name) @function))
(mixin name: (variable) @function)
(mixin namespace: (class_selector (class_name) @namespace))
(mixin namespace: (id_selector (id_name) @namespace))
(mixin_value name: (class_selector (class_name) @function))
(mixin_value name: (id_selector (id_name) @function))
(mixin_value namespace: (class_selector (class_name) @namespace))
(mixin_value namespace: (id_selector (id_name) @namespace))
(params (variable) @parameter)
(keyword_param var: (variable) @parameter)
(variadic_param (variable) @parameter)
(keyword_argument var: (variable) @parameter)
["@plugin" "when" "from" "to" "true" "false" ":extend("] @keyword
(keyword) @keyword
(import_option) @constant
(extend_statement (descendant_selector descendant: (tag_name) @keyword)
  (#eq? @keyword "all"))
["%" "..." "=<" "./" "+_"] @operator
(escaped_value "~" @string)
(javascript_value) @string
(permissive_value) @plain
((pseudo_class_selector name: (class_name) @keyword)
  (#eq? @keyword "extend"))
((pseudo_class_selector
  name: (class_name) @_name
  args: (arguments (descendant_selector descendant: (tag_name) @keyword)))
  (#eq? @_name "extend")
  (#eq? @keyword "all")))scm",
     "",
     R"scm([(block) (arguments) (params) (comment)] @fold)scm"},
    {"lua",
     tree_sitter_lua,
     R"scm((identifier) @variable
"global" @variable
(dot_index_expression field: (identifier) @property)
(field name: (identifier) @property)
(field "[" . name: (identifier) @variable)
((identifier) @constant
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))
(function_call name: [
  (identifier) @function
  (dot_index_expression field: (identifier) @function)
  (method_index_expression method: (identifier) @function)
])
(function_declaration name: [
  (identifier) @function
  (dot_index_expression field: (identifier) @function)
  (method_index_expression method: (identifier) @function)
])
(assignment_statement
  (variable_list . name: [
    (identifier) @function
    (dot_index_expression field: (identifier) @function)
  ] .)
  (expression_list . value: (function_definition) .))
(field name: (identifier) @function value: (function_definition))
(parameters name: (identifier) @parameter)
((identifier) @keyword
  (#eq? @keyword "self"))
(label_statement (identifier) @namespace)
(goto_statement (identifier) @namespace)
(attribute (identifier) @annotation)
[(nil) (true) (false)] @keyword
(number) @number
(string) @string
(escape_sequence) @escape
[(comment) (hash_bang_line)] @comment
(binary_expression operator: _ @operator)
(unary_expression operator: _ @operator)
(compound_assignment_statement operator: _ @operator)
["=" "." "?." "->" (vararg_expression)] @operator
(method_index_expression ":" @operator)
(ternary_expression ["?" ":"] @operator)
["," ";" "::" "(" ")" "[" "]" "{" "}"] @punctuation
(attribute ["<" ">"] @punctuation)
(parameters ["|" "||"] @punctuation)
(implicit_variable_declaration "*" @operator)
[
  "and" "do" "else" "elseif" "end" "for" "function" "goto" "if" "in" "local" "not" "or" "repeat" "return" "then"
  "until" "while" (break_statement) (continue_statement)
] @keyword
(function_declaration ["const" "global"] @keyword)
(variable_declaration ["const" "global"] @keyword)
(implicit_variable_declaration "global" @keyword))scm",
     R"scm(((function_call
  name: [
    (identifier) @_name
    (dot_index_expression field: (identifier) @_name)
  ]
  arguments: (arguments (string) @injection.content))
  (#eq? @_name "cdef")
  (#set! injection.language "c")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (variable_declaration (assignment_statement (expression_list . (string) @injection.content)))
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (assignment_statement (expression_list . (string) @injection.content))
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (block . (variable_declaration (assignment_statement (expression_list . (string) @injection.content))))
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (string) @injection.content
  (#match? @injection.language "language=")
  (#set! injection.only "string_content")))scm",
     R"scm((if_statement !alternative) @fold
(if_statement consequence: (block) @fold.body alternative: (_))
(elseif_statement consequence: (block) @fold.body)
(else_statement body: (block) @fold.body)
[
  (function_declaration) (function_definition) (for_statement) (while_statement) (repeat_statement) (do_statement)
  (table_constructor) (arguments) (parameters) (parenthesized_expression) (string) (comment)
] @fold)scm"},
    {"markdown",
     tree_sitter_markdown,
     R"scm([(atx_heading) (setext_heading)] @heading
(plus_metadata) @punctuation
[(fenced_code_block) (indented_code_block)] @code
(info_string) @annotation
(link_label) @namespace
(link_destination) @link
(link_title) @string
(link_reference_definition ":" @punctuation)
(link_label ["[" "]"] @punctuation)
[(backslash_escape) (entity_reference) (numeric_character_reference)] @escape
[
  (atx_h1_marker) (atx_h2_marker) (atx_h3_marker) (atx_h4_marker) (atx_h5_marker) (atx_h6_marker)
  (setext_h1_underline) (setext_h2_underline)
  (list_marker_minus) (list_marker_plus) (list_marker_star) (list_marker_dot) (list_marker_parenthesis)
  (task_list_marker_checked) (task_list_marker_unchecked)
  (block_quote_marker) (thematic_break) (fenced_code_block_delimiter) (pipe_table_delimiter_row)
] @punctuation
(pipe_table_header "|" @punctuation)
(pipe_table_row "|" @punctuation)
((block_continuation) @punctuation
  (#match? @punctuation ">")))scm",
     R"scm(([(inline) (pipe_table_cell)] @injection.content
  (#set! injection.language "markdown-inline")
  (#set! injection.keeps-styles))
(fenced_code_block
  (info_string (language) @injection.language)
  (code_fence_content) @injection.content)
((html_block) @injection.content
  (#set! injection.language "html"))
((minus_metadata) @injection.content
  (#set! injection.language "yaml"))
((plus_metadata) @injection.content
  (#set! injection.language "toml")
  (#set! injection.keeps-styles)))scm",
     R"scm((section . [(atx_heading) (setext_heading)]) @fold.all
[(fenced_code_block) (minus_metadata) (plus_metadata)] @fold)scm"},
    {"markdown-inline",
     tree_sitter_markdown_inline,
     R"scm((emphasis) @emphasis
(strong_emphasis) @strong
(code_span) @code
(emphasis_delimiter) @punctuation
(strikethrough (emphasis_delimiter) @punctuation)
(link_label) @namespace
(link_destination) @link
(link_title) @string
[(uri_autolink) (email_autolink)] @link
(inline_link ["[" "]" "(" ")"] @punctuation)
(image ["!" "[" "]" "(" ")"] @punctuation)
(full_reference_link ["[" "]"] @punctuation)
(collapsed_reference_link ["[" "]"] @punctuation)
(shortcut_link ["[" "]"] @punctuation)
(link_label ["[" "]"] @punctuation)
[(backslash_escape) (hard_line_break) (entity_reference) (numeric_character_reference)] @escape)scm",
     R"scm(((html_tag) @injection.content
  (#set! injection.language "html")
  (#set! injection.combined)))scm",
     ""},
    {"objective-c",
     tree_sitter_objc,
     R"scm((identifier) @variable
(field_identifier) @property
(statement_identifier) @namespace
((identifier) @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))
(type_identifier) @type
(primitive_type) @keyword
(enumerator name: (identifier) @constant)
(function_declarator declarator: (identifier) @function)
(call_expression function: (identifier) @function)
(call_expression function: (field_expression field: (field_identifier) @function))
((call_expression function: (identifier) @keyword)
  (#any-of? @keyword "_Static_assert" "static_assert"))
(parameter_declaration declarator: (identifier) @parameter)
(parameter_declaration declarator: (pointer_declarator declarator: (identifier) @parameter))
(parameter_declaration
  declarator: (pointer_declarator declarator: (pointer_declarator declarator: (identifier) @parameter)))
(parameter_declaration declarator: (array_declarator declarator: (identifier) @parameter))
(parameter_declaration
  declarator: (pointer_declarator declarator: (array_declarator declarator: (identifier) @parameter)))
(parameter_declaration
  declarator: (function_declarator
    declarator: (parenthesized_declarator (pointer_declarator declarator: (identifier) @parameter))))
[
  "#include" "#define" "#if" "#ifdef" "#ifndef" "#elif" "#elifdef" "#elifndef" "#else" "#endif" "defined"
  (preproc_directive)
] @annotation
(preproc_call argument: (preproc_arg) @annotation)
(preproc_def name: (identifier) @function)
(preproc_function_def name: (identifier) @function)
(preproc_ifdef name: (identifier) @function)
(preproc_defined (identifier) @function)
((preproc_def name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_function_def name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_ifdef name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_defined (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
(preproc_params (identifier) @parameter)
(system_lib_string) @string
["__attribute__" "__attribute" "__declspec"] @annotation
(attribute name: (identifier) @annotation)
(attribute prefix: (identifier) @annotation)
(attribute_specifier (argument_list (identifier) @annotation))
(attribute_specifier (argument_list (call_expression function: (identifier) @annotation)))
(attribute_specifier (argument_list (call_expression arguments: (argument_list (identifier) @annotation))))
(ms_declspec_modifier (identifier) @annotation)
[
  "break" "case" "const" "continue" "default" "do" "else" "enum" "extern" "for" "goto" "if" "inline" "register"
  "restrict" "return" "sizeof" "static" "struct" "switch" "typedef" "union" "volatile" "while"
  "alignas" "alignof" "constexpr" "noreturn" "offsetof" "thread_local" "long" "short" "signed" "unsigned"
  "_Alignas" "_Alignof" "_Atomic" "_Generic" "_Nonnull" "_Noreturn" "_alignof" "__alignof" "__alignof__" "_unaligned"
  "asm" "__asm" "__asm__" "__based" "__cdecl" "__clrcall" "__extension__" "__fastcall" "__finally"
  "__forceinline" "__inline" "__inline__" "__restrict__" "__stdcall" "__thiscall" "__thread" "__try" "__unaligned"
  "__vectorcall" "__volatile__"
] @keyword
[(true) (false) (null)] @keyword
(number_literal) @number
[(string_literal) (char_literal)] @string
(escape_sequence) @escape
(comment) @comment
[
  "=" "+=" "-=" "*=" "/=" "%=" "&=" "|=" "^=" "<<=" ">>=" "+" "-" "*" "/" "%" "++" "--" "==" "!=" "<" ">" "<="
  ">=" "&&" "||" "!" "&" "|" "^" "~" "<<" ">>" "?" "." "->" "..." "::"
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
(class_declaration (identifier) @type)
(class_interface "@interface" . (identifier) @type)
(class_interface superclass: (identifier) @type)
(class_interface category: (identifier) @namespace)
(class_implementation "@implementation" . (identifier) @type)
(class_implementation superclass: (identifier) @type)
(class_implementation category: (identifier) @namespace)
(protocol_declaration "@protocol" . (identifier) @type)
(protocol_forward_declaration (identifier) @type)
(protocol_reference_list (identifier) @type)
(module_import path: (identifier) @namespace)
((type_identifier) @keyword
  (#eq? @keyword "instancetype"))
((field_expression argument: (identifier) @type)
  (#match? @type "^[A-Z]+[a-z]"))
((message_expression receiver: (identifier) @type)
  (#match? @type "^[A-Z]+[a-z]"))
(method_declaration (identifier) @function)
(method_definition (identifier) @function)
(method_parameter (identifier) @parameter)
(message_expression method: (identifier) @function)
(selector_expression) @function
((method_declaration (identifier) @annotation)
  (#match? @annotation "^[A-Z0-9]+_[A-Z0-9_]+$"))
(struct_declarator (identifier) @property)
(struct_declarator (pointer_declarator declarator: (identifier) @property))
(struct_declarator
  (function_declarator
    declarator: (parenthesized_declarator (block_pointer_declarator declarator: (identifier) @property))))
(property_implementation (identifier) @property)
(property_attribute (identifier) @keyword)
(property_attribute "=" . (identifier) @function)
(parameter_declaration
  declarator: (function_declarator
    declarator: (parenthesized_declarator (block_pointer_declarator declarator: (identifier) @parameter))))
(availability_attribute_specifier) @annotation
([(identifier) (type_identifier)] @annotation
  (#any-of? @annotation "IBOutlet" "IBAction" "IBInspectable" "IB_DESIGNABLE"))
((identifier) @keyword
  (#eq? @keyword "typedef"))
([(identifier) (type_identifier)] @annotation
  (#any-of? @annotation "NS_ASSUME_NONNULL_BEGIN" "NS_ASSUME_NONNULL_END"))
(preproc_undef name: (identifier) @constant)
["#import" "#undef"] @annotation
[
  "@autoreleasepool" "@available" "@catch" "@compatibility_alias" "@defs" "@dynamic" "@encode" "@end" "@finally"
  "@implementation" "@import" "@interface" "@optional" "@package" "@private" "@property" "@protected" "@protocol"
  "@public" "@required" "@selector" "@synchronized" "@synthesize" "@throw" "@try" "__builtin_available"
  "auto" "in" "typeof" "__typeof" "__typeof__" "va_arg" "__catch" "__const" "__real" "__imag" "_Complex" "__complex"
  "bycopy" "byref" "inout" "oneway" "out" "nullable" "nothrow" "__autoreleasing" "__block" "__bridge"
  "__bridge_retained" "__bridge_transfer" "__contravariant" "__covariant" "__kindof" "__nonnull" "__nullable"
  "_Null_unspecified" "_Nullable" "_Nullable_result" "__strong" "__unsafe_unretained" "__unused" "__weak"
  "BOOL" "IMP" "SEL" "Class" "id"
] @keyword
(class_declaration ["@" "class"] @keyword)
((identifier) @keyword
  (#any-of? @keyword "self" "super" "YES" "NO" "nil" "Nil"))
(platform) @constant
(available_expression (identifier) @constant)
(version) @number
(at_expression "@" @operator)
(at_expression "@" @number (number_literal))
(at_expression "@" @string (char_literal))
(at_expression "@" @keyword (identifier) @_name
  (#any-of? @_name "YES" "NO"))
(at_expression
  "@" @keyword
  (call_expression function: (identifier) @keyword @_name arguments: (argument_list (identifier) @type))
  (#eq? @_name "protocol"))
(array_literal "@" @punctuation)
(dictionary_literal "@" @punctuation)
"^" @operator
(parameterized_arguments ["<" ">"] @punctuation)
(protocol_reference_list ["<" ">"] @punctuation))scm",
     R"scm((preproc_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "objc")
  (#set! injection.include-children))
(preproc_function_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "objc")
  (#set! injection.include-children)))scm",
     R"scm([
  (compound_statement) (field_declaration_list) (enumerator_list) (initializer_list) (parameter_list)
  (argument_list) (comment) (preproc_if) (preproc_ifdef) (class_interface) (class_implementation)
  (protocol_declaration) (instance_variables) (array_literal) (dictionary_literal)
] @fold)scm"},
    {"php",
     tree_sitter_php,
     R"scm((name) @constant
(namespace_name (name) @namespace)
(relative_name "namespace" @keyword)
(variable_name "$" @variable (name) @variable)
((variable_name "$" @keyword (name) @keyword) @_variable
  (#eq? @_variable "$this"))
(relative_scope) @keyword
(namespace_use_clause (name) @type)
(namespace_use_clause (qualified_name (name) @type))
(namespace_use_clause alias: (name) @type)
(namespace_use_group (namespace_use_clause (name) @type))
(namespace_use_clause type: "function" (qualified_name (name) @function))
(namespace_use_clause type: "function" (name) @function)
(namespace_use_clause type: "const" (qualified_name (name) @constant))
(namespace_use_clause type: "const" (name) @constant)
(class_declaration name: (name) @type)
(interface_declaration name: (name) @type)
(trait_declaration name: (name) @type)
(enum_declaration name: (name) @type)
(base_clause [(name) @type (qualified_name (name) @type)])
(class_interface_clause [(name) @type (qualified_name (name) @type)])
(use_declaration [(name) @type (qualified_name (name) @type)])
(named_type [(name) @type (qualified_name (name) @type) (relative_name (name) @type)])
((named_type (name) @keyword)
  (#any-of? @keyword "self" "static" "parent"))
(primitive_type) @keyword
(cast_type) @keyword
(object_creation_expression [(name) @type (qualified_name (name) @type) (relative_name (name) @type)])
(scoped_call_expression scope: [(name) @type (qualified_name (name) @type) (relative_name (name) @type)])
(scoped_property_access_expression scope: [(name) @type (qualified_name (name) @type)])
(class_constant_access_expression . [(name) @type (qualified_name (name) @type)])
(binary_expression operator: "instanceof" right: [(name) @type (qualified_name (name) @type)])
(function_definition name: (name) @function)
(method_declaration name: (name) @function)
(function_call_expression
  function: [(name) @function (qualified_name (name) @function) (relative_name (name) @function)])
(scoped_call_expression name: (name) @function)
(member_call_expression name: (name) @function)
(nullsafe_member_call_expression name: (name) @function)
(property_element name: (variable_name "$" @property (name) @property))
(property_promotion_parameter name: (variable_name "$" @property (name) @property))
(member_access_expression name: (name) @property)
(nullsafe_member_access_expression name: (name) @property)
(scoped_property_access_expression name: (variable_name "$" @property (name) @property))
(simple_parameter name: (variable_name "$" @parameter (name) @parameter))
(variadic_parameter name: (variable_name "$" @parameter (name) @parameter))
(argument name: (name) @parameter)
(attribute_group ["#[" "]"] @annotation)
(attribute [(name) @annotation (qualified_name (name) @annotation)])
[
  "and" "as" "break" "case" "catch" "class" "clone" "const" "continue" "declare" "default" "do" "echo" "else"
  "elseif" "enddeclare" "endfor" "endforeach" "endif" "endswitch" "endwhile" "enum" "exit" "extends" "finally"
  "fn" "for" "foreach" "function" "global" "goto" "if" "implements" "include" "include_once" "instanceof"
  "insteadof" "interface" "match" "namespace" "new" "or" "print" "require" "require_once" "return" "switch"
  "throw" "trait" "try" "unset" "use" "while" "xor" "yield" "yield from"
  (abstract_modifier) (final_modifier) (readonly_modifier) (static_modifier) (visibility_modifier) (var_modifier)
] @keyword
(function_static_declaration "static" @keyword)
(array_creation_expression "array" @keyword)
(list_literal "list" @keyword)
[(boolean) (null)] @keyword
[(integer) (float)] @number
[(string) (encapsed_string) (heredoc) (nowdoc) (shell_command_expression)] @string
(escape_sequence) @escape
[(heredoc_start) (heredoc_end)] @keyword
"<<<" @operator
(comment) @comment
(encapsed_string (_ [(name) (variable_name)]) @plain
  (#not-match? @plain "^\\\\"))
(encapsed_string [(member_access_expression) (subscript_expression)] @plain)
(heredoc_body [(member_access_expression) (subscript_expression)] @plain)
(encapsed_string ["{" "}"] @punctuation)
(heredoc_body ["{" "}"] @punctuation)
[
  "=" "+=" "-=" "*=" "/=" "%=" "**=" ".=" "??=" "&=" "|=" "^=" "<<=" ">>="
  "+" "-" "*" "/" "%" "**" "." "==" "===" "!=" "!==" "<>" "<" ">" "<=" ">=" "<=>" "&&" "||" "!" "??" "?"
  "&" "|" "^" "~" "<<" ">>" "++" "--" "->" "?->" "=>" "::" "..." "@" "|>"
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}" "\\"] @punctuation
(encapsed_string ["\""] @string)
[(php_tag) (php_end_tag)] @tag)scm",
     R"scm(((text) @injection.content
  (#set! injection.language "html")
  (#set! injection.combined))
(heredoc
  identifier: (heredoc_start) @injection.language
  value: (heredoc_body) @injection.content
  (#set! injection.only "string_content"))
(nowdoc
  identifier: (heredoc_start) @injection.language
  value: (nowdoc_body) @injection.content
  (#set! injection.include-children))
((comment) @injection.language
  .
  [(string) (encapsed_string)] @injection.content
  (#match? @injection.language "@lang |language=")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (expression_statement
    (assignment_expression
      right: [(string) (encapsed_string)] @injection.content))
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (return_statement [(string) (encapsed_string)] @injection.content)
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (argument [(string) (encapsed_string)] @injection.content)
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_content")))scm",
     R"scm([
  (compound_statement) (declaration_list) (enum_declaration_list) (array_creation_expression) (arguments)
  (formal_parameters) (match_block) (switch_block) (colon_block) (comment) (heredoc) (nowdoc) (namespace_use_group)
] @fold)scm"},
    {"postcss",
     tree_sitter_scss,
     R"scm((comment) @comment
["~" ">" "+" "-" "*" "/" "=" "<" "<=" ">" ">=" "^=" "|=" "~=" "$=" "*=" "|"] @operator
["," ":" "::" ";" "." "{" "}" "(" ")" "[" "]"] @punctuation
(id_selector "#" @punctuation)
[(tag_name) (nesting_selector) (universal_selector)] @tag
[(class_name) (id_name)] @type
(pseudo_class_selector (class_name) @attribute)
(pseudo_element_selector "::" . (tag_name) @attribute)
(attribute_name) @attribute
(namespace_name) @namespace
["@media" "@import" "@charset" "@namespace" "@supports" (at_keyword)] @keyword
["and" "or" "not" "only"] @keyword
(keyframes_name) @constant
(keyword_query) @constant
((keyword_query) @variable
  (#match? @variable "^--"))
(feature_name) @property
(selector_query "selector" @function)
(property_name) @property
((property_name) @variable
  (#match? @variable "^--"))
(important) @keyword
(plain_value) @constant
((plain_value) @variable
  (#match? @variable "^--"))
(attribute_selector (plain_value) @string)
(function_name) @function
((call_expression
  (function_name) @_name
  (arguments (plain_value) @string))
  (#any-of? @_name "url" "url("))
(string_value) @string
[(integer_value) (float_value) (color_value)] @number
(color_value "#" @number)
((plain_value) @number
  (#match? @number "^[-+]?[0-9]*n([-+][0-9]+)?$"))
((pseudo_class_selector
  (arguments (tag_name) @constant))
  (#any-of? @constant "even" "odd"))
((plain_value) @number
  (#match? @number "^([a-z]+/[0-9.]|[Uu]\\+)"))
(js_comment) @comment
"@keyframes" @keyword
[(from) (to)] @keyword
(attribute_flag) @keyword
(variable) @variable
((property_name) @variable
  (#match? @variable "^([A-Za-z_]+\\.)?\\$"))
(module) @namespace
(as_clause [(identifier) (plain_value)] @namespace)
(visibility_parameters (identifier) @function)
(map_value key: (plain_value) @property)
[(default) (global) (optional)] @keyword
(suffixed_selector) @type
(mixin_statement name: (identifier) @function)
(function_statement name: (identifier) @function)
(include_statement (identifier) @function)
(parameter (variable) @parameter)
(argument name: (variable) @parameter)
((plain_value) @keyword
  (#any-of? @keyword "true" "false" "null"))
[
  "@at-root" "@debug" "@each" "@else" "@error" "@extend" "@for" "@forward" "@function" "@if" "@include" "@mixin"
  "@return" "@use" "@warn" "@while" "@content" "as" "from" "hide" "if" "in" "show" "through" "to" "using" "with"
] @keyword
["==" "!=" "%" "..."] @operator
(interpolation ["#{" "}"] @punctuation)
(placeholder ["%" (identifier)] @type))scm",
     "",
     R"scm([(block) (keyframe_block_list) (comment)] @fold)scm"},
    {"python",
     tree_sitter_python,
     R"scm((identifier) @variable
(attribute attribute: (identifier) @property)
(call function: (identifier) @function)
(call function: (attribute attribute: (identifier) @function))
(type (identifier) @type)
((identifier) @type
  (#match? @type "^_*[A-Z]"))
((identifier) @constant
  (#match? @constant "^_*[A-Z][A-Z0-9_]+$"))
((identifier) @keyword
  (#any-of? @keyword
    "bool" "bytearray" "bytes" "complex" "dict" "float" "frozenset" "int" "list" "object" "set" "str" "tuple"))
((call function: (identifier) @keyword)
  (#eq? @keyword "type"))
(import_statement name: (dotted_name (identifier) @namespace))
(import_statement name: (aliased_import name: (dotted_name (identifier) @namespace) alias: (identifier) @namespace))
(import_from_statement module_name: (dotted_name (identifier) @namespace))
(relative_import (dotted_name (identifier) @namespace))
(future_import_statement "__future__" @namespace)
(class_definition
  body: (block (expression_statement (assignment left: (identifier) @property)))
  (#not-match? @property "^_*[A-Z][A-Z0-9_]+$"))
(class_definition name: (identifier) @type)
(function_definition name: (identifier) @function)
(type_alias_statement left: (type (identifier) @type))
(parameters (identifier) @parameter)
(parameters [(list_splat_pattern (identifier) @parameter) (dictionary_splat_pattern (identifier) @parameter)])
(lambda_parameters (identifier) @parameter)
(lambda_parameters [(list_splat_pattern (identifier) @parameter) (dictionary_splat_pattern (identifier) @parameter)])
(typed_parameter . (identifier) @parameter)
(typed_parameter [(list_splat_pattern (identifier) @parameter) (dictionary_splat_pattern (identifier) @parameter)])
(default_parameter name: (identifier) @parameter)
(typed_default_parameter name: (identifier) @parameter)
(keyword_argument name: (identifier) @parameter)
(keyword_pattern . (identifier) @parameter)
((identifier) @keyword
  (#any-of? @keyword "self" "cls" "NotImplemented" "Ellipsis"))
(decorator "@" @annotation)
(decorator (identifier) @annotation)
(decorator (attribute object: (identifier) @annotation attribute: (identifier) @annotation))
(decorator (call function: (identifier) @annotation))
(decorator (call function: (attribute object: (identifier) @annotation attribute: (identifier) @annotation)))
[(true) (false) (none) (ellipsis)] @keyword
[(integer) (float)] @number
(string) @string
[(escape_sequence) (escape_interpolation)] @escape
(comment) @comment
(module (expression_statement (string) @comment))
(block (expression_statement (string) @comment))
(interpolation) @plain
(interpolation ["{" "}"] @punctuation)
(interpolation "=" @operator)
(type_conversion) @operator
(format_specifier) @string
(format_specifier (format_expression) @plain)
(format_expression ["{" "}"] @punctuation)
[
  "and" "as" "assert" "async" "await" "break" "case" "class" "continue" "def" "del" "elif" "else" "except" "exec"
  "finally" "for" "from" "global" "if" "import" "in" "is" "lambda" "match" "nonlocal" "not" "or" "pass" "print" "raise"
  "return" "try" "type" "while" "with" "yield" "is not" "not in"
] @keyword
((identifier) @keyword
  (#eq? @keyword "_"))
(case_pattern "_" @keyword)
[
  "!=" "%" "%=" "&" "&=" "*" "**" "**=" "*=" "+" "+=" "-" "-=" "->" "." "/" "//" "//=" "/=" ":=" "<" "<<" "<<=" "<=" "<>"
  "=" "==" ">" ">=" ">>" ">>=" "@" "@=" "^" "^=" "|" "|=" "~"
] @operator
(decorator "@" @annotation)
(except_clause "*" @keyword)
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
(interpolation "=" @operator))scm",
     R"scm(((comment) @injection.language
  .
  (assignment right: (string) @injection.content)
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (expression_statement (assignment right: (string) @injection.content))
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (string) @injection.content
  (#match? @injection.language "language=")
  (#set! injection.only "string_content")))scm",
     R"scm((_ (block) @fold.body)
[
  (argument_list) (parameters) (list) (dictionary) (set) (tuple) (list_comprehension) (dictionary_comprehension)
  (set_comprehension) (generator_expression) (parenthesized_expression) (string)
] @fold)scm"},
    {"qml",
     tree_sitter_qmljs,
     R"scm((identifier) @variable
[(property_identifier) (private_property_identifier)] @property
[(shorthand_property_identifier) (shorthand_property_identifier_pattern)] @variable
(statement_identifier) @namespace
((identifier) @type
  (#match? @type "^[A-Z]"))
([(identifier) (shorthand_property_identifier) (shorthand_property_identifier_pattern)] @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))
(function_expression name: (identifier) @function)
(function_declaration name: (identifier) @function)
(generator_function name: (identifier) @function)
(generator_function_declaration name: (identifier) @function)
(method_definition name: [(property_identifier) (private_property_identifier)] @function)
((method_definition name: (property_identifier) @keyword)
  (#eq? @keyword "constructor"))
(pair
  key: (property_identifier) @function
  value: [(function_expression) (arrow_function)])
(variable_declarator
  name: (identifier) @function
  value: [(function_expression) (arrow_function)])
(assignment_expression
  left: [(identifier) @function (member_expression property: (property_identifier) @function)]
  right: [(function_expression) (arrow_function)])
(call_expression function: (identifier) @function)
(call_expression function: (member_expression property: [(property_identifier) (private_property_identifier)] @function))
(new_expression constructor: (identifier) @type)
(new_expression constructor: (member_expression property: (property_identifier) @type))
(arrow_function parameter: (identifier) @parameter)
(catch_clause parameter: (identifier) @parameter)
[(this) (super)] @keyword
[(true) (false) (null) (undefined)] @keyword
(number) @number
((identifier) @number
  (#any-of? @number "NaN" "Infinity"))
[(string) (template_string)] @string
(escape_sequence) @escape
(regex) @string
(regex_flags) @keyword
[(comment) (html_comment)] @comment
(hash_bang_line) @comment
(template_substitution) @plain
(template_substitution ["${" "}"] @punctuation)
(decorator "@" @annotation)
(decorator (identifier) @annotation)
(decorator (call_expression function: (identifier) @annotation))
(decorator (member_expression property: (property_identifier) @annotation))
(decorator (call_expression function: (member_expression property: (property_identifier) @annotation)))
[
  "as" "async" "await" "break" "case" "catch" "class" "const" "continue" "debugger" "default" "delete" "do" "else"
  "export" "extends" "finally" "for" "from" "function" "get" "if" "import" "in" "instanceof" "let" "new" "of"
  "return" "set" "static" "switch" "target" "throw" "try" "typeof" "var" "void" "while" "with" "yield"
] @keyword
(import) @keyword
(meta_property) @keyword
[
  "=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>=" ">>>=" "&&=" "||=" "??="
  "+" "-" "*" "/" "%" "**" "++" "--" "==" "===" "!=" "!==" "<" ">" "<=" ">=" "&&" "||" "!" "??"
  "&" "|" "^" "~" "<<" ">>" ">>>" "=>" "..." "?" "." (optional_chain)
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
(type_identifier) @type
(predefined_type) @keyword
(nested_type_identifier module: (identifier) @namespace)
(required_parameter pattern: (identifier) @parameter)
(optional_parameter pattern: (identifier) @parameter)
(ui_object_definition type_name: (identifier) @type)
(ui_object_definition type_name: (nested_identifier (identifier) @type))
(ui_object_definition type_name: (nested_identifier object: (_) @namespace))
((ui_object_definition type_name: (identifier) @property)
  (#match? @property "^[a-z]"))
(ui_object_definition_binding type_name: (identifier) @type)
(ui_inline_component name: (identifier) @type)
(enum_declaration name: (identifier) @type)
(enum_body name: (identifier) @constant)
(enum_assignment name: (identifier) @constant)
(ui_binding name: (identifier) @property)
(ui_binding name: (nested_identifier (identifier) @property))
(ui_binding name: (nested_identifier (nested_identifier (identifier) @property)))
(ui_object_definition_binding name: (identifier) @property)
(ui_object_definition_binding name: (nested_identifier (identifier) @property))
((ui_binding name: (nested_identifier . (identifier) @type))
  (#match? @type "^[A-Z]"))
(ui_property name: (identifier) @property)
(ui_required name: (identifier) @property)
(ui_signal name: (identifier) @function)
(ui_signal_parameter name: (identifier) @parameter)
((type_identifier) @keyword
  (#any-of? @keyword "alias" "bool" "double" "int" "list" "real" "string" "url" "var" "variant"))
((member_expression object: (identifier) @_object property: (property_identifier) @constant)
  (#match? @_object "^[A-Z]")
  (#match? @constant "^[A-Z]"))
(ui_import source: (identifier) @namespace)
(ui_import source: (nested_identifier (identifier) @namespace))
(ui_import source: (nested_identifier (nested_identifier (identifier) @namespace)))
(ui_import alias: (identifier) @namespace)
(ui_version_specifier (number) @number)
(ui_pragma name: (identifier) @annotation)
(ui_pragma value: (identifier) @constant)
(ui_annotation "@" @annotation)
(ui_annotation type_name: (identifier) @annotation)
[
  "component" "default" "enum" "final" "on" "override" "pragma" "property" "readonly" "required" "signal" "virtual"
] @keyword
(ui_list_property_type ["<" ">"] @punctuation))scm",
     R"scm(((call_expression
  function: (identifier) @injection.language
  arguments: (template_string) @injection.content)
  (#any-of? @injection.language "css" "html" "sql" "json" "markdown" "md")
  (#set! injection.only "string_fragment"))
((call_expression
  function: [
    (member_expression object: (identifier) @_name)
    (call_expression function: (identifier) @_name)
    (identifier) @_name
  ]
  arguments: (template_string) @injection.content)
  (#any-of? @_name "styled" "keyframes" "createGlobalStyle")
  (#set! injection.language "scss")
  (#set! injection.only "string_fragment"))
((comment) @injection.language
  .
  [(string) (template_string)] @injection.content
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_fragment"))
((regex_pattern) @injection.content
  (#set! injection.language "javascript-regex")
  (#set! injection.keeps-styles)))scm",
     R"scm([
  (ui_object_initializer) (ui_object_array) (statement_block) (switch_body) (object) (array) (enum_body) (arguments)
  (formal_parameters) (template_string) (comment)
] @fold)scm"},
    {"scss",
     tree_sitter_scss,
     R"scm((comment) @comment
["~" ">" "+" "-" "*" "/" "=" "<" "<=" ">" ">=" "^=" "|=" "~=" "$=" "*=" "|"] @operator
["," ":" "::" ";" "." "{" "}" "(" ")" "[" "]"] @punctuation
(id_selector "#" @punctuation)
[(tag_name) (nesting_selector) (universal_selector)] @tag
[(class_name) (id_name)] @type
(pseudo_class_selector (class_name) @attribute)
(pseudo_element_selector "::" . (tag_name) @attribute)
(attribute_name) @attribute
(namespace_name) @namespace
["@media" "@import" "@charset" "@namespace" "@supports" (at_keyword)] @keyword
["and" "or" "not" "only"] @keyword
(keyframes_name) @constant
(keyword_query) @constant
((keyword_query) @variable
  (#match? @variable "^--"))
(feature_name) @property
(selector_query "selector" @function)
(property_name) @property
((property_name) @variable
  (#match? @variable "^--"))
(important) @keyword
(plain_value) @constant
((plain_value) @variable
  (#match? @variable "^--"))
(attribute_selector (plain_value) @string)
(function_name) @function
((call_expression
  (function_name) @_name
  (arguments (plain_value) @string))
  (#any-of? @_name "url" "url("))
(string_value) @string
[(integer_value) (float_value) (color_value)] @number
(color_value "#" @number)
((plain_value) @number
  (#match? @number "^[-+]?[0-9]*n([-+][0-9]+)?$"))
((pseudo_class_selector
  (arguments (tag_name) @constant))
  (#any-of? @constant "even" "odd"))
((plain_value) @number
  (#match? @number "^([a-z]+/[0-9.]|[Uu]\\+)"))
(js_comment) @comment
"@keyframes" @keyword
[(from) (to)] @keyword
(attribute_flag) @keyword
(variable) @variable
((property_name) @variable
  (#match? @variable "^([A-Za-z_]+\\.)?\\$"))
(module) @namespace
(as_clause [(identifier) (plain_value)] @namespace)
(visibility_parameters (identifier) @function)
(map_value key: (plain_value) @property)
[(default) (global) (optional)] @keyword
(suffixed_selector) @type
(mixin_statement name: (identifier) @function)
(function_statement name: (identifier) @function)
(include_statement (identifier) @function)
(parameter (variable) @parameter)
(argument name: (variable) @parameter)
((plain_value) @keyword
  (#any-of? @keyword "true" "false" "null"))
[
  "@at-root" "@debug" "@each" "@else" "@error" "@extend" "@for" "@forward" "@function" "@if" "@include" "@mixin"
  "@return" "@use" "@warn" "@while" "@content" "as" "from" "hide" "if" "in" "show" "through" "to" "using" "with"
] @keyword
["==" "!=" "%" "..."] @operator
(interpolation ["#{" "}"] @punctuation)
(placeholder ["%" (identifier)] @type))scm",
     "",
     R"scm([(block) (keyframe_block_list) (list_value) (parameters) (comment)] @fold)scm"},
    {"sh",
     tree_sitter_bash,
     R"scm((string [(expansion) (command_substitution) (arithmetic_expansion)] @plain)
(heredoc_body [(expansion) (command_substitution)] @plain)
[(variable_name) (special_variable_name)] @variable
(simple_expansion) @variable
(function_definition name: (word) @function)
(command_name (word) @function)
((command_name (word) @keyword)
  (#any-of? @keyword "break" "continue" "exit" "return"))
["case" "do" "done" "elif" "else" "esac" "fi" "for" "function" "if" "in" "select" "then" "until" "while"] @keyword
["declare" "export" "local" "readonly" "typeset" "unset" "unsetenv"] @function
(number) @number
((variable_assignment value: (word) @number)
  (#match? @number "^-?[0-9]+\\.[0-9]*([eE][-+]?[0-9]+)?$"))
(file_descriptor) @number
[(string) (raw_string) (ansi_c_string) (translated_string)] @string
(comment) @comment
(heredoc_body) @string
[(heredoc_start) (heredoc_end)] @keyword
(binary_expression operator: "=~" right: (regex) @string)
(test_operator) @operator
[
  "=" "==" "=~" "!=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>="
  "+" "-" "*" "/" "%" "**" "++" "--" "<" ">" "<=" ">=" "&&" "||" "!" "&" "|" "|&" "^" "~" "?"
  "<<" ">>" "<<-" "<<<" "&>" "&>>" "<&" ">&" ">|" "<&-" ">&-"
  "#" "##" "%%" "//" "/#" "/%" ":-" ":=" ":+" ":?" ",," "^^" "@" "U" "u" "L" "Q" "E" "P" "A" "K" "a" "k"
] @operator
["," ";" ";;" ";&" ";;&" ":" "(" ")" "((" "))" "[" "]" "[[" "]]" "{" "}" "$(" "$((" "$[" "`" "$`" "<(" ">("] @punctuation
(expansion ["${" "}"] @punctuation)
(expansion operator: "," @operator)
(ternary_expression ":" @operator))scm",
     R"scm((heredoc_redirect
  (heredoc_start) @injection.language
  (heredoc_body [(heredoc_content) @injection.content _]*) @injection.content))scm",
     R"scm([
  (compound_statement) (subshell) (do_group) (if_statement) (case_statement) (case_item) (array)
  (command_substitution) (heredoc_redirect)
] @fold)scm"},
    {"sql",
     tree_sitter_sql,
     R"scm((object_reference name: (identifier) @type)
(object_reference schema: (identifier) @namespace)
(object_reference database: (identifier) @namespace)
(relation alias: (identifier) @variable)
(cte . (identifier) @type)
(cte argument: (identifier) @property)
(cross_join alias: (identifier) @variable)
(lateral_join alias: (identifier) @variable)
(lateral_cross_join alias: (identifier) @variable)
(pivot alias: (identifier) @variable)
(unpivot alias: (identifier) @variable)
(window_clause (identifier) @variable)
(window_function (identifier) @variable)
(field (object_reference name: (identifier) @variable))
(all_fields (object_reference name: (identifier) @variable))
(column_definition name: (identifier) @property)
(column name: (identifier) @property)
(field column: (identifier) @property)
(list (column (identifier) @property))
(constraint (keyword_references) (identifier) @property)
(column_definition (keyword_references) (identifier) @property)
(field name: (identifier) @property)
(path_expression key: (identifier) @property)
(term alias: (identifier) @property)
(rename_column old_name: (identifier) @property)
(rename_column new_name: (identifier) @property)
(alter_column name: (identifier) @property)
(drop_column name: (identifier) @property)
((field name: (identifier) @keyword)
  (#any-of-ignoring-case? @keyword "current_date" "current_time" "localtime" "localtimestamp"))
((field name: (identifier) @keyword)
  (#any-of-ignoring-case? @keyword "and" "or"))
((add_constraint (identifier) @keyword)
  (#any-of-ignoring-case? @keyword "foreign" "primary"))
(invocation (object_reference name: (identifier) @function))
(create_function (object_reference name: (identifier) @function))
(drop_function (object_reference name: (identifier) @function))
(keyword_cast) @function
(function_argument (identifier) @parameter)
(named_argument name: (identifier) @parameter)
(parameter) @parameter
(function_declaration (identifier) @variable)
(var_declaration (identifier) @variable)
(literal) @string
((literal) @number
  (#match? @number "^[-+]?([.]?[0-9]|0[xXoObB])"))
(literal (identifier) @keyword)
[(comment) (marginalia)] @comment
(interval) @string
[
  (keyword_action) (keyword_add) (keyword_admin) (keyword_after) (keyword_all) (keyword_alter) (keyword_always)
  (keyword_analyze) (keyword_and) (keyword_any) (keyword_array) (keyword_as) (keyword_asc) (keyword_atomic)
  (keyword_attribute) (keyword_authorization) (keyword_auto_increment) (keyword_avro) (keyword_before) (keyword_begin)
  (keyword_between) (keyword_bigint) (keyword_bigserial) (keyword_bin_pack) (keyword_binary) (keyword_bit)
  (keyword_boolean) (keyword_box2d) (keyword_box3d) (keyword_brin) (keyword_btree) (keyword_by) (keyword_bytea)
  (keyword_cache) (keyword_cached) (keyword_called) (keyword_cascade) (keyword_cascaded) (keyword_case)
  (keyword_change) (keyword_char) (keyword_character) (keyword_characteristics) (keyword_check) (keyword_collate)
  (keyword_column) (keyword_columns) (keyword_comment) (keyword_commit) (keyword_committed) (keyword_compression)
  (keyword_compute) (keyword_concurrently) (keyword_conflict) (keyword_connection) (keyword_constraint)
  (keyword_constraints) (keyword_copy) (keyword_cost) (keyword_create) (keyword_cross) (keyword_csv) (keyword_current)
  (keyword_current_role) (keyword_current_timestamp) (keyword_current_user) (keyword_cycle) (keyword_data)
  (keyword_database) (keyword_date) (keyword_datetime) (keyword_datetime2) (keyword_datetimeoffset) (keyword_decimal)
  (keyword_declare) (keyword_default) (keyword_deferrable) (keyword_deferred) (keyword_definer) (keyword_delayed)
  (keyword_delete) (keyword_delimited) (keyword_delimiter) (keyword_desc) (keyword_disable) (keyword_distinct)
  (keyword_do) (keyword_double) (keyword_drop) (keyword_duplicate) (keyword_each) (keyword_else) (keyword_enable)
  (keyword_encoding) (keyword_encrypted) (keyword_end) (keyword_engine) (keyword_enum) (keyword_escape)
  (keyword_escaped) (keyword_except) (keyword_exclude) (keyword_execute) (keyword_exists) (keyword_explain)
  (keyword_extended) (keyword_extension) (keyword_external) (keyword_false) (keyword_fields) (keyword_filter)
  (keyword_first) (keyword_float) (keyword_following) (keyword_follows) (keyword_for) (keyword_force)
  (keyword_force_not_null) (keyword_force_null) (keyword_force_quote) (keyword_foreign) (keyword_format)
  (keyword_freeze) (keyword_from) (keyword_full) (keyword_function) (keyword_generated) (keyword_geography)
  (keyword_geometry) (keyword_gin) (keyword_gist) (keyword_grant) (keyword_granted) (keyword_group) (keyword_groups)
  (keyword_hash) (keyword_having) (keyword_header) (keyword_high_priority) (keyword_if) (keyword_ignore)
  (keyword_image) (keyword_immediate) (keyword_immutable) (keyword_in) (keyword_include) (keyword_increment)
  (keyword_incremental) (keyword_index) (keyword_inet) (keyword_initially) (keyword_inner) (keyword_inout)
  (keyword_input) (keyword_inputformat) (keyword_insert) (keyword_instead) (keyword_int) (keyword_intersect)
  (keyword_interval) (keyword_into) (keyword_invoker) (keyword_is) (keyword_isolation) (keyword_join) (keyword_json)
  (keyword_jsonb) (keyword_jsonfile) (keyword_key) (keyword_language) (keyword_last) (keyword_lateral)
  (keyword_leakproof) (keyword_left) (keyword_level) (keyword_like) (keyword_limit) (keyword_lines) (keyword_local)
  (keyword_location) (keyword_logged) (keyword_low_priority) (keyword_main) (keyword_maintain) (keyword_match)
  (keyword_matched) (keyword_materialized) (keyword_maxvalue) (keyword_mediumint) (keyword_merge) (keyword_metadata)
  (keyword_minvalue) (keyword_modify) (keyword_money) (keyword_name) (keyword_names) (keyword_natural) (keyword_nchar)
  (keyword_new) (keyword_no) (keyword_none) (keyword_noscan) (keyword_not) (keyword_nothing) (keyword_nowait)
  (keyword_null) (keyword_nulls) (keyword_numeric) (keyword_nvarchar) (keyword_object_id) (keyword_of) (keyword_off)
  (keyword_offset) (keyword_oid) (keyword_oids) (keyword_old) (keyword_on) (keyword_only) (keyword_optimize)
  (keyword_option) (keyword_or) (keyword_orc) (keyword_order) (keyword_ordinality) (keyword_others) (keyword_out)
  (keyword_outer) (keyword_outputformat) (keyword_over) (keyword_overwrite) (keyword_owned) (keyword_owner)
  (keyword_parallel) (keyword_parquet) (keyword_partition) (keyword_partitioned) (keyword_password)
  (keyword_permissive) (keyword_pivot) (keyword_plain) (keyword_policy) (keyword_precedes) (keyword_preceding)
  (keyword_precision) (keyword_primary) (keyword_privileges) (keyword_procedure) (keyword_program) (keyword_public)
  (keyword_qualify) (keyword_quote) (keyword_range) (keyword_rcfile) (keyword_read) (keyword_real) (keyword_recursive)
  (keyword_references) (keyword_referencing) (keyword_refresh) (keyword_regclass) (keyword_regnamespace)
  (keyword_regproc) (keyword_regtype) (keyword_rename) (keyword_repeatable) (keyword_replace) (keyword_replication)
  (keyword_reset) (keyword_respect) (keyword_restart) (keyword_restrict) (keyword_restricted) (keyword_restrictive)
  (keyword_return) (keyword_returning) (keyword_returns) (keyword_revoke) (keyword_rewrite) (keyword_right)
  (keyword_rlike) (keyword_role) (keyword_rollback) (keyword_row) (keyword_rows) (keyword_safe) (keyword_schema)
  (keyword_security) (keyword_select) (keyword_separator) (keyword_sequence) (keyword_sequencefile) (keyword_serde)
  (keyword_serial) (keyword_serializable) (keyword_session) (keyword_session_user) (keyword_set) (keyword_setof)
  (keyword_show) (keyword_similar) (keyword_smalldatetime) (keyword_smallint) (keyword_smallmoney)
  (keyword_smallserial) (keyword_snapshot) (keyword_some) (keyword_sort) (keyword_spgist) (keyword_split)
  (keyword_stable) (keyword_start) (keyword_statement) (keyword_statistics) (keyword_stats) (keyword_stdin)
  (keyword_storage) (keyword_stored) (keyword_strict) (keyword_string) (keyword_support) (keyword_table)
  (keyword_tables) (keyword_tablespace) (keyword_tablets) (keyword_tblproperties) (keyword_temp) (keyword_temporary)
  (keyword_terminated) (keyword_text) (keyword_textfile) (keyword_then) (keyword_ties) (keyword_time)
  (keyword_timestamp) (keyword_timestamptz) (keyword_tinyint) (keyword_to) (keyword_transaction) (keyword_trigger)
  (keyword_true) (keyword_truncate) (keyword_type) (keyword_unbounded) (keyword_uncached) (keyword_uncommitted)
  (keyword_union) (keyword_unique) (keyword_unload) (keyword_unlogged) (keyword_unpivot) (keyword_unsafe)
  (keyword_unsigned) (keyword_until) (keyword_update) (keyword_use) (keyword_user) (keyword_using) (keyword_uuid)
  (keyword_vacuum) (keyword_valid) (keyword_value) (keyword_values) (keyword_varbinary) (keyword_varchar)
  (keyword_variadic) (keyword_varying) (keyword_verbose) (keyword_version) (keyword_view) (keyword_virtual)
  (keyword_volatile) (keyword_wait) (keyword_when) (keyword_where) (keyword_while) (keyword_window) (keyword_with)
  (keyword_within) (keyword_without) (keyword_write) (keyword_xml) (keyword_zerofill) (keyword_zone)
] @keyword
[
  "+" "-" "*" "/" "%" "^" "=" "<" "<=" "!=" "<>" ">=" ">" ":=" "=>" "@" (op_other) (op_unary_other) (bang)
] @operator
["(" ")" "[" "]" "," ";" "." "::" ":"] @punctuation)scm",
     "",
     R"scm([
  (statement) (transaction) (block) (column_definitions) (cte) (subquery) (case) (enum_elements) (marginalia)
] @fold)scm"},
    {"swift",
     tree_sitter_swift,
     R"scm((interpolated_expression) @plain
[
  "actor" "any" "as" "as!" "as?" "associatedtype" "async" "await" "borrowing" "break" "case" "class" "consume"
  "consuming" "continue" "convenience" "copy" "deinit" "didSet" "discard" "distributed" "do" "dynamic" "each"
  "enum" "extension" "fallthrough" "false" "fileprivate" "final" "for" "func" "get" "guard" "if" "import" "in"
  "indirect" "infix" "init" "inout" "internal" "is" "isolated" "lazy" "let" "macro" "mutating" "nonisolated"
  "nonmutating" "nonsending" "of" "open" "operator" "optional" "override" "package" "postfix" "precedencegroup"
  "prefix" "private" "protocol" "public" "repeat" "required" "return" "self" "sending" "set" "some" "static"
  "struct" "subscript" "switch" "true" "try" "typealias" "unowned" "unowned(safe)" "unowned(unsafe)" "unsafe" "var"
  "weak" "while" "willSet" "yield" "_modify" "Protocol" "Type"
  (visibility_modifier) (member_modifier) (function_modifier) (property_modifier) (parameter_modifier)
  (inheritance_modifier) (property_behavior_modifier) (mutation_modifier) (ownership_modifier)
  (throws) (throws_clause) (where_keyword) (default_keyword) (catch_keyword) (throw_keyword) (try_operator)
  (as_operator) (else) (getter_specifier) (setter_specifier) (modify_specifier)
  (self_expression) (super_expression) (nil_literal) (boolean_literal) (wildcard_pattern)
] @keyword
(simple_identifier) @variable
((simple_identifier) @keyword
  (#any-of? @keyword "self" "_" "fallthrough"))
((simple_identifier) @parameter
  (#match? @parameter "^\\$[0-9]+$"))
(type_identifier) @type
((type_identifier) @keyword
  (#any-of? @keyword "Any" "Self"))
(statement_label) @namespace
(control_transfer_statement ["break" "continue"] result: (simple_identifier) @namespace)
(class_body (property_declaration name: (pattern bound_identifier: (simple_identifier) @property)))
(enum_class_body (property_declaration name: (pattern bound_identifier: (simple_identifier) @property)))
(protocol_property_declaration name: (pattern bound_identifier: (simple_identifier) @property))
(navigation_suffix suffix: (simple_identifier) @property)
(tuple_type_item name: (simple_identifier) @property)
(tuple_expression name: (simple_identifier) @property)
(function_declaration name: (simple_identifier) @function)
(protocol_function_declaration name: (simple_identifier) @function)
(macro_declaration (simple_identifier) @function)
(call_expression . (simple_identifier) @function)
(call_expression . (navigation_expression suffix: (navigation_suffix suffix: (simple_identifier) @function)))
(call_expression . (prefix_expression operation: "." target: (simple_identifier) @function))
((simple_identifier) @type
  (#match? @type "^[A-Z]"))
((simple_identifier) @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))
(import_declaration (identifier (simple_identifier) @namespace))
(import_declaration
  ["class" "enum" "protocol" "struct" "typealias"]
  (identifier (simple_identifier) @type .))
(enum_entry name: (simple_identifier) @constant)
(prefix_expression operation: "." target: (simple_identifier) @constant)
(pattern "." . (simple_identifier) @constant)
(switch_pattern
  (pattern (navigation_expression suffix: (navigation_suffix suffix: (simple_identifier) @constant))))
(if_statement "." . (simple_identifier) @constant)
(guard_statement "." . (simple_identifier) @constant)
(pattern (user_type) "." (simple_identifier) @keyword
  (#eq? @keyword "self"))
(parameter external_name: (simple_identifier) @parameter)
(parameter name: (simple_identifier) @parameter)
(lambda_parameter external_name: (simple_identifier) @parameter)
(lambda_parameter name: (simple_identifier) @parameter)
(value_argument_label (simple_identifier) @parameter)
(enum_type_parameters (simple_identifier) @parameter)
(pattern (simple_identifier) @parameter . ":")
(call_suffix name: (simple_identifier) @parameter)
(attribute "@" @annotation)
(attribute (user_type (type_identifier) @annotation))
["@autoclosure" "@escaping"] @annotation
(macro_invocation "#" @annotation . (simple_identifier) @annotation)
[(diagnostic) (special_literal) (playground_literal) (external_macro_definition)] @annotation
["#if" "#elseif" "#else" "#endif"] @annotation
(directive ["arch" "canImport" "compiler" "hasAttribute" "hasFeature" "os" "swift" "targetEnvironment"] @annotation)
(directive (simple_identifier) @constant)
(availability_condition ["#" "available" "unavailable"] @annotation)
(availability_condition (identifier (simple_identifier) @constant))
[(integer_literal) (hex_literal) (oct_literal) (bin_literal) (real_literal)] @number
[(line_string_literal) (multi_line_string_literal) (raw_string_literal) (regex_literal)] @string
(str_escaped_char) @escape
[(comment) (multiline_comment) (shebang_line)] @comment
["\\(" (raw_str_interpolation_start)] @punctuation
(line_string_literal ")" @punctuation)
(multi_line_string_literal ")" @punctuation)
(raw_str_interpolation ")" @punctuation)
[
  "!" "!=" "!==" "%" "%=" "&" "&&" "*" "*=" "+" "++" "+=" "-" "--" "-=" "->" "." "..." "..<" "/" "/=" "<" "<<"
  "<=" "=" "==" "===" ">" ">=" ">>" "?" "??" "^" "|" "||" "~"
  (bang) (custom_operator)
] @operator
(key_path_expression "\\" @operator)
["," ";" ":" "(" ")" "[" "]" "{" "}" "^{"] @punctuation
(type_arguments ["<" ">"] @punctuation)
(type_parameters ["<" ">"] @punctuation))scm",
     R"scm(((regex_literal) @injection.content
  (#set! injection.language "javascript-regex")
  (#set! injection.keeps-styles)))scm",
     R"scm([
  (protocol_body) (class_body) (enum_class_body) (function_body) (computed_property) (computed_getter)
  (computed_setter) (willset_didset_block) (willset_clause) (didset_clause) (lambda_literal) (do_statement)
  (if_statement) (guard_statement) (for_statement) (while_statement) (repeat_while_statement) (switch_statement)
  (value_arguments) (array_literal) (dictionary_literal) (multi_line_string_literal) (comment) (multiline_comment)
] @fold)scm"},
    {"toml",
     tree_sitter_toml,
     R"scm([(bare_key) (quoted_key)] @property
(table [(bare_key) (quoted_key)] @type)
(table (dotted_key (_) @type))
(table (dotted_key (dotted_key (_) @type)))
(table (dotted_key (dotted_key (dotted_key (_) @type))))
(table_array_element [(bare_key) (quoted_key)] @type)
(table_array_element (dotted_key (_) @type))
(table_array_element (dotted_key (dotted_key (_) @type)))
(table_array_element (dotted_key (dotted_key (dotted_key (_) @type))))
(string) @string
(escape_sequence) @escape
[(integer) (float) (local_date) (local_date_time) (local_time) (offset_date_time)] @number
(boolean) @keyword
(comment) @comment
"=" @operator
["." "," "[" "]" "[[" "]]" "{" "}"] @punctuation)scm",
     "",
     R"scm([(table) (table_array_element)] @fold.all
[(array) (inline_table) (string)] @fold)scm"},
    {"tsx",
     tree_sitter_tsx,
     R"scm((identifier) @variable
[(property_identifier) (private_property_identifier)] @property
[(shorthand_property_identifier) (shorthand_property_identifier_pattern)] @variable
(statement_identifier) @namespace
((identifier) @type
  (#match? @type "^[A-Z]"))
([(identifier) (shorthand_property_identifier) (shorthand_property_identifier_pattern)] @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))
(function_expression name: (identifier) @function)
(function_declaration name: (identifier) @function)
(generator_function name: (identifier) @function)
(generator_function_declaration name: (identifier) @function)
(method_definition name: [(property_identifier) (private_property_identifier)] @function)
((method_definition name: (property_identifier) @keyword)
  (#eq? @keyword "constructor"))
(pair
  key: (property_identifier) @function
  value: [(function_expression) (arrow_function)])
(variable_declarator
  name: (identifier) @function
  value: [(function_expression) (arrow_function)])
(assignment_expression
  left: [(identifier) @function (member_expression property: (property_identifier) @function)]
  right: [(function_expression) (arrow_function)])
(call_expression function: (identifier) @function)
(call_expression function: (member_expression property: [(property_identifier) (private_property_identifier)] @function))
(new_expression constructor: (identifier) @type)
(new_expression constructor: (member_expression property: (property_identifier) @type))
(arrow_function parameter: (identifier) @parameter)
(catch_clause parameter: (identifier) @parameter)
[(this) (super)] @keyword
[(true) (false) (null) (undefined)] @keyword
(number) @number
((identifier) @number
  (#any-of? @number "NaN" "Infinity"))
[(string) (template_string)] @string
(escape_sequence) @escape
(regex) @string
(regex_flags) @keyword
[(comment) (html_comment)] @comment
(hash_bang_line) @comment
(template_substitution) @plain
(template_substitution ["${" "}"] @punctuation)
(decorator "@" @annotation)
(decorator (identifier) @annotation)
(decorator (call_expression function: (identifier) @annotation))
(decorator (member_expression property: (property_identifier) @annotation))
(decorator (call_expression function: (member_expression property: (property_identifier) @annotation)))
[
  "as" "async" "await" "break" "case" "catch" "class" "const" "continue" "debugger" "default" "delete" "do" "else"
  "export" "extends" "finally" "for" "from" "function" "get" "if" "import" "in" "instanceof" "let" "new" "of"
  "return" "set" "static" "switch" "target" "throw" "try" "typeof" "var" "void" "while" "with" "yield"
] @keyword
(import) @keyword
(meta_property) @keyword
[
  "=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>=" ">>>=" "&&=" "||=" "??="
  "+" "-" "*" "/" "%" "**" "++" "--" "==" "===" "!=" "!==" "<" ">" "<=" ">=" "&&" "||" "!" "??"
  "&" "|" "^" "~" "<<" ">>" ">>>" "=>" "..." "?" "." (optional_chain)
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
(type_identifier) @type
[(predefined_type) (this_type)] @keyword
(nested_type_identifier module: (identifier) @namespace)
(nested_identifier [(identifier) (property_identifier)] @namespace)
(internal_module name: (identifier) @namespace)
(module name: (identifier) @namespace)
(enum_declaration name: (identifier) @type)
(enum_body name: (property_identifier) @constant)
(enum_assignment name: (property_identifier) @constant)
(abstract_class_declaration name: (type_identifier) @type)
(function_signature name: (identifier) @function)
(method_signature name: (property_identifier) @function)
(abstract_method_signature name: (property_identifier) @function)
(public_field_definition
  name: [(property_identifier) (private_property_identifier)] @function
  value: [(function_expression) (arrow_function)])
(property_signature
  name: (property_identifier) @function
  type: (type_annotation (function_type)))
(required_parameter pattern: (identifier) @parameter)
(required_parameter pattern: (this) @keyword)
(required_parameter pattern: (rest_pattern (identifier) @parameter))
(required_parameter pattern: (object_pattern (shorthand_property_identifier_pattern) @parameter))
(required_parameter
  pattern: (object_pattern (object_assignment_pattern left: (shorthand_property_identifier_pattern) @parameter)))
(required_parameter pattern: (object_pattern (rest_pattern (identifier) @parameter)))
(required_parameter pattern: (object_pattern (pair_pattern value: (identifier) @parameter)))
(required_parameter pattern: (array_pattern (identifier) @parameter))
(optional_parameter pattern: (identifier) @parameter)
(index_signature name: (identifier) @parameter)
(type_predicate name: (identifier) @parameter)
(template_literal_type) @string
(template_type) @plain
(template_type ["${" "}"] @punctuation)
[
  "abstract" "accessor" "asserts" "declare" "enum" "global" "implements" "infer" "interface" "is" "keyof" "module"
  "namespace" "override" "private" "protected" "public" "readonly" "require" "satisfies" "type" "unique symbol"
] @keyword
(type_arguments ["<" ">"] @punctuation)
(type_parameters ["<" ">"] @punctuation)
["?:" "-?:" "+?:"] @operator
(jsx_opening_element name: (_) @tag)
(jsx_closing_element name: (_) @tag)
(jsx_self_closing_element name: (_) @tag)
(jsx_namespace_name (identifier) @tag)
(jsx_opening_element name: (member_expression [(identifier) (property_identifier)] @type))
(jsx_closing_element name: (member_expression [(identifier) (property_identifier)] @type))
(jsx_self_closing_element name: (member_expression [(identifier) (property_identifier)] @type))
((jsx_opening_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
((jsx_closing_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
((jsx_self_closing_element name: (identifier) @type)
  (#match? @type "^[A-Z]"))
(jsx_opening_element ["<" ">"] @punctuation)
(jsx_closing_element ["</" ">"] @punctuation)
(jsx_self_closing_element ["<" "/>"] @punctuation)
(jsx_attribute (property_identifier) @attribute)
(jsx_attribute (jsx_namespace_name (identifier) @attribute))
(jsx_text) @plain
(html_character_reference) @escape)scm",
     R"scm(((call_expression
  function: (identifier) @injection.language
  arguments: (template_string) @injection.content)
  (#any-of? @injection.language "css" "html" "sql" "json" "markdown" "md")
  (#set! injection.only "string_fragment"))
((call_expression
  function: [
    (member_expression object: (identifier) @_name)
    (call_expression function: (identifier) @_name)
    (identifier) @_name
  ]
  arguments: (template_string) @injection.content)
  (#any-of? @_name "styled" "keyframes" "createGlobalStyle")
  (#set! injection.language "scss")
  (#set! injection.only "string_fragment"))
((comment) @injection.language
  .
  [(string) (template_string)] @injection.content
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_fragment"))
((regex_pattern) @injection.content
  (#set! injection.language "javascript-regex")
  (#set! injection.keeps-styles)))scm",
     R"scm([
  (statement_block) (class_body) (interface_body) (enum_body) (object_type) (switch_body) (object) (array)
  (object_pattern) (array_pattern) (arguments) (formal_parameters) (named_imports) (export_clause)
  (template_string) (comment)
] @fold
[(jsx_element) (jsx_opening_element) (jsx_self_closing_element)] @fold)scm"},
    {"twig",
     tree_sitter_twig,
     R"scm((interpolated_string) @string
(interpolated_string (_) @plain)
(string) @string
[(comment) (inline_comment)] @comment
["embedded_begin" "embedded_end"] @tag
(interpolated_string ["embedded_begin" "embedded_end"] @punctuation)
(variable) @variable
(property) @property
(function) @function
(call_expression name: (member_expression property: (property) @function))
(block name: (identifier) @function)
(macro name: (identifier) @function)
(macro (identifier) @function)
(import variable: (variable) @namespace)
(from variable: (variable) @function)
(from variable: (as_operator (variable) @function))
(use variable: (as_operator (variable) @function))
(parameter) @parameter
(macro arguments: (arguments (variable) @parameter))
(macro arguments: (arguments (named_argument key: (string) @parameter)))
(named_argument key: (string) @parameter)
(pair key: (variable) @property)
(types_key) @property
(number) @number
[(boolean) (null)] @keyword
"keyword" @keyword
["=" "." "?." "?" "=>" "..." "+" "-"] @operator
["," ":" "(" ")" "[" "]" "{" "}"] @punctuation
"operator" @operator
("operator" @keyword
  (#match? @keyword "^[a-z]"))
["not" "with" "same as" "divisible by"] @keyword
((binary_expression
  operator: _ @_operator
  right: [(variable) @keyword (call_expression name: (function) @keyword)])
  (#any-of? @_operator "is" "is not")))scm",
     R"scm(((content) @injection.content
  (#set! injection.language "html")
  (#set! injection.combined)))scm",
     R"scm([
  (apply) (autoescape) (block) (cache) (embed) (for) (if) (macro) (sandbox) (set_block) (verbatim) (with)
  (object) (array) (arguments) (comment)
] @fold)scm"},
    {"typescript",
     tree_sitter_typescript,
     R"scm((identifier) @variable
[(property_identifier) (private_property_identifier)] @property
[(shorthand_property_identifier) (shorthand_property_identifier_pattern)] @variable
(statement_identifier) @namespace
((identifier) @type
  (#match? @type "^[A-Z]"))
([(identifier) (shorthand_property_identifier) (shorthand_property_identifier_pattern)] @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))
(function_expression name: (identifier) @function)
(function_declaration name: (identifier) @function)
(generator_function name: (identifier) @function)
(generator_function_declaration name: (identifier) @function)
(method_definition name: [(property_identifier) (private_property_identifier)] @function)
((method_definition name: (property_identifier) @keyword)
  (#eq? @keyword "constructor"))
(pair
  key: (property_identifier) @function
  value: [(function_expression) (arrow_function)])
(variable_declarator
  name: (identifier) @function
  value: [(function_expression) (arrow_function)])
(assignment_expression
  left: [(identifier) @function (member_expression property: (property_identifier) @function)]
  right: [(function_expression) (arrow_function)])
(call_expression function: (identifier) @function)
(call_expression function: (member_expression property: [(property_identifier) (private_property_identifier)] @function))
(new_expression constructor: (identifier) @type)
(new_expression constructor: (member_expression property: (property_identifier) @type))
(arrow_function parameter: (identifier) @parameter)
(catch_clause parameter: (identifier) @parameter)
[(this) (super)] @keyword
[(true) (false) (null) (undefined)] @keyword
(number) @number
((identifier) @number
  (#any-of? @number "NaN" "Infinity"))
[(string) (template_string)] @string
(escape_sequence) @escape
(regex) @string
(regex_flags) @keyword
[(comment) (html_comment)] @comment
(hash_bang_line) @comment
(template_substitution) @plain
(template_substitution ["${" "}"] @punctuation)
(decorator "@" @annotation)
(decorator (identifier) @annotation)
(decorator (call_expression function: (identifier) @annotation))
(decorator (member_expression property: (property_identifier) @annotation))
(decorator (call_expression function: (member_expression property: (property_identifier) @annotation)))
[
  "as" "async" "await" "break" "case" "catch" "class" "const" "continue" "debugger" "default" "delete" "do" "else"
  "export" "extends" "finally" "for" "from" "function" "get" "if" "import" "in" "instanceof" "let" "new" "of"
  "return" "set" "static" "switch" "target" "throw" "try" "typeof" "var" "void" "while" "with" "yield"
] @keyword
(import) @keyword
(meta_property) @keyword
[
  "=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>=" ">>>=" "&&=" "||=" "??="
  "+" "-" "*" "/" "%" "**" "++" "--" "==" "===" "!=" "!==" "<" ">" "<=" ">=" "&&" "||" "!" "??"
  "&" "|" "^" "~" "<<" ">>" ">>>" "=>" "..." "?" "." (optional_chain)
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
(type_identifier) @type
[(predefined_type) (this_type)] @keyword
(nested_type_identifier module: (identifier) @namespace)
(nested_identifier [(identifier) (property_identifier)] @namespace)
(internal_module name: (identifier) @namespace)
(module name: (identifier) @namespace)
(enum_declaration name: (identifier) @type)
(enum_body name: (property_identifier) @constant)
(enum_assignment name: (property_identifier) @constant)
(abstract_class_declaration name: (type_identifier) @type)
(function_signature name: (identifier) @function)
(method_signature name: (property_identifier) @function)
(abstract_method_signature name: (property_identifier) @function)
(public_field_definition
  name: [(property_identifier) (private_property_identifier)] @function
  value: [(function_expression) (arrow_function)])
(property_signature
  name: (property_identifier) @function
  type: (type_annotation (function_type)))
(required_parameter pattern: (identifier) @parameter)
(required_parameter pattern: (this) @keyword)
(required_parameter pattern: (rest_pattern (identifier) @parameter))
(required_parameter pattern: (object_pattern (shorthand_property_identifier_pattern) @parameter))
(required_parameter
  pattern: (object_pattern (object_assignment_pattern left: (shorthand_property_identifier_pattern) @parameter)))
(required_parameter pattern: (object_pattern (rest_pattern (identifier) @parameter)))
(required_parameter pattern: (object_pattern (pair_pattern value: (identifier) @parameter)))
(required_parameter pattern: (array_pattern (identifier) @parameter))
(optional_parameter pattern: (identifier) @parameter)
(index_signature name: (identifier) @parameter)
(type_predicate name: (identifier) @parameter)
(template_literal_type) @string
(template_type) @plain
(template_type ["${" "}"] @punctuation)
[
  "abstract" "accessor" "asserts" "declare" "enum" "global" "implements" "infer" "interface" "is" "keyof" "module"
  "namespace" "override" "private" "protected" "public" "readonly" "require" "satisfies" "type" "unique symbol"
] @keyword
(type_arguments ["<" ">"] @punctuation)
(type_parameters ["<" ">"] @punctuation)
["?:" "-?:" "+?:"] @operator)scm",
     R"scm(((call_expression
  function: (identifier) @injection.language
  arguments: (template_string) @injection.content)
  (#any-of? @injection.language "css" "html" "sql" "json" "markdown" "md")
  (#set! injection.only "string_fragment"))
((call_expression
  function: [
    (member_expression object: (identifier) @_name)
    (call_expression function: (identifier) @_name)
    (identifier) @_name
  ]
  arguments: (template_string) @injection.content)
  (#any-of? @_name "styled" "keyframes" "createGlobalStyle")
  (#set! injection.language "scss")
  (#set! injection.only "string_fragment"))
((comment) @injection.language
  .
  [(string) (template_string)] @injection.content
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_fragment"))
((regex_pattern) @injection.content
  (#set! injection.language "javascript-regex")
  (#set! injection.keeps-styles)))scm",
     R"scm([
  (statement_block) (class_body) (interface_body) (enum_body) (object_type) (switch_body) (object) (array)
  (object_pattern) (array_pattern) (arguments) (formal_parameters) (named_imports) (export_clause)
  (template_string) (comment)
] @fold)scm"},
    {"xml",
     tree_sitter_xml,
     R"scm((STag (Name) @tag)
(ETag (Name) @tag)
(EmptyElemTag (Name) @tag)
(Attribute (Name) @attribute)
(PseudoAtt (Name) @attribute)
["version" "encoding" "standalone"] @attribute
[(AttValue) (PseudoAttValue) (VersionNum) (EncName) (SystemLiteral) (PubidLiteral) (EntityValue)] @string
(XMLDecl ["yes" "no" "\"" "'"] @string)
[(EntityRef) (CharRef) (PEReference)] @escape
(Comment) @comment
["xml" "xml-model" "xml-stylesheet" (PITarget)] @keyword
["DOCTYPE" "ELEMENT" "ATTLIST" "ENTITY" "NOTATION" "NDATA" "SYSTEM" "PUBLIC" "CDATA"] @keyword
["EMPTY" "ANY" "#PCDATA" "#REQUIRED" "#IMPLIED" "#FIXED" (StringType) (TokenizedType)] @keyword
(doctypedecl (Name) @type)
(elementdecl (Name) @tag)
(contentspec (children (Name) @tag))
(contentspec (Mixed (Name) @tag))
(AttlistDecl (Name) @tag)
(AttDef (Name) @attribute)
(Enumeration (Nmtoken) @constant)
(NotationType (Name) @constant)
(GEDecl (Name) @constant)
(PEDecl (Name) @constant)
(NotationDecl (Name) @constant)
(NDataDecl (Name) @constant)
["<" ">" "</" "/>" "<?" "?>" "<!" "<![" "]]>" "[" "]" "(" ")" ","] @punctuation
["=" "|" "*" "?" "+"] @operator
(PEDecl "%" @operator))scm",
     R"scm(((element
  (STag (Name) @_name)
  (content (CharData) @injection.content))
  (#eq? @_name "style")
  (#set! injection.language "css"))
((element
  (STag (Name) @_name)
  (content (CDSect (CData) @injection.content)))
  (#eq? @_name "style")
  (#set! injection.language "css"))
((element
  (STag (Name) @_name)
  (content (CharData) @injection.content))
  (#eq? @_name "script")
  (#set! injection.language "javascript"))
((element
  (STag (Name) @_name)
  (content (CDSect (CData) @injection.content)))
  (#eq? @_name "script")
  (#set! injection.language "javascript")))scm",
     R"scm([(element) (EmptyElemTag) (Comment) (CDSect) (doctypedecl) (PI)] @fold)scm"},
    {"yaml",
     tree_sitter_yaml,
     R"scm((string_scalar) @string
[(double_quote_scalar) (single_quote_scalar) (block_scalar)] @string
(escape_sequence) @escape
[(integer_scalar) (float_scalar) (timestamp_scalar)] @number
[(boolean_scalar) (null_scalar)] @keyword
(comment) @comment
(block_mapping_pair
  key: (flow_node [(double_quote_scalar) (single_quote_scalar)] @property))
(block_mapping_pair
  key: (flow_node (plain_scalar (_) @property)))
(flow_pair
  key: (flow_node [(double_quote_scalar) (single_quote_scalar)] @property))
(flow_pair
  key: (flow_node (plain_scalar (_) @property)))
(flow_mapping
  (flow_node [(double_quote_scalar) (single_quote_scalar)] @property))
(flow_mapping
  (flow_node (plain_scalar (_) @property)))
[(anchor) (alias)] @variable
(tag) @type
[(yaml_directive) (tag_directive) (reserved_directive)] @annotation
["-" "?" ":" "," "[" "]" "{" "}" "---" "..."] @punctuation)scm",
     R"scm(((block_mapping_pair
  key: (flow_node) @_key
  value: (block_node (block_scalar) @injection.content))
  (#any-of? @_key "run" "script" "before_script" "after_script")
  (#set! injection.language "bash")
  (#set! injection.after-first-line)
  (#set! injection.include-children))
((block_mapping_pair
  key: (flow_node) @_key
  value: (block_node
    (block_sequence (block_sequence_item (block_node (block_scalar) @injection.content)))))
  (#any-of? @_key "script" "before_script" "after_script")
  (#set! injection.language "bash")
  (#set! injection.after-first-line)
  (#set! injection.include-children)))scm",
     R"scm([(block_mapping_pair) (block_sequence_item)] @fold.all
[(flow_mapping) (flow_sequence) (double_quote_scalar) (single_quote_scalar)] @fold)scm"},
    {"zsh",
     tree_sitter_zsh,
     R"scm((string [(expansion) (command_substitution) (arithmetic_expansion)] @plain)
(heredoc_body [(expansion) (command_substitution)] @plain)
[(variable_name) (simple_variable_name) (special_variable_name)] @variable
(variable_ref "$" @variable)
((declaration_command (word) @variable)
  (#match? @variable "^[A-Za-z_]"))
(function_definition name: (word) @function)
(command_name (word) @function)
(arithmetic_call name: (word) @function)
((command_name (word) @keyword)
  (#any-of? @keyword "break" "continue" "exit" "return"))
[
  "always" "case" "coproc" "do" "done" "elif" "else" "end" "esac" "fi" "for" "foreach" "function" "if" "in"
  "repeat" "select" "then" "until" "while"
] @keyword
["declare" "export" "float" "integer" "local" "readonly" "typeset" "unset" "unsetenv"] @function
(number) @number
((variable_assignment value: (word) @number)
  (#match? @number "^-?[0-9]+\\.[0-9]*([eE][-+]?[0-9]+)?$"))
(file_descriptor) @number
[(string) (raw_string) (ansi_c_string) (translated_string)] @string
(comment) @comment
(heredoc_body) @string
[(heredoc_start) (heredoc_end)] @keyword
(binary_expression operator: "=~" right: (regex) @string)
(test_operator) @operator
[(expansion_flags) (expansion_style) (zsh_glob_qualifier) (zsh_glob_modifier) (zsh_extended_glob_flags)
 (zsh_array_subscript_flags) (expansion_modifier)] @operator
(expansion_pattern ":" @operator)
(expansion_array ":" @operator)
["} elif" "} else"] @keyword
[
  "=" "==" "=~" "!=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>=" "+" "-" "*" "/" "%" "**" "++" "--"
  "<" ">" "<=" ">=" "<>" "&&" "||" "!" "&" "|" "|&" "^" "~" "~~" "?" "<<" ">>" "<<-" "<<<" "&>" "&>>" "<&" ">&"
  ">|" "<&-" ">&-" ">!" ">>|" ">>!" "&>|" "&>!" "&>>|" "&>>!" "&|" "&!"
  "#" "%%" "//" ":-" ":=" "::=" ":+" ":?" ":G"
] @operator
["," ";" ";;" ":" "(" ")" "((" "))" "[" "]" "[[" "]]" "{" "}" "$(" "$((" "$[" "`" "<(" ">(" "=("] @punctuation
[(case_fallthrough) (case_test_next)] @punctuation
(expansion ["${" "}"] @punctuation)
(ternary_expression ":" @operator))scm",
     R"scm((heredoc_redirect
  (heredoc_start) @injection.language
  (heredoc_body [(heredoc_content) @injection.content _]*) @injection.content))scm",
     R"scm([
  (compound_statement) (subshell) (do_group) (if_statement) (case_statement) (case_item) (array)
  (command_substitution) (heredoc_redirect) (foreach_statement)
] @fold)scm"},
};

constexpr LanguageInfo kLanguages[] = {
    {"bash", "Bash", kList0, kList1, kList2, kList3, "#", "", {"", ""}, kList4, kList5, kList6, {}, kList7, {}, {}, 0, false, false},
    {"c", "C", kList8, {}, {}, {}, "//", "", {"/*", "*/"}, kList9, kList10, kList11, {}, kList12, {}, {}, 1, false, false},
    {"cmake", "CMake", kList13, kList14, {}, {}, "#", "", {"#[[", "]]"}, kList15, kList16, {}, kList17, kList18, {}, {}, 2, false, false},
    {"cpp", "C++", kList19, {}, {}, kList20, "//", "", {"/*", "*/"}, kList21, kList22, kList23, {}, kList24, {}, {}, 3, false, false},
    {"css", "CSS", kList25, {}, {}, {}, "", "", {"/*", "*/"}, kList26, kList27, {}, {}, {}, {}, {}, 4, false, false},
    {"dockerfile", "Dockerfile", kList28, kList29, {}, kList30, "#", "", {"", ""}, kList31, kList32, {}, {}, {}, {}, {}, 5, false, false},
    {"dotenv", "Env", kList33, kList34, {}, {}, "#", "", {"", ""}, {}, kList35, {}, {}, {}, {}, {}, 6, false, false},
    {"fish", "fish", kList36, {}, kList37, {}, "#", "", {"", ""}, kList38, kList39, kList40, kList41, kList42, {}, {}, 7, false, false},
    {"go", "Go", kList43, {}, {}, kList44, "//", "", {"/*", "*/"}, kList45, kList46, kList47, {}, kList48, {}, {}, 8, false, false},
    {"html", "HTML", kList49, {}, {}, {}, "", "", {"<!--", "-->"}, kList50, kList51, {}, {}, {}, {}, {}, 9, true, false},
    {"ini", "INI", kList52, kList53, {}, {}, "#", "", {"", ""}, kList54, kList55, {}, {}, {}, {}, {}, 10, false, false},
    {"javascript", "JavaScript", kList56, {}, kList57, {}, "//", "", {"/*", "*/"}, kList58, kList59, kList60, {}, kList61, {}, {}, 11, false, false},
    {"json", "JSON", kList62, kList63, {}, {}, "//", "", {"/*", "*/"}, kList64, kList65, {}, {}, {}, {}, {}, 13, false, false},
    {"jsx", "JSX", kList66, {}, {}, {}, "//", "", {"/*", "*/"}, kList67, kList68, kList69, {}, kList70, {}, {}, 14, true, false},
    {"less", "Less", kList71, {}, {}, {}, "//", "", {"/*", "*/"}, kList72, kList73, {}, {}, {}, {}, {}, 15, false, false},
    {"lua", "Lua", kList74, kList75, kList76, {}, "--", "", {"--[[", "]]"}, kList77, kList78, {}, {}, kList79, kList80, kList81, 16, false, false},
    {"markdown", "Markdown", kList82, {}, {}, {}, "", "", {"<!--", "-->"}, kList83, kList84, {}, {}, {}, {}, {}, 17, false, false},
    {"objective-c", "Objective-C", kList85, {}, {}, kList86, "//", "", {"/*", "*/"}, kList87, kList88, kList89, {}, kList90, {}, {}, 19, false, false},
    {"php", "PHP", kList91, kList92, kList93, {}, "//", ";", {"/*", "*/"}, kList94, kList95, kList96, {}, kList97, {}, {}, 20, false, false},
    {"postcss", "PostCSS", kList98, {}, {}, {}, "", "", {"/*", "*/"}, kList99, kList100, {}, {}, {}, {}, {}, 21, false, false},
    {"python", "Python", kList101, {}, kList102, {}, "#", "", {"", ""}, kList103, kList104, kList105, {}, kList106, {}, {}, 22, false, true},
    {"qml", "QML", kList107, {}, {}, {}, "//", "", {"/*", "*/"}, kList108, kList109, kList110, {}, kList111, {}, {}, 23, false, false},
    {"scss", "SCSS", kList112, {}, {}, {}, "//", "", {"/*", "*/"}, kList113, kList114, {}, {}, {}, {}, {}, 24, false, false},
    {"sh", "Shell", kList115, kList116, kList117, {}, "#", "", {"", ""}, kList118, kList119, kList120, {}, kList121, {}, {}, 25, false, false},
    {"sql", "SQL", kList122, {}, {}, kList123, "--", "", {"/*", "*/"}, kList124, kList125, {}, {}, {}, {}, {}, 26, false, false},
    {"swift", "Swift", kList126, {}, kList127, {}, "//", "", {"/*", "*/"}, kList128, kList129, kList130, {}, kList131, {}, {}, 27, false, false},
    {"toml", "TOML", kList132, kList133, {}, {}, "#", "", {"", ""}, kList134, kList135, {}, {}, {}, {}, {}, 28, false, false},
    {"tsx", "TSX", kList136, {}, {}, {}, "//", "", {"/*", "*/"}, kList137, kList138, kList139, {}, kList140, {}, {}, 29, true, false},
    {"twig", "Twig", kList141, {}, {}, {}, "", "", {"{#", "#}"}, kList142, kList143, {}, kList144, kList145, {}, {}, 30, true, false},
    {"typescript", "TypeScript", kList146, {}, kList147, {}, "//", "", {"/*", "*/"}, kList148, kList149, kList150, {}, kList151, {}, {}, 31, false, false},
    {"xml", "XML", kList152, {}, {}, {}, "", "", {"<!--", "-->"}, {}, kList153, {}, {}, {}, {}, {}, 32, true, false},
    {"yaml", "YAML", kList154, kList155, {}, {}, "#", "", {"", ""}, kList156, kList157, kList158, {}, {}, {}, {}, 33, false, true},
    {"zsh", "Zsh", kList159, kList160, kList161, {}, "#", "", {"", ""}, kList162, kList163, kList164, {}, kList165, {}, {}, 34, false, false},
};

} // namespace

std::span<const GrammarSource> grammarSources() {
    return kGrammars;
}

std::span<const LanguageInfo> languageTable() {
    return kLanguages;
}

} // namespace transom
// NOLINTEND(modernize-raw-string-literal)
