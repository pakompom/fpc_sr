{ %OPT=-O4 }
{ Reassociating a Currency scale with an ordinary real multiplier loses
  the scale. Check both orders as well as division by a fractional literal. }
program tw41865k;
{$mode objfpc}

procedure Check(value: Currency; expected: Int64; code: LongInt);
begin
  if PInt64(@value)^ <> expected then
    Halt(code);
end;

procedure Test(const c: Currency; d: Double);
begin
  Check(c / 2.5, 40000, 1);
  Check(c / -2, -50000, 2);
  Check((c / 2) * 3, 150000, 3);
  Check(d * 0.25, 25000, 4);
  Check(0.25 * d, 25000, 5);
  if d / 2 <> 5 then
    Halt(6);
end;

begin
  Test(10, 10);
  WriteLn('ok');
end.
