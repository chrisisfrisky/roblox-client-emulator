# notice

parts of this emulator are derived from **roblox-engine-emulator**
(https://github.com/Anime-Vanguards/roblox-engine-emulator), Copyright 2026 The roblox-engine-emulator authors,
licensed under the GNU General Public License, version 2 or (at your option) any later version.

## ported or rewritten from it

| file | what |
|---|---|
| `emulator/rbx/reflection.lua` | the reflection data and ReflectionService |
| `emulator/rbx/behaviour.lua` | wedge moments, pathfinding argument checks and waits, ray queries, convex face order and contacts |
| `emulator/rbx/camera.lua` | camera moves |
| `emulator/rbx/datatypes.lua` | assembly frame rules |
| `emulator/rbx/instances.lua` | Actor, parent class and Path2D rules |
| `emulator/rbx/joints.lua` | joint, face and attachment rules |
| `emulator/rbx/members.lua` | the spatial query grid |
| `emulator/rbx/moretypes.lua` | SharedTable rules |
| `emulator/rbx/runtime.lua` | the thread memory category |
| `emulator/rbx/text.lua` | text layout |

more formulas (CFrame math, curves, projection, ordering and scheduler rules) were rewritten from its notes and code.

## data generated from it

| file | made by |
|---|---|
| `emulator/rbx/data/reflection_db.lua` | `emulator/dev/gen_reflection_db.py` |
| `emulator/rbx/data/` enums_full, services, signatures, property_security, parent_locks, text_advances, starting_services, known_names, classes | `emulator/dev/gen_reflection.py` |
| `emulator/rbx/data/service_access.tsv`, `known_extra.txt` | `emulator/dev/gen_services.py` |
| `emulator/rbx/data/stats_tree.txt` | `emulator/dev/gen_stats.py` |
| `emulator/rbx/data/fredoka-sizes.json`, `text-faces.json` | copied from its data |

## other

luau (https://github.com/luau-lang/luau), MIT, is downloaded by `emulator/host/setup_luau.py` and not part of this
repository.

`dashboard/static/fonts/inter.woff2` is **Inter** 4.1 (https://github.com/rsms/inter), Copyright 2016 The Inter Project
Authors, licensed under the SIL Open Font License 1.1. the licence is next to it in `inter_LICENSE.txt`.