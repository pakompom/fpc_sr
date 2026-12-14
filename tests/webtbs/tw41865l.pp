{ Div and mod on scaled Currency operands, including integral divisors. }
program tw41865l;
{$mode objfpc}
{$ifdef FPC_CURRENCY_IS_INT64}
procedure Check(value: Currency; expected: Int64; code: LongInt);
begin
  if PInt64(@value)^ <> expected then
    Halt(code);
end;

procedure Test(a, b: Currency; i: LongInt);
begin
  Check(a div b, 40000, 1);
  Check(a mod b, 5000, 2);
  Check((a mod b) + 1, 15000, 3);
  Check(a div 1, 100000, 4);
  Check(a mod -1, 5000, 5);
  Check(a div i, 50000, 6);
  Check(11 div b, 40000, 7);
  Check((-a) mod b, -5000, 8);
  Check(a div (-b), -40000, 9);
  { Checked multiplication can lower to an Int64 helper on 32-bit targets. }
  {$Q+}
  Check((a div b) + 1, 50000, 10);
  Check(a div -1, -100000, 11);
  PInt64(@a)^ := Low(Int64);
  Check(a mod Currency(-0.0001), 0, 12);
end;
{$endif}

begin
{$ifdef FPC_CURRENCY_IS_INT64}
  Test(10.5, 2.5, 2);
{$endif}
  WriteLn('ok');
end.
