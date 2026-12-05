package multiscript;

import haxe.io.Bytes;
import multiscript.Ast.Expr;
import multiscript.MSError.MSThrow;
import multiscript.Values;

class MultiScript
{
  public static inline final VERSION:String = '1.2.0';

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

  public var timeLimit:Float = 0;

  public var onError:Null<MSError->Void> = null;

  public var destroyed(default, null):Bool = false;

  static var listeners:Map<String, Array<ScriptListener>> = new Map();

  var timers:Array<ScriptTimer> = [];

  var tweens:Array<Motion.ScriptTween> = [];

  var sequences:Array<Motion.ScriptSequence> = [];

  var nextTimerId:Int = 1;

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

  /**
   * Runs new source in place of the current one and keeps the data the script had, so edits apply without losing state.
   * Functions and classes come from the new source, values of variables are kept, and `onReload` is called if the script has it.
   * @return False when the new source has an error, in which case the old code keeps running.
   */
  public function reload(source:String):Bool
  {
    if (destroyed) return false;
    final newProgram:Expr = try parse(source, name) catch (e:MSError)
    {
      if (onError != null) onError(e);
      return false;
    }

    final saved:Map<String, Dynamic> = runtime.globals.copy();
    final savedConstants:Map<String, Bool> = runtime.constants.copy();
    cancelAllTimers();
    for (event in [for (key in listeners.keys()) key]) off(event);
    runtime.globals.clear();
    runtime.constants.clear();
    program = newProgram;

    try
    {
      execute();
    }
    catch (e:MSError)
    {
      runtime.globals = saved;
      runtime.constants = savedConstants;
      if (onError != null) onError(e);
      else
        throw e;
      return false;
    }

    for (key => value in saved)
    {
      if (isCode(value)) continue;
      if (!runtime.globals.exists(key))
      {
        runtime.globals.set(key, value);
        continue;
      }
      if (runtime.constants.exists(key) || isCode(runtime.globals.get(key))) continue;
      runtime.globals.set(key, value);
    }

    final hook:Dynamic = runtime.globals.get('onReload');
    if (hook != null) safely(() -> runtime.callValue(hook, []));
    return true;
  }

  static function isCode(value:Dynamic):Bool
  {
    return Std.isOfType(value, MSFunction) || Std.isOfType(value, MSClass) || Std.isOfType(value, Class) || Std.isOfType(value, Enum)
      || Reflect.isFunction(value);
  }

  /**
   * Starts counting calls and time for every script function.
   */
  public function startProfile():Void
  {
    runtime.profile.clear();
    runtime.profiling = true;
  }

  /**
   * Stops profiling and returns the functions, slowest first. `time` includes the functions they call and `self` does not.
   */
  public function stopProfile():Array<{name:String, calls:Int, time:Float, self:Float}>
  {
    runtime.profiling = false;
    return profileResults();
  }

  public function profileResults():Array<{name:String, calls:Int, time:Float, self:Float}>
  {
    final result = [for (name => entry in runtime.profile) {name: name, calls: entry.calls, time: entry.time, self: entry.self}];
    result.sort((a, b) -> a.self < b.self ? 1 : (a.self > b.self ? -1 : 0));
    return result;
  }

  public function profileReport(limit:Int = 15):String
  {
    final lines:Array<String> = [];
    for (entry in profileResults().slice(0, limit))
    {
      lines.push('${entry.name}: ${entry.calls} calls, ${Math.round(entry.self * 100000) / 100} ms self, ${Math.round(entry.time * 100000) / 100} ms total');
    }
    return lines.length == 0 ? 'No calls were profiled' : lines.join('\n');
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
    final outer:Bool = runtime.deadline == 0;
    if (outer && timeLimit > 0) runtime.deadline = haxe.Timer.stamp() + timeLimit;
    try
    {
      final result:Dynamic = fn();
      if (outer) runtime.deadline = 0;
      return result;
    }
    catch (e:MSError)
    {
      if (outer) runtime.deadline = 0;
      runtime.flow = Runtime.FLOW_NONE;
      throw e;
    }
    catch (e:MSThrow)
    {
      if (outer) runtime.deadline = 0;
      runtime.flow = Runtime.FLOW_NONE;
      final failure:MSError = new MSError('Uncaught ' + runtime.stringify(e.value), name, runtime.line, e);
      failure.scriptStack = e.scriptStack;
      throw failure;
    }
    catch (e:haxe.Exception)
    {
      if (outer) runtime.deadline = 0;
      runtime.flow = Runtime.FLOW_NONE;
      throw new MSError(e.message, name, runtime.line, e);
    }
  }

  function safely(fn:Void->Dynamic):Dynamic
  {
    if (onError == null) return guard(fn);
    try
    {
      return guard(fn);
    }
    catch (e:MSError)
    {
      onError(e);
      return null;
    }
  }

  public function on(event:String, callback:Dynamic, once:Bool = false):Void
  {
    if (callback == null) return;
    var list:Null<Array<ScriptListener>> = listeners.get(event);
    if (list == null)
    {
      list = [];
      listeners.set(event, list);
    }
    list.push({script: this, callback: callback, once: once});
  }

  public function off(event:String, ?callback:Dynamic):Void
  {
    final list:Null<Array<ScriptListener>> = listeners.get(event);
    if (list == null) return;
    for (listener in list.copy())
    {
      if (listener.script == this && (callback == null || listener.callback == callback)) list.remove(listener);
    }
    if (list.length == 0) listeners.remove(event);
  }

  public function emit(event:String, ?args:Array<Dynamic>):Array<Dynamic>
  {
    return broadcast(event, args);
  }

  public static function broadcast(event:String, ?args:Array<Dynamic>):Array<Dynamic>
  {
    final results:Array<Dynamic> = [];
    final list:Null<Array<ScriptListener>> = listeners.get(event);
    if (list == null) return results;
    for (listener in list.copy())
    {
      if (listener.script.destroyed) continue;
      if (listener.once) list.remove(listener);
      results.push(listener.script.safely(() -> listener.script.runtime.callValue(listener.callback, args == null ? [] : args)));
    }
    if (list.length == 0) listeners.remove(event);
    return results;
  }

  public static function hasListeners(event:String):Bool
  {
    final list:Null<Array<ScriptListener>> = listeners.get(event);
    return list != null && list.length > 0;
  }

  public function after(seconds:Float, callback:Dynamic):Int
  {
    return addTimer(seconds, callback, false);
  }

  public function every(seconds:Float, callback:Dynamic):Int
  {
    return addTimer(seconds, callback, true);
  }

  public function cancelTimer(id:Int):Bool
  {
    for (timer in timers)
    {
      if (timer.id == id && !timer.cancelled)
      {
        timer.cancelled = true;
        return true;
      }
    }
    for (tween in tweens)
    {
      if (tween.id == id && !tween.cancelled)
      {
        tween.cancelled = true;
        return true;
      }
    }
    for (sequence in sequences)
    {
      if (sequence.id == id && !sequence.cancelled)
      {
        sequence.cancelled = true;
        return true;
      }
    }
    return false;
  }

  public function cancelAllTimers():Void
  {
    for (timer in timers) timer.cancelled = true;
    for (tween in tweens) tween.cancelled = true;
    for (sequence in sequences) sequence.cancelled = true;
  }

  /**
   * Animates number fields of `target` to the values in `props` over `duration` seconds.
   * `options` is an ease name, or an object with `ease`, `delay`, `type` (`once`, `loop` or `pingpong`), `onUpdate` and `onComplete`.
   */
  public function tween(target:Dynamic, props:Dynamic, duration:Float, ?options:Dynamic, ?onComplete:Dynamic):Int
  {
    if (target == null || props == null) return -1;
    final tween:Motion.ScriptTween = new Motion.ScriptTween(nextTimerId++, target, props, Math.max(0, duration));
    if (Std.isOfType(options, String)) tween.ease = Motion.Ease.get(options);
    else if (options != null)
    {
      final ease:Dynamic = runtime.getField(options, 'ease');
      if (ease != null) tween.ease = Std.isOfType(ease, String) ? Motion.Ease.get(ease) : t -> runtime.callValue(ease, [t]);
      final delay:Dynamic = runtime.getField(options, 'delay');
      if (delay != null) tween.delay = Std.parseFloat(Std.string(delay));
      final type:Dynamic = runtime.getField(options, 'type');
      if (type != null) tween.type = Std.string(type);
      tween.onUpdate = runtime.getField(options, 'onUpdate');
      tween.onComplete = runtime.getField(options, 'onComplete');
    }
    if (onComplete != null) tween.onComplete = onComplete;
    tweens.push(tween);
    return tween.id;
  }

  /**
   * Runs steps one after another: a number waits that many seconds and a function is called.
   * `loops` repeats the whole sequence, 0 forever.
   */
  public function sequence(steps:Array<Dynamic>, loops:Int = 1):Int
  {
    final sequence:Motion.ScriptSequence = new Motion.ScriptSequence(nextTimerId++, steps.copy(), loops);
    sequences.push(sequence);
    advanceSequence(sequence, 0);
    return sequence.id;
  }

  public var tweenCount(get, never):Int;

  function get_tweenCount():Int
  {
    var count:Int = 0;
    for (tween in tweens) if (!tween.cancelled) count++;
    return count;
  }

  function updateTweens(elapsed:Float):Void
  {
    for (tween in tweens.copy())
    {
      if (tween.cancelled) continue;
      var step:Float = elapsed;
      if (tween.delay > 0)
      {
        tween.delay -= step;
        if (tween.delay > 0) continue;
        step = -tween.delay;
        tween.delay = 0;
      }
      if (tween.fields == null)
      {
        tween.fields = [];
        for (pair in runtime.iteratePairs(tween.props))
        {
          final name:String = Std.string(pair.key);
          final from:Float = Std.parseFloat(Std.string(runtime.getField(tween.target, name)));
          final to:Float = Std.parseFloat(Std.string(pair.value));
          tween.fields.push({name: name, from: Math.isNaN(from) ? 0 : from, to: Math.isNaN(to) ? 0 : to});
        }
      }
      tween.time += step;
      var progress:Float = tween.duration <= 0 ? 1 : Math.min(1, tween.time / tween.duration);
      final finished:Bool = progress >= 1;
      final eased:Float = tween.ease(tween.forward ? progress : 1 - progress);
      safely(() -> {
        for (field in tween.fields) runtime.setField(tween.target, field.name, field.from + (field.to - field.from) * eased);
        if (tween.onUpdate != null) runtime.callValue(tween.onUpdate, [eased]);
        return null;
      });
      if (!finished) continue;
      switch (tween.type)
      {
        case 'loop':
          tween.time = 0;
        case 'pingpong':
          tween.time = 0;
          tween.forward = !tween.forward;
        default:
          tween.cancelled = true;
      }
      if (tween.onComplete != null) safely(() -> runtime.callValue(tween.onComplete, [tween.id]));
    }
    tweens = [for (tween in tweens) if (!tween.cancelled) tween];
  }

  function advanceSequence(sequence:Motion.ScriptSequence, elapsed:Float):Void
  {
    if (sequence.cancelled) return;
    sequence.wait -= elapsed;
    var guardSteps:Int = 0;
    while (!sequence.cancelled && sequence.wait <= 0 && guardSteps++ < 1000)
    {
      if (sequence.index >= sequence.steps.length)
      {
        sequence.loops--;
        if (sequence.loops == 0 || sequence.steps.length == 0)
        {
          sequence.cancelled = true;
          return;
        }
        if (sequence.loops < 0) sequence.loops = 0;
        sequence.index = 0;
      }
      final step:Dynamic = sequence.steps[sequence.index++];
      if (Runtime.isNumber(step))
      {
        sequence.wait += (step : Float);
      }
      else if (step != null)
      {
        safely(() -> runtime.callValue(step, [sequence.index - 1]));
      }
    }
  }

  function updateSequences(elapsed:Float):Void
  {
    for (sequence in sequences.copy()) advanceSequence(sequence, elapsed);
    sequences = [for (sequence in sequences) if (!sequence.cancelled) sequence];
  }

  public var timerCount(get, never):Int;

  function get_timerCount():Int
  {
    var count:Int = 0;
    for (timer in timers) if (!timer.cancelled) count++;
    return count;
  }

  public function update(elapsed:Float):Void
  {
    if (destroyed) return;
    if (tweens.length > 0) updateTweens(elapsed);
    if (sequences.length > 0) updateSequences(elapsed);
    if (timers.length == 0) return;
    for (timer in timers.copy())
    {
      if (timer.cancelled) continue;
      timer.remaining -= elapsed;
      var runs:Int = 0;
      while (timer.remaining <= 0 && !timer.cancelled && runs < 16)
      {
        runs++;
        timer.count++;
        if (timer.repeat) timer.remaining += Math.max(timer.delay, 0.0001);
        else timer.cancelled = true;
        safely(() -> runtime.callValue(timer.callback, [timer.count]));
      }
      if (timer.repeat && timer.remaining <= 0) timer.remaining = timer.delay;
    }
    timers = [for (timer in timers) if (!timer.cancelled) timer];
  }

  public function destroy():Void
  {
    if (destroyed) return;
    final hook:Dynamic = runtime.globals.get('onDestroy');
    if (hook != null) safely(() -> runtime.callValue(hook, []));
    destroyed = true;
    timers = [];
    tweens = [];
    sequences = [];
    for (event in [for (key in listeners.keys()) key]) off(event);
  }

  function addTimer(seconds:Float, callback:Dynamic, repeat:Bool):Int
  {
    if (callback == null) return -1;
    final timer:ScriptTimer = {
      id: nextTimerId++,
      delay: seconds,
      remaining: seconds,
      callback: callback,
      repeat: repeat,
      cancelled: false,
      count: 0
    };
    timers.push(timer);
    return timer.id;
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

typedef ScriptListener =
{
  var script:MultiScript;
  var callback:Dynamic;
  var once:Bool;
}

typedef ScriptTimer =
{
  var id:Int;
  var delay:Float;
  var remaining:Float;
  var callback:Dynamic;
  var repeat:Bool;
  var cancelled:Bool;
  var count:Int;
}
