{ %CPU=aarch64,x86_64,i386,wasm32 }
{ %OPT=-O4 -OoNOFASTMATH }
{ Define FPC_USE_PC24_MATH when building both the RTL and this test to
  check the Wasm fallback against the x87 signed-zero convention. }
program tpc24atan2;
{$mode objfpc}{$LEGACYPC24 ON}{$INLINE OFF}

uses Math;

procedure Check(Zero: Double);
var Angle: Double;
    Bits: QWord absolute Angle;
begin
  Angle:=ArcTan2(1,Zero);
  if Round(Angle*180/Pi)<>90 then Halt(6);
{$if defined(FPC_USE_PC24_MATH) or defined(CPUX86_64) or defined(CPUI386)}
  Angle:=ArcTan2(Zero,-Zero);
  if Round(Angle*180/Pi)<>180 then Halt(1);
  Angle:=ArcTan2(-Zero,-Zero);
  if Round(Angle*180/Pi)<>-180 then Halt(2);
  Angle:=ArcTan2(Zero,Zero);
  if Bits<>0 then Halt(3);
  Angle:=ArcTan2(-Zero,Zero);
  if Bits<>(QWord(1) shl 63) then Halt(4);
  Angle:=ArcTan2(-Zero,-1);
  if Round(Angle*180/Pi)<>-180 then Halt(5);
{$endif}
end;

begin
  Check(0.0);
end.
