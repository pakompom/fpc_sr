"""Run with ppcrosswasm32, its WASI RTL and tool flags, optionally -Clflto."""
from pathlib import Path
import subprocess
import sys
import tempfile

UNIT = """
unit producer;
interface
function Value: LongInt; cdecl;
implementation
var Counter: LongInt;
function Value: LongInt; cdecl;
begin Value := Counter end;
initialization
  Inc(Counter);
finalization
  Inc(Counter, 10);
end.
"""

CHECK = """
const { WASI } = require('node:wasi');
const root = require('node:path').dirname(process.argv[1]);
const wasi = new WASI({version: 'preview1', preopens: {'/': root}});
const mod = new WebAssembly.Module(require('fs').readFileSync(process.argv[1]));
const instance = new WebAssembly.Instance(mod, wasi.getImportObject());
const api = instance.exports;
for (const name of ['wasiAlloc', 'wasiFree', 'answer', 'local'])
  if (typeof api[name] !== 'function') throw Error(name);
if (process.argv[2] === 'library') {
  wasi.initialize(instance);
  if (api.answer() !== 1 || api.local() !== 42) throw Error('initialization');
  api._finalize();
  if (api.answer() !== 11) throw Error('finalization');
} else if (wasi.start(instance) !== 0) throw Error('program startup');
"""

if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        (directory / 'producer.pas').write_text(UNIT)
        for kind in ['program', 'library']:
            source = directory / 'probe.pas'
            source.write_text(f"""
{kind} probe;
uses producer, SysUtils;
var Handle: THandle; F: file;
function LocalValue: LongInt; cdecl;
begin LocalValue := 42 end;
exports Value name 'answer', LocalValue name 'local';
begin
  Handle := FileCreate('sample');
  if not FileTruncate(Handle, 3) then Halt(1);
  FileClose(Handle);
  Assign(F, 'sample');
  Reset(F, 1);
  if FileSize(F) <> 3 then Halt(2);
  Close(F);
  if not DeleteFile('sample') then Halt(3);
  if DeleteFile('sample') or (GetLastOSError = 0) then Halt(4);
end.
""")
            target = directory / 'probe.wasm'
            subprocess.run([*sys.argv[1:], '-Twasip1', '-FU' + tmp, '-FE' + tmp,
                            '-o' + str(target), source], check=True)
            subprocess.run(['node', '--no-warnings', '-e', CHECK, target, kind], check=True)
