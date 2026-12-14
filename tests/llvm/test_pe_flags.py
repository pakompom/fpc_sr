"""Pass the Win32 LLVM compiler and its usual RTL and linker search options.

    python3 test_pe_flags.py /path/to/ppcross386 -n -Fu... -FD... -Fl...
"""
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def headers(directory, name, directive):
    source = directory / (name + '.pas')
    source.write_text(f'program {name};\n{directive}\nbegin end.\n')
    subprocess.run([*sys.argv[1:], '-Twin32', '-XLL', '-FE' + str(directory),
                    '-FU' + str(directory), source], check=True)
    data = source.with_suffix('.exe').read_bytes()
    pe, = struct.unpack_from('<I', data, 0x3c)
    assert data[pe:pe + 4] == b'PE\0\0'
    flags, magic = struct.unpack_from('<HH', data, pe + 22)
    assert magic == 0x10b  # PE32
    loader_flags, = struct.unpack_from('<I', data, pe + 24 + 88)
    assert loader_flags == 0, hex(loader_flags)
    return flags


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        default = headers(Path(tmp), 'plain', '')
        requested = headers(Path(tmp), 'large', '{$SETPEFLAGS $20}')
        assert not default & 0x20, hex(default)
        assert requested == default | 0x20, (hex(default), hex(requested))
