# api v2

what the page (`dashboard/static/`) and the MCP server (`dashboard/mcp_server.py`, registered in `.mcp.json`) talk to.
served by `dashboard/server.py`. code in `dashboard/`: `api.py` (routes), `workspace.py` (cases and the rest), `compare.py` (two runs),
`emulator/tracestore.py` (events).

## access

- 127.0.0.1 only, `Host` must be `127.0.0.1:<port>` or `localhost:<port>`
- every call sends `X-Token: <token of this launch>`. the server writes `{url, token}` to `dashboard/.session.json`
  while it runs (git-ignored), which is how a local client such as the MCP server finds it. a server that was killed
  hard leaves the file behind; a call then fails to connect
- `X-Author: agent` marks what the agent does; anything else is `you`
- the two streams take the token as `?token=` (a browser `EventSource` cannot send headers)
- errors: `400 {"error"}` bad input, `404` no such thing, `409` too many runs going (3 at most)

## scripts and runs

    GET  /api/v2/games                         {games, running: [run ids]}
    GET  /api/v2/scripts?game=                 every dumped script, my_scripts file and chain: ref, path, protected, case,
                                               last run (chains have kind Chain and ref chain:<name>)
    GET  /api/v2/chains?game=                  [{name, title, about, entry, error}]
    GET  /api/v2/chains/<name>?game=           {name, chain, error}: the json as stored and what is wrong with it
    POST /api/v2/chains/<name>                 {game, chain}: check and save games/<game>/chains/<name>.json (format in
                                               emulator/README.md, chains)
    POST /api/v2/chains/<name>/remove          {game}
    GET  /api/v2/files?game=                   .bin/.lua/.luau files in the game folder, for chain mounts
    GET  /api/v2/tree?game=                    scripts, remotes, defaults, added objects, classes that can be added
    POST /api/v2/runs                          {game, script: "dump:<n>"|"mine:<file>"|"chain:<name>", seconds, rig, invent, deferred,
                                                trace, checks, profile, input, player, place, gameid, force, watch, add,
                                                scenario, case}. scenario: [{fire: remote path, at: s, args: [...]} |
                                                {reply: remote path, values: [...]}], the stand-in server. a chain
                                                run keeps a copy of the chain, so replays run what ran
                                               -> {id}
    GET  /api/v2/runs?game=&case=&script=&limit=   newest first: verdict, events, sent, case, experiment, author
    GET  /api/v2/runs/<id>                     config, running, verdict, trust, blockers, network, checks, errors, pins
    GET  /api/v2/runs/<id>/events?q=&after=&limit=&last=1   paged events, filter language below -> {events, next,
                                               total}; last=1 gives the newest matching events (still oldest first)
    GET  /api/v2/runs/<id>/density?q=&buckets=  matching events per slice of game time (or of event order, `by: seq`,
                                               when time does not spread them), split into error / send / call
    GET  /api/v2/runs/<id>/log                 the text output (last 1500 lines)
    GET  /api/v2/runs/<id>/story               the run cut into phases (story.py)
    GET  /api/v2/runs/<id>/surface             every distinct question to the engine with its answers, source, compared
    GET  /api/v2/runs/<id>/strings | objects | threads | profile
    GET  /api/v2/runs/<id>/origin?value=       events that took or gave exactly this value (not data flow)
    POST /api/v2/runs/<id>/inspect             {seq}: replays the run to event seq and returns the script's stack there
                                               {same, event, replay_event, frames: [{site, line, registers, upvalues,
                                               constants}]}; kept per run and seq; replays are not listed as runs
    GET  /api/v2/runs/<id>/stream?token=&after=&q=   server-sent events: each event as `data:`, `event: end` when done
    POST /api/v2/runs/<id>/stop
    GET  /api/v2/compare?a=&b=&window=         two runs aligned: same_start, first {a, b, a_text, b_text}, events,
                                               only_a, only_b, aligned [{op same|a|b, …}], setup (what was set differently)

filter (`q`): `kind:call api:buffer.* th:1 t:0..5 seq:100..200 site:<chunk>|14|* target:Players.* "free text"`. `*`
is a wildcard, terms are and-ed, the same field twice is or-ed, `-kind:time` leaves out what a field term matches.

## cases

    GET  /api/v2/cases?game=                   cases with open questions, findings and experiments counted
    POST /api/v2/cases                         {game, title, script, goal, settings, run: true} -> the case; with a script
                                               it runs it once and makes that run the baseline
    GET  /api/v2/cases/<id>                    case + questions, findings, experiments, runs, state_line {latest,
                                               against_baseline: what the newest run changed against the baseline}
    POST /api/v2/cases/<id>                    {title, goal, state: open|stuck|done, baseline: run id}
    POST /api/v2/cases/<id>/questions          {text}
    POST /api/v2/questions/<id>                {state: open|closed, finding, text}
    POST /api/v2/cases/<id>/findings           {text, evidence: {run, seq, experiment, site}}
    POST /api/v2/cases/<id>/experiments        {change: {force: {site: bool}, add: [{class, path}], watch: [values],
                                                settings: {…}}, base_run, title} -> the experiment, already running.
                                               when its run ends, `result` gets one line: what moved against the base
    GET  /api/v2/experiments/<id>
    POST /api/v2/{findings|questions|notes|pins|experiments}/<id>/remove
    POST /api/v2/cases/<id>/remove                 (with its questions, findings, experiments)
    POST /api/v2/runs/<id>/remove                  (not while running)
    POST /api/v2/runs/clean                        {game?, dry_run (default true), all, older_than_hours}
    POST /api/v2/clear/{activity|messages|notes|labels|pins}   {game}

## notes, labels, pins

    GET/POST /api/v2/notes      ?game=&target= / {game, target, text}
    GET/POST /api/v2/labels     ?game=         / {game, target, name}   (empty name removes the label)
    GET/POST /api/v2/pins       ?game=&run=    / {game, run, seq, text}

a target is `kind:id`: `case:3`, `run:<id>`, `event:<run>:<seq>`, `site:<chunk|proto|pc>`, `instance:<path>`,
`string:<text>`, `value:<text>`, `check:<site>`, `remote:<path>`, `script:<ref>`, `experiment:<id>`, `finding:<id>`.

## working together

    GET  /api/v2/activity?game=&after=          every change, in order, with its author
    GET  /api/v2/activity/stream?token=&game=&after=   the same, live
    POST /api/v2/messages        {game, text, ref}     the page asks the agent something about `ref`
    GET  /api/v2/messages?game=&all=1                  pending ones (all with all=1)
    POST /api/v2/messages/<id>/done
    GET  /api/v2/ui                                    {selection, follow}: what the page has selected
    POST /api/v2/ui/selection    {selection: {game, target, text}}   the page says what is selected
    POST /api/v2/ui/follow       {follow: bool}
    POST /api/v2/ui/focus        {game, target}        the agent points the page at something (an activity row)
