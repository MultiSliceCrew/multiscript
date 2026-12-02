package multiscript;

class Tokens
{
  public var types:Array<Int>;

  public var lines:Array<Int>;

  public var texts:Array<String>;

  public function new()
  {
    types = [];
    lines = [];
    texts = [];
  }
}

class Lexer
{
  public static inline final EOF:Int = 0;

  public static inline final IDENT:Int = 1;

  public static inline final NUMBER:Int = 2;

  public static inline final STRING:Int = 3;

  public static inline final PUNCT:Int = 5;

  static final PUNCT3:Array<String> = ['...', '**=', '??=', '<<=', '>>='];

  static final PUNCT2:Array<String> = [
    '|>', '=>', '==', '!=', '<=', '>=', '&&', '||', '??', '?.', '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '++', '--', '**', '<<', '>>'
  ];

  static final PUNCT1:String = '+-*/%=<>!&|^~?:.,;()[]{}@';

  public static var useNative:Bool = true;

  public static function tokenize(source:String, file:String):Tokens
  {
    #if cpp
    if (useNative) return multiscript.native.NativeLexer.tokenize(source, file);
    #end
    return new Lexer(source, file).run();
  }

  var source:String;

  var file:String;

  var pos:Int = 0;

  var line:Int = 1;

  var length:Int;

  var tokens:Tokens = new Tokens();

  public function new(source:String, file:String)
  {
    this.source = source;
    this.file = file;
    this.length = source.length;
  }

  inline function code(index:Int):Int
  {
    return index < length ? StringTools.fastCodeAt(source, index) : 0;
  }

  static inline function isIdentStart(c:Int):Bool
  {
    return (c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || c == '_'.code || c >= 128;
  }

  static inline function isDigit(c:Int):Bool
  {
    return c >= '0'.code && c <= '9'.code;
  }

  static inline function isHex(c:Int):Bool
  {
    return isDigit(c) || (c >= 'a'.code && c <= 'f'.code) || (c >= 'A'.code && c <= 'F'.code);
  }

  function push(type:Int, text:String, tokenLine:Int):Void
  {
    tokens.types.push(type);
    tokens.lines.push(tokenLine);
    tokens.texts.push(text);
  }

  public function run():Tokens
  {
    if (code(0) == '#'.code && code(1) == '!'.code)
    {
      while (pos < length && code(pos) != '\n'.code) pos++;
    }

    while (true)
    {
      skipSpace();
      if (pos >= length)
      {
        push(EOF, '', line);
        return tokens;
      }

      final c:Int = code(pos);
      final start:Int = pos;
      final startLine:Int = line;

      if (isIdentStart(c))
      {
        pos++;
        while (pos < length && (isIdentStart(code(pos)) || isDigit(code(pos)))) pos++;
        push(IDENT, source.substring(start, pos), startLine);
        continue;
      }

      if (isDigit(c))
      {
        readNumber();
        push(NUMBER, source.substring(start, pos), startLine);
        continue;
      }

      if (c == '"'.code || c == "'".code)
      {
        pos++;
        readString(c, startLine);
        push(STRING, source.substring(start + 1, pos - 1), startLine);
        continue;
      }

      final punct:Null<String> = matchPunct();
      if (punct == null) throw new MSError('Unexpected character "' + String.fromCharCode(c) + '"', file, line);
      pos += punct.length;
      push(PUNCT, punct, startLine);
    }
  }

  function skipSpace():Void
  {
    while (pos < length)
    {
      final c:Int = code(pos);
      if (c == '\n'.code)
      {
        line++;
        pos++;
      }
      else if (c == ' '.code || c == '\t'.code || c == '\r'.code)
      {
        pos++;
      }
      else if (c == '/'.code && code(pos + 1) == '/'.code)
      {
        while (pos < length && code(pos) != '\n'.code) pos++;
      }
      else if (c == '/'.code && code(pos + 1) == '*'.code)
      {
        final startLine:Int = line;
        pos += 2;
        while (pos < length && !(code(pos) == '*'.code && code(pos + 1) == '/'.code))
        {
          if (code(pos) == '\n'.code) line++;
          pos++;
        }
        if (pos >= length) throw new MSError('Unterminated comment', file, startLine);
        pos += 2;
      }
      else
      {
        break;
      }
    }
  }

  function readNumber():Void
  {
    if (code(pos) == '0'.code && (code(pos + 1) == 'x'.code || code(pos + 1) == 'X'.code))
    {
      pos += 2;
      while (pos < length && (isHex(code(pos)) || code(pos) == '_'.code)) pos++;
      return;
    }
    while (pos < length && (isDigit(code(pos)) || code(pos) == '_'.code)) pos++;
    if (code(pos) == '.'.code && isDigit(code(pos + 1)))
    {
      pos++;
      while (pos < length && (isDigit(code(pos)) || code(pos) == '_'.code)) pos++;
    }
    if (code(pos) == 'e'.code || code(pos) == 'E'.code)
    {
      var next:Int = pos + 1;
      if (code(next) == '+'.code || code(next) == '-'.code) next++;
      if (isDigit(code(next)))
      {
        pos = next;
        while (pos < length && isDigit(code(pos))) pos++;
      }
    }
  }

  function readString(quote:Int, startLine:Int):Void
  {
    while (true)
    {
      if (pos >= length) throw new MSError('Unterminated string', file, startLine);
      final c:Int = code(pos);
      if (c == '\\'.code)
      {
        if (code(pos + 1) == '\n'.code) line++;
        pos += 2;
        continue;
      }
      if (c == '\n'.code) line++;
      if (c == quote)
      {
        pos++;
        return;
      }
      if (c == '$'.code && code(pos + 1) == '{'.code)
      {
        pos += 2;
        var depth:Int = 1;
        while (depth > 0)
        {
          if (pos >= length) throw new MSError('Unterminated string', file, startLine);
          final inner:Int = code(pos);
          if (inner == '\n'.code) line++;
          if (inner == '{'.code) depth++;
          else if (inner == '}'.code) depth--;
          else if (inner == '"'.code || inner == "'".code)
          {
            pos++;
            while (pos < length && code(pos) != inner)
            {
              if (code(pos) == '\\'.code) pos++;
              else if (code(pos) == '\n'.code) line++;
              pos++;
            }
          }
          pos++;
        }
        continue;
      }
      pos++;
    }
  }

  function matchPunct():Null<String>
  {
    if (pos + 3 <= length)
    {
      final three:String = source.substr(pos, 3);
      if (PUNCT3.contains(three)) return three;
    }
    if (pos + 2 <= length)
    {
      final two:String = source.substr(pos, 2);
      if (PUNCT2.contains(two)) return two;
    }
    final one:String = source.charAt(pos);
    return PUNCT1.indexOf(one) >= 0 ? one : null;
  }
}
