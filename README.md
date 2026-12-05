# roblox-client-emulator

an offline roblox client emulator. it runs a client script, raw bytecode or luau source, in a native luau vm against a
fake roblox, and shows what the script touched, what it tried to send and what it compared.

every behaviour of the fake is measured against roblox studio: error texts, datatype results, layout and physics
numbers. so a script that fingerprints its environment gets the answers a real client would give.

## what it can do

an example of what has been run in it: a real game's obfuscated client anti-cheat, unmodified, booted in the order the
game boots it, with the server's side scripted. its environment probes all pass, its scan loop runs and reports back
like it would in a live server, and changing one thing at a time shows exactly which check fires. scripts can also
run next to the game's in a logged, offline executor environment, which was enough to see what a popular admin script
gets caught by, all without a live game, an account or the network.

## what is in here

    emulator/      the emulator: run.py, check.py, the fake roblox (rbx/), the c++ vm host (host/), checks and tests
    dashboard/     a local web app over the emulator
    scripts/       format.py, spacing.py, strip_comments.py
    docs/          the dashboard's api
    dashboard.bat  opens the dashboard

## requirements

- windows, python 3.11
- [zig](https://ziglang.org/download/), the host is built with `zig c++`
- optional: roblox studio, for the live bridge (`run.py --live`) and for measuring behaviour again
- optional: `pip install pywebview`, so the dashboard opens in its own window instead of an edge app window

## setup

    python emulator/host/setup_luau.py     # downloads luau 0.748 and applies two small engine patches
    python emulator/host/build.py          # builds emuhost.exe and luau-compile.exe, set ZIG=path\to\zig.exe if zig is not on the path

## use

    cd emulator
    python run.py path\to\script.luau --seconds 60
    python run.py path\to\script.bin --remotes path\to\remotes.txt --trace --checks
    python check.py                        # every fidelity check at once, prints the scores

`emulator/README.md` has every option, the layout of `rbx/` and `host/`, and how the checks work.

## dashboard

`dashboard.bat`, or `python dashboard/server.py --open`. it shows a run as a timeline: what the script asked, what it
was told, what it sent and how it ended. scripts you put in a `my_scripts` folder next to `dashboard` show up in it.

## mcp server

`dashboard/mcp_server.py` lets an ai agent work in the same place you do. it speaks mcp over stdio, starts the
dashboard if it is not running, and works through the dashboard's api, so you see what the agent does live and it sees
what you select.

`.mcp.json` registers it as `roblox-client-emulator` for claude code when you open the repository root. to have it in
every folder, add it at user scope:

```
claude mcp add -s user roblox-client-emulator -- python <repo>/dashboard/mcp_server.py
```

for another client, run `python dashboard/mcp_server.py`; it finds the dashboard from its own path, not the working
folder.

its 45 tools:

- runs: `start_run`, `wait_run`, `stop_run`, `get_run`, `list_runs`, `get_log`, `compare_runs`
- evidence: `query_events`, `events_around`, `inspect_event`, `get_story`, `get_surface`, `list_strings`,
  `get_profile`, `find_value_origin`
- cases: `list_cases`, `get_case`, `create_case`, `update_case`, `run_experiment`, `add_question`, `close_question`,
  `add_finding`, `add_note`, `set_label`, `list_labels`, `pin_event`
- with you: `get_ui_selection`, `point_user_to`, `get_messages`, `mark_message_done`, `get_activity`, `dashboard_url`
- scripts: `list_games`, `list_scripts`, `get_game`, `list_chains`, `get_chain`, `save_chain`, `remove_chain`
- cleanup: `remove_run`, `clean_runs`, `remove_case`, `remove_item`, `clear`

## formatting

    pip install black clang-format
    python scripts/format.py               # stylua, black, clang-format, prettier, then spacing

## licence

gpl-2.0-or-later, see `LICENSE`. parts of the emulator are derived from a gpl-2.0-or-later project, `NOTICE.md` lists
which ones, and the other third party parts (luau, the inter font).

roblox, roblox studio and luau are trademarks of roblox corporation. this project is not affiliated with, sponsored by
or endorsed by roblox corporation.
