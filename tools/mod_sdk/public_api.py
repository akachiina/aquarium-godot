"""Generate typed, forwarding SDK references from public host signatures only."""
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
GAME = HERE.parent.parent / "aquarium-godot"
SIGNATURE = re.compile(r"^func ([a-z]\w*)\((.*?)\)(?: -> ([^:\n]+))?:\n", re.MULTILINE | re.DOTALL)


def _methods(file, indent="", ui_return=False):
    source = file.read_text(encoding="utf-8")
    for name, arguments, result in SIGNATURE.findall(source):
        signature = " ".join(arguments.split())
        names = []
        for field in signature.split(",") if signature else ():
            match = re.match(r"\s*([A-Za-z_]\w*)(?:\s*:\s*|\s*=|\s*$)", field)
            if not match:
                raise ValueError(f"Unsupported public argument in {name}: {field}")
            names.append(match[1])
        if result == "ModUi":
            if not ui_return:
                raise ValueError("The UI factory belongs on the API reference")
            result = "UiReference"
            call = 'UiReference.new(_host.get_ref().call("ui"))'
        else:
            parameters = ", ".join([f'"{name}"', *names])
            call = f"_host.get_ref().call({parameters})"
        result = result or "void"
        yield f"{indent}func {name}({signature}) -> {result}:\n{indent}\t{'' if result == 'void' else 'return '}{call}\n"


def author_api():
    # No host implementation, global class registration or substitute
    # logic: this script simply forwards to the live host object.
    lines = [
        "extends RefCounted",
        "## Generated typed SDK reference. Use the host only while this mod is active.",
        "signal story_event(kind: String, context: Dictionary)",
        "var _host: WeakRef",
        "",
        "func _init(host: RefCounted) -> void:",
        "\t_host = weakref(host)",
        '\tif host.has_signal("story_event"):',
        '\t\thost.connect("story_event", _relay_story)',
        "",
        "func _relay_story(kind: String, context: Dictionary) -> void:",
        "\tstory_event.emit(kind, context)",
        "",
        *_methods(GAME / "mods/mod_api.gd", ui_return=True),
        "class UiReference:",
        "\textends RefCounted",
        "\tvar _host: WeakRef",
        "",
        "\tfunc _init(host: RefCounted) -> void:",
        "\t\t_host = weakref(host)",
        "",
        *_methods(GAME / "mods/ui/mod_ui.gd", indent="\t"),
    ]
    return "\n".join(lines).encode("utf-8")
