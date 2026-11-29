package multiscript;

import haxe.io.Bytes;
import haxe.io.BytesOutput;
import multiscript.Ast.Expr;

class Binary
{
  public static inline final VERSION:Int = 1;

  static inline final FLAG_COMPRESSED:Int = 1;

  static inline final HEADER_SIZE:Int = 13;

  public static function isBinary(bytes:Bytes):Bool
  {
    return bytes != null && bytes.length >= HEADER_SIZE && bytes.get(0) == 'M'.code && bytes.get(1) == 'S'.code && bytes.get(2) == 'S'.code
      && bytes.get(3) == 0x1A;
  }

  public static function encode(program:Expr, compress:Bool = true):Bytes
  {
    final serializer:haxe.Serializer = new haxe.Serializer();
    serializer.useEnumIndex = true;
    serializer.serialize(program);
    var payload:Bytes = Bytes.ofString(serializer.toString());
    var flags:Int = 0;
    #if (sys || cpp || hl || neko)
    if (compress)
    {
      payload = haxe.zip.Compress.run(payload, 9);
      flags |= FLAG_COMPRESSED;
    }
    #end
    final output:BytesOutput = new BytesOutput();
    output.writeByte('M'.code);
    output.writeByte('S'.code);
    output.writeByte('S'.code);
    output.writeByte(0x1A);
    output.writeByte(VERSION);
    output.writeInt32(hash(payload, payload.length));
    output.writeInt32(payload.length);
    output.writeByte(flags);
    output.writeBytes(payload, 0, payload.length);
    return output.getBytes();
  }

  public static function decode(bytes:Bytes, file:String):Expr
  {
    if (!isBinary(bytes)) throw new MSError('Not a compiled MultiScript file', file, 0);
    final version:Int = bytes.get(4);
    if (version != VERSION) throw new MSError('Unsupported .mss version ' + version, file, 0);
    final checksum:Int = bytes.getInt32(5);
    final length:Int = bytes.getInt32(9);
    final flags:Int = bytes.get(HEADER_SIZE);
    if (HEADER_SIZE + 1 + length > bytes.length) throw new MSError('Truncated .mss file', file, 0);
    var payload:Bytes = bytes.sub(HEADER_SIZE + 1, length);
    if (hash(payload, payload.length) != checksum) throw new MSError('Corrupted .mss file', file, 0);
    if (flags & FLAG_COMPRESSED != 0)
    {
      #if (sys || cpp || hl || neko)
      payload = haxe.zip.Uncompress.run(payload);
      #else
      throw new MSError('Compressed .mss files are not supported on this target', file, 0);
      #end
    }
    final unserializer:haxe.Unserializer = new haxe.Unserializer(payload.toString());
    return unserializer.unserialize();
  }

  public static function hash(bytes:Bytes, length:Int):Int
  {
    #if cpp
    if (Lexer.useNative) return multiscript.native.NativeLexer.hash(bytes, length);
    #end
    var value:haxe.Int32 = cast 0x811C9DC5;
    final prime:haxe.Int32 = 16777619;
    for (i in 0...length)
    {
      value = value ^ bytes.get(i);
      value = value * prime;
    }
    return value;
  }
}
