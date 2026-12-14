program LTOArch;
{$mode objfpc}
{$ifdef CHECK_CPU_FLAGS}
  {$ifdef CPUAARCH64_HAS_LSE}{$fatal LSE should be disabled}{$endif}
{$endif}
uses LTOArchOps;
var Value: LongInt;
begin
  Value := 41;
  if FetchAdd(@Value) <> 41 then Halt(1);
  if Value <> 42 then Halt(2);
  WriteLn('OK');
end.
