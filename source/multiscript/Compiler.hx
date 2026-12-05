package multiscript;

import multiscript.Ast;
import multiscript.Values;

class Scope
{
  public var parent:Null<Scope>;

  public var info:FunctionInfo;

  public var global:Bool;

  public var blocks:Array<Map<String, Int>> = [new Map()];

  public var constSlots:Map<Int, Bool> = new Map();

  public function new(parent:Null<Scope>, info:FunctionInfo, global:Bool)
  {
    this.parent = parent;
    this.info = info;
    this.global = global;
  }
}

class Compiler
{
  var rt:Runtime;

  var scope:Scope;

  var classRef:Null<ClassRef> = null;

  var file:String;

  public function new(rt:Runtime, file:String)
  {
    this.rt = rt;
    this.file = file;
  }

  public function compileProgram(program:Expr):FunctionInfo
  {
    final info:FunctionInfo = new FunctionInfo('main');
    scope = new Scope(null, info, true);
    final body:Array<Expr> = switch (program.e)
    {
      case EBlock(items): items;
      default: [program];
    }
    info.body = compileBlock(body, false);
    return info;
  }

  function fail(message:String, line:Int):Dynamic
  {
    throw new MSError(message, file, line);
  }

  function pushBlock():Void
  {
    scope.blocks.push(new Map());
  }

  function popBlock():Void
  {
    scope.blocks.pop();
  }

  function isGlobalLevel():Bool
  {
    return scope.global && scope.blocks.length == 1;
  }

  function declare(name:String, constant:Bool):Int
  {
    if (isGlobalLevel()) return -1;
    final slot:Int = scope.info.slots++;
    scope.blocks[scope.blocks.length - 1].set(name, slot);
    if (constant) scope.constSlots.set(slot, true);
    return slot;
  }

  function resolve(name:String):Null<{depth:Int, slot:Int, constant:Bool}>
  {
    var current:Null<Scope> = scope;
    var depth:Int = 0;
    while (current != null)
    {
      var i:Int = current.blocks.length - 1;
      while (i >= 0)
      {
        final block:Map<String, Int> = current.blocks[i];
        if (block.exists(name))
        {
          final slot:Int = block.get(name);
          return {depth: depth, slot: slot, constant: current.constSlots.exists(slot)};
        }
        i--;
      }
      current = current.parent;
      depth++;
    }
    return null;
  }

  static function frameAt(frame:Frame, depth:Int):Frame
  {
    var current:Frame = frame;
    for (_ in 0...depth) current = current.parent;
    return current;
  }

  function getter(name:String):Eval
  {
    final local = resolve(name);
    if (local == null)
    {
      final runtime:Runtime = rt;
      if (classRef != null) return f -> runtime.getImplicit(f.self, name);
      return f -> runtime.getGlobal(name);
    }
    final slot:Int = local.slot;
    return switch (local.depth)
    {
      case 0: f -> f.slots[slot];
      case 1: f -> f.parent.slots[slot];
      case 2: f -> f.parent.parent.slots[slot];
      default:
        final depth:Int = local.depth;
        f -> frameAt(f, depth).slots[slot];
    }
  }

  function setter(name:String, line:Int, allowConst:Bool = false):Frame->Dynamic->Dynamic
  {
    final local = resolve(name);
    final runtime:Runtime = rt;
    if (local == null)
    {
      if (classRef != null) return (f, v) -> runtime.setImplicit(f.self, name, v);
      return (f, v) -> runtime.setGlobal(name, v);
    }
    if (local.constant && !allowConst) fail('Cannot assign to constant "' + name + '"', line);
    final slot:Int = local.slot;
    return switch (local.depth)
    {
      case 0: (f, v) -> f.slots[slot] = v;
      case 1: (f, v) -> f.parent.slots[slot] = v;
      default:
        final depth:Int = local.depth;
        (f, v) -> frameAt(f, depth).slots[slot] = v;
    }
  }

  function definer(name:String, constant:Bool):Frame->Dynamic->Void
  {
    final runtime:Runtime = rt;
    final slot:Int = declare(name, constant);
    if (slot < 0) return (f, v) -> runtime.defineGlobal(name, v, constant);
    return (f, v) -> f.slots[slot] = v;
  }

  function compileBlock(body:Array<Expr>, newBlock:Bool):Eval
  {
    if (newBlock) pushBlock();
    final runtime:Runtime = rt;
    final hoisted:Array<Eval> = [];
    for (stmt in body)
    {
      switch (stmt.e)
      {
        case EFunDecl(decl):
          final define:Frame->Dynamic->Void = definer(decl.name, false);
          final info:FunctionInfo = compileFunction(decl);
          hoisted.push(f -> {
            define(f, new MSFunction(runtime, info, f, f.self));
            return null;
          });
        default:
      }
    }
    final statements:Array<Eval> = [];
    final lines:Array<Int> = [];
    for (stmt in body)
    {
      switch (stmt.e)
      {
        case EFunDecl(_):
        default:
          statements.push(compile(stmt));
          lines.push(stmt.line);
      }
    }
    if (newBlock) popBlock();

    final hoistCount:Int = hoisted.length;
    final count:Int = statements.length;
    if (hoistCount == 0 && count == 1)
    {
      final single:Eval = statements[0];
      final singleLine:Int = lines[0];
      return f -> {
        runtime.line = singleLine;
        single(f);
        return null;
      };
    }
    return f -> {
      for (i in 0...hoistCount) hoisted[i](f);
      for (i in 0...count)
      {
        runtime.line = lines[i];
        statements[i](f);
        if (runtime.flow != Runtime.FLOW_NONE) break;
      }
      return null;
    };
  }

  function compileFunction(decl:FunctionDecl):FunctionInfo
  {
    final info:FunctionInfo = new FunctionInfo(decl.name == null ? 'anonymous' : decl.name);
    info.arrow = decl.arrow;
    info.owner = classRef;
    final previous:Scope = scope;
    scope = new Scope(previous, info, false);
    for (param in decl.params)
    {
      final slot:Int = declare(param.name, false);
      if (param.rest)
      {
        info.restSlot = slot;
        continue;
      }
      info.paramSlots.push(slot);
      info.defaults.push(param.value == null ? null : compile(param.value));
    }
    info.body = switch (decl.body.e)
    {
      case EBlock(items): compileBlock(items, false);
      default: compile(decl.body);
    }
    scope = previous;
    return info;
  }

  static function hasSpread(items:Array<Expr>):Bool
  {
    for (item in items) if (item.e.match(ESpread(_))) return true;
    return false;
  }

  function compileSpreadList(items:Array<Expr>):Frame->Array<Dynamic>
  {
    final runtime:Runtime = rt;
    final spreads:Array<Bool> = [];
    final compiled:Array<Eval> = [];
    for (item in items)
    {
      switch (item.e)
      {
        case ESpread(value):
          spreads.push(true);
          compiled.push(compile(value));
        default:
          spreads.push(false);
          compiled.push(compile(item));
      }
    }
    return f -> {
      final result:Array<Dynamic> = [];
      for (i in 0...compiled.length)
      {
        final value:Dynamic = compiled[i](f);
        if (spreads[i])
        {
          if (value != null) for (item in runtime.iterate(value)) result.push(item);
        }
        else
        {
          result.push(value);
        }
      }
      return result;
    };
  }

  function compileArgs(args:Array<Expr>):Frame->Array<Dynamic>
  {
    if (hasSpread(args)) return compileSpreadList(args);
    final compiled:Array<Eval> = [for (arg in args) compile(arg)];
    return switch (compiled.length)
    {
      case 0: f -> [];
      case 1:
        final a:Eval = compiled[0];
        f -> [a(f)];
      case 2:
        final a:Eval = compiled[0];
        final b:Eval = compiled[1];
        f -> [a(f), b(f)];
      default: f -> [for (arg in compiled) arg(f)];
    }
  }

  public function compile(expr:Expr):Eval
  {
    final runtime:Runtime = rt;
    final line:Int = expr.line;
    switch (expr.e)
    {
      case EConst(c):
        final value:Dynamic = switch (c)
        {
          case CInt(v): v;
          case CFloat(v): v;
          case CString(v): v;
          case CBool(v): v;
          case CNull: null;
        }
        return f -> value;

      case EIdent(name):
        return getter(name);

      case EThis:
        return f -> f.self;

      case ESuper:
        return fail('"super" must be called or used with a field', line);

      case EInterp(parts):
        final compiled:Array<Eval> = [for (part in parts) compile(part)];
        return f -> {
          final buffer:StringBuf = new StringBuf();
          for (part in compiled) buffer.add(runtime.stringify(part(f)));
          return buffer.toString();
        };

      case EArray(items):
        if (hasSpread(items))
        {
          final list:Frame->Array<Dynamic> = compileSpreadList(items);
          return f -> list(f);
        }
        final compiled:Array<Eval> = [for (item in items) compile(item)];
        return f -> [for (item in compiled) item(f)];

      case EObject(fields) if (Lambda.exists(fields, field -> field.key == '...')):
        final keys:Array<String> = [for (field in fields) field.key];
        final values:Array<Eval> = [for (field in fields) compile(field.value)];
        return f -> {
          final object:Dynamic = {};
          for (i in 0...keys.length)
          {
            final value:Dynamic = values[i](f);
            if (keys[i] == '...') runtime.spreadInto(object, value);
            else Reflect.setField(object, keys[i], runtime.toHaxeValue(value));
          }
          return object;
        };

      case EObject(fields):
        final keys:Array<String> = [for (field in fields) field.key];
        final values:Array<Eval> = [for (field in fields) compile(field.value)];
        return f -> runtime.makeObject(keys, [for (value in values) value(f)]);

      case EField(target, name, safe):
        switch (target.e)
        {
          case ESuper:
            final ref:Null<ClassRef> = classRef;
            if (ref == null) return fail('"super" used outside of a class', line);
            return f -> runtime.superGet(ref, f.self, name);
          default:
        }
        final object:Eval = compile(target);
        if (safe)
        {
          return f -> {
            final value:Dynamic = object(f);
            return value == null ? null : runtime.getField(value, name);
          };
        }
        return f -> runtime.getField(object(f), name);

      case EIndex(target, index, safe):
        final object:Eval = compile(target);
        final key:Eval = compile(index);
        if (safe)
        {
          return f -> {
            final value:Dynamic = object(f);
            return value == null ? null : runtime.getIndex(value, key(f));
          };
        }
        return f -> runtime.getIndex(object(f), key(f));

      case ECall(target, args):
        final argsEval:Frame->Array<Dynamic> = compileArgs(args);
        switch (target.e)
        {
          case ESuper:
            final ref:Null<ClassRef> = classRef;
            if (ref == null) return fail('"super" used outside of a class', line);
            return f -> runtime.superConstruct(ref, f.self, argsEval(f));
          case EField({e: ESuper}, name, _):
            final ref:Null<ClassRef> = classRef;
            if (ref == null) return fail('"super" used outside of a class', line);
            return f -> runtime.superCall(ref, f.self, name, argsEval(f));
          case EField(objectExpr, name, safe):
            final object:Eval = compile(objectExpr);
            return f -> {
              final value:Dynamic = object(f);
              if (value == null && safe) return null;
              return runtime.callMethod(value, name, argsEval(f));
            };
          default:
            final callee:Eval = compile(target);
            return f -> runtime.callValue(callee(f), argsEval(f));
        }

      case ENew(target, args):
        final type:Eval = compile(target);
        final argsEval:Frame->Array<Dynamic> = compileArgs(args);
        return f -> runtime.construct(type(f), argsEval(f));

      case EUnop(op, prefix, target):
        switch (op)
        {
          case '++', '--':
            return compileIncrement(target, op == '++' ? 1 : -1, prefix, line);
          case '-':
            final value:Eval = compile(target);
            return f -> runtime.negate(value(f));
          case '!':
            final value:Eval = compile(target);
            return f -> !runtime.truthy(value(f));
          default:
            final value:Eval = compile(target);
            return f -> ~Builtins.toInt(value(f));
        }

      case EBinop(op, left, right):
        return compileBinop(op, compile(left), compile(right));

      case EAssign(op, target, value):
        return compileAssign(op, target, compile(value), line);

      case ETernary(cond, then, otherwise):
        final c:Eval = compile(cond);
        final a:Eval = compile(then);
        final b:Eval = compile(otherwise);
        return f -> runtime.truthy(c(f)) ? a(f) : b(f);

      case ERange(from, to):
        final a:Eval = compile(from);
        final b:Eval = compile(to);
        return f -> new MSRange(Builtins.toInt(a(f)), Builtins.toInt(b(f)));

      case EFunction(decl):
        if (decl.name != null)
        {
          pushBlock();
          final define:Frame->Dynamic->Void = definer(decl.name, false);
          final info:FunctionInfo = compileFunction(decl);
          popBlock();
          return f -> {
            final fn:MSFunction = new MSFunction(runtime, info, f, f.self);
            define(f, fn);
            return fn;
          };
        }
        final info:FunctionInfo = compileFunction(decl);
        return f -> new MSFunction(runtime, info, f, f.self);

      case EFunDecl(decl):
        final define:Frame->Dynamic->Void = definer(decl.name, false);
        final info:FunctionInfo = compileFunction(decl);
        return f -> {
          define(f, new MSFunction(runtime, info, f, f.self));
          return null;
        };

      case EVar(decls):
        final steps:Array<Eval> = [];
        for (decl in decls)
        {
          if (decl.pattern != null)
          {
            steps.push(compileDestructure(decl.pattern, compile(decl.value), decl.constant));
            continue;
          }
          final isFunction:Bool = decl.value != null && decl.value.e.match(EFunction(_));
          var define:Null<Frame->Dynamic->Void> = isFunction ? definer(decl.name, decl.constant) : null;
          final value:Null<Eval> = decl.value == null ? null : compile(decl.value);
          if (define == null) define = definer(decl.name, decl.constant);
          steps.push(f -> {
            define(f, value == null ? null : value(f));
            return null;
          });
        }
        if (steps.length == 1) return steps[0];
        return f -> {
          for (step in steps) step(f);
          return null;
        };

      case EBlock(body):
        return compileBlock(body, true);

      case EIf(cond, then, otherwise):
        final c:Eval = compile(cond);
        final a:Eval = compileScoped(then);
        if (otherwise == null)
        {
          return f -> {
            if (runtime.truthy(c(f))) a(f);
            return null;
          };
        }
        final b:Eval = compileScoped(otherwise);
        return f -> {
          if (runtime.truthy(c(f))) a(f);
          else b(f);
          return null;
        };

      case EWhile(cond, body):
        final c:Eval = compile(cond);
        final b:Eval = compileScoped(body);
        return f -> {
          while (runtime.truthy(c(f)))
          {
            b(f);
            runtime.tick();
            if (runtime.flow != Runtime.FLOW_NONE)
            {
              if (runtime.flow == Runtime.FLOW_BREAK)
              {
                runtime.flow = Runtime.FLOW_NONE;
                break;
              }
              if (runtime.flow == Runtime.FLOW_CONTINUE) runtime.flow = Runtime.FLOW_NONE;
              else break;
            }
          }
          return null;
        };

      case EDoWhile(body, cond):
        final c:Eval = compile(cond);
        final b:Eval = compileScoped(body);
        return f -> {
          do
          {
            b(f);
            runtime.tick();
            if (runtime.flow != Runtime.FLOW_NONE)
            {
              if (runtime.flow == Runtime.FLOW_BREAK)
              {
                runtime.flow = Runtime.FLOW_NONE;
                break;
              }
              if (runtime.flow == Runtime.FLOW_CONTINUE) runtime.flow = Runtime.FLOW_NONE;
              else break;
            }
          }
          while (runtime.truthy(c(f)));
          return null;
        };

      case EFor(key, value, iterable, body):
        return compileFor(key, value, iterable, body);

      case EReturn(value):
        if (value == null)
        {
          return f -> {
            runtime.returnValue = null;
            runtime.flow = Runtime.FLOW_RETURN;
            return null;
          };
        }
        final v:Eval = compile(value);
        return f -> {
          runtime.returnValue = v(f);
          runtime.flow = Runtime.FLOW_RETURN;
          return null;
        };

      case EBreak:
        return f -> {
          runtime.flow = Runtime.FLOW_BREAK;
          return null;
        };

      case EContinue:
        return f -> {
          runtime.flow = Runtime.FLOW_CONTINUE;
          return null;
        };

      case EThrow(value):
        final v:Eval = compile(value);
        return f -> runtime.throwValue(v(f));

      case ETry(body, catchName, catchBody, finallyBody):
        return compileTry(body, catchName, catchBody, finallyBody);

      case ESwitch(subject, cases, defaultBody):
        final s:Eval = compile(subject);
        final caseValues:Array<Array<Eval>> = [for (c in cases) [for (v in c.values) compile(v)]];
        final caseBodies:Array<Eval> = [for (c in cases) compileBlock(c.body, true)];
        final fallback:Null<Eval> = defaultBody == null ? null : compileBlock(defaultBody, true);
        return f -> {
          final value:Dynamic = s(f);
          for (i in 0...caseValues.length)
          {
            for (candidate in caseValues[i])
            {
              if (runtime.equals(value, candidate(f)))
              {
                caseBodies[i](f);
                return null;
              }
            }
          }
          if (fallback != null) fallback(f);
          return null;
        };

      case EClass(decl):
        return compileClass(decl, line);

      case EImport(path, alias, isFile):
        return compileImport(path, alias, isFile, line);

      case ESpread(_):
        return fail('Spread "..." can only be used in arrays, objects and calls', line);

      case EDefer(body):
        final deferred:Eval = compile(body);
        return f -> {
          if (f.defers == null) f.defers = [];
          f.defers.push(() -> deferred(f));
          return null;
        };

      case ESafeCall(target, args):
        final callee:Eval = compile(target);
        final argsEval:Frame->Array<Dynamic> = compileArgs(args);
        return f -> {
          final fn:Dynamic = callee(f);
          return fn == null ? null : runtime.callValue(fn, argsEval(f));
        };

      case EMatch(subject, cases, fallback):
        final s:Eval = compile(subject);
        final caseValues:Array<Array<Eval>> = [for (c in cases) [for (v in c.values) compile(v)]];
        final guards:Array<Null<Eval>> = [for (c in cases) c.guard == null ? null : compile(c.guard)];
        final results:Array<Eval> = [for (c in cases) compile(c.value)];
        final otherwise:Null<Eval> = fallback == null ? null : compile(fallback);
        return f -> {
          final value:Dynamic = s(f);
          for (i in 0...caseValues.length)
          {
            var matched:Bool = false;
            for (candidate in caseValues[i])
            {
              final expected:Dynamic = candidate(f);
              if (runtime.equals(value, expected) || (Std.isOfType(expected, MSRange) && runtime.contains(expected, value)))
              {
                matched = true;
                break;
              }
            }
            final guard:Null<Eval> = guards[i];
            if (matched && (guard == null || runtime.truthy(guard(f)))) return results[i](f);
          }
          return otherwise == null ? null : otherwise(f);
        };

      case EEnum(name, values):
        final define:Frame->Dynamic->Void = definer(name, true);
        final names:Array<String> = [for (v in values) v.name];
        final explicit:Array<Null<Eval>> = [for (v in values) v.value == null ? null : compile(v.value)];
        return f -> {
          final object:Dynamic = {};
          final lookup:Map<String, String> = new Map();
          var next:Int = 0;
          for (i in 0...names.length)
          {
            final custom:Null<Eval> = explicit[i];
            final value:Dynamic = custom == null ? next : custom(f);
            if (Std.isOfType(value, Int)) next = (value : Int) + 1;
            Reflect.setField(object, names[i], value);
            lookup.set(runtime.stringify(value), names[i]);
          }
          Reflect.setField(object, 'names', names.copy());
          Reflect.setField(object, 'nameOf', Reflect.makeVarArgs(args -> lookup.get(runtime.stringify(args[0]))));
          define(f, object);
          return null;
        };
    }
  }

  function compileScoped(expr:Expr):Eval
  {
    return switch (expr.e)
    {
      case EBlock(body): compileBlock(body, true);
      default:
        pushBlock();
        final compiled:Eval = compile(expr);
        popBlock();
        final runtime:Runtime = rt;
        final line:Int = expr.line;
        f -> {
          runtime.line = line;
          compiled(f);
          return null;
        };
    }
  }

  function compileBinop(op:String, a:Eval, b:Eval):Eval
  {
    final runtime:Runtime = rt;
    return switch (op)
    {
      case '+': f -> runtime.add(a(f), b(f));
      case '-', '*', '/', '%', '**': f -> runtime.arith(op, a(f), b(f));
      case '==': f -> runtime.equals(a(f), b(f));
      case '!=': f -> !runtime.equals(a(f), b(f));
      case '<': f -> runtime.compare(a(f), b(f)) < 0;
      case '<=': f -> runtime.compare(a(f), b(f)) <= 0;
      case '>': f -> runtime.compare(a(f), b(f)) > 0;
      case '>=': f -> runtime.compare(a(f), b(f)) >= 0;
      case '&&': f -> {
          final left:Dynamic = a(f);
          return runtime.truthy(left) ? b(f) : left;
        };
      case '||': f -> {
          final left:Dynamic = a(f);
          return runtime.truthy(left) ? left : b(f);
        };
      case '??': f -> {
          final left:Dynamic = a(f);
          return left != null ? left : b(f);
        };
      case 'is': f -> runtime.isInstance(a(f), b(f));
      case 'in': f -> runtime.contains(b(f), a(f));
      default: f -> runtime.bitwise(op, a(f), b(f));
    }
  }

  function applyOp(op:String, current:Dynamic, value:Dynamic):Dynamic
  {
    return switch (op)
    {
      case '+=': rt.add(current, value);
      case '-=', '*=', '/=', '%=', '**=': rt.arith(op.substr(0, op.length - 1), current, value);
      default: rt.bitwise(op.substr(0, op.length - 1), current, value);
    }
  }

  function compileAssign(op:String, target:Expr, value:Eval, line:Int):Eval
  {
    final runtime:Runtime = rt;
    final self:Compiler = this;
    switch (target.e)
    {
      case EIdent(name):
        final set:Frame->Dynamic->Dynamic = setter(name, line);
        if (op == '=') return f -> set(f, value(f));
        final get:Eval = getter(name);
        if (op == '??=') return f -> {
          final current:Dynamic = get(f);
          return current != null ? current : set(f, value(f));
        };
        return f -> set(f, self.applyOp(op, get(f), value(f)));

      case EField(objectExpr, name, _):
        final object:Eval = compile(objectExpr);
        if (op == '=') return f -> runtime.setField(object(f), name, value(f));
        return f -> {
          final o:Dynamic = object(f);
          final current:Dynamic = runtime.getField(o, name);
          if (op == '??=') return current != null ? current : runtime.setField(o, name, value(f));
          return runtime.setField(o, name, self.applyOp(op, current, value(f)));
        };

      case EIndex(objectExpr, indexExpr, _):
        final object:Eval = compile(objectExpr);
        final index:Eval = compile(indexExpr);
        if (op == '=') return f -> {
          final o:Dynamic = object(f);
          final i:Dynamic = index(f);
          return runtime.setIndex(o, i, value(f));
        };
        return f -> {
          final o:Dynamic = object(f);
          final i:Dynamic = index(f);
          final current:Dynamic = runtime.getIndex(o, i);
          if (op == '??=') return current != null ? current : runtime.setIndex(o, i, value(f));
          return runtime.setIndex(o, i, self.applyOp(op, current, value(f)));
        };

      default:
        return fail('Invalid assignment target', line);
    }
  }

  function compileIncrement(target:Expr, delta:Int, prefix:Bool, line:Int):Eval
  {
    final runtime:Runtime = rt;
    switch (target.e)
    {
      case EIdent(name):
        final get:Eval = getter(name);
        final set:Frame->Dynamic->Dynamic = setter(name, line);
        return f -> {
          final old:Dynamic = get(f);
          final updated:Dynamic = runtime.add(old, delta);
          set(f, updated);
          return prefix ? updated : old;
        };
      case EField(objectExpr, name, _):
        final object:Eval = compile(objectExpr);
        return f -> {
          final o:Dynamic = object(f);
          final old:Dynamic = runtime.getField(o, name);
          final updated:Dynamic = runtime.add(old, delta);
          runtime.setField(o, name, updated);
          return prefix ? updated : old;
        };
      case EIndex(objectExpr, indexExpr, _):
        final object:Eval = compile(objectExpr);
        final index:Eval = compile(indexExpr);
        return f -> {
          final o:Dynamic = object(f);
          final i:Dynamic = index(f);
          final old:Dynamic = runtime.getIndex(o, i);
          final updated:Dynamic = runtime.add(old, delta);
          runtime.setIndex(o, i, updated);
          return prefix ? updated : old;
        };
      default:
        return fail('Invalid increment target', line);
    }
  }

  function compileFor(key:Null<String>, value:String, iterable:Expr, body:Expr):Eval
  {
    final runtime:Runtime = rt;
    pushBlock();
    final source:Null<Eval> = switch (iterable.e)
    {
      case ERange(_, _): null;
      default: compile(iterable);
    }
    var from:Null<Eval> = null;
    var to:Null<Eval> = null;
    switch (iterable.e)
    {
      case ERange(a, b):
        from = compile(a);
        to = compile(b);
      default:
    }
    final keySlot:Int = key == null ? -1 : declare(key, false);
    final valueSlot:Int = declare(value, false);
    final loopBody:Eval = switch (body.e)
    {
      case EBlock(items): compileBlock(items, true);
      default: compileScoped(body);
    }
    popBlock();

    if (source == null && key == null)
    {
      final start:Eval = from;
      final end:Eval = to;
      return f -> {
        var i:Int = Builtins.toInt(start(f));
        final limit:Int = Builtins.toInt(end(f));
        while (i < limit)
        {
          f.slots[valueSlot] = i;
          loopBody(f);
          i++;
          runtime.tick();
          if (runtime.flow != Runtime.FLOW_NONE)
          {
            if (runtime.flow == Runtime.FLOW_BREAK)
            {
              runtime.flow = Runtime.FLOW_NONE;
              break;
            }
            if (runtime.flow == Runtime.FLOW_CONTINUE) runtime.flow = Runtime.FLOW_NONE;
            else break;
          }
        }
        return null;
      };
    }

    final iterableEval:Eval = source != null ? source : {
      final start:Eval = from;
      final end:Eval = to;
      f -> new MSRange(Builtins.toInt(start(f)), Builtins.toInt(end(f)));
    };

    if (key == null)
    {
      return f -> {
        final iterator:Iterator<Dynamic> = runtime.iterate(iterableEval(f));
        while (iterator.hasNext())
        {
          f.slots[valueSlot] = iterator.next();
          loopBody(f);
          runtime.tick();
          if (runtime.flow != Runtime.FLOW_NONE)
          {
            if (runtime.flow == Runtime.FLOW_BREAK)
            {
              runtime.flow = Runtime.FLOW_NONE;
              break;
            }
            if (runtime.flow == Runtime.FLOW_CONTINUE) runtime.flow = Runtime.FLOW_NONE;
            else break;
          }
        }
        return null;
      };
    }

    return f -> {
      final iterator:Iterator<Runtime.KeyValue> = runtime.iteratePairs(iterableEval(f));
      while (iterator.hasNext())
      {
        final pair:Runtime.KeyValue = iterator.next();
        f.slots[keySlot] = pair.key;
        f.slots[valueSlot] = pair.value;
        loopBody(f);
        runtime.tick();
        if (runtime.flow != Runtime.FLOW_NONE)
        {
          if (runtime.flow == Runtime.FLOW_BREAK)
          {
            runtime.flow = Runtime.FLOW_NONE;
            break;
          }
          if (runtime.flow == Runtime.FLOW_CONTINUE) runtime.flow = Runtime.FLOW_NONE;
          else break;
        }
      }
      return null;
    };
  }

  function compileTry(body:Expr, catchName:Null<String>, catchBody:Null<Expr>, finallyBody:Null<Expr>):Eval
  {
    final runtime:Runtime = rt;
    final tryEval:Eval = compileScoped(body);
    var catchEval:Null<Eval> = null;
    var catchSlot:Int = -1;
    if (catchBody != null)
    {
      pushBlock();
      if (catchName != null) catchSlot = declare(catchName, false);
      catchEval = compileScoped(catchBody);
      popBlock();
    }
    final finallyEval:Null<Eval> = finallyBody == null ? null : compileScoped(finallyBody);
    final slot:Int = catchSlot;
    final handler:Null<Eval> = catchEval;

    return f -> {
      final line:Int = runtime.line;
      var pending:Dynamic = null;
      var failed:Bool = false;
      try
      {
        tryEval(f);
      }
      catch (e:Dynamic)
      {
        runtime.line = line;
        if (handler != null)
        {
          if (slot >= 0) f.slots[slot] = runtime.caughtValue(e);
          if (finallyEval == null)
          {
            handler(f);
          }
          else
          {
            try
            {
              handler(f);
            }
            catch (inner:Dynamic)
            {
              pending = inner;
              failed = true;
            }
          }
        }
        else
        {
          pending = e;
          failed = true;
        }
      }
      if (finallyEval != null)
      {
        final savedFlow:Int = runtime.flow;
        final savedReturn:Dynamic = runtime.returnValue;
        runtime.flow = Runtime.FLOW_NONE;
        finallyEval(f);
        if (runtime.flow == Runtime.FLOW_NONE)
        {
          runtime.flow = savedFlow;
          runtime.returnValue = savedReturn;
        }
        else
        {
          failed = false;
        }
      }
      if (failed) throw pending;
      return null;
    };
  }

  function compileDestructure(pattern:Pattern, value:Eval, constant:Bool):Eval
  {
    final runtime:Runtime = rt;
    switch (pattern)
    {
      case PArray(names, rest):
        final defines:Array<Null<Frame->Dynamic->Void>> = [for (name in names) name == null ? null : definer(name, constant)];
        final restDefine:Null<Frame->Dynamic->Void> = rest == null ? null : definer(rest, constant);
        return f -> {
          final source:Array<Dynamic> = runtime.toArray(value(f));
          for (i in 0...defines.length)
          {
            final define:Null<Frame->Dynamic->Void> = defines[i];
            if (define != null) define(f, i < source.length ? source[i] : null);
          }
          if (restDefine != null) restDefine(f, source.slice(defines.length));
          return null;
        };
      case PObject(fields, rest):
        final keys:Array<String> = [for (field in fields) field.key];
        final fallbacks:Array<Null<Eval>> = [for (field in fields) field.value == null ? null : compile(field.value)];
        final defines:Array<Frame->Dynamic->Void> = [for (field in fields) definer(field.name, constant)];
        final restDefine:Null<Frame->Dynamic->Void> = rest == null ? null : definer(rest, constant);
        return f -> {
          final source:Dynamic = value(f);
          if (source == null) return runtime.error('Cannot destructure null');
          for (i in 0...keys.length)
          {
            var item:Dynamic = runtime.getField(source, keys[i]);
            final fallback:Null<Eval> = fallbacks[i];
            if (item == null && fallback != null) item = fallback(f);
            defines[i](f, item);
          }
          if (restDefine != null)
          {
            final remaining:Dynamic = {};
            for (pair in runtime.iteratePairs(source))
            {
              if (Std.isOfType(pair.key, String) && !keys.contains(pair.key)) Reflect.setField(remaining, pair.key, pair.value);
            }
            restDefine(f, remaining);
          }
          return null;
        };
    }
  }

  function compileClass(decl:ClassDecl, line:Int):Eval
  {
    final runtime:Runtime = rt;
    final define:Frame->Dynamic->Void = definer(decl.name, false);
    final parent:Null<Eval> = decl.parent == null ? null : compile(decl.parent);
    final ref:ClassRef = new ClassRef();
    final previousRef:Null<ClassRef> = classRef;
    classRef = ref;

    final instanceNames:Array<String> = [];
    final instanceInits:Array<Null<FunctionInfo>> = [];
    final staticNames:Array<String> = [];
    final staticInits:Array<Null<FunctionInfo>> = [];
    for (field in decl.fields)
    {
      final init:Null<FunctionInfo> = field.value == null ? null : compileFunction({
        name: decl.name + '.' + field.name,
        params: [],
        body: {e: EReturn(field.value), line: field.value.line},
        arrow: false,
        isStatic: field.isStatic
      });
      if (field.isStatic)
      {
        staticNames.push(field.name);
        staticInits.push(init);
      }
      else
      {
        instanceNames.push(field.name);
        instanceInits.push(init);
      }
    }

    final methodNames:Array<String> = [];
    final methodInfos:Array<FunctionInfo> = [];
    final methodStatic:Array<Bool> = [];
    for (method in decl.methods)
    {
      final info:FunctionInfo = compileFunction(method);
      info.name = decl.name + '.' + method.name;
      methodNames.push(method.name);
      methodInfos.push(info);
      methodStatic.push(method.isStatic);
    }

    final getterNames:Array<String> = [];
    final getterInfos:Array<FunctionInfo> = [];
    for (getter in (decl.getters == null ? [] : decl.getters))
    {
      final info:FunctionInfo = compileFunction(getter);
      info.name = decl.name + '.get ' + getter.name;
      getterNames.push(getter.name);
      getterInfos.push(info);
    }
    final setterNames:Array<String> = [];
    final setterInfos:Array<FunctionInfo> = [];
    for (setter in (decl.setters == null ? [] : decl.setters))
    {
      final info:FunctionInfo = compileFunction(setter);
      info.name = decl.name + '.set ' + setter.name;
      setterNames.push(setter.name);
      setterInfos.push(info);
    }

    classRef = previousRef;
    final name:String = decl.name;

    return f -> {
      final parentValue:Dynamic = parent == null ? null : parent(f);
      if (parent != null && parentValue == null) runtime.error('Parent class of "' + name + '" is null');
      final scriptParent:Null<MSClass> = Std.isOfType(parentValue, MSClass) ? parentValue : null;
      final haxeParent:Null<Class<Dynamic>> = scriptParent == null && parentValue != null ? cast parentValue : null;
      final cls:MSClass = new MSClass(runtime, name, scriptParent, haxeParent, f);
      ref.value = cls;
      for (i in 0...instanceNames.length)
      {
        cls.fieldNames.push(instanceNames[i]);
        cls.fieldInits.push(instanceInits[i]);
      }
      for (i in 0...methodNames.length)
      {
        if (methodStatic[i]) cls.statics.set(methodNames[i], new MSFunction(runtime, methodInfos[i], f, cls));
        else cls.methods.set(methodNames[i], new MSFunction(runtime, methodInfos[i], f, null));
      }
      for (i in 0...getterNames.length) cls.getters.set(getterNames[i], new MSFunction(runtime, getterInfos[i], f, null));
      for (i in 0...setterNames.length) cls.setters.set(setterNames[i], new MSFunction(runtime, setterInfos[i], f, null));
      define(f, cls);
      for (i in 0...staticNames.length)
      {
        final init:Null<FunctionInfo> = staticInits[i];
        cls.statics.set(staticNames[i], init == null ? null : runtime.invokeInfo(init, f, cls, []));
      }
      return null;
    };
  }

  function compileImport(path:String, alias:Null<String>, isFile:Bool, line:Int):Eval
  {
    final runtime:Runtime = rt;
    if (isFile)
    {
      if (alias == null)
      {
        return f -> {
          runtime.script.importAll(path);
          return null;
        };
      }
      final define:Frame->Dynamic->Void = definer(alias, false);
      return f -> {
        define(f, runtime.script.importModule(path));
        return null;
      };
    }
    if (StringTools.endsWith(path, '.*')) return fail('Wildcard imports are not supported', line);
    final name:String = alias != null ? alias : path.substr(path.lastIndexOf('.') + 1);
    final define:Frame->Dynamic->Void = definer(name, false);
    return f -> {
      define(f, runtime.script.resolveType(path));
      return null;
    };
  }
}
