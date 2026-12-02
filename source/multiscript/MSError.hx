package multiscript;

class MSError extends haxe.Exception
{
  public var file(default, null):String;

  public var line(default, null):Int;

  public var reason(default, null):String;

  public var scriptStack:Null<Array<String>> = null;

  public function describe():String
  {
    if (scriptStack == null || scriptStack.length == 0) return message;
    return message + '\n' + [for (entry in scriptStack) '  at ' + entry].join('\n');
  }

  public function new(reason:String, file:String, line:Int, ?previous:haxe.Exception)
  {
    super(file + ':' + line + ': ' + reason, previous);
    this.reason = reason;
    this.file = file;
    this.line = line;
  }
}

class MSThrow extends haxe.Exception
{
  public var value(default, null):Dynamic;

  public var scriptStack:Null<Array<String>> = null;

  public function new(value:Dynamic)
  {
    super(Std.string(value));
    this.value = value;
  }
}
