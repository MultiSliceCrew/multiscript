package multiscript;

typedef Eval = Frame->Dynamic;

class Frame
{
  public var slots:Array<Dynamic>;

  public var parent:Null<Frame>;

  public var self:Dynamic;

  public var defers:Null<Array<Void->Void>> = null;

  public function new(size:Int, parent:Null<Frame>, self:Dynamic)
  {
    slots = size > 0 ? [for (_ in 0...size) null] : [];
    this.parent = parent;
    this.self = self;
  }
}

class FunctionInfo
{
  public var name:String;

  public var slots:Int = 0;

  public var paramSlots:Array<Int> = [];

  public var defaults:Array<Null<Eval>> = [];

  public var restSlot:Int = -1;

  public var body:Null<Eval> = null;

  public var arrow:Bool = false;

  public var owner:Null<ClassRef> = null;

  public function new(name:String)
  {
    this.name = name;
  }
}

class ClassRef
{
  public var value:Null<MSClass> = null;

  public function new() {}
}

class MSFunction
{
  public var info(default, null):FunctionInfo;

  public var closure(default, null):Null<Frame>;

  public var self(default, null):Dynamic;

  public var runtime(default, null):Runtime;

  var native:Dynamic = null;

  public function new(runtime:Runtime, info:FunctionInfo, closure:Null<Frame>, self:Dynamic)
  {
    this.runtime = runtime;
    this.info = info;
    this.closure = closure;
    this.self = self;
  }

  public function bind(target:Dynamic):MSFunction
  {
    return new MSFunction(runtime, info, closure, target);
  }

  public function call(args:Array<Dynamic>):Dynamic
  {
    return runtime.invoke(this, args);
  }

  public function toHaxe():Dynamic
  {
    if (native == null) native = Reflect.makeVarArgs(function(args:Array<Dynamic>):Dynamic return call(args));
    return native;
  }

  public function toString():String
  {
    return '<fun ' + info.name + '>';
  }
}

class MSClass
{
  public var name(default, null):String;

  public var parent(default, null):Null<MSClass>;

  public var haxeParent(default, null):Null<Class<Dynamic>>;

  public var fieldNames:Array<String> = [];

  public var fieldInits:Array<Null<FunctionInfo>> = [];

  public var methods:Map<String, MSFunction> = new Map();

  public var statics:Map<String, Dynamic> = new Map();

  public var getters:Map<String, MSFunction> = new Map();

  public var setters:Map<String, MSFunction> = new Map();

  public var frame:Null<Frame>;

  public var runtime(default, null):Runtime;

  public function new(runtime:Runtime, name:String, parent:Null<MSClass>, haxeParent:Null<Class<Dynamic>>, frame:Null<Frame>)
  {
    this.runtime = runtime;
    this.name = name;
    this.parent = parent;
    this.haxeParent = parent != null ? parent.haxeParent : haxeParent;
    this.frame = frame;
  }

  public function findMethod(name:String):Null<MSFunction>
  {
    var current:Null<MSClass> = this;
    while (current != null)
    {
      final method:Null<MSFunction> = current.methods.get(name);
      if (method != null) return method;
      current = current.parent;
    }
    return null;
  }

  public function findGetter(name:String):Null<MSFunction>
  {
    var current:Null<MSClass> = this;
    while (current != null)
    {
      final getter:Null<MSFunction> = current.getters.get(name);
      if (getter != null) return getter;
      current = current.parent;
    }
    return null;
  }

  public function findSetter(name:String):Null<MSFunction>
  {
    var current:Null<MSClass> = this;
    while (current != null)
    {
      final setter:Null<MSFunction> = current.setters.get(name);
      if (setter != null) return setter;
      current = current.parent;
    }
    return null;
  }

  public function isSubclassOf(other:MSClass):Bool
  {
    var current:Null<MSClass> = this;
    while (current != null)
    {
      if (current == other) return true;
      current = current.parent;
    }
    return false;
  }

  public function toString():String
  {
    return '<class ' + name + '>';
  }
}

class MSInstance
{
  public var cls(default, null):MSClass;

  public var fields:Map<String, Dynamic> = new Map();

  public var base:Dynamic = null;

  public function new(cls:MSClass)
  {
    this.cls = cls;
  }

  public function toString():String
  {
    final method:Null<MSFunction> = cls.findMethod('toString');
    if (method != null) return Std.string(method.bind(this).call([]));
    return '<' + cls.name + '>';
  }
}

class MSModule
{
  public var name(default, null):String;

  public var script(default, null):MultiScript;

  public function new(name:String, script:MultiScript)
  {
    this.name = name;
    this.script = script;
  }

  public function toString():String
  {
    return '<module ' + name + '>';
  }
}

class MSRange
{
  public var from:Int;

  public var to:Int;

  public function new(from:Int, to:Int)
  {
    this.from = from;
    this.to = to;
  }

  public function iterator():Iterator<Int>
  {
    return new IntIterator(from, to);
  }

  public function toString():String
  {
    return from + '...' + to;
  }
}
