package multiscript;

import haxe.Constraints.IMap;
import multiscript.MSError.MSThrow;
import multiscript.Values;

class Builtins
{
  public static function create(rt:Runtime):Map<String, Dynamic>
  {
    final map:Map<String, Dynamic> = new Map();
    inline function define(name:String, fn:Array<Dynamic>->Dynamic):Void
    {
      map.set(name, Reflect.makeVarArgs(fn));
    }

    define('print', args -> {
      rt.script.print([for (arg in args) rt.stringify(arg)].join(' '));
      return null;
    });
    define('str', args -> rt.stringify(args[0]));
    define('int', args -> toInt(args[0]));
    define('float', args -> toFloat(args[0]));
    define('bool', args -> rt.truthy(args[0]));
    define('len', args -> length(rt, args[0]));
    define('typeof', args -> rt.typeOf(args[0]));
    define('keys', args -> keys(rt, args[0]));
    define('values', args -> [for (pair in rt.iteratePairs(args[0])) pair.value]);
    define('has', args -> hasKey(args[0], args[1]));
    define('range', args -> {
      final from:Int = args.length > 1 ? toInt(args[0]) : 0;
      final to:Int = args.length > 1 ? toInt(args[1]) : toInt(args[0]);
      final step:Int = args.length > 2 ? toInt(args[2]) : 1;
      if (step == 0) return rt.error('range step cannot be 0');
      final result:Array<Dynamic> = [];
      var i:Int = from;
      while (step > 0 ? i < to : i > to)
      {
        result.push(i);
        i += step;
      }
      return result;
    });
    define('assert', args -> {
      if (!rt.truthy(args[0])) throw new MSThrow(args.length > 1 ? args[1] : 'Assertion failed');
      return null;
    });
    define('error', args -> throw new MSThrow(args[0]));
    define('time', args -> haxe.Timer.stamp());
    define('chr', args -> String.fromCharCode(toInt(args[0])));
    define('ord', args -> {
      final text:String = rt.stringify(args[0]);
      return text.length > 0 ? StringTools.fastCodeAt(text, 0) : 0;
    });
    define('isInstance', args -> rt.isInstance(args[0], args[1]));
    define('call', args -> rt.callValue(args[0], args.length > 1 && args[1] != null ? args[1] : []));
    define('copy', args -> copy(rt, args[0]));
    define('map', args -> new Map<String, Dynamic>());
    define('format', args -> format(rt, rt.stringify(args[0]), args.slice(1)));
    define('zip', args -> {
      final a:Array<Dynamic> = rt.toArray(args[0]);
      final b:Array<Dynamic> = rt.toArray(args[1]);
      return [for (i in 0...(a.length < b.length ? a.length : b.length)) ([a[i], b[i]] : Array<Dynamic>)];
    });
    define('enumerate', args -> {
      final items:Array<Dynamic> = rt.toArray(args[0]);
      return [for (i in 0...items.length) ([i, items[i]] : Array<Dynamic>)];
    });
    define('sorted', args -> arrayMethod(rt, rt.toArray(args[0]).copy(), 'sort', args.slice(1)));
    define('reversed', args -> {
      final items:Array<Dynamic> = rt.toArray(args[0]).copy();
      items.reverse();
      return items;
    });

    define('on', args -> {
      rt.script.on(rt.stringify(args[0]), args[1]);
      return null;
    });
    define('once', args -> {
      rt.script.on(rt.stringify(args[0]), args[1], true);
      return null;
    });
    define('off', args -> {
      rt.script.off(rt.stringify(args[0]), args[1]);
      return null;
    });
    define('emit', args -> rt.script.emit(rt.stringify(args[0]), args.slice(1)));
    define('after', args -> rt.script.after(toFloat(args[0]), args[1]));
    define('every', args -> rt.script.every(toFloat(args[0]), args[1]));
    define('cancel', args -> rt.script.cancelTimer(toInt(args[0])));
    define('tween', args -> rt.script.tween(args[0], args[1], toFloat(args[2]), args[3], args[4]));
    define('sequence', args -> rt.script.sequence(args));
    define('repeatSequence', args -> rt.script.sequence(args.slice(1), toInt(args[0])));
    define('ease', args -> Motion.Ease.apply(rt.stringify(args[0]), toFloat(args[1])));
    define('stack', args -> rt.stackTrace());
    define('pipe', args -> {
      var value:Dynamic = args[0];
      for (i in 1...args.length) value = rt.callValue(args[i], [value]);
      return value;
    });
    define('compose', args -> {
      final fns:Array<Dynamic> = args.copy();
      return Reflect.makeVarArgs(inner -> {
        var value:Dynamic = inner[0];
        for (fn in fns) value = rt.callValue(fn, [value]);
        return value;
      });
    });

    map.set('math', createMath(rt));
    map.set('json', createJson(rt));
    return map;
  }

  static function createMath(rt:Runtime):Dynamic
  {
    final math:Dynamic = {};
    inline function define(name:String, fn:Array<Dynamic>->Dynamic):Void
    {
      Reflect.setField(math, name, Reflect.makeVarArgs(fn));
    }
    define('floor', args -> Math.floor(toFloat(args[0])));
    define('ceil', args -> Math.ceil(toFloat(args[0])));
    define('round', args -> Math.round(toFloat(args[0])));
    define('abs', args -> Std.isOfType(args[0], Int) ? (args[0] < 0 ? -args[0] : args[0]) : Math.abs(toFloat(args[0])));
    define('sqrt', args -> Math.sqrt(toFloat(args[0])));
    define('pow', args -> Math.pow(toFloat(args[0]), toFloat(args[1])));
    define('sin', args -> Math.sin(toFloat(args[0])));
    define('cos', args -> Math.cos(toFloat(args[0])));
    define('tan', args -> Math.tan(toFloat(args[0])));
    define('asin', args -> Math.asin(toFloat(args[0])));
    define('acos', args -> Math.acos(toFloat(args[0])));
    define('atan', args -> Math.atan(toFloat(args[0])));
    define('atan2', args -> Math.atan2(toFloat(args[0]), toFloat(args[1])));
    define('exp', args -> Math.exp(toFloat(args[0])));
    define('log', args -> Math.log(toFloat(args[0])));
    define('min', args -> pick(rt, args, -1));
    define('max', args -> pick(rt, args, 1));
    define('random', args -> Math.random());
    define('randomInt', args -> toInt(args[0]) + Std.random(toInt(args[1]) - toInt(args[0]) + 1));
    define('randomFloat', args -> toFloat(args[0]) + Math.random() * (toFloat(args[1]) - toFloat(args[0])));
    define('lerp', args -> toFloat(args[0]) + (toFloat(args[1]) - toFloat(args[0])) * toFloat(args[2]));
    define('clamp', args -> {
      final value:Float = toFloat(args[0]);
      final low:Float = toFloat(args[1]);
      final high:Float = toFloat(args[2]);
      return value < low ? args[1] : (value > high ? args[2] : args[0]);
    });
    define('sign', args -> {
      final value:Float = toFloat(args[0]);
      return value > 0 ? 1 : (value < 0 ? -1 : 0);
    });
    define('roundTo', args -> {
      final factor:Float = Math.pow(10, toInt(args[1]));
      return Math.round(toFloat(args[0]) * factor) / factor;
    });
    define('isNaN', args -> Math.isNaN(toFloat(args[0])));
    define('isFinite', args -> Math.isFinite(toFloat(args[0])));
    Reflect.setField(math, 'PI', Math.PI);
    Reflect.setField(math, 'E', Math.exp(1));
    Reflect.setField(math, 'INF', Math.POSITIVE_INFINITY);
    Reflect.setField(math, 'NAN', Math.NaN);
    return math;
  }

  static function createJson(rt:Runtime):Dynamic
  {
    final json:Dynamic = {};
    Reflect.setField(json, 'parse', Reflect.makeVarArgs(args -> haxe.Json.parse(rt.stringify(args[0]))));
    Reflect.setField(json, 'stringify', Reflect.makeVarArgs(args -> haxe.Json.stringify(plain(rt, args[0]), null, args.length > 1 ? rt.stringify(args[1]) : null)));
    return json;
  }

  public static function format(rt:Runtime, template:String, args:Array<Dynamic>):String
  {
    final named:Dynamic = args.length == 1 && !Std.isOfType(args[0], Array) && (Runtime.isAnonymous(args[0]) || Std.isOfType(args[0], MSInstance)) ? args[0] : null;
    final buffer:StringBuf = new StringBuf();
    var index:Int = 0;
    var auto:Int = 0;
    while (index < template.length)
    {
      final open:Int = template.indexOf('{', index);
      if (open < 0)
      {
        buffer.add(template.substr(index));
        break;
      }
      final close:Int = template.indexOf('}', open);
      if (close < 0)
      {
        buffer.add(template.substr(index));
        break;
      }
      buffer.add(template.substring(index, open));
      final key:String = StringTools.trim(template.substring(open + 1, close));
      final position:Null<Int> = key.length == 0 ? auto++ : Std.parseInt(key);
      if (position != null) buffer.add(position < args.length ? rt.stringify(args[position]) : '');
      else if (named != null) buffer.add(rt.stringify(rt.getField(named, key)));
      else buffer.add('{' + key + '}');
      index = close + 1;
    }
    return buffer.toString();
  }

  static function pick(rt:Runtime, args:Array<Dynamic>, direction:Int):Dynamic
  {
    final values:Array<Dynamic> = args.length == 1 && Std.isOfType(args[0], Array) ? args[0] : args;
    if (values.length == 0) return null;
    var best:Dynamic = values[0];
    for (value in values) if (rt.compare(value, best) == direction) best = value;
    return best;
  }

  public static function toInt(value:Dynamic):Int
  {
    if (value == null) return 0;
    if (Std.isOfType(value, Int)) return value;
    if (Std.isOfType(value, Float)) return Std.int(value);
    if (Std.isOfType(value, Bool)) return value ? 1 : 0;
    final parsed:Null<Int> = Std.parseInt(Std.string(value));
    return parsed == null ? 0 : parsed;
  }

  public static function toFloat(value:Dynamic):Float
  {
    if (value == null) return 0;
    if (Std.isOfType(value, Float) || Std.isOfType(value, Int)) return value;
    if (Std.isOfType(value, Bool)) return value ? 1 : 0;
    return Std.parseFloat(Std.string(value));
  }

  static function length(rt:Runtime, value:Dynamic):Int
  {
    if (value == null) return 0;
    if (Std.isOfType(value, String)) return (value : String).length;
    if (Std.isOfType(value, Array)) return (value : Array<Dynamic>).length;
    if (Std.isOfType(value, IMap)) return Lambda.count({iterator: (value : IMap<Dynamic, Dynamic>).keys});
    if (Std.isOfType(value, MSInstance))
    {
      final instance:MSInstance = value;
      if (instance.cls.findMethod('length') != null) return toInt(rt.callMethod(instance, 'length', []));
      return Lambda.count({iterator: instance.fields.keys});
    }
    if (Runtime.isAnonymous(value)) return Reflect.fields(value).length;
    return toInt(Reflect.getProperty(value, 'length'));
  }

  static function keys(rt:Runtime, value:Dynamic):Array<Dynamic>
  {
    return [for (pair in rt.iteratePairs(value)) pair.key];
  }

  static function hasKey(value:Dynamic, key:Dynamic):Bool
  {
    if (value == null) return false;
    if (Std.isOfType(value, IMap)) return (value : IMap<Dynamic, Dynamic>).exists(key);
    if (Std.isOfType(value, MSInstance)) return (value : MSInstance).fields.exists(Std.string(key));
    if (Std.isOfType(value, Array)) return (value : Array<Dynamic>).contains(key);
    return Reflect.hasField(value, Std.string(key));
  }

  static function copy(rt:Runtime, value:Dynamic):Dynamic
  {
    if (Std.isOfType(value, Array)) return (value : Array<Dynamic>).copy();
    if (Std.isOfType(value, IMap)) return (value : IMap<Dynamic, Dynamic>).copy();
    if (Runtime.isAnonymous(value)) return Reflect.copy(value);
    return value;
  }

  static function plain(rt:Runtime, value:Dynamic):Dynamic
  {
    if (Std.isOfType(value, Array)) return [for (item in (value : Array<Dynamic>)) plain(rt, item)];
    if (Std.isOfType(value, MSInstance))
    {
      final object:Dynamic = {};
      final fields:Map<String, Dynamic> = (value : MSInstance).fields;
      for (key in fields.keys())
      {
        final field:Dynamic = fields.get(key);
        if (!Std.isOfType(field, MSFunction)) Reflect.setField(object, key, plain(rt, field));
      }
      return object;
    }
    if (Std.isOfType(value, IMap))
    {
      final object:Dynamic = {};
      final map:IMap<Dynamic, Dynamic> = value;
      for (key in map.keys()) Reflect.setField(object, Std.string(key), plain(rt, map.get(key)));
      return object;
    }
    if (Runtime.isAnonymous(value))
    {
      final object:Dynamic = {};
      for (key in Reflect.fields(value))
      {
        final field:Dynamic = Reflect.field(value, key);
        if (!Reflect.isFunction(field)) Reflect.setField(object, key, plain(rt, field));
      }
      return object;
    }
    return value;
  }

  static function callback(rt:Runtime, fn:Dynamic, item:Dynamic, index:Int):Dynamic
  {
    return rt.callValue(fn, Std.isOfType(fn, MSFunction) ? [item, index] : [item]);
  }

  public static function stringMethod(rt:Runtime, text:String, name:String, args:Array<Dynamic>):Dynamic
  {
    return switch (name)
    {
      case 'upper', 'toUpperCase': text.toUpperCase();
      case 'lower', 'toLowerCase': text.toLowerCase();
      case 'trim': StringTools.trim(text);
      case 'ltrim': StringTools.ltrim(text);
      case 'rtrim': StringTools.rtrim(text);
      case 'split': text.split(args.length > 0 ? rt.stringify(args[0]) : '');
      case 'contains', 'includes': text.indexOf(rt.stringify(args[0])) >= 0;
      case 'startsWith': StringTools.startsWith(text, rt.stringify(args[0]));
      case 'endsWith': StringTools.endsWith(text, rt.stringify(args[0]));
      case 'replace': StringTools.replace(text, rt.stringify(args[0]), rt.stringify(args[1]));
      case 'indexOf': text.indexOf(rt.stringify(args[0]), args.length > 1 ? toInt(args[1]) : 0);
      case 'lastIndexOf': text.lastIndexOf(rt.stringify(args[0]));
      case 'substr': args.length > 1 ? text.substr(toInt(args[0]), toInt(args[1])) : text.substr(toInt(args[0]));
      case 'substring', 'slice':
        var start:Int = toInt(args[0]);
        var end:Int = args.length > 1 ? toInt(args[1]) : text.length;
        if (start < 0) start += text.length;
        if (end < 0) end += text.length;
        text.substring(start, end);
      case 'charAt': text.charAt(toInt(args[0]));
      case 'charCodeAt', 'code': text.charCodeAt(args.length > 0 ? toInt(args[0]) : 0);
      case 'repeat':
        final buffer:StringBuf = new StringBuf();
        for (_ in 0...toInt(args[0])) buffer.add(text);
        buffer.toString();
      case 'padStart': StringTools.lpad(text, args.length > 1 ? rt.stringify(args[1]) : ' ', toInt(args[0]));
      case 'padEnd': StringTools.rpad(text, args.length > 1 ? rt.stringify(args[1]) : ' ', toInt(args[0]));
      case 'reverse':
        final chars:Array<String> = text.split('');
        chars.reverse();
        chars.join('');
      case 'chars': [for (i in 0...text.length) text.charAt(i)];
      case 'lines': ~/\r?\n/g.split(text);
      case 'isEmpty': text.length == 0;
      case 'toString': text;
      case 'toInt': toInt(text);
      case 'format': format(rt, text, args);
      case 'count': text.split(rt.stringify(args[0])).length - 1;
      case 'capitalize': text.length == 0 ? text : text.charAt(0).toUpperCase() + text.substr(1);
      case 'toFloat': toFloat(text);
      default: rt.error('Unknown string method "' + name + '"');
    }
  }

  public static function arrayMethod(rt:Runtime, array:Array<Dynamic>, name:String, args:Array<Dynamic>):Dynamic
  {
    switch (name)
    {
      case 'push':
        for (arg in args) array.push(arg);
        return array.length;
      case 'pop':
        return array.pop();
      case 'shift':
        return array.shift();
      case 'unshift':
        for (i in 0...args.length) array.insert(i, args[i]);
        return array.length;
      case 'insert':
        array.insert(toInt(args[0]), args[1]);
        return null;
      case 'remove':
        for (i in 0...array.length)
        {
          if (rt.equals(array[i], args[0]))
          {
            array.splice(i, 1);
            return true;
          }
        }
        return false;
      case 'removeAt':
        final index:Int = toInt(args[0]);
        return index >= 0 && index < array.length ? array.splice(index, 1)[0] : null;
      case 'indexOf':
        for (i in 0...array.length) if (rt.equals(array[i], args[0])) return i;
        return -1;
      case 'lastIndexOf':
        var i:Int = array.length - 1;
        while (i >= 0)
        {
          if (rt.equals(array[i], args[0])) return i;
          i--;
        }
        return -1;
      case 'contains', 'includes':
        for (item in array) if (rt.equals(item, args[0])) return true;
        return false;
      case 'join':
        return [for (item in array) rt.stringify(item)].join(args.length > 0 ? rt.stringify(args[0]) : ',');
      case 'slice':
        var start:Int = args.length > 0 ? toInt(args[0]) : 0;
        var end:Int = args.length > 1 ? toInt(args[1]) : array.length;
        if (start < 0) start += array.length;
        if (end < 0) end += array.length;
        return array.slice(start, end);
      case 'splice':
        return array.splice(toInt(args[0]), args.length > 1 ? toInt(args[1]) : array.length);
      case 'concat':
        return array.concat(args[0]);
      case 'reverse':
        array.reverse();
        return array;
      case 'sort':
        final fn:Dynamic = args.length > 0 ? args[0] : null;
        array.sort((a, b) -> fn == null ? rt.compare(a, b) : toInt(rt.callValue(fn, [a, b])));
        return array;
      case 'map':
        return [for (i in 0...array.length) callback(rt, args[0], array[i], i)];
      case 'filter':
        return [for (i in 0...array.length) if (rt.truthy(callback(rt, args[0], array[i], i))) array[i]];
      case 'find':
        for (i in 0...array.length) if (rt.truthy(callback(rt, args[0], array[i], i))) return array[i];
        return null;
      case 'findIndex':
        for (i in 0...array.length) if (rt.truthy(callback(rt, args[0], array[i], i))) return i;
        return -1;
      case 'some', 'any':
        for (i in 0...array.length) if (rt.truthy(callback(rt, args[0], array[i], i))) return true;
        return false;
      case 'every', 'all':
        for (i in 0...array.length) if (!rt.truthy(callback(rt, args[0], array[i], i))) return false;
        return true;
      case 'reduce':
        var start:Int = 0;
        var accumulator:Dynamic = null;
        if (args.length > 1) accumulator = args[1];
        else if (array.length > 0)
        {
          accumulator = array[0];
          start = 1;
        }
        for (i in start...array.length) accumulator = rt.callValue(args[0], [accumulator, array[i]]);
        return accumulator;
      case 'forEach', 'each':
        for (i in 0...array.length) callback(rt, args[0], array[i], i);
        return null;
      case 'copy':
        return array.copy();
      case 'clear':
        array.resize(0);
        return null;
      case 'first':
        return array.length > 0 ? array[0] : null;
      case 'last':
        return array.length > 0 ? array[array.length - 1] : null;
      case 'isEmpty':
        return array.length == 0;
      case 'sum':
        var total:Dynamic = 0;
        for (item in array) total = rt.add(total, item);
        return total;
      case 'min':
        return pick(rt, array, -1);
      case 'max':
        return pick(rt, array, 1);
      case 'flatten':
        final result:Array<Dynamic> = [];
        for (item in array)
        {
          if (Std.isOfType(item, Array)) for (inner in (item : Array<Dynamic>)) result.push(inner);
          else result.push(item);
        }
        return result;
      case 'unique':
        final result:Array<Dynamic> = [];
        for (item in array)
        {
          var seen:Bool = false;
          for (existing in result) if (rt.equals(existing, item)) seen = true;
          if (!seen) result.push(item);
        }
        return result;
      case 'count':
        if (args.length == 0) return array.length;
        var total:Int = 0;
        for (i in 0...array.length) if (Std.isOfType(args[0], MSFunction) || Reflect.isFunction(args[0]) ? rt.truthy(callback(rt, args[0], array[i], i)) : rt.equals(array[i], args[0])) total++;
        return total;
      case 'chunk':
        final size:Int = toInt(args[0]);
        if (size <= 0) return rt.error('chunk size must be above 0');
        return [for (i in 0...Math.ceil(array.length / size)) array.slice(i * size, i * size + size)];
      case 'groupBy':
        final groups:Dynamic = {};
        for (i in 0...array.length)
        {
          final key:String = rt.stringify(callback(rt, args[0], array[i], i));
          var group:Null<Array<Dynamic>> = Reflect.field(groups, key);
          if (group == null)
          {
            group = [];
            Reflect.setField(groups, key, group);
          }
          group.push(array[i]);
        }
        return groups;
      case 'sortBy':
        array.sort((a, b) -> rt.compare(rt.callValue(args[0], [a]), rt.callValue(args[0], [b])));
        return array;
      case 'toString':
        return rt.stringify(array);
      default:
        return rt.error('Unknown array method "' + name + '"');
    }
  }

  public static function mapMethod(rt:Runtime, map:IMap<Dynamic, Dynamic>, name:String, args:Array<Dynamic>):Dynamic
  {
    return switch (name)
    {
      case 'get': map.get(args[0]);
      case 'set':
        map.set(args[0], args[1]);
        args[1];
      case 'exists', 'has': map.exists(args[0]);
      case 'remove': map.remove(args[0]);
      case 'keys': [for (key in map.keys()) key];
      case 'values': [for (key in map.keys()) map.get(key)];
      case 'clear':
        map.clear();
        null;
      case 'size', 'length': Lambda.count({iterator: map.keys});
      case 'copy': map.copy();
      default: rt.error('Unknown map method "' + name + '"');
    }
  }
}
