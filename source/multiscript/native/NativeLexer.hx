package multiscript.native;

#if cpp
import multiscript.Lexer.Tokens;

@:build(multiscript.native.NativeMacro.embed())
class NativeLexer
{
  public static function tokenize(source:String, file:String):Tokens
  {
    final tokens:Tokens = new Tokens();
    final types:Array<Int> = tokens.types;
    final lines:Array<Int> = tokens.lines;
    final texts:Array<String> = tokens.texts;
    final error:Array<Int> = [];
    final status:Int = untyped __cpp__('multiscript_native::lex({0}, {1}, {2}, {3}, {4})', source, types, lines, texts, error);
    if (status != 0)
    {
      final message:String = switch (error[0])
      {
        case 1: 'Unterminated comment';
        case 2: 'Unterminated string';
        default: 'Unexpected character "' + String.fromCharCode(error[2]) + '"';
      }
      throw new multiscript.MSError(message, file, error[1]);
    }
    return tokens;
  }

  public static function hash(bytes:haxe.io.Bytes, length:Int):Int
  {
    final data:haxe.io.BytesData = bytes.getData();
    return untyped __cpp__('multiscript_native::fnv1a((const unsigned char *){0}->getBase(), {1})', data, length);
  }
}
#end
