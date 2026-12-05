# MultiScript

A scripting language made with **Haxe** and **C++**, built for MultiSlice and any Haxe/Lime game.

- **`.ms`**: MultiScript source files.
- **`.mss`**: compiled MultiScript files. They are pre-parsed, compressed and checksummed, so they load faster and do not ship the source.
- Scripts are compiled into a tree of Haxe closures with variable slots resolved ahead of time, so there are no name lookups at runtime.
- On C++ targets, the lexer and the `.mss` checksum run in native C++. Every other target uses the identical Haxe implementation.
- Haxe interop: import Haxe classes and enums, construct them, call methods and read or write properties.

## Install

```bash
haxelib git multiscript https://github.com/MultiSliceCrew/multiscript
```

```xml
<haxelib name="multiscript" />
```

## Using it from Haxe

```haxe
import multiscript.MultiScript;

var script = MultiScript.fromSource(source, 'scripts/test.ms');
script.set('game', this);
script.execute();
script.call('onCreate');
var hp = script.get('health');

var bytes = MultiScript.compile(source, 'scripts/test.ms');
var compiled = MultiScript.fromBytes(bytes, 'scripts/test.mss');
```

| API | Description |
| --- | --- |
| `fromSource`, `fromBytes`, `fromData`, `fromFile` | Create a script from `.ms` source or `.mss` bytes |
| `execute()` | Run the top level of the script |
| `call(name, args)` | Call a global function (returns `null` if it does not exist) |
| `get`, `set`, `exists` | Read and write script globals |
| `compile(source)` | Compile to `.mss` bytes |
| `onPrint` | Receive `print` output |
| `update(elapsed)`, `destroy()` | Run timers, and clean up the script |
| `on`, `off`, `emit`, `MultiScript.broadcast` | Script events |
| `timeLimit`, `onError` | Stop slow calls, and handle errors from timers and events |
| `importer` | Load `import "file.ms"` modules (String source or Bytes) |
| `allowHaxeTypes`, `blockedTypes` | Control which Haxe types scripts can import |
| `MultiScript.sharedGlobals` | Globals visible to every script |

Errors are thrown as `multiscript.MSError`, which carries `file`, `line` and `reason`.

## The language

```js
import "utils.ms" as utils
import flixel.FlxG

const SPEED = 200
var score = 0

fun add(a, b = 1) => a + b
fun total(...values) {
  var sum = 0
  for (value in values) sum += value
  return sum
}

class Enemy {
  var hp = 100
  static var count = 0

  fun new(name) {
    this.name = name
    Enemy.count++
  }

  fun hit(damage) {
    hp -= damage
    return hp <= 0
  }

  fun toString() => "Enemy(${name}, ${hp})"
}

class Boss extends Enemy {
  fun new(name) {
    super(name)
    hp = 500
  }
  fun hit(damage) => super.hit(damage / 2)
}

fun main() {
  var boss = new Boss("Daddy")
  boss.hit(100)
  print(boss, Enemy.count)

  var list = [3, 1, 2].sort().map(x => x * 10)
  var data = {name: "bf", combo: 0, notes: [0, 1, 2, 3]}
  print(data.notes[-1], data?.missing ?? "none", list)

  for (i in 0...4) if (i % 2 == 0) print(i)
  for (key, value in data) print(key, value)

  switch (data.name) {
    case "bf", "pico": print("player")
    default: print("someone else")
  }

  try {
    error("oops")
  } catch (e) {
    print("caught", e)
  } finally {
    print("cleanup")
  }
}
```

- **Values:** `int`, `float`, `string`, `bool`, `null`, arrays, objects, maps, functions, classes, instances.
- **Variables:** `var`, `let`, and `const` (assigning to a `const` is an error).
- **Functions:**
  - `fun name() {}`, `fun name() => expr` and `function` declarations
  - Lambdas like `(a, b) => a + b` and `x => x * 2`
  - Default parameters and `...rest` parameters
  - Closures, and function declarations are hoisted
- **Classes:**
  - Fields, `static` fields and methods
  - `extends` a script class or a Haxe class (the Haxe object becomes the instance base)
  - `super(...)` and `super.method()`
  - Inside methods, fields can be used without `this`
- **Operator methods:** `add`, `sub`, `mul`, `div`, `mod`, `pow`, `neg`, `get`, `set`, `iterator`, `toString`.
- **Operators:**
  - Arithmetic: `+ - * / % **`
  - Comparison: `== != < <= > >=`
  - Logic: `&& || !` (they return operand values, like JS)
  - Null handling: `?? ?. ?.[]`
  - Bitwise: `& | ^ ~ << >>`
  - Assignment: `= += -= *= /= %= **= ??= &= |= ^= <<= >>=`
  - Others: `++ --`, `a ? b : c`, `is`, and ranges `a...b`
- **Strings:** `"..."` or `'...'`, with `${expr}` interpolation and the escapes `\n \t \r \0 \xNN \u{NNNN}`.
- **Control flow:** `if/else`, `while`, `do/while`, `for (x in iterable)`, `for (key, value in iterable)`, `switch` (no fallthrough), `break`, `continue`, `return`, `throw`, `try/catch/finally`.
- **Modules:** `import "file.ms" as name`, `import "file.ms"` (merges its globals) and `import haxe.Class as Alias`.

### New in 1.1

```js
enum Rank { SICK, GOOD = 5, BAD }

class Temperature {
  var celsius = 0
  get fahrenheit() => celsius * 9 / 5 + 32
  set fahrenheit(value) { celsius = (value - 32) * 5 / 9 }
}

var [first, second, ...others] = [1, 2, 3, 4]
var {x, y: why = 9, ...remaining} = {x: 1, z: 3}
var merged = [0, ...others, 5]
var options = {...defaults, speed: 2}
total(...merged)

var grade = match (score) {
  90...101 => "S",
  80...90 if score > 85 => "A+",
  80...90 => "A",
  _ => "B"
}

print(3 in merged, "a" in "cat", "x" in {x: 1}, callback?.())
print(format("{0} hit {name}", 1, {name: "bf"}), Rank.nameOf(5))
```

- **Spread:** `...` works in arrays, objects and function calls.
- **Destructuring:** `var [a, b, ...rest] = list` and `var {key, other: alias = fallback, ...rest} = object`.
- **`match` expressions:** they return a value. Cases can list several values, use ranges, and add an `if` guard. `_` is the fallback.
- **Enums:** `enum` with automatic or explicit values, plus `names` and `nameOf(value)`.
- **Class properties:** `get name()` and `set name(value)`.
- **`in` operator:** works on arrays, strings, ranges, maps, objects and instances.
- **Safe calls:** `fn?.()` returns `null` when `fn` is null.
- **New built-ins:** `format`, `zip`, `enumerate`, `sorted`, `reversed` and `math.roundTo`.
- **New string methods:** `format`, `count`, `capitalize`.
- **New array methods:** `unique`, `count`, `chunk`, `groupBy`, `sortBy`.

### New in 1.2

```js
var hp: Float = 100
fun heal(amount: Int = 10): Float => hp += amount

var result = 5 |> double |> add(10)
print([1, 2, 3, 4][1...3], "multislice"[5...10], [1, 2, 3][-2...3])

on("noteHit", (note) => print("hit", note))
emit("noteHit", 2)

var id = every(0.5, (count) => print("tick", count))
after(2, () => cancel(id))
```

- **Type hints:** `var x: Type`, `name: Type` parameters and `fun f(): Type` are accepted and ignored, so Haxe style code works.
- **Pipe operator:** `value |> fn` calls `fn(value)`, and `value |> fn(a)` calls `fn(value, a)`.
- **Slicing:** indexing an array or string with a range returns a slice. Negative bounds count from the end.
- **Events:** `on`, `once`, `off` and `emit` work across every loaded script. From Haxe, use `script.on`, `script.emit` and `MultiScript.broadcast`.
- **Timers:** `after(seconds, fn)`, `every(seconds, fn)` and `cancel(id)`. The host calls `script.update(elapsed)` every frame.
- **Stack traces:** errors keep the script call stack. `MSError.describe()` prints it, and `stack()` returns it inside scripts.
- **Time limit:** `script.timeLimit` stops calls that run longer than the given number of seconds.
- **Error handler:** `script.onError` receives errors from timers and events instead of throwing them.
- **Lifecycle:** `script.destroy()` calls `onDestroy`, stops the timers and removes the listeners of the script.
- **New built-ins:** `pipe`, `compose`, `stack`, `on`, `once`, `off`, `emit`, `after`, `every`, `cancel`.

### New in 1.3

```js
fun playCutscene() {
  busy = true
  defer busy = false
  if (skipped) return
  runCutscene()
}

var box = {x: 0, alpha: 1}
tween(box, {x: 300}, 0.5, "quadOut")
tween(box, {alpha: 0}, 1, {ease: "sineInOut", delay: 0.5, type: "pingpong", onComplete: () => print("faded")})

sequence(
  () => show("3"), 1,
  () => show("2"), 1,
  () => show("1"), 1,
  () => show("GO!")
)
repeatSequence(3, () => flash(), 0.2)

print(ease("bounceOut", 0.5))
```

- **`defer`:** runs a statement or block when the function returns, throws or ends, the last `defer` first. Inside loops it still waits for the function to end. `defer` can still be used as a variable name.
- **`tween(target, props, seconds, ease or options, onComplete)`:** animates number fields of script objects or Haxe objects. Options are `ease` (a name or a function), `delay`, `type` (`once`, `loop` or `pingpong`), `onUpdate` and `onComplete`. It returns an id for `cancel(id)`.
- **Easings:** `linear`, `smoothStep`, `smootherStep`, and `In`, `Out` and `InOut` versions of `quad`, `cube`, `quart`, `quint`, `sine`, `expo`, `circ`, `back`, `elastic` and `bounce`. `ease(name, t)` returns the eased value.
- **`sequence(...steps)`:** numbers wait that many seconds and functions are called, one after another. `repeatSequence(times, ...steps)` repeats it, 0 means forever. It returns an id for `cancel(id)`.
- **Hot reload:** `script.reload(source)` runs new code and keeps the values of variables and anything set from Haxe. Functions and classes come from the new code, `onReload()` is called, and an error in the new code keeps the old one running.
- **Profiler:** `script.startProfile()`, then `script.stopProfile()` returns every function with its calls, total time and own time, and `script.profileReport()` prints it.

Tweens and sequences run in `script.update(elapsed)`, like timers.

`print`, `str`, `int`, `float`, `bool`, `len`, `typeof`, `keys`, `values`, `has`, `range`, `assert`, `error`, `time`, `chr`, `ord`, `isInstance`, `call`, `copy`, `map`.

The `math` and `json` objects:

| `math` | `json` |
| --- | --- |
| `floor`, `ceil`, `round`, `abs`, `sqrt`, `pow` | `parse` |
| `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2` | `stringify` |
| `exp`, `log`, `min`, `max` | |
| `random`, `randomInt`, `randomFloat` | |
| `lerp`, `clamp`, `sign`, `isNaN`, `isFinite` | |
| constants `PI`, `E`, `INF`, `NAN` | |

String methods:

- **Case and trimming:** `upper`, `lower`, `trim`, `ltrim`, `rtrim`
- **Searching:** `contains`, `startsWith`, `endsWith`, `indexOf`, `lastIndexOf`
- **Slicing and splitting:** `split`, `substr`, `substring`, `slice`, `chars`, `lines`
- **Characters:** `charAt`, `code`
- **Building:** `replace`, `repeat`, `padStart`, `padEnd`, `reverse`
- **Converting:** `toInt`, `toFloat`

Array methods:

- **Adding and removing:** `push`, `pop`, `shift`, `unshift`, `insert`, `remove`, `removeAt`, `splice`, `clear`
- **Searching:** `indexOf`, `lastIndexOf`, `contains`, `find`, `findIndex`, `some`, `every`
- **Transforming:** `join`, `slice`, `concat`, `reverse`, `sort`, `map`, `filter`, `reduce`, `forEach`, `flatten`, `copy`
- **Inspecting:** `first`, `last`, `isEmpty`, `sum`, `min`, `max`

## Command line

```bash
haxelib run multiscript run game.ms
haxelib run multiscript compile scripts/
haxelib run multiscript check scripts/
```
