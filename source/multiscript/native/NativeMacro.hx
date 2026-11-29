package multiscript.native;

#if macro
import haxe.io.Path;
import haxe.macro.Context;
import haxe.macro.Expr;
import sys.io.File;

class NativeMacro
{
  public static function embed():Array<Field>
  {
    final here:String = Context.resolvePath('multiscript/native/NativeMacro.hx');
    final file:String = Path.normalize(Path.join([Path.directory(here), '..', '..', '..', 'native', 'ms_native.cpp']));
    Context.registerModuleDependency(Context.getLocalModule(), file);
    final cls = Context.getLocalClass().get();
    cls.meta.add(':cppFileCode', [macro $v{File.getContent(file)}], cls.pos);
    return Context.getBuildFields();
  }
}
#end
