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

  { The leading Double for 0.009 puts the product one step below a
    Single midpoint and the quotient one step above another. The
    binary80 literal puts each on the opposite side of its midpoint. }
  a:=FromBits($406bc71bd9000000);
  Check(a*0.009,$3ffffffb,3);
  a:=FromBits($3f926e9580000000);
  Check(a/0.009,$3fffffe3,4);
  { The numerator is 1 + 2^-24 plus one binary80 step. }
  a:=FromBits(QWord($bff0000000000000)); { -1 }
  Check(1.0000000596046447755/a,$bf800001,5);

  { The leading divisor is 2^-1000. Without scaling, the product
    of its positive tail and the midpoint underflows to zero. }
  a:=FromBits($0000000400000c00);
  Check(a/9.3326361850321888e-302,$2b800001,6);
{$if not defined(CPUI386) or defined(CPULLVM)}
  { Just above 2^-150. Native i386 rounds the significand before
    storing to Single, whereas these helpers round directly. }
  a:=FromBits($36e7cf3cf3cf3cf4);
  Check(a*0.021,$00000001,7);
{$endif}

  { Refining every result with the tail can erase the sign of zero
    or turn a valid infinite result into a NaN. }
  a:=FromBits(QWord($8000000000000000));
  Check(a*0.1,$80000000,8);
  Check(a/0.1,$80000000,9);
  Check(0.1/a,$ff800000,10);
  a:=FromBits($7ff0000000000000);
  Check(a*0.1,$7f800000,11);
  Check(a/0.1,$7f800000,12);
  Check(0.1/a,0,13);
end.
