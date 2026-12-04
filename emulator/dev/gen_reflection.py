import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
DATA = HERE / "rbx" / "data"
SOURCE = HERE.parent / "tools" / "ree-ref"


def word(kind):
    engine = kind.get("engine", "Variant")

    if kind.get("enum"):
        return "Enum:" + kind["enum"]

    return engine


def main():
    reflection = json.loads((SOURCE / "data" / "reflection.json").read_text(encoding="utf-8"))

    enums = [
        "N\t%s\t%s" % (e["name"], ",".join("%s=%d" % (i["name"], i["value"]) for i in e["items"]))
        for e in reflection["enums"]
    ]

    (DATA / "enums_full.tsv").write_text("\n".join(sorted(enums)) + "\n", encoding="utf-8", newline="\n")

    blocked = dict(
        ((c, m), cap)
        for c, m, cap in re.findall(
            r'\("(\w+)", "(\w+)", "(\w+)"\)',
            (SOURCE / "src" / "lua" / "method_capabilities.rs").read_text(encoding="utf-8"),
        )
    )

    measured, yielding = {}, set()

    for c, m, listed in re.findall(
        r'\("(\w+)", "(\w+)", "([^"]*)", "[^"]*"\)',
        (SOURCE / "src" / "lua" / "method_arguments.rs").read_text(encoding="utf-8"),
    ):
        words = [w for w in listed.split() if w != "yields"]

        if "yields" in listed.split():
            yielding.add((c, m))

        measured[(c, m)] = [(w.split(":")[0] if not w.startswith("Enum.") else "Enum:" + w[5:]) for w in words]

    services = sorted(
        c["name"] for c in reflection["classes"] if isinstance(c["permits"], dict) and "GetService" in c["permits"]
    )

    (DATA / "services.txt").write_text("\n".join(services) + "\n", encoding="utf-8", newline="\n")
    methods, events = [], []

    for cls in reflection["classes"]:
        name = cls["name"]

        for method in cls["methods"]:
            callable_ = isinstance(method["permits"], dict) and "Call" in method["permits"]
            params = []

            for p in method.get("parameters", []):
                params.append(
                    word(p["type"]) + ("?" if "default" in p or str(p["type"].get("engine", "")).endswith("?") else "")
                )

            known = measured.get((name, method["name"]))

            if known:
                params = [
                    "%s%s"
                    % (w.rstrip("?"), "?" if w.endswith("?") or (i < len(params) and params[i].endswith("?")) else "")
                    for i, w in enumerate(known)
                ]
            elif known == []:
                params = ["~" + p for p in params]

            returns = method.get("returns")
            returns = returns.get("engine", "Void") if isinstance(returns, dict) else "Tuple"
            capability = blocked.get((name, method["name"]), "" if callable_ else "RobloxScript")

            methods.append(
                "\t".join(
                    (
                        name,
                        method["name"],
                        returns,
                        ";".join(params),
                        capability,
                        "yields" if (name, method["name"]) in yielding else "",
                    )
                )
            )

        for event in cls["events"]:
            events.append("%s\t%s" % (name, event["name"]))

    (DATA / "signatures.tsv").write_text("\n".join(methods) + "\n", encoding="utf-8", newline="\n")
    security = []
    listed = (SOURCE / "data" / "capability-properties.rs").read_text(encoding="utf-8")

    for owner, prop, read, write in re.findall(
        r'\("(\w+)", "(\w+)", (None|Some\("[^"]*"\)), (None|Some\("[^"]*"\)),', listed
    ):
        refusing = (
            "RobloxScript",
            "Plugin",
            "PluginOrOpenCloud",
            "LocalUser",
            "RobloxEngine",
            "InternalTest",
            "NotAccessible",
            "RobloxSecurity",
        )

        values = []

        for v in (read, write):
            wanted = v[6:-2].split(" | ") if v != "None" else []
            held = "UI" in wanted and "Input" in wanted
            values.append("" if held else next((c for c in wanted if c in refusing), ""))

        if any(values):
            security.append("\t".join((owner, prop, *values)))

    (DATA / "property_security.tsv").write_text("\n".join(security) + "\n", encoding="utf-8", newline="\n")
    locks = []
    measured_locks = SOURCE / "tools" / "parity" / "expected" / "parent_locks.txt"

    for line in measured_locks.read_text(encoding="utf-8").splitlines():
        name = line.split(" | ")[0]

        if "Cannot change Parent of type " + name in line:
            locks.append(name + "\tforbidden")
        elif "The Parent property of %s is locked, current parent: <game>" % name in line:
            locks.append(name + "\tlocked")

    (DATA / "parent_locks.tsv").write_text("\n".join(locks) + "\n", encoding="utf-8", newline="\n")
    advances = json.loads((SOURCE / "data" / "text-advances.json").read_text(encoding="utf-8"))

    rows = [
        "\t".join((name, str(v["height"]), ",".join(map(str, v["a"])), ",".join(map(str, v["c"]))))
        for name, v in advances.items()
    ]

    (DATA / "text_advances.tsv").write_text(chr(10).join(rows) + chr(10), encoding="utf-8", newline=chr(10))
    expected = SOURCE / "tools" / "parity" / "expected"
    tree = (expected / "starting_tree.txt").read_text(encoding="utf-8").splitlines()
    listed = " ".join(row[len("services ") :] for row in tree if row.startswith("services "))

    for shown, real in (
        ("Run Service", "RunService"),
        ("Teleport Service", "TeleportService"),
        ("Script Context", "ScriptContext"),
    ):
        listed = listed.replace(shown, real)

    (DATA / "starting_services.txt").write_text(
        chr(10).join(listed.split()) + chr(10), encoding="utf-8", newline=chr(10)
    )

    access = (expected / "service_access.txt").read_text(encoding="utf-8").splitlines()

    names = sorted(
        {row.split(" | ")[0] for row in access if " | " in row and re.fullmatch(r"\w+", row.split(" | ")[0])}
    )

    (DATA / "known_names.txt").write_text(chr(10).join(names) + chr(10), encoding="utf-8", newline=chr(10))
    classes = ["\t".join((c["name"], c.get("superclass") or "")) for c in reflection["classes"]]
    (DATA / "classes.tsv").write_text("\n".join(classes) + "\n", encoding="utf-8", newline="\n")
    print(len(enums), "enums,", len(methods), "methods,", len(classes), "classes")


if __name__ == "__main__":
    main()