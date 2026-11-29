import haxe.io.Path;
import multiscript.MSError;
import multiscript.MultiScript;
import sys.FileSystem;
import sys.io.File;

class Run
{
  static function main():Void
  {
    final args:Array<String> = Sys.args().copy();
    if (Sys.getEnv('HAXELIB_RUN') == '1' && args.length > 0)
    {
      final cwd:String = args.pop();
      if (FileSystem.exists(cwd)) Sys.setCwd(cwd);
    }

    final command:String = args.length > 0 ? args.shift() : 'help';
    try
    {
      switch (command)
      {
        case 'run':
          requireArgs(args, 1);
          final script:MultiScript = MultiScript.fromFile(args[0]);
          script.execute();
          if (script.exists('main'))
          {
            final result:Dynamic = script.call('main', [args.slice(1)]);
            if (result != null) Sys.println(script.runtime.stringify(result));
          }
        case 'compile':
          requireArgs(args, 1);
          for (input in expandInputs(args.length > 1 && !MultiScript.isScriptFile(args[1]) ? [args[0]] : args))
          {
            final output:String = args.length == 2 && Path.extension(args[1]) == 'mss' ? args[1] : Path.withoutExtension(input) + '.mss';
            final bytes:haxe.io.Bytes = MultiScript.compile(File.getContent(input), input);
            File.saveBytes(output, bytes);
            Sys.println(input + ' -> ' + output + ' (' + bytes.length + ' bytes)');
          }
        case 'check':
          requireArgs(args, 1);
          var failed:Int = 0;
          for (input in expandInputs(args))
          {
            try
            {
              MultiScript.parse(File.getContent(input), input);
              Sys.println('ok  ' + input);
            }
            catch (e:MSError)
            {
              failed++;
              Sys.println('err ' + e.message);
            }
          }
          if (failed > 0) Sys.exit(1);
        case 'version':
          Sys.println('MultiScript ' + MultiScript.VERSION);
        default:
          help();
      }
    }
    catch (e:MSError)
    {
      Sys.println(e.message);
      Sys.exit(1);
    }
  }

  static function expandInputs(inputs:Array<String>):Array<String>
  {
    final result:Array<String> = [];
    for (input in inputs)
    {
      if (FileSystem.isDirectory(input)) collect(input, result);
      else result.push(input);
    }
    return result;
  }

  static function collect(directory:String, result:Array<String>):Void
  {
    for (entry in FileSystem.readDirectory(directory))
    {
      final path:String = Path.join([directory, entry]);
      if (FileSystem.isDirectory(path)) collect(path, result);
      else if (Path.extension(path) == 'ms') result.push(path);
    }
  }

  static function requireArgs(args:Array<String>, count:Int):Void
  {
    if (args.length < count)
    {
      help();
      Sys.exit(1);
    }
  }

  static function help():Void
  {
    Sys.println('MultiScript ' + MultiScript.VERSION);
    Sys.println('');
    Sys.println('  haxelib run multiscript run <file.ms|file.mss> [args]   Run a script and its main()');
    Sys.println('  haxelib run multiscript compile <file.ms|folder> [out]  Compile to .mss bytecode');
    Sys.println('  haxelib run multiscript check <file.ms|folder>          Check syntax');
    Sys.println('  haxelib run multiscript version                         Show the version');
  }
}
