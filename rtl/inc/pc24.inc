{ Hardware PC24 arithmetic for finite binary32 results.
  Double operands (including exact Int32 loads) are never narrowed before the
  operation. Only a binary32 midpoint needs the error-free residual; changing
  the Double approximation by one ulp then makes conversion round correctly.
  The test includes binary32 subnormal midpoints. This is intentionally not
  an implementation of x87's extended exponent range or exception state.
  Actual native Extended operands use separate x87 routines below. }
{$ifdef FPC_HAS_PC24_HELPERS}
{$push}
{$optimization nofastmath}
{$Q-}{$R-}

type
  TPC24DoubleBits = record
    case Boolean of
      False: (value: Double);
      True: (bits: QWord);
  end;

{$ifdef CPUWASM32}
{ WebAssembly has no FMA instruction, and standalone WASI links have no
  libm supplying LLVM's fma libcall. Keep the residual exact in both backends. }
{$I pc24fma.inc}
{$else CPUWASM32}
{$ifdef CPULLVM}
{ LLVM lowers the intrinsic to an instruction or an exact library operation,
  including on baseline x86-64 processors without the FMA instruction set. }
{$if defined(UNIX) and not defined(DARWIN)}
{ LLVM's fma libcall needs an explicit link dependency, including in programs
  using only System. Darwin supplies it through libSystem. }
{$linklib m}
{$endif}
function pc24_fma(a,b,c: Double): Double; inline;
begin
  pc24_fma:=FMADouble(a,b,c);
end;
{$else CPULLVM}
{$ifdef CPUAARCH64}
{ Also supported by the 3.2 bootstrap compiler. }
function pc24_fma(a,b,c: Double): Double; assembler; nostackframe;
asm
  fmadd d0,d0,d1,d2
end;
{$else CPUAARCH64}
{$ifndef UNIX}
{$I pc24fma.inc}
{$else}
{ The native bootstrap compiler may not support an FMA intrinsic for its
  selected CPU. libc fma provides the required single rounding nevertheless. }
function pc24_fma(a,b,c: Double): Double; cdecl;
  external {$ifdef DARWIN}'c'{$else}'m'{$endif} name 'fma';
{$endif}
{$endif CPUAARCH64}
{$endif CPULLVM}
{$endif CPUWASM32}

function fpc_pc24_midpoint(v: Double): Boolean; inline;
var
  u: TPC24DoubleBits;
  e,shift: LongWord;
begin
  u.value:=v;
  { Binary32 midpoints span exponents -150..127. Subtract the first
    biased exponent (1023-150) so smaller values wrap above 277. }
  e:=LongWord((u.bits shr 52) and $7ff)-873;
  { A tie has only the highest discarded bit set. Move it to bit 63.
    Normals discard 29 bits, subnormals up to 53. At e=0 the low
    exponent bit supplies the implicit leading one. The shift stays
    in 11..35 for every input, so both tests can run unconditionally. }
  shift:=35;
  if e<24 then
    shift:=11+e;
  {$push}{$B+}
  fpc_pc24_midpoint:=(e<=277) and ((u.bits shl shift)=(QWord(1) shl 63));
  {$pop}
end;

function fpc_pc24_adjust(v,error: Double): Single; inline;
var
  u: TPC24DoubleBits;
begin
  u.value:=v;
  if error<>0 then
    if (error>0)=(v>0) then
      inc(u.bits)
    else
      dec(u.bits);
  fpc_pc24_adjust:=Single(u.value);
end;

function fpc_pc24_add_impl(a,b: Double): Single; inline;
var
  v,z,error: Double;
begin
  v:=a+b;
  if fpc_pc24_midpoint(v) then
    begin
      z:=v-a;
      error:=(a-(v-z))+(b-z);
      exit(fpc_pc24_adjust(v,error));
    end;
  fpc_pc24_add_impl:=Single(v);
end;

function fpc_pc24_sub_impl(a,b: Double): Single; inline;
begin
  fpc_pc24_sub_impl:=fpc_pc24_add_impl(a,-b);
end;

function fpc_pc24_mul_impl(a,b: Double): Single; inline;
var
  v,error: Double;
begin
  v:=a*b;
  if fpc_pc24_midpoint(v) then
    begin
      error:=pc24_fma(a,b,-v);
      exit(fpc_pc24_adjust(v,error));
    end;
  fpc_pc24_mul_impl:=Single(v);
end;

{ A split binary80 literal differs from its leading Double by at most
  half a Double ulp. If the tail changes the rounded product or quotient,
  the leading result is at a Single midpoint or one Double step away.
  Every midpoint has at least 28 trailing zero bits. Group it with both
  neighbours for the test only, keeping the original result on a miss. }
function pc24_midpoint_candidate(v: Double): Double; inline;
var
  u: TPC24DoubleBits;
begin
  u.value:=v;
  u.bits:=(u.bits+2) and not QWord(3);
  pc24_midpoint_candidate:=u.value;
end;

type
  TPC24DivTail = (dtNone,dtNumerator,dtDenominator);

function fpc_pc24_div_impl(a,b,tail: Double; part: TPC24DivTail): Single; inline;
const
  Scale = 3.4028236692093846346e38; { 2^128 }
var
  v,t,error: Double;
begin
  v:=a/b;
  t:=v;
  if part<>dtNone then
    t:=pc24_midpoint_candidate(v);
  if fpc_pc24_midpoint(t) then
    begin
      { Even a normal quotient can have a residual smaller than the
        least Double. The product t*b has at most 25+53 bits. Scale
        tiny operands together to keep those bits above underflow.
        At a Single midpoint |b| is at most about 2^150 times |a|. }
      if Abs(a)<1.0e-250 then
        begin
          a:=a*Scale;
          b:=b*Scale;
          if part<>dtNone then
            tail:=tail*Scale;
        end;
      { Compare the exact numerator with t times the denominator.
        Cancellation makes the leading residual exact here, and a
        literal tail has at most 11 bits, so t*tail is exact too. }
      error:=pc24_fma(-t,b,a);
      case part of
        dtNone: ;
        dtNumerator: error:=error+tail;
        dtDenominator: error:=error-t*tail;
      end;
      if b<0 then
        error:=-error;
      exit(fpc_pc24_adjust(t,error));
    end;
  fpc_pc24_div_impl:=Single(v);
end;

function fpc_pc24_sqr_single_impl(a: Single): Single; inline;
begin
  fpc_pc24_sqr_single_impl:=a*a;
end;

function fpc_pc24_sqr_impl(a: Double): Single; inline;
begin
  fpc_pc24_sqr_impl:=fpc_pc24_mul_impl(a,a);
end;

function fpc_pc24_sqrt_impl(a: Double): Single; inline;
var
  v,error: Double;
begin
  v:=Sqrt(a);
  if fpc_pc24_midpoint(v) then
    begin
      error:=pc24_fma(-v,v,a);
      exit(fpc_pc24_adjust(v,error));
    end;
  fpc_pc24_sqrt_impl:=Single(v);
end;
{ The literal b+tail is exact. These paths are needed only when no
  coefficient certificate covers the other operand's significand width. }
function fpc_pc24_add_tail_impl(a,b,tail: Double): Single; inline;
var
  v,z,e,t,w: Double;
begin
  v:=a+b;
  z:=v-a;
  e:=(a-(v-z))+(b-z);
  t:=v+tail;
  if fpc_pc24_midpoint(t) then
    begin
      z:=t-v;
      w:=(v-(t-z))+(tail-z);
      exit(fpc_pc24_adjust(t,e+w));
    end;
  fpc_pc24_add_tail_impl:=Single(t);
end;

function fpc_pc24_sub_tail_impl(a,b,tail: Double): Single; inline;
begin
  fpc_pc24_sub_tail_impl:=fpc_pc24_add_tail_impl(a,-b,-tail);
end;

function fpc_pc24_rsub_tail_impl(a,b,tail: Double): Single; inline;
begin
  fpc_pc24_rsub_tail_impl:=fpc_pc24_add_tail_impl(-a,b,tail);
end;

function fpc_pc24_mul_tail_impl(a,b,tail: Double): Single; inline;
var
  v,t,error: Double;
begin
  v:=a*b;
  t:=pc24_midpoint_candidate(v);
  if fpc_pc24_midpoint(t) then
    begin
      { In units of ulp(a)*ulp(b), |a*tail| is at most 2^52.
        If it can cancel a*b-t, that difference is exact. Otherwise
        rounding the difference cannot change which term dominates. }
      error:=pc24_fma(a,b,-t);
      error:=pc24_fma(a,tail,error);
      exit(fpc_pc24_adjust(t,error));
    end;
  fpc_pc24_mul_tail_impl:=Single(v);
end;

function fpc_pc24_add(a,b: Double): Single; compilerproc; inline;
begin
  fpc_pc24_add:=fpc_pc24_add_impl(a,b);
end;

function fpc_pc24_sub(a,b: Double): Single; compilerproc; inline;
begin
  fpc_pc24_sub:=fpc_pc24_sub_impl(a,b);
end;

function fpc_pc24_mul(a,b: Double): Single; compilerproc; inline;
begin
  fpc_pc24_mul:=fpc_pc24_mul_impl(a,b);
end;

function fpc_pc24_div(a,b: Double): Single; compilerproc; inline;
begin
  fpc_pc24_div:=fpc_pc24_div_impl(a,b,0,dtNone);
end;

function fpc_pc24_sqr_single(a: Single): Single; compilerproc; inline;
begin
  fpc_pc24_sqr_single:=fpc_pc24_sqr_single_impl(a);
end;

function fpc_pc24_sqr(a: Double): Single; compilerproc; inline;
begin
  fpc_pc24_sqr:=fpc_pc24_sqr_impl(a);
end;

function fpc_pc24_sqrt(a: Double): Single; compilerproc; inline;
begin
  fpc_pc24_sqrt:=fpc_pc24_sqrt_impl(a);
end;

function fpc_pc24_add_tail(a,b,tail: Double): Single; compilerproc; inline;
begin
  fpc_pc24_add_tail:=fpc_pc24_add_tail_impl(a,b,tail);
end;

function fpc_pc24_sub_tail(a,b,tail: Double): Single; compilerproc; inline;
begin
  fpc_pc24_sub_tail:=fpc_pc24_sub_tail_impl(a,b,tail);
end;

function fpc_pc24_rsub_tail(a,b,tail: Double): Single; compilerproc; inline;
begin
  fpc_pc24_rsub_tail:=fpc_pc24_rsub_tail_impl(a,b,tail);
end;

function fpc_pc24_mul_tail(a,b,tail: Double): Single; compilerproc; inline;
begin
  fpc_pc24_mul_tail:=fpc_pc24_mul_tail_impl(a,b,tail);
end;

function fpc_pc24_div_tail(a,b,tail: Double): Single; compilerproc; inline;
begin
  fpc_pc24_div_tail:=fpc_pc24_div_impl(a,b,tail,dtDenominator);
end;

function fpc_pc24_rdiv_tail(a,b,tail: Double): Single; compilerproc; inline;
begin
  fpc_pc24_rdiv_tail:=fpc_pc24_div_impl(b,a,tail,dtNumerator);
end;

function fpc_pc24_unrepresentable_equal(a: Double): Boolean; compilerproc; inline;
begin
  { The compiler uses this only against a finite non-binary64 literal.
    Keep the actual argument evaluation, including its side effects. }
  fpc_pc24_unrepresentable_equal:=False;
end;

function fpc_pc24_exp_reduced_impl(a: Double): Double;
const
  Ln2: Double = 0.693147180559945309417232121;
var
  u: TPC24DoubleBits;
  k: LongInt;
  fraction: Single;
begin
  { a is the PC24 product with the original binary80 log2(e) constant.
    Delphi 2007 uses FRNDINT, FSUB, F2XM1, FADD and FSCALE after that
    multiply. The add rounds the significand to 24 bits; scaling must
    retain the result type's exponent range rather than store a Single. }
  u.value:=a;
  if (u.bits and QWord($7ff0000000000000))=QWord($7ff0000000000000) then
    begin
      { The original subtraction of the integral part produces an invalid
        result for either infinity, rather than exp(+Inf)=+Inf. }
      if (u.bits and QWord($000fffffffffffff))=0 then
        begin
          u.value:=a-a;
          u.bits:=u.bits or QWord($8000000000000000);
          exit(u.value);
        end;
      exit(a+a);
    end;
  if a>1024 then
    exit(ldexp(1.0,2048));
  if a< -1076 then
    exit(ldexp(1.0,-2048));
  k:=Round(a);
  { The reduced argument is at most one half. Ordinary Exp here only
    implements F2XM1 + 1 before the explicit PC24 rounding; it does not
    repeat the original, PC24-rounded argument reduction. }
  fraction:=Exp((a-k)*Ln2);
  fpc_pc24_exp_reduced_impl:=ldexp(Double(fraction),k);
end;

function fpc_pc24_exp_reduced(a: Double): Double; compilerproc;
begin
  fpc_pc24_exp_reduced:=fpc_pc24_exp_reduced_impl(a);
end;

function fpc_pc24_exp(a: Double): Double; compilerproc;
const
  { Together these are exactly the x87 FLDL2E binary80 constant:
    significand $b8aa3b295c17f0bc, exponent zero. Keep its low bits when
    the product lies at a binary32 midpoint. }
  Log2EHi: Double = 1.4426950408889634;
  Log2ELo: Double = 2.0383000842727483e-17;
var
  u: TPC24DoubleBits;
begin
  u.value:=a;
  if (u.bits and QWord($7ff0000000000000))=QWord($7ff0000000000000) then
    exit(fpc_pc24_exp_reduced_impl(a));
  { Avoid narrowing a huge finite argument to Single before reducing it.
    Its sign already determines the stored Double overflow/underflow. }
  if a>1024 then
    exit(ldexp(1.0,2048));
  if a< -1024 then
    exit(ldexp(1.0,-2048));
  fpc_pc24_exp:=fpc_pc24_exp_reduced_impl(fpc_pc24_mul_tail_impl(a,Log2EHi,Log2ELo));
end;

{$if (defined(CPUX86_64) or defined(CPUI386)) and defined(SUPPORT_EXTENDED)}
{$asmmode att}
{$if defined(CPUX86_64) and defined(CPULLVM)}
{ Match Win64's conversions for operands that fit in XMM registers.
  Use the hardware result for invalid inputs and honor MXCSR rounding
  for Round. CVT does not flag denormal operands. UCOMI preserves the
  denormal-operand exception of the original x87 load. }
function fpc_pc24_round_single(d: Single): Int64; compilerproc; assembler; nostackframe;
asm
  ucomiss %xmm0,%xmm0
  cvtss2si %xmm0,%rax
end;

function fpc_pc24_trunc_single(d: Single): Int64; compilerproc; assembler; nostackframe;
asm
  ucomiss %xmm0,%xmm0
  cvttss2si %xmm0,%rax
end;

function fpc_pc24_round(d: Double): Int64; compilerproc; assembler; nostackframe;
asm
  ucomisd %xmm0,%xmm0
  cvtsd2si %xmm0,%rax
end;

function fpc_pc24_trunc(d: Double): Int64; compilerproc; assembler; nostackframe;
asm
  ucomisd %xmm0,%xmm0
  cvttsd2si %xmm0,%rax
end;
{$endif}

{ Native binary80 operands cannot be narrowed to Double before an operation.
  Keep the complete operation inside one assembler routine so the compiler
  cannot move arithmetic across the precision-control changes. These routines
  preserve the caller's rounding mode and restore its original control word.
  When PC24 is already selected, avoid the serializing control-word loads;
  keep the arithmetic and FWAIT unchanged, including unmasked exceptions. }
function fpc_pc24_add_extended(a,b: Extended): Extended; compilerproc; assembler;
var
  oldcw, pc24cw: Word;
asm
  fnstcw oldcw
  testw $0x0300,oldcw
  jz .Lcalculate
  movw oldcw,%ax
  andw $0xfcff,%ax
  movw %ax,pc24cw
  fldcw pc24cw
.Lcalculate:
  fldt a
  fldt b
  faddp %st,%st(1)
  fwait
  testw $0x0300,oldcw
  jz .Ldone
  fldcw oldcw
.Ldone:
end;

function fpc_pc24_sub_extended(a,b: Extended): Extended; compilerproc; assembler;
var
  oldcw, pc24cw: Word;
asm
  fnstcw oldcw
  testw $0x0300,oldcw
  jz .Lcalculate
  movw oldcw,%ax
  andw $0xfcff,%ax
  movw %ax,pc24cw
  fldcw pc24cw
.Lcalculate:
  fldt a
  fldt b
  fsubrp %st,%st(1)
  fwait
  testw $0x0300,oldcw
  jz .Ldone
  fldcw oldcw
.Ldone:
end;

function fpc_pc24_mul_extended(a,b: Extended): Extended; compilerproc; assembler;
var
  oldcw, pc24cw: Word;
asm
  fnstcw oldcw
  testw $0x0300,oldcw
  jz .Lcalculate
  movw oldcw,%ax
  andw $0xfcff,%ax
  movw %ax,pc24cw
  fldcw pc24cw
.Lcalculate:
  fldt a
  fldt b
  fmulp %st,%st(1)
  fwait
  testw $0x0300,oldcw
  jz .Ldone
  fldcw oldcw
.Ldone:
end;

function fpc_pc24_div_extended(a,b: Extended): Extended; compilerproc; assembler;
var
  oldcw, pc24cw: Word;
asm
  fnstcw oldcw
  testw $0x0300,oldcw
  jz .Lcalculate
  movw oldcw,%ax
  andw $0xfcff,%ax
  movw %ax,pc24cw
  fldcw pc24cw
.Lcalculate:
  fldt a
  fldt b
  fdivrp %st,%st(1)
  fwait
  testw $0x0300,oldcw
  jz .Ldone
  fldcw oldcw
.Ldone:
end;

function fpc_pc24_sqr_extended(a: Extended): Extended; compilerproc; assembler;
var
  oldcw, pc24cw: Word;
asm
  fnstcw oldcw
  testw $0x0300,oldcw
  jz .Lcalculate
  movw oldcw,%ax
  andw $0xfcff,%ax
  movw %ax,pc24cw
  fldcw pc24cw
.Lcalculate:
  fldt a
  fld %st
  fmulp %st,%st(1)
  fwait
  testw $0x0300,oldcw
  jz .Ldone
  fldcw oldcw
.Ldone:
end;

function fpc_pc24_sqrt_extended(a: Extended): Extended; compilerproc; assembler;
var
  oldcw, pc24cw: Word;
asm
  fnstcw oldcw
  testw $0x0300,oldcw
  jz .Lcalculate
  movw oldcw,%ax
  andw $0xfcff,%ax
  movw %ax,pc24cw
  fldcw pc24cw
.Lcalculate:
  fldt a
  fsqrt
  fwait
  testw $0x0300,oldcw
  jz .Ldone
  fldcw oldcw
.Ldone:
end;

function fpc_pc24_frac_extended(a: Extended): Extended; compilerproc; assembler;
var
  oldcw, truncw, pc24cw: Word;
asm
  fnstcw oldcw
  movw oldcw,%ax
  andw $0xfcff,%ax
  movw %ax,pc24cw
  orw $0x0f00,%ax
  movw %ax,truncw
  fldt a
  fld %st
  fldcw truncw
  frndint
  fldcw pc24cw
  fsubrp %st,%st(1)
  fwait
  fldcw oldcw
end;
{$endif}
{$if (defined(CPUX86_64) or defined(CPUI386)) and defined(SUPPORT_EXTENDED)}
{$asmmode att}
function fpc_pc24_exp_extended(a: Extended): Extended; compilerproc; assembler;
var
  oldcw, pc24cw: Word;
asm
  fnstcw oldcw
  movw oldcw,%ax
  andw $0xfcff,%ax
  movw %ax,pc24cw
  fldcw pc24cw
  fldt a
  fldl2e
  fmulp %st,%st(1)
  fld %st
  frndint
  fxch %st(1)
  fsub %st(1),%st
  f2xm1
  fld1
  faddp %st,%st(1)
  fscale
  fstp %st(1)
  fwait
  fldcw oldcw
end;
{$endif}
{$pop}
{$endif}
