{ %CPU=aarch64,arm,x86_64,i386,wasm32 }
{ %OPT=-O4 -OoNOFASTMATH }
program tpc24residual;

{$mode objfpc}
{$LEGACYPC24 ON}
uses Math;

function FromBits(Bits: QWord): Double;
begin
  Move(Bits,Result,SizeOf(Result));
end;

procedure Check(Value: Single; Expected: LongWord; TestNumber: Integer);
var
  Bits: LongWord;
begin
  Move(Value,Bits,SizeOf(Bits));
  if Bits<>Expected then Halt(TestNumber);
end;

var
  a,b: Double;
begin
  SetExceptionMask([exInvalidOp,exDenormalized,exZeroDivide,
    exOverflow,exUnderflow,exPrecision]);
  { The Double quotient is a Single midpoint. The exact quotient is
    just below it, but the unscaled FMA residual rounds to zero. }
  a:=FromBits(1);
  b:=FromBits($02cfffffa0000120);
  Check(a/b,$0f800001,1);
  Check(a/(-b),$8f800001,2);
end.
