"""Check PC24 operand widths before LLVM optimization. Pass FPC and target flags."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile


SOURCE = """
unit operands;
{$mode delphi}{$LEGACYPC24 ON}{$DELPHIORDER ON}{$EXCESSPRECISION ON}
interface
function Check(a, b, c: Single): Boolean;
function Compare(x, y: Double): Boolean;
{$if defined(CPUX86_64) and defined(FPC_HAS_TYPE_EXTENDED)}
function Convert(a: Single; b: Double): Int64;
{$endif}
implementation
function Check(a, b, c: Single): Boolean;
var d, e: Single;
begin
  d := Sqr(a) - b + c*c;
  e := Sqrt(Sqr(a) + Sqr(b));
  Result := (d < e) or (Sqr(a) + Sqr(b) <= c*c)
end;
function Compare(x, y: Double): Boolean;
begin Result := x < y end;
{$if defined(CPUX86_64) and defined(FPC_HAS_TYPE_EXTENDED)}
function Convert(a: Single; b: Double): Int64;
begin Result := Round(a) + Trunc(b) end;
{$endif}
end.
"""


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / 'operands.pas'
        path.write_text(SOURCE)
        subprocess.run([*sys.argv[1:], '-s', '-O4', '-OoNOFASTMATH',
                        '-FU' + tmp, str(path)], cwd=tmp, check=True)
        ir = path.with_suffix('.ll').read_text()
        assert 'fcmp olt float' in ir and 'fcmp olt double' in ir
        assert 'sqrt.f32' in ir
        assert not re.search(r'\b(?:fpext|fptrunc)\b|fpc_pc24_\w+_extended', ir)
        if '$_CONVERT$' in ir:
            assert 'fpc_pc24_round_single' in ir and 'fpc_pc24_trunc' in ir
