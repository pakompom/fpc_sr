{ %CPU=x86_64,i386 }
{ %OPT=-O4 -OoNOFASTMATH }
{ Binary80 materialization must not pass through a host Double. }

program tpc24const80;

{$mode objfpc}
{$LEGACYPC24 ON}

{$if sizeof(Extended)=10}
type
  TExtendedBits = packed record
    Significand: QWord;
    SignExponent: Word;
  end;

const
  Coefficient = 0.99;
  Difference = 0.3 - 0.2;
  Stored: Extended = 0.99;
  Values: array[0..1] of Extended = (0.99, -0.99);
  Pair: packed record Tag: Byte; Value: Extended end =
    (Tag: 1; Value: 1.0000000000000000001);

procedure Check(const Value: Extended; Significand: QWord;
  SignExponent: Word; TestNumber: Integer);
var
  Bits: TExtendedBits;
begin
  Move(Value, Bits, SizeOf(Bits));
  if (Bits.Significand <> Significand) or
     (Bits.SignExponent <> SignExponent) then
    Halt(TestNumber);
end;

var
  Value: Extended;
begin
  Value := Coefficient;
  Check(Value, QWord($fd70a3d70a3d70a4), $3ffe, 1);
  Value := Difference;
  Check(Value, QWord($cccccccccccccccd), $3ffb, 2);
  Check(Stored, QWord($fd70a3d70a3d70a4), $3ffe, 3);
  Value := 1.0000000000000000001;
  Check(Value, QWord($8000000000000001), $3fff, 4);
  Check(Values[0], QWord($fd70a3d70a3d70a4), $3ffe, 5);
  Check(Values[1], QWord($fd70a3d70a3d70a4), $bffe, 6);
  Check(Pair.Value, QWord($8000000000000001), $3fff, 7);
  {$LEGACYPC24 OFF}
  Value := Coefficient;
  Check(Value, QWord($fd70a3d70a3d70a4), $3ffe, 8);
end.
{$else}
begin
end.
{$endif}
