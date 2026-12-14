"""Inspect NDK links without running Android binaries.

Pass llvm-readelf, an LLVM compiler and the usual target, RTL, builtins and
NDK search flags. Repeat with -Clflto and an RTL built with -gw3 -Clflto.
Do not pass an explicit page-size override or link libdl in the command.
"""
from pathlib import Path
import subprocess
import sys
import tempfile


def link(directory, name, body, *flags):
    source = directory / (name + '.pas')
    source.write_text(f'library {name};\n{body}\nbegin end.\n')
    subprocess.run([*sys.argv[2:], '-Tandroid', '-Cg', '-XLL', '-gw3', '-gl',
                    '-k--no-undefined', '-FE' + str(directory), '-FU' + str(directory),
                    *flags, source], check=True)
    return directory / ('lib' + name + '.so')


def readelf(file, option):
    return subprocess.check_output([sys.argv[1], option, file], text=True)


def check_android(directory):
    plain = link(directory, 'plain', '', '-Xg')
    assert (directory / 'plain.dbg').stat().st_size > 0
    assert '.gnu_debuglink' in readelf(plain, '-SW')
    assert 'JNI_OnLoad' not in readelf(plain, '--dyn-syms')
    loads = [line.split() for line in readelf(plain, '-lW').splitlines()
             if line.lstrip().startswith('LOAD ')]
    assert loads and all(int(row[-1], 16) >= 16384 for row in loads), loads

    jni = link(directory, 'jni', """
function init(vm, reserved: Pointer): LongInt; cdecl;
begin
  init := $10006;
end;
exports init name 'JNI_OnLoad';
""")
    dynamic = readelf(jni, '--dyn-syms').split()
    assert dynamic.count('JNI_OnLoad') == 1
    assert 'FPC_JNI_ON_LOAD' not in dynamic
    symbols = {row[7]: int(row[1], 16) for row in
               map(str.split, readelf(jni, '-sW').splitlines())
               if len(row) >= 8 and row[0][:-1].isdigit()}
    assert symbols['JNI_OnLoad'] == symbols['FPC_JNI_ON_LOAD_PROXY']
    assert symbols['FPC_LIB_MAIN_ANDROID'] == symbols['FPC_JNI_LIB_MAIN_ANDROID']
    assert symbols['FPC_JNI_ON_LOAD'] not in (0, symbols['JNI_OnLoad'])


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        check_android(Path(tmp))
