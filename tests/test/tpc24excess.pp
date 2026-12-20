{ %CPU=aarch64,arm,x86_64,i386,wasm32 }
{ %OPT=-O4 -OoNOFASTMATH }
program tpc24excess;
{$mode delphi}{$EXCESSPRECISION ON}{$LEGACYPC24 ON}
uses BaseMath;
function Chain(a,b,c:Single):Single;
begin Result:=(a+b)+c; end;
function Bound(a:Double):Int64;
begin Result:=Trunc(a*1000+1); end;
function CardinalDivide(a:Cardinal):Double;
begin Result:=Frac(a/10011001); end;
function Mixed(a: Single; b: Double): Boolean;
begin Result:=(a<b) and (Single(b)=a) end;
{$DELPHIORDER ON}
var
  Calls: Integer;
  Square: Double;
  Tiny: Single;
function ReadOnce(v: Single): Single;
begin Inc(Calls); Result:=v end;
function WideSquare(v: Single): Double;
begin Result:=Sqr(ReadOnce(v)+v) end;
{$ifdef FPC_HAS_TYPE_EXTENDED}
function WideCompare(a: Double; b: Extended): Boolean;
begin Result:=a<b end;
{$else}
function PlainSquare(v: Single): Double;
begin Result:=Sqr(v+v) end;
{$endif}
begin
  if Chain(16777216,1,-16777216)<>0 then Halt(1);
  if Bound(65536.9999)<>65537000 then Halt(2);
  if Bound(-32768.9987)<>-32768996 then Halt(3);
  { Only the explicit Single cast may discard the last bit of b. }
  if not Mixed(1,1.0000000000000002) then Halt(7);
  SetExceptionMask(exAllArithmeticExceptions);
  Square:=WideSquare(QWord(1) shl 63);
  PLongWord(@Tiny)^:=(127-81) shl 23;
{$ifdef FPC_HAS_TYPE_EXTENDED}
  if not WideCompare(9007199254740992,9007199254740993) then Halt(8);
  { Native Extended preserves the wider exponent through the ordered
    expression, both above and below the range of Single. }
  if PQWord(@Square)^<>(QWord(1023+128) shl 52) then Halt(4);
  Square:=WideSquare(Tiny);
  if PQWord(@Square)^<>(QWord(1023-160) shl 52) then Halt(5);
{$else}
  { Double-sized Extended uses the same Single operation with and
    without an ordering temporary. }
  if (SizeOf(Extended)<>8) or (SizeOf(ValReal)<>8) then Halt(9);
  if (PQWord(@Square)^<>QWord($7ff0000000000000)) or
     (Square<>PlainSquare(QWord(1) shl 63)) then Halt(10);
  Square:=WideSquare(Tiny);
  if (Square<>0) or (Square<>PlainSquare(Tiny)) then Halt(11);
{$endif}
  if Calls<>2 then Halt(6);
  WriteLn('ok');
end.
