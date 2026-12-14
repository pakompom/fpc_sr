unit LTOArchOps;
{$mode objfpc}
{$ifdef CHECK_CPU_FLAGS}
  {$ifndef CPUAARCH64_HAS_LSE}{$fatal LSE should be enabled}{$endif}
  {$ifdef CPUAARCH64_HAS_AES}{$fatal AES should be disabled}{$endif}
{$endif}
interface
function FetchAdd(P: PLongInt): LongInt;
implementation
function FetchAdd(P: PLongInt): LongInt; assembler; nostackframe;
asm
  mov w1, #1
  ldadd w1, w0, [x0]
end;
end.
