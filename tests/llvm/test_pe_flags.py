"""Use absolute paths to the Win32 LLVM compiler, RTL and linker inputs.

    python3 test_pe_flags.py /path/to/ppcross386 -n -Fu... -FD... -Fl...

The LLD path should work with just clang and ld.lld on PATH.
"""
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def headers(directory, name, directive, dll=False):
    source = directory / (name + '.pas')
    kind = 'library' if dll else 'program'
    source.write_text(f'{kind} {name};\n{directive}\nbegin end.\n')
    options = ['-Dv5.7'] if dll else []
    subprocess.run([*sys.argv[1:], '-Twin32', '-XLL', '-FE' + str(directory),
                    '-FU' + str(directory), *options, source], cwd=directory, check=True)
    data = source.with_suffix('.dll' if dll else '.exe').read_bytes()
    pe, = struct.unpack_from('<I', data, 0x3c)
    assert data[pe:pe + 4] == b'PE\0\0'
    flags, magic = struct.unpack_from('<HH', data, pe + 22)
    assert magic == 0x10b  # PE32
    if dll:
        assert flags & 0x2000
        assert struct.unpack_from('<HH', data, pe + 24 + 44) == (5, 7)
    loader_flags, = struct.unpack_from('<I', data, pe + 24 + 88)
    assert loader_flags == 0, hex(loader_flags)
    return flags


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        default = headers(Path(tmp), 'plain', '')
        requested = headers(Path(tmp), 'large', '{$SETPEFLAGS $20}')
        assert not default & 0x20, hex(default)
        assert requested == default | 0x20, (hex(default), hex(requested))
        assert headers(Path(tmp), 'plugin', '{$SETPEFLAGS $20}', dll=True) & 0x20
