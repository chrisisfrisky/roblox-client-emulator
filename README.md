# roblox-client-emulator

an offline roblox client emulator. it runs a client script, raw bytecode or luau source, in a native luau vm against a
fake roblox, and shows what the script touched, what it tried to send and what it compared. the fake is measured
against roblox studio (error texts, datatype results, layout and physics numbers), so a script that fingerprints its
environment gets the answers a real client would give.

## layout

    emulator/      run.py, the fake roblox (rbx/), the c++ vm host (host/)
    dashboard/     a local web app and the mcp server
    formatting/    format.py, spacing.py, strip_comments.py

## setup

windows, python 3.11 and [zig](https://ziglang.org/download/) (the host is built with `zig c++`).

    python emulator/host/setup_luau.py     # downloads luau 0.748 and applies two small engine patches
    python emulator/host/build.py          # builds emuhost.exe, set ZIG=path\to\zig.exe if zig is not on the path

optional: roblox studio for the live bridge (`run.py --live`), `pip install pywebview` for a dashboard window of its own.

## use

    cd emulator
    python run.py path\to\script.luau --seconds 60
    python run.py path\to\script.luau --executor --live-network --persist-files

output: `> ...` remote calls, `+ ...` touches, `=== STOPPED` means the step budget ran out. every option, chains,
executor settings and the event format are in `emulator/README.md`.

## dashboard

`dashboard.bat`, or `python dashboard/server.py --open`. a run is shown as a timeline: what the script asked, what it
was told, what it sent and how it ended. to run a single script, paste it or open a file on the start page. it is
saved in `scripts/`, and files you put there yourself show up too.

## mcp server

`dashboard/mcp_server.py` lets an ai agent work in the same place you do. it speaks mcp over stdio, starts the
dashboard if it is not running and works through the dashboard's api, so you see what the agent does live and it sees
what you select.

`.mcp.json` registers it as `roblox-client-emulator` when you open the repository root in claude code. for every
folder, add it at user scope; any other client can run the same command:

    claude mcp add -s user roblox-client-emulator -- python <repo>/dashboard/mcp_server.py

scripts are named `dump:<n>` (a dumped script), `mine:<file>` (from `scripts/`) or `chain:<name>`. events are filtered
with `kind:call api:buffer.* th:1 t:0..5 seq:100..200 site:<chunk>|14|* target:Players.* "free text"`: terms are
and-ed, the same field twice is or-ed, `*` is a wildcard, `-kind:time` leaves a match out.

**runs**

| tool | what it does |
|---|---|
| `start_run` | run a script: `game`, `script`, `settings`, `force`, `watch`, `add`, `case` |
| `wait_run` | wait until a run ends and return its summary |
| `stop_run` | stop a run |
| `get_run` | summary of a run |
| `list_runs` | runs, newest first |
| `get_log` | the text output of a run |
| `compare_runs` | two runs aligned: where they first differ, what only one has, what was set differently |

**reading a run**

| tool | what it does |
|---|---|
| `get_story` | the run cut into phases (set up, asked the environment, waited, sent, died). read this first |
| `query_events` | events with a filter, one line each |
| `events_around` | the events just before and after one event |
| `inspect_event` | replay to one event and return the script's stack: frames, registers, upvalues, constants |
| `get_surface` | every distinct question the script put to the engine, with the answer and where it came from |
| `list_strings` | every string that crossed between the script and the engine |
| `find_value_origin` | the calls and reads that took or gave exactly this value |
| `get_profile` | script functions by instructions, library calls and buffer sizes (runs made with `profile`) |

**cases** (an investigation of one script)

| tool | what it does |
|---|---|
| `create_case`, `list_cases`, `get_case`, `update_case` | start, list, read and change a case (goal, state, baseline run) |
| `run_experiment` | try one change against the baseline: force a comparison, add objects, watch values, change settings |
| `add_question`, `close_question` | open questions and the finding that closes them |
| `add_finding` | record what is known, with the evidence (run, seq, experiment, site) |
| `add_note`, `set_label`, `list_labels`, `pin_event` | notes, names for sites and values, bookmarks |

**with you**

| tool | what it does |
|---|---|
| `get_ui_selection` | what you have selected on the page right now |
| `point_user_to` | shows you something in your activity line, with a go button |
| `get_messages`, `mark_message_done` | what you asked the agent from the page |
| `get_activity` | what happened in the workspace, by you and the agent |
| `dashboard_url` | where to open the page |

**games, scripts and chains**

| tool | what it does |
|---|---|
| `list_games`, `get_game` | games with a dump, and one game's remotes, default ids and added objects |
| `list_scripts` | a game's scripts with protected flag, case and last run |
| `list_chains`, `get_chain`, `save_chain`, `remove_chain` | chains: several scripts started in order, mounted modules, added objects and a scripted server |

**cleanup**

| tool | what it does |
|---|---|
| `remove_run`, `clean_runs` | delete one run, or many (`dry_run` by default) |
| `remove_case`, `remove_item` | delete a case, or one finding, question, note, pin or experiment |
| `clear` | empty a game's activity, messages, notes, labels or pins |

## formatting

    pip install black clang-format
    python formatting/format.py

## licence

gpl-2.0-or-later, see `LICENSE`. parts of the emulator are derived from a gpl-2.0-or-later project, `NOTICE.md` lists
which ones and the other third party parts (luau, the inter font).

roblox, roblox studio and luau are trademarks of roblox corporation. this project is not affiliated with, sponsored by
or endorsed by roblox corporation.
