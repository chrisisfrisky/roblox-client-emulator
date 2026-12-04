import sys
from pathlib import Path
from xml.sax.saxutils import escape


def main():
    probe, out, block = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
    body = probe.read_text(encoding="utf-8")
    source = 'task.wait(3)\nprint("@@BEGIN %s")\n' % block + body + '\nprint("@@END %s")\n' % block

    item = (
        '<Item class="LocalScript"><Properties><string name="Name">EmuProbe</string><ProtectedString name="Source">%s</ProtectedString></Properties></Item>'
        % escape(source)
    )

    player = (
        '<Item class="StarterPlayer"><Properties><string name="Name">StarterPlayer</string></Properties><Item class="StarterPlayerScripts"><Properties><string name="Name">StarterPlayerScripts</string></Properties>%s</Item></Item>'
        % item
    )

    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text('<roblox version="4">%s</roblox>' % player, encoding="utf-8", newline=chr(10))
    print(out)


if __name__ == "__main__":
    main()