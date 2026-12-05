package multiscript;

class Ease
{
  public static final NAMES:Array<String> = [
    'linear', 'smoothStep', 'smootherStep', 'quadIn', 'quadOut', 'quadInOut', 'cubeIn', 'cubeOut', 'cubeInOut', 'quartIn', 'quartOut', 'quartInOut',
    'quintIn', 'quintOut', 'quintInOut', 'sineIn', 'sineOut', 'sineInOut', 'expoIn', 'expoOut', 'expoInOut', 'circIn', 'circOut', 'circInOut',
    'backIn', 'backOut', 'backInOut', 'elasticIn', 'elasticOut', 'elasticInOut', 'bounceIn', 'bounceOut', 'bounceInOut'
  ];

  public static function get(name:Null<String>):Float->Float
  {
    if (name == null) return linear;
    return switch (name)
    {
      case 'smoothStep': t -> t * t * (3 - 2 * t);
      case 'smootherStep': t -> t * t * t * (t * (t * 6 - 15) + 10);
      case 'quadIn': t -> t * t;
      case 'quadOut': t -> 1 - (1 - t) * (1 - t);
      case 'quadInOut': inOut(t -> t * t);
      case 'cubeIn', 'cubicIn': t -> t * t * t;
      case 'cubeOut', 'cubicOut': t -> 1 - Math.pow(1 - t, 3);
      case 'cubeInOut', 'cubicInOut': inOut(t -> t * t * t);
      case 'quartIn': t -> Math.pow(t, 4);
      case 'quartOut': t -> 1 - Math.pow(1 - t, 4);
      case 'quartInOut': inOut(t -> Math.pow(t, 4));
      case 'quintIn': t -> Math.pow(t, 5);
      case 'quintOut': t -> 1 - Math.pow(1 - t, 5);
      case 'quintInOut': inOut(t -> Math.pow(t, 5));
      case 'sineIn': t -> 1 - Math.cos(t * Math.PI / 2);
      case 'sineOut': t -> Math.sin(t * Math.PI / 2);
      case 'sineInOut': t -> -(Math.cos(Math.PI * t) - 1) / 2;
      case 'expoIn': t -> t <= 0 ? 0 : Math.pow(2, 10 * t - 10);
      case 'expoOut': t -> t >= 1 ? 1 : 1 - Math.pow(2, -10 * t);
      case 'expoInOut': inOut(t -> t <= 0 ? 0 : Math.pow(2, 10 * t - 10));
      case 'circIn': t -> 1 - Math.sqrt(1 - t * t);
      case 'circOut': t -> Math.sqrt(1 - (t - 1) * (t - 1));
      case 'circInOut': inOut(t -> 1 - Math.sqrt(1 - t * t));
      case 'backIn': t -> 2.70158 * t * t * t - 1.70158 * t * t;
      case 'backOut': t -> 1 + 2.70158 * Math.pow(t - 1, 3) + 1.70158 * Math.pow(t - 1, 2);
      case 'backInOut': inOut(t -> 2.70158 * t * t * t - 1.70158 * t * t);
      case 'elasticIn': t -> t <= 0 ? 0 : (t >= 1 ? 1 : -Math.pow(2, 10 * t - 10) * Math.sin((t * 10 - 10.75) * (2 * Math.PI / 3)));
      case 'elasticOut': elasticOut;
      case 'elasticInOut': inOut(t -> 1 - elasticOut(1 - t));
      case 'bounceIn': t -> 1 - bounceOut(1 - t);
      case 'bounceOut': bounceOut;
      case 'bounceInOut': inOut(t -> 1 - bounceOut(1 - t));
      default: linear;
    }
  }

  public static function apply(name:Null<String>, t:Float):Float
  {
    return get(name)(t < 0 ? 0 : (t > 1 ? 1 : t));
  }

  static function linear(t:Float):Float
  {
    return t;
  }

  static function inOut(easeIn:Float->Float):Float->Float
  {
    return t -> t < 0.5 ? easeIn(t * 2) / 2 : 1 - easeIn((1 - t) * 2) / 2;
  }

  static function elasticOut(t:Float):Float
  {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    return Math.pow(2, -10 * t) * Math.sin((t * 10 - 0.75) * (2 * Math.PI / 3)) + 1;
  }

  static function bounceOut(t:Float):Float
  {
    if (t < 1 / 2.75) return 7.5625 * t * t;
    if (t < 2 / 2.75) return 7.5625 * (t -= 1.5 / 2.75) * t + 0.75;
    if (t < 2.5 / 2.75) return 7.5625 * (t -= 2.25 / 2.75) * t + 0.9375;
    return 7.5625 * (t -= 2.625 / 2.75) * t + 0.984375;
  }
}

typedef TweenField =
{
  var name:String;
  var from:Float;
  var to:Float;
}

class ScriptTween
{
  public var id:Int;
  public var target:Dynamic;
  public var props:Dynamic;
  public var fields:Null<Array<TweenField>> = null;
  public var duration:Float;
  public var delay:Float = 0;
  public var time:Float = 0;
  public var ease:Float->Float;
  public var type:String = 'once';
  public var onComplete:Dynamic = null;
  public var onUpdate:Dynamic = null;
  public var cancelled:Bool = false;
  public var forward:Bool = true;

  public function new(id:Int, target:Dynamic, props:Dynamic, duration:Float)
  {
    this.id = id;
    this.target = target;
    this.props = props;
    this.duration = duration;
    this.ease = Ease.get('linear');
  }
}

class ScriptSequence
{
  public var id:Int;
  public var steps:Array<Dynamic>;
  public var index:Int = 0;
  public var wait:Float = 0;
  public var loops:Int = 1;
  public var cancelled:Bool = false;

  public function new(id:Int, steps:Array<Dynamic>, loops:Int)
  {
    this.id = id;
    this.steps = steps;
    this.loops = loops;
  }
}
