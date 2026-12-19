"""Regenerate the portable Windows-31J lookup in presentation/spm_cp932.gd."""
from base64 import b64encode
from pathlib import Path
from struct import pack
from textwrap import wrap
from zlib import compress

target = Path(__file__).resolve().parents[1] / "presentation/spm_cp932.gd"


def codepoint(raw: bytes) -> int:
    try:
        text = raw.decode("cp932")
    except UnicodeError:
        return 0
    return ord(text) if len(text) == 1 else 0


singles = (bytes([byte]) for byte in range(256))
leads = [*range(0x81, 0xA0), *range(0xE0, 0xFD)]
trails = [*range(0x40, 0x7F), *range(0x80, 0xFD)]
pairs = (bytes([lead, trail]) for lead in leads for trail in trails)
table = b"".join(pack("<H", codepoint(raw)) for raw in (*singles, *pairs))
encoded = b64encode(compress(table, 9)).decode("ascii")
gd = target.read_text(encoding="utf-8")
start = gd.index("# BEGIN GENERATED")
end = gd.index("# END GENERATED", start)
lines = "\n".join(f'\t"{line}"' for line in wrap(encoded, 100))
lines = lines.replace('"\n', '" +\n')
generated = f'# BEGIN GENERATED\nconst TABLE_BYTES := {len(table)}\nconst DATA := (\n{lines}\n)\n'
target.write_text(gd[:start] + generated + gd[end:], encoding="utf-8")
