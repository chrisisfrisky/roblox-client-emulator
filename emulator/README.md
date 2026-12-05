# emulator

runs a client script offline against a fake roblox and prints what it touched and what it sent. the main path runs the
untranslated client bytecode in a native luau 0.748 vm.

## setup

`python host/setup_luau.py` downloads luau 0.748 and applies the two engine differences. `python host/build.py` then
builds `host/build/emuhost.exe` and `host/build/luau-compile.exe` with zig. source scripts are compiled with that
compiler, so they always come from the same luau as the vm. set `ZIG` to your zig.exe if zig is not on the path.

## run

    python run.py <script.bin|.luau> [--remotes <remotes.txt>] [--seconds 60] [--steps 3e8] [--timeout 120]

        --live          answer datatype cache misses from studio (see the studio bridge)
        --trace         log every fake datatype and engine call with its arguments and results
        --errors N      log the first N caught errors, behaviour stays the same
        --verbose       log every instance index
        --checks        log both sides of what the script compares, and the errors it catches itself
        --watch v       point out comparisons with v too (game id, place id and the player always are)
        --force "SITE=true|false"   make one comparison, named by its site in --checks, answer that way
        --events f      write the run as structured events
        --work dir      a folder of its own for the files a run builds
        --setup x.lua   a file run before the script, it sees R
        --tree <dir>    mount dumped scripts, so require runs them
        --deferred      SignalBehavior Deferred
        --invent        make up missing instances, without it WaitForChild really waits

output: `> ...` remote calls, `+ ...` touches, `=== STOPPED` means the step budget ran out (the stack is shown).

a `--setup` file sees `R`: `R.hook(base)` replaces globals, `R.add(class, path)` adds instances. it can also play the
server. `R.after(t, function() R.serverFire("ReplicatedStorage.Remotes.X", args...) end)` fires that RemoteEvent's
OnClientEvent at game time t, and `R.serverReply("ReplicatedStorage.Remotes.F", fn)` answers its InvokeServer with fn's
results. both show up as `server` events.

## chains

a run that needs more than one script, extra modules or a scripted server is a chain: one json file in
`games/<game>/chains/<name>.json`. the dashboard lists them under chains and edits them (same file), the mcp server has
`list_chains`/`get_chain`/`save_chain`, and from a terminal:

    python run.py --chain ../games/<game>/chains/<name>.json [flags win over its settings]

    title, about        shown on the dashboard
    entry               {script, path, name}: the script that starts the run. script is dump:<n>, mine:<file> or
                        file:<path in the game folder>; path is where it sits (default PlayerScripts.<name>)
    then                [{script, path, class: LocalScript|Script, after: s}], started in this order, each `after`
                        seconds after the entry first yields
    tree                mount the game's dump too (default true; also adds its remotes)
    mount               [{class, path, file}] one file at a path, or [{class, under, glob, numbers: [lo, hi]}] every
                        matching file under a parent, named from the file name (`021_ModuleScript_Foo.bin` -> Foo)
    add                 [{class, path}] empty instances, added before the mounts
    script_for          {module path: instance path}: what that module sees as `script`
    scenario            the stand-in server: [{reply, values} | {fire|invoke, at, args}]; {"$buffer": "<hex>"} is a buffer
    lua                 extra setup lua, runs after all of the above and sees R
    settings            seconds, timeout, steps, rig, invent, deferred, trace, checks, player, place, gameid, no_physics

## what did it check?

`python run.py script.luau --game 123456 --checks` prints lines like

    check * line 3: 123456 == 182381238 -> false   [chunk|proto|pc]

`*` is your game or player, a space strings and big numbers, `.` the rest. the part in brackets is the site `--force`
takes.

`host/watch.h` does this with the vm's single step hook. the script's bytecode runs as it is, a forced site has its one
jump rewritten. it also sees table lookups keyed by a watched value, and `find` / `match` / `rawequal` given one.

a value the script transforms first shows transformed, a constant against a constant is folded away by the compiler,
and a run is slower, protected scripts about 10x.

## events

`--events f.jsonl` writes the run as one json object a line. touches carry `rep` (every occurrence is written, not
only the first), the instance they were done to as a typed `target`, and the `site` / `ln` of the script instruction
behind them. that is read off the vm stack in c, so it costs the script no steps. with `--trace` every engine call also
carries typed `args` and `ret`, and the property reads the script makes itself are events too. sends carry typed args.

nothing of this is written without `--events`, so plain runs and the checks stay the same.

    python tracestore.py run/events.jsonl kind:call api:buffer.* th:1 t:0..5 "text" --limit 50

loads the file into `events.sqlite` next to it and prints the matching events. the dashboard reads runs the same way.

    --inspect N    stop at event N and write the script's stack there: per frame its site and line, every register,
                   its upvalues and constants. a run replays the same way from the same settings, so this is
                   "pause here" (host/inspect.h)
    --profile      instructions per script function and pc, library and fast calls, buffer.create sizes, as one
                   event at the end. slower, like --checks (host/profile.h)

## studio bridge

some roblox float math can't be reproduced bit for bit everywhere (CFrame.new(pos, target), rotation between vectors,
CFrame lerp, Path2D), so the emulator asks studio and caches the answers in `rbx/data/oracle_cache.json`. localhost
only, and studio only runs whitelisted datatype operations with typed arguments, never code.

1. open an empty throwaway place
2. start `python run.py ... --live`
3. within 90 s, in studio's command bar:
   `local H = game:GetService("HttpService") H.HttpEnabled = true loadstring(H:GetAsync("http://127.0.0.1:8765/bridge"))()`

the bridge keeps polling for an hour, so later `--live` runs reconnect by themselves. cached answers work with studio
closed.

## layout

    run.py          run a script
    check.py        every check at once
    bridge.py       the studio bridge
    transpile.py    the translator the legacy tools and studio/client_place.py use
    tracestore.py   load a run's events and query them
    host/           the c++ vm host, build.py, setup_luau.py
    rbx/            the fake roblox and its data
    tests/          probe and smoke scripts, studio captures
    checks/         what check.py runs: conformance, values_diff, parity, corpus, and probes/ for studio comparisons
    studio/         make studio places and read studio output
    dev/            data generators
    legacy/         the old translator emulator and vm debuggers

`host/host.cpp` is the vm host: named c functions that yield and rethrow like engine functions, typeof via `__type`,
the vector metatable, script threads, the step budget and the rng (the same pcg as roblox's Random).

`rbx/` is the fake roblox:

- `instances.lua` the tree, properties typed from the studio dump, events, tags, clone and destroy
- `behaviour.lua` derived properties, gui layout, services
- `datatypes.lua`, `moretypes.lua` (BrickColor, Font, DateTime, ...), `enums.lua`, `path2d.lua`
- `signatures.lua`, `arguments.lua` argument errors and casting
- `camera.lua`, `joints.lua`, `text.lua`, `localization.lua`, `unicode.lua`
- `runtime.lua` globals and the scheduler
- `oracle.lua` the studio bridge's cache

the classes, members and events come from `data/api.tsv` (a ReflectionService dump, rerun it after a studio update)
and the hand written `data/api_extra.tsv`. where the other data tables and some of the rules come from is in
`../NOTICE.md`.

## checks

`python check.py [--corpus] [--protected]` runs every check at once. run it after each change.

- error texts: `tests/fidelity/errors.luau` against `rbx/data/studio_errors_client.txt`, 602/602
- datatype values: `tests/fidelity/values.luau` against `rbx/data/studio_values.txt`, 381/381 bit identical (170 differ
  without the bridge, all within 1e-3)
- behaviour: `python checks/parity.py compare [suite] [--show]`, 66 cases in `tests/parity/` against
  `rbx/data/parity/` (immediate) and `parity_deferred/` (`--deferred`). to capture again: `python checks/parity.py
  place [--deferred]`, open it, press play, `python checks/parity.py capture [--deferred]`
- `checks/probes/*.luau`: run one in studio and with `run.py`, the outputs must match

to run something in a real client:

- `python studio/probe_place.py <probe.luau> <place.rbxlx> <block>` makes a place that runs a probe as a real client
  LocalScript. the command bar is not the same environment (loadstring, settings)
- `python studio/client_place.py <script.bin> <place.rbxlx>` runs the translated script as a LocalScript. translation
  halves the recursion depth, so it drifts from the native run late on. studio's script timeout is 10 s, raise it with
  `ScriptContext:SetTimeout` in the client datamodel
- `python studio/studio_log.py <block> <out>` pulls `@@BEGIN x` ... `@@END x` output out of studio's log

## legacy

`legacy/emulate.py`, `transpile.py` and `legacy/mock.lua` are the translator (`legacy/difftest.py` checks it),
`legacy/lvm.lua` a lua vm, and `studio/studio_place.py` with `studio/studio_run.luau` runs the translated script in
studio. `legacy/vmtrace.py <bin> <proto> <block>` logs the virtual pc and opcodes of an obfuscator's dispatch loop.
these need the official luau release binaries (luau.exe, luau-compile.exe).