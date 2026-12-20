{ %CPU=aarch64,arm,x86_64,i386,wasm32 }
{ %OPT=-O4 -OoNOFASTMATH }
program tpc24excess;
{$mode delphi}{$EXCESSPRECISION ON}{$LEGACYPC24 ON}
function Chain(a,b,c:Single):Single;
begin Result:=(a+b)+c; end;
function Bound(a:Double):Int64;
begin Result:=Trunc(a*1000+1); end;
function CardinalDivide(a:Cardinal):Double;
begin Result:=Frac(a/10011001); end;
function Mixed(a: Single; b: Double): Boolean;
begin Result:=(a<b) and (Single(b)=a) end;
{$ifdef FPC_HAS_TYPE_EXTENDED}
{$DELPHIORDER ON}
var
  Calls: Integer;
  Square: Double;
  Tiny: Single;
function ReadOnce(v: Single): Single;
begin Inc(Calls); Result:=v end;
function WideSquare(v: Single): Double;
begin Result:=Sqr(ReadOnce(v)+v) end;
function WideCompare(a: Double; b: Extended): Boolean;
begin Result:=a<b end;
{$endif}
begin
  if Chain(16777216,1,-16777216)<>0 then Halt(1);
  if Bound(65536.9999)<>65537000 then Halt(2);
  if Bound(-32768.9987)<>-32768996 then Halt(3);
  { Only the explicit Single cast may discard the last bit of b. }
  if not Mixed(1,1.0000000000000002) then Halt(7);
{$ifdef FPC_HAS_TYPE_EXTENDED}
  if not WideCompare(9007199254740992,9007199254740993) then Halt(8);
  { The ordered sum 2^63 + 2^63 fits Single, but its square 2^128 does
    not. Preserve the Extended exponent until the Double store. }
  Square:=WideSquare(QWord(1) shl 63);
  if PQWord(@Square)^<>(QWord(1023+128) shl 52) then Halt(4);
  { Likewise, 2^-80 squared is below the least Single subnormal. }
  PLongWord(@Tiny)^:=(127-81) shl 23;
  Square:=WideSquare(Tiny);
  if PQWord(@Square)^<>(QWord(1023-160) shl 52) then Halt(5);
  if Calls<>2 then Halt(6);
{$endif}
  WriteLn('ok');
end.
