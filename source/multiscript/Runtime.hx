package multiscript;

import haxe.Constraints.IMap;
import multiscript.MSError.MSThrow;
import multiscript.Values;

class KeyValue
{
  public var key:Dynamic;

  public var value:Dynamic;

  public function new(key:Dynamic, value:Dynamic)
  {
    this.key = key;
    this.value = value;
  }
}

class LiveArrayIterator
{
  var array:Array<Dynamic>;

  var index:Int = 0;

  public function new(array:Array<Dynamic>)
  {
    this.array = array;
  }

  public inline function hasNext():Bool
  {
    return index < array.length;
  }

  public inline function next():Dynamic
  {
    return array[index++];
  }
}

class ScriptIterator
{
  var runtime:Runtime;

  var target:Dynamic;

  public function new(runtime:Runtime, target:Dynamic)
  {
    this.runtime = runtime;
    this.target = target;
  }

  public function hasNext():Bool
  {
    return runtime.truthy(runtime.callMethod(target, 'hasNext', []));
  }

  public function next():Dynamic
  {
    return runtime.callMethod(target, 'next', []);
  }
}

class Runtime
{
  public static inline final FLOW_NONE:Int = 0;

  public static inline final FLOW_BREAK:Int = 1;

  public static inline final FLOW_CONTINUE:Int = 2;

  public static inline final FLOW_RETURN:Int = 3;

  public var flow:Int = FLOW_NONE;

  public var returnValue:Dynamic = null;

  public var line:Int = 0;

  public var file:String;

  public var globals:Map<String, Dynamic> = new Map();

  public var constants:Map<String, Bool> = new Map();

  public var profiling:Bool = false;

  public var profile:Map<String, {calls:Int, time:Float, self:Float}> = new Map();

  var profileChild:Array<Float> = [];

  function recordProfile(name:String, started:Float):Void
  {
    final elapsed:Float = haxe.Timer.stamp() - started;
    final children:Float = profileChild.pop() ?? 0;
    var entry = profile.get(name);
    if (entry == null)
    {
      entry = {calls: 0, time: 0, self: 0};
      profile.set(name, entry);
    }
    entry.calls++;
    entry.time += elapsed;
    entry.self += Math.max(0, elapsed - children);
    if (profileChild.length > 0) profileChild[profileChild.length - 1] += elapsed;
  }

  public var script(default, null):MultiScript;

  public var maxCallDepth:Int = 400;

  public var deadline:Float = 0;

  var callDepth:Int = 0;

  var ticks:Int = 0;

  var callNames:Array<String> = [];

  var callLines:Array<Int> = [];

  public inline function tick():Void
  {
    if (deadline > 0 && (++ticks & 1023) == 0 && haxe.Timer.stamp() > deadline) timeout();
  }

  function timeout():Void
  {
    deadline = 0;
    error('Script ran for longer than ' + script.timeLimit + ' seconds');
  }

  public function stackTrace(?currentLine:Int):Array<String>
  {
    final result:Array<String> = [];
    var i:Int = callNames.length;
    while (i-- > 0)
    {
      final at:Int = i == callNames.length - 1 ? (currentLine ?? line) : callLines[i + 1];
      result.push(callNames[i] + ' (' + file + ':' + at + ')');
    }
    return result;
  }

  var builtins:Null<Map<String, Dynamic>> = null;

  public function new(script:MultiScript, file:String)
  {
    this.script = script;
    this.file = file;
  }

  public function error(message:String):Dynamic
  {
    throw new MSError(message, file, line);
  }

  public function getGlobal(name:String):Dynamic
  {
    if (globals.exists(name)) return globals.get(name);
    if (builtins == null) builtins = Builtins.create(this);
    if (builtins.exists(name)) return builtins.get(name);
    if (MultiScript.sharedGlobals.exists(name)) return MultiScript.sharedGlobals.get(name);
    return error('Unknown identifier "' + name + '"');
  }

  public function getImplicit(self:Dynamic, name:String):Dynamic
  {
    if (Std.isOfType(self, MSInstance))
    {
      final instance:MSInstance = self;
      if (instance.fields.exists(name)) return instance.fields.get(name);
      final getter:Null<MSFunction> = instance.cls.findGetter(name);
      if (getter != null) return invokeAs(getter, instance, []);
      final method:Null<MSFunction> = instance.cls.findMethod(name);
      if (method != null) return method.bind(instance);
    }
    else if (Std.isOfType(self, MSClass))
    {
      var current:Null<MSClass> = self;
      while (current != null)
      {
        if (current.statics.exists(name)) return current.statics.get(name);
        current = current.parent;
      }
    }
    return getGlobal(name);
  }

  public function setImplicit(self:Dynamic, name:String, value:Dynamic):Dynamic
  {
    if (Std.isOfType(self, MSInstance) && (self : MSInstance).fields.exists(name))
    {
      (self : MSInstance).fields.set(name, value);
      return value;
    }
    if (Std.isOfType(self, MSInstance) && (self : MSInstance).cls.findSetter(name) != null)
    {
      invokeAs((self : MSInstance).cls.findSetter(name), self, [value]);
      return value;
    }
    if (Std.isOfType(self, MSClass) && (self : MSClass).statics.exists(name))
    {
      (self : MSClass).statics.set(name, value);
      return value;
    }
    return setGlobal(name, value);
  }

  public function hasGlobal(name:String):Bool
  {
    if (builtins == null) builtins = Builtins.create(this);
    return globals.exists(name) || builtins.exists(name) || MultiScript.sharedGlobals.exists(name);
  }

  public function setGlobal(name:String, value:Dynamic):Dynamic
  {
    if (constants.exists(name) && globals.exists(name)) return error('Cannot assign to constant "' + name + '"');
    globals.set(name, value);
    return value;
  }

  public function defineGlobal(name:String, value:Dynamic, constant:Bool):Void
  {
    globals.set(name, value);
    if (constant) constants.set(name, true);
    else constants.remove(name);
  }

  public function invoke(fn:MSFunction, args:Array<Dynamic>):Dynamic
  {
    return fn.runtime.invokeInfo(fn.info, fn.closure, fn.self, args);
  }

  public function invokeAs(fn:MSFunction, self:Dynamic, args:Array<Dynamic>):Dynamic
  {
    return fn.runtime.invokeInfo(fn.info, fn.closure, self, args);
  }

  function runDefers(frame:Frame):Void
  {
    final defers:Array<Void->Void> = frame.defers;
    frame.defers = null;
    var index:Int = defers.length - 1;
    while (index >= 0)
    {
      defers[index]();
      flow = FLOW_NONE;
      index--;
    }
  }

  public function invokeInfo(info:FunctionInfo, closure:Null<Frame>, self:Dynamic, args:Array<Dynamic>):Dynamic
  {
    final frame:Frame = new Frame(info.slots, closure, self);
    final paramSlots:Array<Int> = info.paramSlots;
    final count:Int = paramSlots.length;
    for (i in 0...count)
    {
      var value:Dynamic = i < args.length ? args[i] : null;
      if (value == null)
      {
        final fallback:Null<Eval> = info.defaults[i];
        if (fallback != null) value = fallback(frame);
      }
      frame.slots[paramSlots[i]] = value;
    }
    if (info.restSlot >= 0) frame.slots[info.restSlot] = args.length > count ? args.slice(count) : [];

    if (++callDepth > maxCallDepth)
    {
      callDepth--;
      error('Stack overflow in "' + info.name + '"');
    }

    final savedLine:Int = line;
    callNames.push(info.name);
    callLines.push(line);
    final profiled:Bool = profiling;
    final started:Float = profiled ? haxe.Timer.stamp() : 0;
    if (profiled) profileChild.push(0);
    tick();
    try
    {
      info.body(frame);
      if (frame.defers != null)
      {
        final savedFlow:Int = flow;
        final savedReturn:Dynamic = returnValue;
        flow = FLOW_NONE;
        runDefers(frame);
        flow = savedFlow;
        returnValue = savedReturn;
      }
    }
    catch (e:Dynamic)
    {
      if (frame.defers != null)
      {
        flow = FLOW_NONE;
        runDefers(frame);
      }
      if (Std.isOfType(e, MSError))
      {
        final failure:MSError = e;
        if (failure.scriptStack == null)
        {
          failure.scriptStack = stackTrace(failure.line);
        }
      }
      else if (Std.isOfType(e, MSThrow))
      {
        final thrown:MSThrow = e;
        if (thrown.scriptStack == null) thrown.scriptStack = stackTrace();
      }
      callNames.pop();
      callLines.pop();
      callDepth--;
      flow = FLOW_NONE;
      if (profiled) recordProfile(info.name, started);
      throw e;
    }
    callNames.pop();
    callLines.pop();
    callDepth--;
    if (profiled) recordProfile(info.name, started);
    line = savedLine;

    if (flow == FLOW_RETURN)
    {
      final result:Dynamic = returnValue;
      returnValue = null;
      flow = FLOW_NONE;
      return result;
    }
    flow = FLOW_NONE;
    return null;
  }

  public function truthy(value:Dynamic):Bool
  {
    if (value == null) return false;
    if (Std.isOfType(value, Bool)) return value == true;
    if (Std.isOfType(value, Float)) return (value : Float) != 0;
    if (Std.isOfType(value, String)) return (value : String).length > 0;
    return true;
  }

  public static inline function isNumber(value:Dynamic):Bool
  {
    return Std.isOfType(value, Float) || Std.isOfType(value, Int);
  }

  public function equals(a:Dynamic, b:Dynamic):Bool
  {
    if (a == null || b == null) return a == null && b == null;
    if (isNumber(a) && isNumber(b)) return (a : Float) == (b : Float);
    if (Std.isOfType(a, String) && Std.isOfType(b, String)) return (a : String) == (b : String);
    if (Std.isOfType(a, Bool) && Std.isOfType(b, Bool)) return (a : Bool) == (b : Bool);
    if (Reflect.isEnumValue(a) && Reflect.isEnumValue(b)) return Type.enumEq(a, b);
    return a == b;
  }

  public function compare(a:Dynamic, b:Dynamic):Int
  {
    if (isNumber(a) && isNumber(b))
    {
      final x:Float = a;
      final y:Float = b;
      return x < y ? -1 : (x > y ? 1 : 0);
    }
    if (Std.isOfType(a, String) && Std.isOfType(b, String))
    {
      final x:String = a;
      final y:String = b;
      return x < y ? -1 : (x > y ? 1 : 0);
    }
    return error('Cannot compare ' + typeOf(a) + ' and ' + typeOf(b));
  }

  public function add(a:Dynamic, b:Dynamic):Dynamic
  {
    if (Std.isOfType(a, Int) && Std.isOfType(b, Int)) return (a : Int) + (b : Int);
    if (isNumber(a) && isNumber(b)) return (a : Float) + (b : Float);
    if (Std.isOfType(a, String) || Std.isOfType(b, String)) return stringify(a) + stringify(b);
    if (Std.isOfType(a, Array) && Std.isOfType(b, Array)) return (a : Array<Dynamic>).concat(b);
    if (Std.isOfType(a, MSInstance)) return callOperator(a, 'add', b);
    return error('Cannot add ' + typeOf(a) + ' and ' + typeOf(b));
  }

  public function arith(op:String, a:Dynamic, b:Dynamic):Dynamic
  {
    if (!isNumber(a) || !isNumber(b))
    {
      if (Std.isOfType(a, MSInstance))
      {
        final name:String = switch (op)
        {
          case '-': 'sub';
          case '*': 'mul';
          case '/': 'div';
          case '%': 'mod';
          default: 'pow';
        }
        return callOperator(a, name, b);
      }
      if (op == '*' && Std.isOfType(a, String) && Std.isOfType(b, Int)) return repeat(a, b);
      return error('Cannot use "' + op + '" on ' + typeOf(a) + ' and ' + typeOf(b));
    }
    final ints:Bool = Std.isOfType(a, Int) && Std.isOfType(b, Int);
    return switch (op)
    {
      case '-': ints ? (a : Int) - (b : Int) : (a : Float) - (b : Float);
      case '*': ints ? (a : Int) * (b : Int) : (a : Float) * (b : Float);
      case '/': (a : Float) / (b : Float);
      case '%': ints && (b : Int) != 0 ? (a : Int) % (b : Int) : (a : Float) % (b : Float);
      default:
        final result:Float = Math.pow(a, b);
        ints && (b : Int) >= 0 && Math.abs(result) < 2147483647 ? Std.int(result) : result;
    }
  }

  function repeat(text:String, count:Int):String
  {
    final buffer:StringBuf = new StringBuf();
    for (_ in 0...count) buffer.add(text);
    return buffer.toString();
  }

  public function bitwise(op:String, a:Dynamic, b:Dynamic):Int
  {
    if (!isNumber(a) || !isNumber(b)) return error('Cannot use "' + op + '" on ' + typeOf(a) + ' and ' + typeOf(b));
    final x:Int = Std.int(a);
    final y:Int = Std.int(b);
    return switch (op)
    {
      case '&': x & y;
      case '|': x | y;
      case '^': x ^ y;
      case '<<': x << y;
      default: x >> y;
    }
  }

  public function negate(value:Dynamic):Dynamic
  {
    if (Std.isOfType(value, Int)) return -(value : Int);
    if (isNumber(value)) return -(value : Float);
    if (Std.isOfType(value, MSInstance)) return callOperator(value, 'neg', null);
    return error('Cannot negate ' + typeOf(value));
  }

  function callOperator(target:MSInstance, name:String, other:Dynamic):Dynamic
  {
    final method:Null<MSFunction> = target.cls.findMethod(name);
    if (method == null) return error(target.cls.name + ' has no "' + name + '" operator method');
    return invokeAs(method, target, other == null ? [] : [other]);
  }

  public function isInstance(value:Dynamic, type:Dynamic):Bool
  {
    if (value == null || type == null) return false;
    if (Std.isOfType(type, MSClass))
    {
      return Std.isOfType(value, MSInstance) && (value : MSInstance).cls.isSubclassOf(type);
    }
    if (Std.isOfType(type, String)) return typeOf(value) == type;
    if (Std.isOfType(value, MSInstance))
    {
      final base:Dynamic = (value : MSInstance).base;
      return base != null && Std.isOfType(base, type);
    }
    return Std.isOfType(value, type);
  }

  public function stringify(value:Dynamic):String
  {
    if (value == null) return 'null';
    if (Std.isOfType(value, String)) return value;
    if (Std.isOfType(value, Array))
    {
      final array:Array<Dynamic> = value;
      return '[' + [for (item in array) Std.isOfType(item, String) ? '"' + item + '"' : stringify(item)].join(', ') + ']';
    }
    if (Std.isOfType(value, MSInstance)) return (value : MSInstance).toString();
    return Std.string(value);
  }

  public function typeOf(value:Dynamic):String
  {
    if (value == null) return 'null';
    if (Std.isOfType(value, Bool)) return 'bool';
    if (Std.isOfType(value, Int)) return 'int';
    if (Std.isOfType(value, Float)) return 'float';
    if (Std.isOfType(value, String)) return 'string';
    if (Std.isOfType(value, Array)) return 'array';
    if (Std.isOfType(value, MSFunction) || Reflect.isFunction(value)) return 'function';
    if (Std.isOfType(value, MSClass) || Std.isOfType(value, Class)) return 'class';
    if (Std.isOfType(value, MSInstance)) return 'instance';
    if (Std.isOfType(value, MSModule)) return 'module';
    if (Std.isOfType(value, IMap)) return 'map';
    if (Reflect.isEnumValue(value)) return 'enum';
    return 'object';
  }

  public static inline function isAnonymous(value:Dynamic):Bool
  {
    return Type.typeof(value) == TObject && !Std.isOfType(value, Class) && !Std.isOfType(value, Enum);
  }

  public function toHaxeValue(value:Dynamic):Dynamic
  {
    if (Std.isOfType(value, MSFunction)) return (value : MSFunction).toHaxe();
    if (Std.isOfType(value, MSInstance))
    {
      final base:Dynamic = (value : MSInstance).base;
      if (base != null) return base;
    }
    return value;
  }

  public function toHaxeArgs(args:Array<Dynamic>):Array<Dynamic>
  {
    return [for (arg in args) toHaxeValue(arg)];
  }

  public function getField(target:Dynamic, name:String):Dynamic
  {
    if (target == null) return error('Cannot read "' + name + '" of null');
    if (Std.isOfType(target, MSInstance))
    {
      final instance:MSInstance = target;
      if (instance.fields.exists(name)) return instance.fields.get(name);
      final getter:Null<MSFunction> = instance.cls.findGetter(name);
      if (getter != null) return invokeAs(getter, instance, []);
      final method:Null<MSFunction> = instance.cls.findMethod(name);
      if (method != null) return method.bind(instance);
      if (instance.base != null) return Reflect.getProperty(instance.base, name);
      return null;
    }
    if (Std.isOfType(target, MSClass))
    {
      var current:Null<MSClass> = target;
      while (current != null)
      {
        if (current.statics.exists(name)) return current.statics.get(name);
        current = current.parent;
      }
      return null;
    }
    if (Std.isOfType(target, MSModule)) return (target : MSModule).script.get(name);
    if (Std.isOfType(target, String))
    {
      if (name == 'length') return (target : String).length;
      return boundBuiltin(target, name);
    }
    if (Std.isOfType(target, Array))
    {
      if (name == 'length') return (target : Array<Dynamic>).length;
      return boundBuiltin(target, name);
    }
    return Reflect.getProperty(target, name);
  }

  function boundBuiltin(target:Dynamic, name:String):Dynamic
  {
    return Reflect.makeVarArgs(function(args:Array<Dynamic>):Dynamic return callMethod(target, name, args));
  }

  public function setField(target:Dynamic, name:String, value:Dynamic):Dynamic
  {
    if (target == null) return error('Cannot set "' + name + '" of null');
    if (Std.isOfType(target, MSInstance))
    {
      final instance:MSInstance = target;
      if (!instance.fields.exists(name))
      {
        final setter:Null<MSFunction> = instance.cls.findSetter(name);
        if (setter != null)
        {
          invokeAs(setter, instance, [value]);
          return value;
        }
      }
      if (instance.base == null || instance.fields.exists(name)) instance.fields.set(name, value);
      else Reflect.setProperty(instance.base, name, toHaxeValue(value));
      return value;
    }
    if (Std.isOfType(target, MSClass))
    {
      var current:Null<MSClass> = target;
      while (current != null)
      {
        if (current.statics.exists(name))
        {
          current.statics.set(name, value);
          return value;
        }
        current = current.parent;
      }
      (target : MSClass).statics.set(name, value);
      return value;
    }
    if (Std.isOfType(target, MSModule))
    {
      (target : MSModule).script.set(name, value);
      return value;
    }
    if (Std.isOfType(target, String) || Std.isOfType(target, Array)) return error('Cannot set "' + name + '" on ' + typeOf(target));
    Reflect.setProperty(target, name, toHaxeValue(value));
    return value;
  }

  public function slice(target:Dynamic, range:MSRange):Dynamic
  {
    if (Std.isOfType(target, Array))
    {
      final array:Array<Dynamic> = target;
      var from:Int = range.from < 0 ? range.from + array.length : range.from;
      var to:Int = range.to < 0 ? range.to + array.length : range.to;
      return array.slice(from, to);
    }
    if (Std.isOfType(target, String))
    {
      final text:String = target;
      var from:Int = range.from < 0 ? range.from + text.length : range.from;
      var to:Int = range.to < 0 ? range.to + text.length : range.to;
      return text.substring(from, to);
    }
    return error('Cannot slice ' + typeOf(target));
  }

  public function getIndex(target:Dynamic, index:Dynamic):Dynamic
  {
    if (target == null) return error('Cannot index null');
    if (Std.isOfType(index, MSRange) && (Std.isOfType(target, Array) || Std.isOfType(target, String))) return slice(target, index);
    if (Std.isOfType(target, Array))
    {
      final array:Array<Dynamic> = target;
      var i:Int = Std.int(index);
      if (i < 0) i += array.length;
      return array[i];
    }
    if (Std.isOfType(target, String))
    {
      final text:String = target;
      var i:Int = Std.int(index);
      if (i < 0) i += text.length;
      return i >= 0 && i < text.length ? text.charAt(i) : null;
    }
    if (Std.isOfType(target, IMap)) return (target : IMap<Dynamic, Dynamic>).get(index);
    if (Std.isOfType(target, MSInstance))
    {
      final instance:MSInstance = target;
      final method:Null<MSFunction> = instance.cls.findMethod('get');
      if (method != null) return invokeAs(method, instance, [index]);
    }
    return getField(target, Std.string(index));
  }

  public function setIndex(target:Dynamic, index:Dynamic, value:Dynamic):Dynamic
  {
    if (target == null) return error('Cannot index null');
    if (Std.isOfType(target, Array))
    {
      final array:Array<Dynamic> = target;
      var i:Int = Std.int(index);
      if (i < 0) i += array.length;
      array[i] = value;
      return value;
    }
    if (Std.isOfType(target, IMap))
    {
      (target : IMap<Dynamic, Dynamic>).set(index, value);
      return value;
    }
    if (Std.isOfType(target, MSInstance))
    {
      final instance:MSInstance = target;
      final method:Null<MSFunction> = instance.cls.findMethod('set');
      if (method != null)
      {
        invokeAs(method, instance, [index, value]);
        return value;
      }
    }
    return setField(target, Std.string(index), value);
  }

  public function callValue(target:Dynamic, args:Array<Dynamic>):Dynamic
  {
    if (Std.isOfType(target, MSFunction)) return invoke(target, args);
    if (Std.isOfType(target, MSClass)) return instantiate(target, args);
    if (target != null && Reflect.isFunction(target)) return Reflect.callMethod(null, target, toHaxeArgs(args));
    return error('Cannot call ' + typeOf(target));
  }

  public function callMethod(target:Dynamic, name:String, args:Array<Dynamic>):Dynamic
  {
    if (target == null) return error('Cannot call "' + name + '" on null');
    if (Std.isOfType(target, MSInstance))
    {
      final instance:MSInstance = target;
      if (instance.fields.exists(name)) return callValue(instance.fields.get(name), args);
      final method:Null<MSFunction> = instance.cls.findMethod(name);
      if (method != null) return invokeAs(method, instance, args);
      if (instance.base != null) return callHaxe(instance.base, name, args);
      return error(instance.cls.name + ' has no method "' + name + '"');
    }
    if (Std.isOfType(target, MSClass) || Std.isOfType(target, MSModule))
    {
      final value:Dynamic = getField(target, name);
      if (value == null) return error('No function "' + name + '" in ' + stringify(target));
      return callValue(value, args);
    }
    if (Std.isOfType(target, String)) return Builtins.stringMethod(this, target, name, args);
    if (Std.isOfType(target, Array)) return Builtins.arrayMethod(this, target, name, args);
    if (Std.isOfType(target, IMap)) return Builtins.mapMethod(this, target, name, args);
    return callHaxe(target, name, args);
  }

  function callHaxe(target:Dynamic, name:String, args:Array<Dynamic>):Dynamic
  {
    final field:Dynamic = Reflect.getProperty(target, name);
    if (field == null) return error('Unknown method "' + name + '" on ' + typeOf(target));
    if (Std.isOfType(field, MSFunction)) return invoke(field, args);
    if (!Reflect.isFunction(field)) return error('"' + name + '" is not a function');
    return Reflect.callMethod(target, field, toHaxeArgs(args));
  }

  public function construct(target:Dynamic, args:Array<Dynamic>):Dynamic
  {
    if (Std.isOfType(target, MSClass)) return instantiate(target, args);
    if (Std.isOfType(target, Class)) return Type.createInstance(target, toHaxeArgs(args));
    return error('Cannot construct ' + typeOf(target));
  }

  public function instantiate(cls:MSClass, args:Array<Dynamic>):MSInstance
  {
    final instance:MSInstance = new MSInstance(cls);
    initFields(cls, instance);
    final constructor:Null<MSFunction> = cls.findMethod('new');
    if (constructor != null) invokeAs(constructor, instance, args);
    else if (cls.haxeParent != null) instance.base = Type.createInstance(cls.haxeParent, toHaxeArgs(args));
    return instance;
  }

  function initFields(cls:MSClass, instance:MSInstance):Void
  {
    if (cls.parent != null) initFields(cls.parent, instance);
    for (i in 0...cls.fieldNames.length)
    {
      final init:Null<FunctionInfo> = cls.fieldInits[i];
      instance.fields.set(cls.fieldNames[i], init == null ? null : cls.runtime.invokeInfo(init, cls.frame, instance, []));
    }
  }

  public function superConstruct(ref:ClassRef, self:Dynamic, args:Array<Dynamic>):Dynamic
  {
    final cls:Null<MSClass> = ref.value;
    if (cls == null || !Std.isOfType(self, MSInstance)) return error('"super" used outside of a class');
    final instance:MSInstance = self;
    if (cls.parent != null)
    {
      final constructor:Null<MSFunction> = cls.parent.findMethod('new');
      if (constructor != null) invokeAs(constructor, instance, args);
      else if (cls.parent.haxeParent != null) instance.base = Type.createInstance(cls.parent.haxeParent, toHaxeArgs(args));
    }
    else if (cls.haxeParent != null)
    {
      instance.base = Type.createInstance(cls.haxeParent, toHaxeArgs(args));
    }
    return null;
  }

  public function superCall(ref:ClassRef, self:Dynamic, name:String, args:Array<Dynamic>):Dynamic
  {
    final cls:Null<MSClass> = ref.value;
    if (cls == null || !Std.isOfType(self, MSInstance)) return error('"super" used outside of a class');
    final instance:MSInstance = self;
    final method:Null<MSFunction> = cls.parent == null ? null : cls.parent.findMethod(name);
    if (method != null) return invokeAs(method, instance, args);
    if (instance.base != null) return callHaxe(instance.base, name, args);
    return error('No parent method "' + name + '"');
  }

  public function superGet(ref:ClassRef, self:Dynamic, name:String):Dynamic
  {
    final cls:Null<MSClass> = ref.value;
    if (cls == null || !Std.isOfType(self, MSInstance)) return error('"super" used outside of a class');
    final instance:MSInstance = self;
    final method:Null<MSFunction> = cls.parent == null ? null : cls.parent.findMethod(name);
    if (method != null) return method.bind(instance);
    if (instance.base != null) return Reflect.getProperty(instance.base, name);
    return null;
  }

  public function iterate(value:Dynamic):Iterator<Dynamic>
  {
    if (value == null) return error('Cannot iterate null');
    if (Std.isOfType(value, Array)) return new LiveArrayIterator(value);
    if (Std.isOfType(value, MSRange)) return (value : MSRange).iterator();
    if (Std.isOfType(value, String)) return [for (i in 0...(value : String).length) (value : String).charAt(i)].iterator();
    if (Std.isOfType(value, IMap)) return (value : IMap<Dynamic, Dynamic>).keys();
    if (Std.isOfType(value, MSInstance))
    {
      final instance:MSInstance = value;
      if (instance.cls.findMethod('iterator') != null) return new ScriptIterator(this, callMethod(instance, 'iterator', []));
      if (instance.cls.findMethod('hasNext') != null) return new ScriptIterator(this, instance);
      return instance.fields.keys();
    }
    if (Std.isOfType(value, MSClass) || Std.isOfType(value, MSModule)) return error('Cannot iterate ' + typeOf(value));
    if (isAnonymous(value))
    {
      final iteratorFn:Dynamic = Reflect.field(value, 'iterator');
      if (iteratorFn != null) return new ScriptIterator(this, callValue(iteratorFn, []));
      if (Reflect.field(value, 'hasNext') != null) return new ScriptIterator(this, value);
      return Reflect.fields(value).iterator();
    }
    if (Reflect.getProperty(value, 'iterator') != null) return new ScriptIterator(this, callMethod(value, 'iterator', []));
    if (Reflect.getProperty(value, 'hasNext') != null) return new ScriptIterator(this, value);
    return error('Cannot iterate ' + typeOf(value));
  }

  public function iteratePairs(value:Dynamic):Iterator<KeyValue>
  {
    if (value == null) return error('Cannot iterate null');
    if (Std.isOfType(value, Array))
    {
      final array:Array<Dynamic> = value;
      return [for (i in 0...array.length) new KeyValue(i, array[i])].iterator();
    }
    if (Std.isOfType(value, String))
    {
      final text:String = value;
      return [for (i in 0...text.length) new KeyValue(i, text.charAt(i))].iterator();
    }
    if (Std.isOfType(value, IMap))
    {
      final map:IMap<Dynamic, Dynamic> = value;
      return [for (key in map.keys()) new KeyValue(key, map.get(key))].iterator();
    }
    if (Std.isOfType(value, MSInstance))
    {
      final fields:Map<String, Dynamic> = (value : MSInstance).fields;
      return [for (key in fields.keys()) new KeyValue(key, fields.get(key))].iterator();
    }
    if (isAnonymous(value)) return [for (key in Reflect.fields(value)) new KeyValue(key, Reflect.field(value, key))].iterator();
    var index:Int = 0;
    return [for (item in iterate(value)) new KeyValue(index++, item)].iterator();
  }

  public function contains(container:Dynamic, item:Dynamic):Bool
  {
    if (container == null) return false;
    if (Std.isOfType(container, Array))
    {
      for (value in (container : Array<Dynamic>)) if (equals(value, item)) return true;
      return false;
    }
    if (Std.isOfType(container, String)) return (container : String).indexOf(stringify(item)) >= 0;
    if (Std.isOfType(container, MSRange))
    {
      final range:MSRange = container;
      return isNumber(item) && (item : Float) >= range.from && (item : Float) < range.to;
    }
    if (Std.isOfType(container, IMap)) return (container : IMap<Dynamic, Dynamic>).exists(item);
    if (Std.isOfType(container, MSInstance))
    {
      final instance:MSInstance = container;
      if (instance.cls.findMethod('contains') != null) return truthy(callMethod(instance, 'contains', [item]));
      return instance.fields.exists(stringify(item));
    }
    if (isAnonymous(container)) return Reflect.hasField(container, stringify(item));
    return false;
  }

  public function toArray(value:Dynamic):Array<Dynamic>
  {
    if (Std.isOfType(value, Array)) return value;
    return [for (item in iterate(value)) item];
  }

  public function spreadInto(target:Dynamic, source:Dynamic):Void
  {
    if (source == null) return;
    for (pair in iteratePairs(source))
    {
      if (Std.isOfType(pair.key, String)) Reflect.setField(target, pair.key, toHaxeValue(pair.value));
    }
  }

  public function makeObject(keys:Array<String>, values:Array<Dynamic>):Dynamic
  {
    final object:Dynamic = {};
    for (i in 0...keys.length) Reflect.setField(object, keys[i], toHaxeValue(values[i]));
    return object;
  }

  public function throwValue(value:Dynamic):Dynamic
  {
    throw new MSThrow(value);
  }

  public function caughtValue(error:Dynamic):Dynamic
  {
    if (Std.isOfType(error, MSThrow)) return (error : MSThrow).value;
    if (Std.isOfType(error, MSError)) return (error : MSError).reason;
    if (Std.isOfType(error, haxe.Exception)) return (error : haxe.Exception).message;
    return error;
  }
}
