"""turn the reflection dumps into rbx/data/reflection_db.lua.

`reflection.json` is ree's studio 0.747 ReflectionService dump; `reflection-security.json` adds the
classes the plugin security context cannot see (Player, UserGameSettings, ...) and the hidden
members, permit patches and visibility of the visible ones. The merge follows ree's
src/services/reflection_data.rs (GPL-2.0-or-later): hidden properties are inserted at their `at`
place, a `visible` override applies to a property without a Read permit, and each class keeps the
capability text its `list` (GetClass/GetClasses) and `members` (the member queries) need.

each class keeps only what it declares itself, the runtime walks the superclass chain for inherited members.
run: python dev/gen_reflection_db.py [<path to reflection.json> [<path to reflection-security.json>]]
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "rbx", "data", "reflection_db.lua")


def lua_str(s):
    s = "" if s is None else str(s)
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def lua_value(v):
    if isinstance(v, bool):
        return "true" if v else "false"

    if v is None:
        return "nil"

    if isinstance(v, (int, float)):
        return repr(v)

    if isinstance(v, str):
        return lua_str(v)

    if isinstance(v, dict):
        return "{" + ",".join(f"[{lua_str(k)}]={lua_value(x)}" for k, x in v.items()) + "}"

    if isinstance(v, list):
        return "{" + ",".join(lua_value(x) for x in v) + "}"

    return "nil"


def ty(t):
    out = {}

    for key in ("engine", "script", "enum", "instance"):
        if key in t:
            out[key] = t[key]

    return "{" + ",".join(f"{k}={lua_str(v)}" for k, v in out.items()) + "}"


def permits(p):
    return "{" + ",".join(f"[{lua_str(k)}]={lua_str(v)}" for k, v in (p or {}).items()) + "}"


def display(d):
    return "{" + ",".join(f"[{lua_str(k)}]={lua_str(v)}" for k, v in (d or {}).items() if isinstance(v, str)) + "}"


def read_permit(p):
    return ((p or {}).get("permits") or {}).get("Read")


def visible_text(p, override):
    read = read_permit(p)

    if read is not None:
        return read

    return override if override is not None else p.get("visible")


def params(ps):
    out = []

    for p in ps or []:
        fields = [f"name={lua_str(p.get('name'))}", f"ty={ty(p.get('type', {}))}"]

        if "default" in p:
            fields.append(f"def={lua_value(p['default'])}")

        out.append("{" + ",".join(fields) + "}")

    return "{" + ",".join(out) + "}"


def prop_row(p, override):
    f = [
        f"name={lua_str(p['name'])}",
        f"ty={ty(p.get('type', {}))}",
        f"ser={'true' if p.get('serialized') else 'false'}",
        f"display={display(p.get('display'))}",
        f"permits={permits(p.get('permits'))}",
    ]

    if p.get("content"):
        f.append(f"content={lua_str(p['content'])}")

    visible = visible_text(p, override)

    if visible:
        f.append(f"visible={lua_str(visible)}")

    return "{" + ",".join(f) + "}"


def method_row(m):
    return (
        "{"
        + ",".join(
            [
                f"name={lua_str(m['name'])}",
                f"params={params(m.get('parameters'))}",
                f"ret={ty(m.get('returns', {}))}",
                f"display={display(m.get('display'))}",
                f"permits={permits(m.get('permits'))}",
            ]
        )
        + "}"
    )


def event_row(e):
    return (
        "{"
        + ",".join(
            [
                f"name={lua_str(e['name'])}",
                f"params={params(e.get('parameters'))}",
                f"display={display(e.get('display'))}",
                f"permits={permits(e.get('permits'))}",
            ]
        )
        + "}"
    )


def callback_row(e):
    return (
        "{"
        + ",".join(
            [
                f"name={lua_str(e['name'])}",
                f"params={params(e.get('parameters'))}",
                f"display={display(e.get('display'))}",
                f"permits={permits(e.get('permits'))}",
            ]
        )
        + "}"
    )


def list_text(class_permits, extend):
    """the capability text GetClass/GetClasses need for the class: its New or GetService permit, else the extend's `list`"""

    for action, text in (class_permits or {}).items():
        if action in ("New", "GetService"):
            return text

    return (extend or {}).get("list")


def class_fields(
    name,
    super_name,
    serialized,
    class_display,
    class_permits,
    props,
    methods,
    events,
    callbacks,
    listed=None,
    subclass=False,
    list_cap=None,
    members=None,
):
    fields = [f"name={lua_str(name)}"]

    if super_name:
        fields.append(f"super={lua_str(super_name)}")

    if serialized is not None:
        fields.append(f"serialized={'true' if serialized else 'false'}")

    if listed is False:
        fields.append("listed=false")

    if subclass:
        fields.append("subclass=true")

    if list_cap:
        fields.append(f"list={lua_str(list_cap)}")

    if members:
        fields.append(f"members={lua_str(members)}")

    fields.append(f"display={display(class_display)}")
    fields.append(f"permits={permits(class_permits)}")
    fields.append("props={" + ",".join(props) + "}")
    fields.append("methods={" + ",".join(methods) + "}")
    fields.append("events={" + ",".join(events) + "}")
    fields.append("callbacks={" + ",".join(callbacks) + "}")

    return "{" + ",".join(fields) + "}"


def main():
    src = (
        sys.argv[1]
        if len(sys.argv) > 1
        else os.path.join(HERE, "..", "..", "tools", "ree-ref", "data", "reflection.json")
    )

    sec_src = (
        sys.argv[2]
        if len(sys.argv) > 2
        else os.path.join(HERE, "..", "..", "tools", "ree-ref", "data", "reflection-security.json")
    )

    data = json.load(open(src, encoding="utf8"))
    security = json.load(open(sec_src, encoding="utf8")) if os.path.exists(sec_src) else {"classes": [], "extend": []}

    extend = {}

    for entry in security.get("extend", []):
        extend[entry["name"]] = entry

    lines = [
        "-- generated by dev/gen_reflection_db.py from a studio 0.747 reflection dump and ree's reflection-security.json.",
        "-- don't hand edit.",
        "return {",
        f"version = {lua_str(data.get('version'))},",
        "classes = {",
    ]

    made = 0

    def emit(row):
        nonlocal made

        lines.append(row + ",")
        made += 1

    for c in data["classes"]:
        ext = extend.pop(c["name"], None)
        class_permits = dict(c.get("permits") or {})
        props = list(c.get("properties") or [])

        if ext:
            hidden = sorted(
                ext.get("properties") or [], key=lambda p: p.get("at") if p.get("at") is not None else 1 << 30
            )

            for p in hidden:
                at = min(p.get("at") if p.get("at") is not None else len(props), len(props))
                props.insert(at, p)

            by_kind = ext.get("permits") or {}
            member_lists = {"properties": props, "methods": c.get("methods") or [], "events": c.get("events") or []}

            for kind, members in member_lists.items():
                for name, more in (by_kind.get(kind) or {}).items():
                    for member in members:
                        if member.get("name") == name:
                            if not isinstance(member.get("permits"), dict):
                                member["permits"] = {}

                            member["permits"].update(more)

            visible_overrides = ext.get("visible") or {}
        else:
            visible_overrides = {}

        rows = [prop_row(p, visible_overrides.get(p["name"])) for p in props]
        methods = [method_row(m) for m in (c.get("methods") or [])]
        events = [event_row(e) for e in (c.get("events") or [])]
        callbacks = [callback_row(e) for e in (c.get("callbacks") or [])]
        cap = list_text(class_permits, ext)

        emit(
            class_fields(
                c["name"],
                c.get("superclass"),
                c.get("serialized"),
                c.get("display"),
                class_permits,
                rows,
                methods,
                events,
                callbacks,
                list_cap=cap,
            )
        )

    for c in security.get("classes", []):
        subclass = bool(c.get("subclass"))
        listed = bool(c.get("listed", True)) and not subclass
        class_permits = c.get("permits") or {}
        cap = list_text(class_permits, c) if listed else None
        members = c.get("members") or cap
        rows = [prop_row(p, None) for p in (c.get("properties") or [])]
        methods = [method_row(m) for m in (c.get("methods") or [])]
        events = [event_row(e) for e in (c.get("events") or [])]

        emit(
            class_fields(
                c["name"],
                c.get("superclass"),
                c.get("serialized"),
                c.get("display"),
                class_permits,
                rows,
                methods,
                events,
                [],
                listed=listed,
                subclass=subclass,
                list_cap=cap,
                members=members,
            )
        )

    lines.append("},")
    lines.append("}")
    os.makedirs(os.path.dirname(OUT), exist_ok=True)

    with open(OUT, "w", encoding="utf8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")

    print(
        "wrote",
        os.path.normpath(OUT),
        os.path.getsize(OUT),
        "bytes,",
        made,
        "classes,",
        len(extend),
        "extend entries unused",
    )


if __name__ == "__main__":
    main()