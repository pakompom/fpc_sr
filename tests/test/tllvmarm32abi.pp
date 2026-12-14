{ %TARGET=android }
{ %CPU=arm }
{ %OPT=-O2 -CpARMV7A -CfVFPV3_D16 -CaEABI }
program tllvmarm32abi;
{$mode objfpc}{$packrecords c}{$inline off}

type
  TOne = record X: Double end;
  TTwo = record X, Y: Double end;
  TUnaligned = packed record X: Double end;

{ Check the C caller layout independently of Pascal's parameter names.
  The aligned argument skips R1 and its first Double occupies R2:R3. }
function One(A: LongWord; B: TOne; C: LongWord): LongWord; cdecl; assembler; nostackframe;
asm
  ldr r1, [sp]
  add r0, r3, r1
end;

function Two(A: LongWord; B: TTwo; C: LongWord): LongWord; cdecl; assembler; nostackframe;
asm
  ldr r1, [sp, #4]
  ldr r2, [sp, #8]
  add r0, r3, r1
  add r0, r0, r2
end;

function Unaligned(A: LongWord; B: TUnaligned; C: LongWord): LongWord; cdecl; assembler; nostackframe;
asm
  mov r0, r3
end;

var
  V: TOne;
  W: TTwo;
  U: TUnaligned;
begin
  V.X := 1.0;
  W.X := 1.0;
  W.Y := 2.0;
  U.X := 1.0;
  if One(1, V, 7) <> $3ff00007 then Halt(1);
  if Two(2, W, 9) <> $7ff00009 then Halt(2);
  if Unaligned(3, U, 11) <> 11 then Halt(3);
  WriteLn('ok');
end.
