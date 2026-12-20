{ %CPU=x86_64 }
{ %OPT=-O4 -OoNOFASTMATH }
program tpc24round;

{$mode delphi}
{$inline off}
uses BaseMath;

{$if defined(CPULLVM) and defined(FPC_HAS_TYPE_EXTENDED)}
const
  { Ties, Int64 boundaries, infinities, quiet/signaling NaNs and subnormals. }
  Doubles: array[0..9] of QWord = (
    $3ff8000000000000, $bff8000000000000, $43dfffffffffffff, $43e0000000000000,
    $c3e0000000000000, $7ff0000000000000, $fff0000000000000, $7ff8000000000042,
    $7ff0000000000042, $1);
  Singles: array[0..9] of DWord = (
    $3fc00000, $bfc00000, $5effffff, $5f000000, $df000000,
    $7f800000, $ff800000, $7fc00042, $7f800042, $1);

function Reference(X: Extended; DoRound: Boolean): Int64;
begin
  if DoRound then Result := Round(X) else Result := Trunc(X);
end;

{$LEGACYPC24 ON}
procedure Check(S: Single; D: Double; Narrow, DoRound: Boolean);
var
  Expected, Actual: Int64;
  Flags: TArithmeticExceptions;
begin
  ClearExceptions(False);
  if Narrow then Expected := Reference(S, DoRound)
  else Expected := Reference(D, DoRound);
  Flags := GetExceptions;
  ClearExceptions(False);
  if Narrow then
    if DoRound then Actual := Round(S) else Actual := Trunc(S)
  else
    if DoRound then Actual := Round(D) else Actual := Trunc(D);
  if (Actual <> Expected) or (GetExceptions <> Flags) then Halt(1);
end;

procedure CheckWide(I: Int64; X: Extended);
begin
  if (Round(I) <> I) or (Trunc(I) <> I) then Halt(2);
  if (Round(X) <> I) or (Trunc(X) <> I) then Halt(3);
end;

var
  I: Integer;
  Mode: TFPURoundingMode;
  S: Single;
  D: Double;
  Narrow, DoRound: Boolean;
{$endif}
begin
{$if defined(CPULLVM) and defined(FPC_HAS_TYPE_EXTENDED)}
  SetExceptionMask(exAllArithmeticExceptions);
  SetPrecisionMode(pmSingle);
  for Mode := Low(Mode) to High(Mode) do
    begin
      SetRoundMode(Mode);
      CheckWide(9007199254740993, 9007199254740993);
      for I := Low(Doubles) to High(Doubles) do
        begin
          Move(Doubles[I], D, SizeOf(D));
          Move(Singles[I], S, SizeOf(S));
          for Narrow := False to True do
            for DoRound := False to True do
              Check(S, D, Narrow, DoRound);
        end;
    end;
{$endif}
  WriteLn('ok');
end.
