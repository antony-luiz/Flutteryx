import 'i18n.dart';

/// Messages of the Dart analyzer (errors, warnings, lints) and titles of its
/// quick fixes, which come only in English, shown in Portuguese when the app
/// is in Portuguese. `$1`, `$2`… are the quoted names of the message; a
/// message not listed stays in English.
const _messages = <(String, String)>[
  // Syntax.
  (r"Expected to find '(.+)'\.?", r"Era esperado '$1'."),
  (r"Expected '(.+)' before this\.?", r"Era esperado '$1' antes disto."),
  (r"Expected '(.+)' after this\.?", r"Era esperado '$1' depois disto."),
  (r'Expected an identifier\.?', 'Era esperado um nome (identificador).'),
  (r'Expected a class member\.?', 'Era esperado um membro da classe (campo ou método).'),
  (
    r'Expected a method, getter, setter or operator declaration\.?',
    'Era esperada a declaração de um método, getter, setter ou operador.',
  ),
  (r'Expected a statement\.?', 'Era esperado um comando.'),
  (r'Expected a type name\.?', 'Era esperado o nome de um tipo.'),
  (r'Expected a string literal\.?', 'Era esperado um texto entre aspas.'),
  (
    r"Expected a function body, but got '(.+)'\.?",
    r"Era esperado o corpo da função, mas veio '$1'.",
  ),
  (
    r'Expected an assignment after the field name\.?',
    'Era esperada uma atribuição depois do nome do campo.',
  ),
  (r"Unexpected text '(.+)'\.?", r"Texto inesperado '$1'."),
  (r'Unexpected tokens?\.?', 'Texto inesperado.'),
  (r'Unterminated string literal\.?', 'Texto entre aspas sem a aspa de fechamento.'),
  (r'Unterminated multi-line comment\.?', 'Comentário de várias linhas sem o */ de fechamento.'),
  (
    r"Variables must be declared using the keywords 'const', 'final', 'var' or a type name\.?",
    "Variáveis precisam ser declaradas com 'const', 'final', 'var' ou o nome de um tipo.",
  ),
  (
    r'Positional arguments must occur before named arguments\.?',
    'Os argumentos sem nome precisam vir antes dos argumentos com nome.',
  ),
  (
    r"Missing selector such as '\.identifier' or '\[0\]'\.?",
    "Falta um seletor como '.nome' ou '[0]'.",
  ),
  (r'A function body must be provided\.?', 'A função precisa de um corpo.'),
  (
    r'Getters must be declared without a parameter list\.?',
    'Getters são declarados sem lista de parâmetros.',
  ),
  (r"The '(.+)' keyword can't be used here\.?", r"A palavra '$1' não pode ser usada aqui."),
  // Names and types.
  (r"Undefined name '(.+)'\.?", r"Nome '$1' não definido."),
  (r"Undefined class '(.+)'\.?", r"Classe '$1' não definida."),
  (r"The function '(.+)' isn't defined\.?", r"A função '$1' não existe."),
  (
    r"The method '(.+)' isn't defined for the type '(.+)'\.?",
    r"O método '$1' não existe no tipo '$2'.",
  ),
  (
    r"The getter '(.+)' isn't defined for the type '(.+)'\.?",
    r"A propriedade '$1' não existe no tipo '$2'.",
  ),
  (
    r"The setter '(.+)' isn't defined for the type '(.+)'\.?",
    r"Não dá para atribuir '$1' no tipo '$2'.",
  ),
  (r"The named parameter '(.+)' isn't defined\.?", r"O parâmetro '$1' não existe."),
  (
    r"The named parameter '(.+)' is required, but there's no corresponding argument\.?",
    r"O parâmetro '$1' é obrigatório e não foi passado.",
  ),
  (
    r"The argument type '(.+)' can't be assigned to the parameter type '(.+)'\.?",
    r"Um valor do tipo '$1' não pode ser passado onde se espera '$2'.",
  ),
  (
    r"A value of type '(.+)' can't be assigned to a variable of type '(.+)'\.?",
    r"Um valor do tipo '$1' não pode ser guardado numa variável do tipo '$2'.",
  ),
  (
    r"A value of type '(.+)' can't be returned from the (?:function|method) '(.+)' because it has a return type of '(.+)'\.?",
    r"'$2' devolve '$3', mas recebeu um valor do tipo '$1'.",
  ),
  (
    r"The return type '(.+)' isn't a '(.+)', as required by the closure's context\.?",
    r"O retorno '$1' não é '$2', como a função espera.",
  ),
  (
    r"Too many positional arguments: (\d+) expected, but (\d+) found\.?",
    r"Argumentos demais: esperava $1, mas recebeu $2.",
  ),
  (
    r"(\d+) positional arguments? expected(?: by '(.+)')?, but (\d+) found\.?",
    r"Esperava $1 argumento(s), mas recebeu $3.",
  ),
  (r"The name '(.+)' is already defined\.?", r"O nome '$1' já foi definido."),
  (
    r"The final variable '(.+)' must be initialized\.?",
    r"A variável final '$1' precisa de um valor inicial.",
  ),
  (
    r"Non-nullable instance field '(.+)' must be initialized\.?",
    r"O campo '$1' não aceita null e precisa de um valor inicial.",
  ),
  (
    r"The non-nullable local variable '(.+)' must be assigned before it can be used\.?",
    r"A variável '$1' precisa receber um valor antes de ser usada.",
  ),
  (
    r"The property '(.+)' can't be unconditionally accessed because the receiver can be 'null'\.?",
    r"A propriedade '$1' não pode ser lida direto porque o objeto pode ser null (use ?. ou !).",
  ),
  (
    r"The method '(.+)' can't be unconditionally invoked because the receiver can be 'null'\.?",
    r"O método '$1' não pode ser chamado direto porque o objeto pode ser null (use ?. ou !).",
  ),
  (r"Missing concrete implementations? of '(.+)'\.?", r"Falta implementar '$1'."),
  (
    r"The type '(.+)' is not exhaustively matched by the switch cases since it doesn't match '(.+)'\.?",
    r"O switch não cobre todos os casos de '$1' (falta '$2').",
  ),
  (r'Invalid constant value\.?', 'Valor constante inválido.'),
  (
    r"The constructor being called isn't a const constructor\.?",
    "O construtor chamado não é const.",
  ),
  (
    r'Methods can.t be invoked in constant expressions\.?',
    'Métodos não podem ser chamados em expressões const.',
  ),
  (r"Target of URI doesn't exist: '(.+)'\.?", r"O arquivo importado não existe: '$1'."),
  (
    r"The imported package '(.+)' isn't a dependency of the importing package\.?",
    r"O pacote '$1' não está nas dependências do pubspec.yaml.",
  ),
  // Warnings.
  (r"Unused import: '(.+)'\.?", r"Import não usado: '$1'."),
  (r'Duplicate import\.?', 'Import repetido.'),
  (
    r"The import of '(.+)' is unnecessary because all of the used elements are also provided by the import of '(.+)'\.?",
    r"O import de '$1' é desnecessário: tudo o que é usado já vem de '$2'.",
  ),
  (
    r"The value of the local variable '(.+)' isn't used\.?",
    r"A variável '$1' recebe um valor que nunca é usado.",
  ),
  (r"The value of the field '(.+)' isn't used\.?", r"O campo '$1' nunca é usado."),
  (r"The declaration '(.+)' isn't referenced\.?", r"'$1' não é usado em lugar nenhum."),
  (r'Dead code\.?', 'Código que nunca roda.'),
  (r'Unnecessary cast\.?', 'Conversão de tipo desnecessária.'),
  (
    r"Unnecessary type check; the result is always '(true|false)'\.?",
    r"Teste de tipo desnecessário: o resultado é sempre $1.",
  ),
  (
    r"The operand can't be 'null', so the condition is always '(true|false)'\.?",
    r"O valor nunca é null, então a condição é sempre $1.",
  ),
  (
    r"'(.+)' is deprecated and shouldn't be used\.?(.*)",
    r"'$1' está obsoleto e não deve ser usado.$2",
  ),
  // Lints.
  (
    r"Use 'const' with the constructor to improve performance\.?",
    "Use 'const' no construtor para melhorar o desempenho.",
  ),
  (
    r"Use 'const' literals as arguments to constructors of '@immutable' classes\.?",
    "Use valores 'const' nos argumentos de construtores de classes '@immutable'.",
  ),
  (
    r"Use 'const' for final variables initialized to a constant value\.?",
    "Use 'const' em variáveis final com valor constante.",
  ),
  (
    r"Don't use 'BuildContext's across async gaps.*",
    "Não use o 'BuildContext' depois de um 'await' sem conferir se a tela ainda existe (mounted).",
  ),
  (
    r"Don't invoke 'print' in production code\.?",
    "Não use 'print' no código do app (use debugPrint ou um log).",
  ),
  (
    r'Name non-constant identifiers using lowerCamelCase\.?',
    'Nomes de variáveis e funções em lowerCamelCase (ex.: meuValor).',
  ),
  (r'Name types using UpperCamelCase\.?', 'Nomes de tipos em UpperCamelCase (ex.: MinhaClasse).'),
  (
    r'Sort child properties last in widget instance creations\.?',
    "Deixe 'child' / 'children' por último nos widgets.",
  ),
  (
    r"Use a 'SizedBox' to add whitespace to a layout\.?",
    "Use um 'SizedBox' para dar espaço no layout.",
  ),
  (r'Avoid using private types in public APIs\.?', 'Evite tipos privados em APIs públicas.'),
  (r"Unnecessary 'this\.' qualifier\.?", "'this.' desnecessário."),
  (
    r"Don't access members with 'this' unless avoiding shadowing\.?",
    "Não use 'this.' sem necessidade.",
  ),
  (r'Missing type annotation\.?', 'Falta o tipo.'),
  (r"Prefer 'final' for private field declarations\.?", "Prefira 'final' em campos privados."),
  (r'Unnecessary use of a .*', 'Uso desnecessário.'),
  // Quick fixes.
  (r"Import library '(.+)'", r"Importar '$1'"),
  (r'Remove unused import', 'Remover o import não usado'),
  (r'Remove all unused imports', 'Remover os imports não usados'),
  (r'Remove duplicate import', 'Remover o import repetido'),
  (r"Add 'const' modifier", "Adicionar 'const'"),
  (r"Add 'late' modifier", "Adicionar 'late'"),
  (r"Add 'await' keyword", "Adicionar 'await'"),
  (r"Add a null check \(!\)", "Adicionar o teste de null (!)"),
  (r"Wrap in 'unawaited'", "Envolver com 'unawaited'"),
  (r"Create method '(.+)'", r"Criar o método '$1'"),
  (r"Create function '(.+)'", r"Criar a função '$1'"),
  (r"Create getter '(.+)'", r"Criar o getter '$1'"),
  (r"Create setter '(.+)'", r"Criar o setter '$1'"),
  (r"Create field '(.+)'", r"Criar o campo '$1'"),
  (r"Create local variable '(.+)'", r"Criar a variável local '$1'"),
  (r"Create class '(.+)'", r"Criar a classe '$1'"),
  (r"Create constructor '(.+)'", r"Criar o construtor '$1'"),
  (r"Create (\d+) missing overrides?", r"Criar $1 implementação(ões) que faltam"),
  (r"Change to '(.+)'", r"Trocar por '$1'"),
  (r'Add missing switch cases', 'Adicionar os casos que faltam no switch'),
  (r"Add (?:missing )?required arguments? '(.+)'", r"Adicionar o argumento obrigatório '$1'"),
  (r"Remove unused (?:local )?variable '(.+)'", r"Remover a variável não usada '$1'"),
  (r'Remove unused element', 'Remover o que não é usado'),
  (r'Remove dead code', 'Remover o código que nunca roda'),
  (r'Remove unnecessary cast', 'Remover a conversão desnecessária'),
  (r"Remove '(.+)'", r"Remover '$1'"),
  (r"Ignore '(.+)' for this line", r"Ignorar '$1' nesta linha"),
  (r"Ignore '(.+)' for the whole file", r"Ignorar '$1' no arquivo inteiro"),
  (r'Wrap with widget\.*', 'Envolver com widget…'),
  (r'Wrap with (\w+)', r'Envolver com $1'),
  (r'Remove this widget', 'Remover este widget'),
  (r'Extract Widget', 'Extrair widget'),
  (r'Extract Method', 'Extrair método'),
  (r'Extract Local Variable', 'Extrair variável local'),
  (r'Move widget up', 'Mover o widget para cima'),
  (r'Move widget down', 'Mover o widget para baixo'),
  (r'Swap with child', 'Trocar com o filho'),
  (r'Swap with parent', 'Trocar com o pai'),
  (r'Convert to (.+)', r'Converter para $1'),
  (r'(.+) everywhere in file', r'$1 em todo o arquivo'),
];

final _compiled = [for (final (en, pt) in _messages) (RegExp('^$en\$'), pt)];

/// [message] (from the Dart analyzer) in the app's language.
String trAnalyzer(String message) {
  if (appLanguage != AppLanguage.pt) return message;
  final m = message.trim();
  for (final (re, pt) in _compiled) {
    final hit = re.firstMatch(m);
    if (hit == null) continue;
    final out = pt.replaceAllMapped(RegExp(r'\$(\d)'), (g) {
      final i = int.parse(g.group(1)!);
      return i <= hit.groupCount ? (hit.group(i) ?? '') : '';
    });
    // "Wrap with widget…" style fixes nested in "… everywhere in file".
    return out.contains(' em todo o arquivo') ? trAnalyzerNested(out) : out;
  }
  return message;
}

/// The inner part of "X em todo o arquivo" translated too.
String trAnalyzerNested(String s) {
  const tail = ' em todo o arquivo';
  final inner = s.substring(0, s.length - tail.length);
  final t = trAnalyzer(inner);
  return '$t$tail';
}
