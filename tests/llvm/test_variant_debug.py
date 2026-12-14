"""Pass llvm-dwarfdump, an LLVM compiler and target flags for a 32/64-bit RTL."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile


SOURCE = """
unit variants;
interface
type
  TPacket = record
    prefix: QWord;
    case Boolean of
      False: (lo, hi: LongWord);
      True: (header: QWord;
        case Boolean of
          False: (first, second: LongWord);
          True: (whole: QWord));
  end;
  TLarge = record
    padding: array[0..536870911] of Byte;
    tail: LongWord;
  end;
var
  packet: TPacket;
  largeptr: ^TLarge;
implementation
end.
"""


def locations(obj, name, fields):
    info = subprocess.check_output([sys.argv[1], '--name=' + name,
                                    '--show-children', obj], text=True)
    for field in fields:
        assert '"' + field + '"' in info, info
    return [int(value, 0) for value in
            re.findall(r'DW_AT_data_member_location\s+\((\w+)\)', info)]


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp) / 'variants.pas'
        source.write_text(SOURCE)
        subprocess.run([*sys.argv[2:], '-gw3', '-FU' + tmp, source], check=True)
        obj = source.with_suffix('.o')
        # Each union starts eight bytes into its enclosing record.
        offsets = locations(obj, 'TPACKET', ['LO', 'HI', 'HEADER', 'FIRST', 'SECOND', 'WHOLE'])
        assert offsets == [0, 8, 0, 0, 4, 0, 0, 8, 0, 0, 4, 0], offsets
        assert locations(obj, 'TLARGE', ['TAIL']) == [0, 536870912]
