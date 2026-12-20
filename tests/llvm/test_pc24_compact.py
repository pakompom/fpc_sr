"""Pass an LLVM-enabled FPC and target flags for a matching RTL."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile


SOURCE = """
unit rounding;
{$mode objfpc}{$LEGACYPC24 ON}
interface
function Before(x, y: Double): Single;
function Shared(x, y: Double): Single; inline;
function After(x, y: Double): Single;
implementation
function Before(x, y: Double): Single;
begin Result := x / y end;
{$push}{$PC24COMPACT ON}
function Shared(x, y: Double): Single;
begin Result := x / y + Sqrt(x) / 0.009 end;
{$pop}
function After(x, y: Double): Single;
begin Result := x / y end;
end.
"""

CALLER = """
unit caller;
{$mode objfpc}{$PC24COMPACT OFF}
interface
uses rounding;
function Evaluate(x, y: Double): Single;
implementation
function Evaluate(x, y: Double): Single;
begin Result := Shared(x, y) end;
end.
"""


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        for unit, source in [('rounding', SOURCE), ('caller', CALLER)]:
            path = Path(tmp) / (unit + '.pas')
            path.write_text(source)
            subprocess.run([*sys.argv[1:], '-s', '-O4', '-OoNOFASTMATH',
                            '-FU' + tmp, str(path)], cwd=tmp, check=True)
            ir = path.with_suffix('.ll').read_text()
            # Only Shared should call these helpers. Its policy must survive
            # importing the inline body from the PPU into the second unit.
            calls = re.findall(r'\bcall\b[^\n]*?fpc_pc24_(\w+)', ir)
            assert sorted(calls) == ['div', 'div_tail', 'sqrt'], (unit, calls)
