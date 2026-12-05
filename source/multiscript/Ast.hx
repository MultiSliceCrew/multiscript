package multiscript;

typedef Expr =
{
  var e:ExprDef;
  var line:Int;
}

@:keep
enum Const
{
  CInt(value:Int);
  CFloat(value:Float);
  CString(value:String);
  CBool(value:Bool);
  CNull;
}

typedef Param =
{
  var name:String;
  var value:Null<Expr>;
  var rest:Bool;
}

typedef FunctionDecl =
{
  var name:Null<String>;
  var params:Array<Param>;
  var body:Expr;
  var arrow:Bool;
  var isStatic:Bool;
}

typedef VarDecl =
{
  var name:String;
  var value:Null<Expr>;
  var constant:Bool;
  var ?pattern:Pattern;
}

@:keep
enum Pattern
{
  PArray(names:Array<Null<String>>, rest:Null<String>);
  PObject(fields:Array<PatternField>, rest:Null<String>);
}

typedef PatternField =
{
  var key:String;
  var name:String;
  var value:Null<Expr>;
}

typedef MatchCase =
{
  var values:Array<Expr>;
  var guard:Null<Expr>;
  var value:Expr;
}

typedef EnumValue =
{
  var name:String;
  var value:Null<Expr>;
}

typedef ClassField =
{
  var name:String;
  var value:Null<Expr>;
  var isStatic:Bool;
}

typedef ClassDecl =
{
  var name:String;
  var parent:Null<Expr>;
  var fields:Array<ClassField>;
  var methods:Array<FunctionDecl>;
  var ?getters:Array<FunctionDecl>;
  var ?setters:Array<FunctionDecl>;
}

typedef SwitchCase =
{
  var values:Array<Expr>;
  var body:Array<Expr>;
}

typedef ObjectField =
{
  var key:String;
  var value:Expr;
}

@:keep
enum ExprDef
{
  EConst(c:Const);
  EIdent(name:String);
  EThis;
  ESuper;
  EInterp(parts:Array<Expr>);
  EArray(items:Array<Expr>);
  EObject(fields:Array<ObjectField>);
  EField(target:Expr, name:String, safe:Bool);
  EIndex(target:Expr, index:Expr, safe:Bool);
  ECall(target:Expr, args:Array<Expr>);
  ENew(target:Expr, args:Array<Expr>);
  EUnop(op:String, prefix:Bool, target:Expr);
  EBinop(op:String, left:Expr, right:Expr);
  EAssign(op:String, target:Expr, value:Expr);
  ETernary(cond:Expr, then:Expr, otherwise:Expr);
  ERange(from:Expr, to:Expr);
  EFunction(decl:FunctionDecl);
  EVar(decls:Array<VarDecl>);
  EBlock(body:Array<Expr>);
  EIf(cond:Expr, then:Expr, otherwise:Null<Expr>);
  EWhile(cond:Expr, body:Expr);
  EDoWhile(body:Expr, cond:Expr);
  EFor(key:Null<String>, value:String, iterable:Expr, body:Expr);
  EReturn(value:Null<Expr>);
  EBreak;
  EContinue;
  EThrow(value:Expr);
  ETry(body:Expr, catchName:Null<String>, catchBody:Null<Expr>, finallyBody:Null<Expr>);
  ESwitch(subject:Expr, cases:Array<SwitchCase>, defaultBody:Null<Array<Expr>>);
  EClass(decl:ClassDecl);
  EImport(path:String, alias:Null<String>, file:Bool);
  EFunDecl(decl:FunctionDecl);
  ESpread(value:Expr);
  EMatch(subject:Expr, cases:Array<MatchCase>, fallback:Null<Expr>);
  EEnum(name:String, values:Array<EnumValue>);
  ESafeCall(target:Expr, args:Array<Expr>);
  EDefer(body:Expr);
}
