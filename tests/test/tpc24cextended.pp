{ %CPU=x86_64,i386 }
{ %OPT=-O4 -OoNOFASTMATH }
program tpc24cextended;
{$mode delphi}{$EXCESSPRECISION ON}
uses ctypes;

{$if sizeof(CExtended)>8}
function Difference(X: clongdouble): clongdouble; cdecl;
begin Result:=X-1.0 end;

{$LEGACYPC24 ON}
function Product(X: clongdouble): clongdouble;
begin Result:=X*1.5 end;

var
  X: clongdouble;
  D: Double;
{$endif}
begin
{$ifdef FPC_DOUBLE_EXTENDED}
  if (SizeOf(Extended)<>8) or (SizeOf(ValReal)<>8) then Halt(1);
{$endif}
{$if defined(CPUX86_64) and (defined(LINUX) or defined(DARWIN)) and not defined(ANDROID)}
  if (SizeOf(CExtended)<>16) or (SizeOf(clongdouble)<>16) then Halt(2);
{$endif}
{$if sizeof(CExtended)>8}
  { C long double retains 1 + 2^-62 across the call. Conversion to
    Pascal Double and PC24 multiplication must round it independently. }
  X:=1.0;
  PQWord(@X)^:=QWord($8000000000000002);
  D:=X;
  if (D<>1) or (X<=D) then Halt(3);
  D:=Difference(X);
  if PQWord(@D)^<>(QWord(1023-62) shl 52) then Halt(4);
  if Product(X)<>1.5 then Halt(5);
  X:=D;
  if X<>D then Halt(6);
  { A PC24 product can still use the C operand's wider exponent. }
  X:=1;
  PWord(PByte(@X)+8)^:=16383+2000;
  X:=Product(X);
  if PWord(PByte(@X)+8)^<>16383+2000 then Halt(7);
{$endif}
  WriteLn('ok');
end.
