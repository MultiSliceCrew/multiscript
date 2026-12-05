package multiscript;

import multiscript.Ast;
import multiscript.Lexer.Tokens;

class Parser
{
  static final KEYWORDS:Array<String> = [
    'var', 'let', 'const', 'fun', 'function', 'class', 'extends', 'static', 'if', 'else', 'while', 'do', 'for', 'in', 'return', 'break', 'continue',
    'throw', 'try', 'catch', 'finally', 'switch', 'case', 'default', 'import', 'as', 'new', 'this', 'super', 'true', 'false', 'null'
  ];

  static final ASSIGN_OPS:Array<String> = ['=', '+=', '-=', '*=', '/=', '%=', '**=', '??=', '&=', '|=', '^=', '<<=', '>>='];

  static final BINARY_LEVELS:Array<Array<String>> = [
    ['|>'],
    ['??'],
    ['||'],
    ['&&'],
    ['|'],
    ['^'],
    ['&'],
    ['==', '!='],
    ['<', '<=', '>', '>=', 'is', 'in'],
    ['<<', '>>'],
    ['...'],
    ['+', '-'],
    ['*', '/', '%']
  ];

  public static function parse(source:String, file:String = 'script', lineOffset:Int = 0):Expr
  {
    final parser:Parser = new Parser(Lexer.tokenize(source, file), file, lineOffset);
    return parser.parseProgram();
  }

  var types:Array<Int>;

  var lines:Array<Int>;

  var texts:Array<String>;

  var pos:Int = 0;

  var file:String;

  var lineOffset:Int;

  public function new(tokens:Tokens, file:String, lineOffset:Int = 0)
  {
    this.types = tokens.types;
    this.lines = tokens.lines;
    this.texts = tokens.texts;
    this.file = file;
    this.lineOffset = lineOffset;
  }

  public function parseProgram():Expr
  {
    final line:Int = currentLine();
    final body:Array<Expr> = [];
    while (types[pos] != Lexer.EOF) body.push(parseStatement());
    return make(EBlock(body), line);
  }

  inline function currentLine():Int
  {
    return lines[pos] + lineOffset;
  }

  inline function make(e:ExprDef, line:Int):Expr
  {
    return {e: e, line: line};
  }

  inline function peekPunct(text:String, offset:Int = 0):Bool
  {
    return types[pos + offset] == Lexer.PUNCT && texts[pos + offset] == text;
  }

  inline function peekWord(text:String, offset:Int = 0):Bool
  {
    return types[pos + offset] == Lexer.IDENT && texts[pos + offset] == text;
  }

  function acceptPunct(text:String):Bool
  {
    if (!peekPunct(text)) return false;
    pos++;
    return true;
  }

  function acceptWord(text:String):Bool
  {
    if (!peekWord(text)) return false;
    pos++;
    return true;
  }

  function expectPunct(text:String):Void
  {
    if (!acceptPunct(text)) unexpected('"' + text + '"');
  }

  function expectIdent():String
  {
    if (types[pos] != Lexer.IDENT || KEYWORDS.contains(texts[pos])) unexpected('an identifier');
    return texts[pos++];
  }

  function expectName():String
  {
    if (types[pos] != Lexer.IDENT) unexpected('a name');
    return texts[pos++];
  }

  function unexpected(expected:String):Dynamic
  {
    final found:String = types[pos] == Lexer.EOF ? 'end of file' : '"' + texts[pos] + '"';
    throw new MSError('Expected ' + expected + ' but found ' + found, file, currentLine());
  }

  function skipSemicolons():Void
  {
    while (acceptPunct(';')) {}
  }

  function parseStatement():Expr
  {
    final line:Int = currentLine();
    if (types[pos] == Lexer.IDENT)
    {
      switch (texts[pos])
      {
        case 'var', 'let', 'const':
          final constant:Bool = texts[pos] == 'const';
          pos++;
          final decls:Array<VarDecl> = [];
          do
          {
            if (peekPunct('[') || peekPunct('{'))
            {
              final pattern:Pattern = parsePattern();
              expectPunct('=');
              decls.push({name: '', value: parseExpr(), constant: constant, pattern: pattern});
              continue;
            }
            final name:String = expectIdent();
            skipTypeHint();
            final value:Null<Expr> = acceptPunct('=') ? parseExpr() : null;
            decls.push({name: name, value: value, constant: constant});
          }
          while (acceptPunct(','));
          skipSemicolons();
          return make(EVar(decls), line);

        case 'fun', 'function' if (types[pos + 1] == Lexer.IDENT):
          pos++;
          final decl:FunctionDecl = parseFunctionRest(expectIdent(), false);
          skipSemicolons();
          return make(EFunDecl(decl), line);

        case 'enum' if (types[pos + 1] == Lexer.IDENT && peekPunct('{', 2)):
          pos++;
          final name:String = expectIdent();
          expectPunct('{');
          final values:Array<EnumValue> = [];
          while (!acceptPunct('}'))
          {
            final valueName:String = expectName();
            values.push({name: valueName, value: acceptPunct('=') ? parseExpr() : null});
            if (!acceptPunct(',') && !acceptPunct(';'))
            {
              expectPunct('}');
              break;
            }
          }
          skipSemicolons();
          return make(EEnum(name, values), line);

        case 'class':
          pos++;
          final decl:ClassDecl = parseClass();
          skipSemicolons();
          return make(EClass(decl), line);

        case 'if':
          pos++;
          expectPunct('(');
          final cond:Expr = parseExpr();
          expectPunct(')');
          final then:Expr = parseStatement();
          final otherwise:Null<Expr> = acceptWord('else') ? parseStatement() : null;
          return make(EIf(cond, then, otherwise), line);

        case 'while':
          pos++;
          expectPunct('(');
          final cond:Expr = parseExpr();
          expectPunct(')');
          return make(EWhile(cond, parseStatement()), line);

        case 'do':
          pos++;
          final body:Expr = parseStatement();
          if (!acceptWord('while')) unexpected('"while"');
          expectPunct('(');
          final cond:Expr = parseExpr();
          expectPunct(')');
          skipSemicolons();
          return make(EDoWhile(body, cond), line);

        case 'for':
          pos++;
          expectPunct('(');
          var key:Null<String> = null;
          var value:String = expectIdent();
          if (acceptPunct(','))
          {
            key = value;
            value = expectIdent();
          }
          if (!acceptWord('in')) unexpected('"in"');
          final iterable:Expr = parseExpr();
          expectPunct(')');
          return make(EFor(key, value, iterable, parseStatement()), line);

        case 'return':
          pos++;
          final value:Null<Expr> = endsStatement() ? null : parseExpr();
          skipSemicolons();
          return make(EReturn(value), line);

        case 'break':
          pos++;
          skipSemicolons();
          return make(EBreak, line);

        case 'continue':
          pos++;
          skipSemicolons();
          return make(EContinue, line);

        case 'throw':
          pos++;
          final value:Expr = parseExpr();
          skipSemicolons();
          return make(EThrow(value), line);

        case 'defer' if (pos + 1 < types.length && (types[pos + 1] == Lexer.IDENT || peekPunct('{', 1)) && lines[pos] == lines[pos + 1]):
          pos++;
          final body:Expr = parseStatement();
          return make(EDefer(body), line);

        case 'try':
          pos++;
          final body:Expr = parseStatement();
          var catchName:Null<String> = null;
          var catchBody:Null<Expr> = null;
          var finallyBody:Null<Expr> = null;
          if (acceptWord('catch'))
          {
            if (acceptPunct('('))
            {
              catchName = expectIdent();
              expectPunct(')');
            }
            catchBody = parseStatement();
          }
          if (acceptWord('finally')) finallyBody = parseStatement();
          if (catchBody == null && finallyBody == null) unexpected('"catch" or "finally"');
          return make(ETry(body, catchName, catchBody, finallyBody), line);

        case 'switch':
          pos++;
          return parseSwitch(line);

        case 'import':
          pos++;
          return parseImport(line);

        default:
      }
    }

    if (peekPunct('{'))
    {
      pos++;
      final body:Array<Expr> = [];
      while (!acceptPunct('}'))
      {
        if (types[pos] == Lexer.EOF) unexpected('"}"');
        body.push(parseStatement());
      }
      skipSemicolons();
      return make(EBlock(body), line);
    }

    if (acceptPunct(';')) return make(EBlock([]), line);

    final expr:Expr = parseExpr();
    skipSemicolons();
    return expr;
  }

  function endsStatement():Bool
  {
    return types[pos] == Lexer.EOF || peekPunct(';') || peekPunct('}') || peekWord('case') || peekWord('default');
  }

  function parsePattern():Pattern
  {
    if (acceptPunct('['))
    {
      final names:Array<Null<String>> = [];
      var rest:Null<String> = null;
      while (!acceptPunct(']'))
      {
        if (acceptPunct('...'))
        {
          rest = expectIdent();
          acceptPunct(',');
          expectPunct(']');
          break;
        }
        if (peekPunct(',')) names.push(null);
        else names.push(expectIdent());
        if (!acceptPunct(','))
        {
          expectPunct(']');
          break;
        }
      }
      return PArray(names, rest);
    }
    expectPunct('{');
    final fields:Array<PatternField> = [];
    var rest:Null<String> = null;
    while (!acceptPunct('}'))
    {
      if (acceptPunct('...'))
      {
        rest = expectIdent();
        acceptPunct(',');
        expectPunct('}');
        break;
      }
      final key:String = types[pos] == Lexer.STRING ? texts[pos++] : expectName();
      final name:String = acceptPunct(':') ? expectIdent() : key;
      final value:Null<Expr> = acceptPunct('=') ? parseExpr() : null;
      fields.push({key: key, name: name, value: value});
      if (!acceptPunct(','))
      {
        expectPunct('}');
        break;
      }
    }
    return PObject(fields, rest);
  }

  function parseImport(line:Int):Expr
  {
    if (types[pos] == Lexer.STRING)
    {
      final path:String = texts[pos++];
      final alias:Null<String> = acceptWord('as') ? expectIdent() : null;
      skipSemicolons();
      return make(EImport(path, alias, true), line);
    }
    final parts:Array<String> = [expectName()];
    while (acceptPunct('.'))
    {
      if (acceptPunct('*'))
      {
        parts.push('*');
        break;
      }
      parts.push(expectName());
    }
    final alias:Null<String> = acceptWord('as') ? expectIdent() : null;
    skipSemicolons();
    return make(EImport(parts.join('.'), alias, false), line);
  }

  function parseSwitch(line:Int):Expr
  {
    expectPunct('(');
    final subject:Expr = parseExpr();
    expectPunct(')');
    expectPunct('{');
    final cases:Array<SwitchCase> = [];
    var defaultBody:Null<Array<Expr>> = null;
    while (!acceptPunct('}'))
    {
      if (acceptWord('case'))
      {
        final values:Array<Expr> = [parseExpr()];
        while (acceptPunct(',')) values.push(parseExpr());
        expectPunct(':');
        cases.push({values: values, body: parseCaseBody()});
      }
      else if (acceptWord('default'))
      {
        expectPunct(':');
        defaultBody = parseCaseBody();
      }
      else
      {
        unexpected('"case" or "default"');
      }
    }
    return make(ESwitch(subject, cases, defaultBody), line);
  }

  function parseCaseBody():Array<Expr>
  {
    final body:Array<Expr> = [];
    while (!peekWord('case') && !peekWord('default') && !peekPunct('}'))
    {
      if (types[pos] == Lexer.EOF) unexpected('"}"');
      body.push(parseStatement());
    }
    return body;
  }

  function parseClass():ClassDecl
  {
    final name:String = expectIdent();
    final parent:Null<Expr> = acceptWord('extends') ? parsePostfix(parsePrimaryNoCall()) : null;
    final decl:ClassDecl = {name: name, parent: parent, fields: [], methods: []};
    expectPunct('{');
    while (!acceptPunct('}'))
    {
      if (types[pos] == Lexer.EOF) unexpected('"}"');
      if (acceptPunct(';')) continue;
      final isStatic:Bool = acceptWord('static');
      if ((peekWord('get') || peekWord('set')) && types[pos + 1] == Lexer.IDENT && peekPunct('(', 2))
      {
        final isGetter:Bool = texts[pos] == 'get';
        pos++;
        final accessorName:String = expectName();
        final accessor:FunctionDecl = parseFunctionRest(accessorName, false);
        if (isGetter)
        {
          if (decl.getters == null) decl.getters = [];
          decl.getters.push(accessor);
        }
        else
        {
          if (decl.setters == null) decl.setters = [];
          decl.setters.push(accessor);
        }
        skipSemicolons();
        continue;
      }
      if (acceptWord('var') || acceptWord('let') || acceptWord('const'))
      {
        do
        {
          final fieldName:String = expectIdent();
          skipTypeHint();
          final value:Null<Expr> = acceptPunct('=') ? parseExpr() : null;
          decl.fields.push({name: fieldName, value: value, isStatic: isStatic});
        }
        while (acceptPunct(','));
        skipSemicolons();
        continue;
      }
      if (!acceptWord('fun') && !acceptWord('function')) unexpected('"var" or "fun"');
      final methodName:String = expectName();
      final method:FunctionDecl = parseFunctionRest(methodName, false);
      method.isStatic = isStatic;
      decl.methods.push(method);
      skipSemicolons();
    }
    return decl;
  }

  function skipTypeHint():Void
  {
    if (!acceptPunct(':')) return;
    skipType();
  }

  function skipType():Void
  {
    acceptPunct('?');
    if (acceptPunct('('))
    {
      var depth:Int = 1;
      while (depth > 0)
      {
        if (types[pos] == Lexer.EOF) unexpected('")"');
        if (peekPunct('(')) depth++;
        else if (peekPunct(')')) depth--;
        pos++;
      }
    }
    else if (acceptPunct('{'))
    {
      var depth:Int = 1;
      while (depth > 0)
      {
        if (types[pos] == Lexer.EOF) unexpected('"}"');
        if (peekPunct('{')) depth++;
        else if (peekPunct('}')) depth--;
        pos++;
      }
    }
    else
    {
      expectName();
      while (acceptPunct('.')) expectName();
      if (acceptPunct('<'))
      {
        var depth:Int = 1;
        while (depth > 0)
        {
          if (types[pos] == Lexer.EOF) unexpected('">"');
          if (peekPunct('<')) depth++;
          else if (peekPunct('>')) depth--;
          else if (peekPunct('>>')) depth -= 2;
          pos++;
        }
      }
    }
    if (peekPunct('-') && peekPunct('>', 1))
    {
      pos += 2;
      skipType();
    }
  }

  function parseParams():Array<Param>
  {
    final params:Array<Param> = [];
    expectPunct('(');
    if (!acceptPunct(')'))
    {
      do
      {
        final rest:Bool = acceptPunct('...');
        acceptPunct('?');
        final name:String = expectIdent();
        skipTypeHint();
        final value:Null<Expr> = acceptPunct('=') ? parseExpr() : null;
        params.push({name: name, value: value, rest: rest});
      }
      while (acceptPunct(','));
      expectPunct(')');
    }
    return params;
  }

  function parseFunctionRest(name:Null<String>, arrow:Bool):FunctionDecl
  {
    final params:Array<Param> = parseParams();
    skipTypeHint();
    final line:Int = currentLine();
    final body:Expr = if (acceptPunct('=>'))
    {
      final value:Expr = parseExpr();
      make(EReturn(value), line);
    }
    else
    {
      parseBlockBody();
    }
    return {name: name, params: params, body: body, arrow: arrow, isStatic: false};
  }

  function parseBlockBody():Expr
  {
    final line:Int = currentLine();
    expectPunct('{');
    final body:Array<Expr> = [];
    while (!acceptPunct('}'))
    {
      if (types[pos] == Lexer.EOF) unexpected('"}"');
      body.push(parseStatement());
    }
    return make(EBlock(body), line);
  }

  public function parseExpr():Expr
  {
    return parseAssign();
  }

  function parseAssign():Expr
  {
    final line:Int = currentLine();
    final left:Expr = parseTernary();
    if (types[pos] == Lexer.PUNCT && ASSIGN_OPS.contains(texts[pos]))
    {
      final op:String = texts[pos++];
      switch (left.e)
      {
        case EIdent(_), EField(_, _, _), EIndex(_, _, _):
        default:
          throw new MSError('Invalid assignment target', file, line);
      }
      return make(EAssign(op, left, parseAssign()), line);
    }
    return left;
  }

  function parseTernary():Expr
  {
    final line:Int = currentLine();
    final cond:Expr = parseBinary(0);
    if (acceptPunct('?'))
    {
      final then:Expr = parseAssign();
      expectPunct(':');
      return make(ETernary(cond, then, parseAssign()), line);
    }
    return cond;
  }

  function parseBinary(level:Int):Expr
  {
    if (level >= BINARY_LEVELS.length) return parsePower();
    final ops:Array<String> = BINARY_LEVELS[level];
    var left:Expr = parseBinary(level + 1);
    while (true)
    {
      final line:Int = currentLine();
      final isOp:Bool = (types[pos] == Lexer.PUNCT || (types[pos] == Lexer.IDENT && (texts[pos] == 'is' || texts[pos] == 'in')))
        && ops.contains(texts[pos]);
      if (!isOp) break;
      final op:String = texts[pos++];
      final right:Expr = parseBinary(level + 1);
      if (op == '|>')
      {
        left = switch (right.e)
        {
          case ECall(target, args): make(ECall(target, [left].concat(args)), line);
          default: make(ECall(right, [left]), line);
        }
        continue;
      }
      left = op == '...' ? make(ERange(left, right), line) : make(EBinop(op, left, right), line);
    }
    return left;
  }

  function parsePower():Expr
  {
    final line:Int = currentLine();
    final base:Expr = parseUnary();
    if (acceptPunct('**')) return make(EBinop('**', base, parseUnary()), line);
    return base;
  }

  function parseUnary():Expr
  {
    final line:Int = currentLine();
    if (types[pos] == Lexer.PUNCT)
    {
      switch (texts[pos])
      {
        case '-', '!', '~':
          final op:String = texts[pos++];
          return make(EUnop(op, true, parseUnary()), line);
        case '+':
          pos++;
          return parseUnary();
        case '++', '--':
          final op:String = texts[pos++];
          return make(EUnop(op, true, parseUnary()), line);
        default:
      }
    }
    return parsePostfix(parsePrimary());
  }

  function parsePostfix(target:Expr):Expr
  {
    var expr:Expr = target;
    while (true)
    {
      final line:Int = currentLine();
      if (acceptPunct('.'))
      {
        expr = make(EField(expr, expectName(), false), line);
      }
      else if (acceptPunct('?.'))
      {
        if (peekPunct('('))
        {
          expr = make(ESafeCall(expr, parseArgs()), line);
        }
        else if (acceptPunct('['))
        {
          final index:Expr = parseExpr();
          expectPunct(']');
          expr = make(EIndex(expr, index, true), line);
        }
        else
        {
          expr = make(EField(expr, expectName(), true), line);
        }
      }
      else if (acceptPunct('['))
      {
        final index:Expr = parseExpr();
        expectPunct(']');
        expr = make(EIndex(expr, index, false), line);
      }
      else if (peekPunct('('))
      {
        expr = make(ECall(expr, parseArgs()), line);
      }
      else if (peekPunct('++') || peekPunct('--'))
      {
        expr = make(EUnop(texts[pos++], false, expr), line);
      }
      else
      {
        break;
      }
    }
    return expr;
  }

  function parseArgs():Array<Expr>
  {
    expectPunct('(');
    final args:Array<Expr> = [];
    if (acceptPunct(')')) return args;
    do
    {
      if (peekPunct(')')) break;
      if (acceptPunct('...')) args.push(make(ESpread(parseExpr()), currentLine()));
      else args.push(parseExpr());
    }
    while (acceptPunct(','));
    expectPunct(')');
    return args;
  }

  function parsePrimary():Expr
  {
    final line:Int = currentLine();
    if (peekWord('new'))
    {
      pos++;
      var target:Expr = make(EIdent(expectName()), line);
      while (acceptPunct('.')) target = make(EField(target, expectName(), false), line);
      final args:Array<Expr> = peekPunct('(') ? parseArgs() : [];
      return make(ENew(target, args), line);
    }
    return parsePrimaryNoCall();
  }

  function parsePrimaryNoCall():Expr
  {
    final line:Int = currentLine();
    final type:Int = types[pos];
    final text:String = texts[pos];

    if (type == Lexer.NUMBER)
    {
      pos++;
      return make(EConst(parseNumber(text, line)), line);
    }

    if (type == Lexer.STRING)
    {
      pos++;
      return parseStringLiteral(text, line);
    }

    if (type == Lexer.IDENT)
    {
      switch (text)
      {
        case 'true':
          pos++;
          return make(EConst(CBool(true)), line);
        case 'false':
          pos++;
          return make(EConst(CBool(false)), line);
        case 'null':
          pos++;
          return make(EConst(CNull), line);
        case 'this':
          pos++;
          return make(EThis, line);
        case 'super':
          pos++;
          return make(ESuper, line);
        case 'match' if (peekPunct('(', 1)):
          final saved:Int = pos;
          pos++;
          expectPunct('(');
          final subject:Expr = parseExpr();
          expectPunct(')');
          if (!peekPunct('{'))
          {
            pos = saved + 1;
            return make(EIdent('match'), line);
          }
          return parseMatchBody(subject, line);
        case 'fun', 'function':
          pos++;
          final name:Null<String> = types[pos] == Lexer.IDENT ? expectIdent() : null;
          return make(EFunction(parseFunctionRest(name, false)), line);
        default:
          if (peekPunct('=>', 1) && !KEYWORDS.contains(text))
          {
            pos += 2;
            final body:Expr = parseArrowBody();
            return make(EFunction({name: null, params: [{name: text, value: null, rest: false}], body: body, arrow: true, isStatic: false}), line);
          }
          return make(EIdent(expectIdent()), line);
      }
    }

    if (type == Lexer.PUNCT)
    {
      switch (text)
      {
        case '(':
          if (isArrowAhead())
          {
            final params:Array<Param> = parseParams();
            expectPunct('=>');
            final body:Expr = parseArrowBody();
            return make(EFunction({name: null, params: params, body: body, arrow: true, isStatic: false}), line);
          }
          pos++;
          final inner:Expr = parseExpr();
          expectPunct(')');
          return inner;
        case '[':
          pos++;
          final items:Array<Expr> = [];
          while (!acceptPunct(']'))
          {
            if (acceptPunct('...')) items.push(make(ESpread(parseExpr()), currentLine()));
            else items.push(parseExpr());
            if (!acceptPunct(','))
            {
              expectPunct(']');
              break;
            }
          }
          return make(EArray(items), line);
        case '{':
          pos++;
          final fields:Array<ObjectField> = [];
          while (!acceptPunct('}'))
          {
            if (acceptPunct('...'))
            {
              fields.push({key: '...', value: parseExpr()});
              if (!acceptPunct(','))
              {
                expectPunct('}');
                break;
              }
              continue;
            }
            final key:String = if (types[pos] == Lexer.STRING || types[pos] == Lexer.IDENT || types[pos] == Lexer.NUMBER) texts[pos++] else unexpected('a key');
            if (acceptPunct(':')) fields.push({key: key, value: parseExpr()});
            else fields.push({key: key, value: make(EIdent(key), line)});
            if (!acceptPunct(','))
            {
              expectPunct('}');
              break;
            }
          }
          return make(EObject(fields), line);
        default:
      }
    }

    return unexpected('an expression');
  }

  function parseMatchBody(subject:Expr, line:Int):Expr
  {
    expectPunct('{');
    final cases:Array<MatchCase> = [];
    var fallback:Null<Expr> = null;
    while (!acceptPunct('}'))
    {
      if (types[pos] == Lexer.EOF) unexpected('"}"');
      if (peekWord('_') || peekWord('default'))
      {
        pos++;
        expectPunct('=>');
        fallback = parseExpr();
      }
      else
      {
        final values:Array<Expr> = [parseTernary()];
        while (acceptPunct(',')) values.push(parseTernary());
        final guard:Null<Expr> = acceptWord('if') ? parseTernary() : null;
        expectPunct('=>');
        cases.push({values: values, guard: guard, value: parseExpr()});
      }
      while (acceptPunct(',') || acceptPunct(';')) {}
    }
    return make(EMatch(subject, cases, fallback), line);
  }

  function parseArrowBody():Expr
  {
    final line:Int = currentLine();
    if (peekPunct('{')) return parseBlockBody();
    return make(EReturn(parseExpr()), line);
  }

  function isArrowAhead():Bool
  {
    var depth:Int = 0;
    var index:Int = pos;
    while (types[index] != Lexer.EOF)
    {
      if (types[index] == Lexer.PUNCT)
      {
        final text:String = texts[index];
        if (text == '(' || text == '[' || text == '{') depth++;
        else if (text == ')' || text == ']' || text == '}')
        {
          depth--;
          if (depth == 0) return types[index + 1] == Lexer.PUNCT && texts[index + 1] == '=>';
        }
      }
      index++;
    }
    return false;
  }

  function parseNumber(text:String, line:Int):Const
  {
    final clean:String = StringTools.replace(text, '_', '');
    if (StringTools.startsWith(clean, '0x') || StringTools.startsWith(clean, '0X'))
    {
      final value:Null<Int> = Std.parseInt(clean);
      if (value == null) throw new MSError('Invalid number ' + text, file, line);
      return CInt(value);
    }
    if (clean.indexOf('.') >= 0 || clean.indexOf('e') >= 0 || clean.indexOf('E') >= 0) return CFloat(Std.parseFloat(clean));
    final value:Null<Int> = Std.parseInt(clean);
    if (value == null || (clean.length > 9 && Std.string(value) != clean)) return CFloat(Std.parseFloat(clean));
    return CInt(value);
  }

  function parseStringLiteral(raw:String, line:Int):Expr
  {
    final parts:Array<Expr> = [];
    var buffer:StringBuf = new StringBuf();
    var index:Int = 0;
    var currentLine:Int = line;
    final length:Int = raw.length;
    while (index < length)
    {
      final c:Int = StringTools.fastCodeAt(raw, index);
      if (c == '\\'.code && index + 1 < length)
      {
        final next:Int = StringTools.fastCodeAt(raw, index + 1);
        index += 2;
        switch (next)
        {
          case 'n'.code:
            buffer.addChar('\n'.code);
          case 't'.code:
            buffer.addChar('\t'.code);
          case 'r'.code:
            buffer.addChar('\r'.code);
          case '0'.code:
            buffer.addChar(0);
          case 'u'.code if (index < length && StringTools.fastCodeAt(raw, index) == '{'.code):
            final close:Int = raw.indexOf('}', index);
            if (close < 0) throw new MSError('Invalid unicode escape', file, currentLine);
            final codePoint:Null<Int> = Std.parseInt('0x' + raw.substring(index + 1, close));
            if (codePoint == null) throw new MSError('Invalid unicode escape', file, currentLine);
            buffer.addChar(codePoint);
            index = close + 1;
          case 'x'.code if (index + 2 <= length):
            final value:Null<Int> = Std.parseInt('0x' + raw.substr(index, 2));
            if (value == null) throw new MSError('Invalid hex escape', file, currentLine);
            buffer.addChar(value);
            index += 2;
          case '\n'.code:
            currentLine++;
          default:
            buffer.addChar(next);
        }
        continue;
      }
      if (c == '$'.code && index + 1 < length && StringTools.fastCodeAt(raw, index + 1) == '{'.code)
      {
        final start:Int = index + 2;
        var depth:Int = 1;
        var cursor:Int = start;
        while (cursor < length && depth > 0)
        {
          final inner:Int = StringTools.fastCodeAt(raw, cursor);
          if (inner == '{'.code) depth++;
          else if (inner == '}'.code) depth--;
          else if (inner == '"'.code || inner == "'".code)
          {
            cursor++;
            while (cursor < length && StringTools.fastCodeAt(raw, cursor) != inner)
            {
              if (StringTools.fastCodeAt(raw, cursor) == '\\'.code) cursor++;
              cursor++;
            }
          }
          if (depth > 0) cursor++;
        }
        if (depth > 0) throw new MSError('Unterminated interpolation', file, currentLine);
        if (buffer.length > 0) parts.push(make(EConst(CString(buffer.toString())), line));
        buffer = new StringBuf();
        final code:String = raw.substring(start, cursor);
        final inner:Parser = new Parser(Lexer.tokenize(code, file), file, currentLine - 1);
        final expr:Expr = inner.parseExpr();
        if (inner.types[inner.pos] != Lexer.EOF) inner.unexpected('"}"');
        parts.push(expr);
        for (i in start...cursor) if (StringTools.fastCodeAt(raw, i) == '\n'.code) currentLine++;
        index = cursor + 1;
        continue;
      }
      if (c == '\n'.code) currentLine++;
      buffer.addChar(c);
      index++;
    }

    if (parts.length == 0) return make(EConst(CString(buffer.toString())), line);
    if (buffer.length > 0) parts.push(make(EConst(CString(buffer.toString())), line));
    return make(EInterp(parts), line);
  }
}
