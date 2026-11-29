package multiscript;

import haxe.io.Bytes;
import multiscript.Ast.Expr;
import multiscript.MSError.MSThrow;
import multiscript.Values;

class MultiScript
{
  public static inline final VERSION:String = '1.1.0';

  public static final EXTENSIONS:Array<String> = ['ms', 'mss'];

  public static var sharedGlobals:Map<String, Dynamic> = new Map();

  public static var defaultPrint:String->Void = function(text:String):Void {
    #if sys
    Sys.println(text);
    #end
  };

  public var name(default, null):String;

  public var program(default, null):Expr;

  public var runtime(default, null):Runtime;

  public var executed(default, null):Bool = false;

  public var onPrint:Null<String->Void> = null;

  public var allowHaxeTypes:Bool = true;

  public var blockedTypes:Array<String> = [];

  public var importer:Null<String->Dynamic> = null;

  public var baseDirectory:Null<String> = null;

  var modules:Map<String, MSModule>;

  public static function isScriptFile(path:String):Bool
  {
    final dot:Int = path.lastIndexOf('.');
    return dot >= 0 && EXTENSIONS.contains(path.substr(dot + 1).toLowerCase());
  }

  public static function parse(source:String, name:String = 'script'):Expr
  {
    return Parser.parse(source, name);
  }

  public static function compile(source:String, name:String = 'script', compress:Bool = true):Bytes
  {
    return Binary.encode(Parser.parse(source, name), compress);
  }

  public static function fromSource(source:String, name:String = 'script'):MultiScript
  {
    return new MultiScript(Parser.parse(source, name), name);
  }

  public static function fromBytes(bytes:Bytes, name:String = 'script'):MultiScript
  {
    if (Binary.isBinary(bytes)) return new MultiScript(Binary.decode(bytes, name), name);
    return fromSource(bytes.toString(), name);
  }

  public static function fromData(data:Dynamic, name:String = 'script'):MultiScript
  {
    if (Std.isOfType(data, Bytes)) return fromBytes(data, name);
    return fromSource(Std.string(data), name);
  }

  #if sys
  public static function fromFile(path:String):MultiScript
  {
    final script:MultiScript = fromBytes(sys.io.File.getBytes(path), path);
    script.baseDirectory = haxe.io.Path.directory(path);
    return script;
  }
  #end

  public function new(program:Expr, name:String = 'script')
  {
    this.program = program;
    this.name = name;
    this.runtime = new Runtime(this, name);
    this.modules = new Map();
  }

  public function execute():Dynamic
  {
    final info:FunctionInfo = new Compiler(runtime, name).compileProgram(program);
    executed = true;
    return guard(() -> runtime.invokeInfo(info, null, null, []));
  }

  public function exists(key:String):Bool
  {
    return runtime.globals.exists(key);
  }

  public function get(key:String):Dynamic
  {
    return runtime.globals.get(key);
  }

  public function set(key:String, value:Dynamic):Void
  {
    runtime.globals.set(key, value);
  }

  public function call(key:String, ?args:Array<Dynamic>):Dynamic
  {
    final fn:Dynamic = runtime.globals.get(key);
    if (fn == null) return null;
    return guard(() -> runtime.callValue(fn, args == null ? [] : args));
  }

  public function callFunction(fn:Dynamic, ?args:Array<Dynamic>):Dynamic
  {
    return guard(() -> runtime.callValue(fn, args == null ? [] : args));
  }

  public function print(text:String):Void
  {
    if (onPrint != null) onPrint(text);
    else defaultPrint(text);
  }

  function guard(fn:Void->Dynamic):Dynamic
  {
    try
    {
      return fn();
    }
    catch (e:MSError)
    {
      runtime.flow = Runtime.FLOW_NONE;
      throw e;
    }
    catch (e:MSThrow)
    {
      runtime.flow = Runtime.FLOW_NONE;
      throw new MSError('Uncaught ' + runtime.stringify(e.value), name, runtime.line, e);
    }
    catch (e:haxe.Exception)
    {
      runtime.flow = Runtime.FLOW_NONE;
      throw new MSError(e.message, name, runtime.line, e);
    }
  }

  function loadModuleData(path:String):Null<{key:String, data:Dynamic}>
  {
    if (importer != null)
    {
      final data:Dynamic = importer(path);
      return data == null ? null : {key: path, data: data};
    }
    #if sys
    final candidates:Array<String> = [path, path + '.ms', path + '.mss'];
    for (candidate in candidates)
    {
      final full:String = baseDirectory == null || haxe.io.Path.isAbsolute(candidate) ? candidate : haxe.io.Path.join([baseDirectory, candidate]);
      if (sys.FileSystem.exists(full) && !sys.FileSystem.isDirectory(full))
      {
        return {key: haxe.io.Path.normalize(sys.FileSystem.absolutePath(full)), data: sys.io.File.getBytes(full)};
      }
    }
    #end
    return null;
  }

  public function importModule(path:String):MSModule
  {
    final loaded = loadModuleData(path);
    if (loaded == null) return runtime.error('Module "' + path + '" not found');
    final existing:Null<MSModule> = modules.get(loaded.key);
    if (existing != null) return existing;

    final child:MultiScript = fromData(loaded.data, path);
    child.onPrint = onPrint;
    child.allowHaxeTypes = allowHaxeTypes;
    child.blockedTypes = blockedTypes;
    child.importer = importer;
    child.modules = modules;
    #if sys
    child.baseDirectory = importer == null ? haxe.io.Path.directory(loaded.key) : baseDirectory;
    #else
    child.baseDirectory = baseDirectory;
    #end
    final module:MSModule = new MSModule(path, child);
    modules.set(loaded.key, module);
    child.execute();
    return module;
  }

  public function importAll(path:String):Void
  {
    final module:MSModule = importModule(path);
    final globals:Map<String, Dynamic> = module.script.runtime.globals;
    for (key in globals.keys()) runtime.globals.set(key, globals.get(key));
  }

  public function resolveType(path:String):Dynamic
  {
    if (!allowHaxeTypes) return runtime.error('Haxe imports are disabled');
    for (blocked in blockedTypes)
    {
      if (path == blocked || StringTools.startsWith(path, blocked + '.') || (StringTools.endsWith(blocked, '.') && StringTools.startsWith(path, blocked)))
      {
        return runtime.error('Import of "' + path + '" is blocked');
      }
    }
    final cls:Null<Class<Dynamic>> = Type.resolveClass(path);
    if (cls != null) return cls;
    final enumType:Null<Enum<Dynamic>> = Type.resolveEnum(path);
    if (enumType != null) return enumType;
    return runtime.error('Type "' + path + '" not found');
  }
}
