# Free Pascal for Space Rangers HD

FPC 3.3.1 based on upstream revision
[`b451b21b26f568a77617293831331c060cf9d080`](https://github.com/fpc/FPCSource/commit/b451b21b26f568a77617293831331c060cf9d080),
synced on 2026-12-14. The original upstream and Space Rangers commit histories
are retained. The upstream development repository is
[Free Pascal](https://gitlab.com/freepascal.org/fpc/source), with a
[GitHub mirror](https://github.com/fpc/FPCSource).

This repository retains the full upstream source tree. The game uses the
compiler, runtime library, and the `rtl-objpas`, `fcl-base`, `fcl-process`, and
`pthreads` packages.

## Local changes

- LLVM Win32 support (`i386-win32`) using LLVM-MinGW's Clang, LLD, compiler
  builtins and `libunwind.dll`. Register calls retain Delphi/FPC's EAX/EDX/ECX
  arguments and callee stack cleanup; cdecl, stdcall, Pascal calls, small
  record returns and binary80 Extended values use the native i386 ABI.
  SSE2 is the LLVM default and is recorded in bitcode so ordinary and LTO
  builds use the same floating-point instruction set. Older CPUs without SSE2
  are outside the validated configuration.
  Pascal exceptions use DWARF unwind tables and FPC's personality routine.
  Windows hardware faults enter that unwinder through a thread-local bridge;
  this does not make native SEH Pascal frames interchangeable with LLVM
  exception frames. Rebuild Pascal libraries with the same exception model
  when exceptions must cross their boundaries.
  EXE and DLL linking supports `-Aclang-llvm -XLL`, including `-Clflto` for
  both applications and the RTL. The personality routine is explicitly
  retained against PE section garbage collection after LTO.
  Keep the SDK's matching i686 `libunwind.dll` beside the executable and add
  both the SDK's target library directory and Clang builtins directory to
  the library search path. The compiler cycle accepts
  `LLVM=1 CPU_TARGET=i386 OS_TARGET=win32 CROSSINSTALL=1`.

- Native Windows hosts can build Win32 and Win64 LLVM programs with LLVM-MinGW.
  Executable lookup preserves dotted tool names such as `ld.lld.exe`, and the
  MinGW LLD response files use forward slashes for Windows paths. PE
  postprocessing skips sections without file padding, preserving exception
  tables when LLD merges BSS into `.data`, and reports successful writes
  correctly. The Win64 LLVM RTL links the C runtime and Clang builtins for
  compiler-generated memory and arithmetic helpers. LLD suppresses COFF and
  debug-directory timestamps so self-hosted compiler stages compare unchanged.

- The Win64 vectored exception handler passes unrecognized native exception
  codes, including MSVC C++ throws, to Windows and the originating library's
  handlers. Known hardware faults and Windows control-C status retain their
  Pascal translations; in-page I/O errors now map to `EAccessViolation`.
  See [Win64 LLVM exception compatibility](#win64-llvm-exception-compatibility)
  for why this fix is needed and how escaping foreign exceptions differ from
  standard FPC. The LLVM bridge copies the native exception
  record into `EExternal`, preserving the fault address and parameters. Custom
  `ErrorProc` hooks still run; delegating to the saved SysUtils handler retains
  the original fault details, including across nested faults and threads.

- Experimental Nintendo Switch LLVM target (`aarch64-switch`) using devkitA64
  and libnx/newlib. The RTL supports UTF-8 device paths such as `sdmc:/` and
  threading through `NxThreads`; put it first in a threaded program's `uses`
  clause. Dynamic loading, subprocesses, arbitrary thread suspension and
  thread priorities are unsupported. Timestamp updates are unsupported for
  handles and on the `sdmc:` filesystem. Applications must join their workers;
  unsafe or unverifiable loader returns terminate the process. Generic RTL make
  integration is pending.

- LLVM WebAssembly support for `wasm32-wasip1` and `wasm32-wasip1threads`:
  C-compatible calls, native Wasm exceptions, memory intrinsics, atomic
  operations and native thread-local storage. Use Clang and `wasm-ld` with
  native Wasm exception support. The standard compiler cycle accepts
  `LLVM=1 CPU_TARGET=wasm32`. Use `wasip1` for standalone LLVM programs
  and libraries. The host calls a library's `_initialize` before its first
  use and `_finalize` after its last use. Older LLD releases such as 23
  require `-k-mllvm -k-wasm-enable-eh` for direct LTO links. Omit this
  option with newer linkers that have removed it.
  LLVM WASI Preview 2 and standalone LLVM worker startup are unsupported.

- The WASI RTL supports standalone programs and embedding in a host runtime.
  `FPC_WASM_EMBEDDED_RUNTIME` exposes `fpc_wasm_start` without a standalone
  entry point; `FPC_WASM_HOST_ALLOCATOR` uses the host's allocation primitives,
  and `FPC_WASM_SEPARATE_WASI_IMPORTS` separates Pascal's WASI imports from the
  host's own imports. For LLVM `wasip1threads`, pass `-dFPC_WASM_EMSCRIPTEN`
  when building both the RTL and the application so their LLVM target and
  layout match Emscripten. The host initializes pthread TLS and a
  thread-manager unit supplies FPC's thread operations. Standalone builds
  include the Wasm unwind helper through the RTL make rules.

- LLVM Wasm fixes retain initialization/finalization functions and exact
  virtual-method signatures, lower bitpacked indexing correctly, and support
  the game's floating-point compatibility directives. WASI `DynLibs` reports
  unsupported dynamic loading through the standard API.

- Incremental compilation refreshes cached symbol references when a dependency
  is recompiled. LLVM also refreshes type references in pending interface
  initializers, including nested constants and procedure pointers. Regression
  coverage is part of the standard `tests/tppu` suite.

- `fpwidestring` UTF-8 case conversion excludes the terminating zero from
  the result length, preserving filenames and other strings passed to
  null-terminated APIs. Coverage is in `tests/test/units/fpwidestring`.

- `-dFPC_DOUBLE_EXTENDED` selects 8-byte Pascal `Extended` and `ValReal` on
  i386 and x86-64. It applies the Win64 real type rules to the target,
  including integer-backed `Comp` and `Currency`. Use the same setting for
  the target RTL, packages and program. The compiler rejects a System unit
  with a different width. Compiler bootstrap builds keep their host defaults.
  `CExtended` follows the target C ABI, including padded binary80 storage
  on x86-64 Linux and Intel macOS. Use `ctypes.clongdouble` at C boundaries.
  The source spelling of Pascal `Extended` still matters for Delphi ordering.

- `{$LEGACYPC24 ON/OFF}` selects 24-bit arithmetic and Delphi binary80 constant
  semantics while preserving declared storage types. It supports LLVM and the
  native ARM64, x86-64, i386 and Wasm32 backends. Native ARM requires
  double-precision VFP (VFPv2 or later). Single/Double expressions use hardware
  operations with corrections at rounding boundaries. Native i386 arithmetic
  and x86 Extended operands use x87 helpers. Both Wasm backends use a software FMA
  for the residual corrections. The mode requires nearest-even rounding and
  `-OoNOFASTMATH`. It does not provide general x87 exception or transcendental
  emulation, or preserve x87's exponent range in the Single/Double paths.
  Constants and inline routines retain their defining unit's arithmetic mode.

  Comparisons can use the smallest common type that holds both operands
  exactly, even through Delphi ordering temporaries. A Single square root
  always fits the Single exponent range for positive finite inputs. A sum
  or difference of Singles can also use Single when stored directly to it.
  A wider intermediate can still matter in expressions such as `Sqr(a+b)`.

  On LLVM x86-64 targets with 80-bit Extended, `Round` and `Trunc` use SSE
  for proven Single and Double inputs. Keep x87 and MXCSR rounding and
  exception settings in sync with the RTL and leave gradual underflow enabled.
  Read combined exception flags through `GetExceptions`. The hardware unit
  raising a flag can change.

- `{$PC24COMPACT ON/OFF}` controls code size under `LEGACYPC24`. With it on,
  mixed arithmetic, split literals and Double Sqr/Sqrt share the RTL rounding
  helpers. Single fast paths and ordinary inline routines are unchanged.
  The default is off. The switch follows the source operation through inlining.

- LLVM uses retained binary80 literal bits for x86 Extended expressions and
  typed constants, including array and record initializers. This preserves
  low bits even when the build host's Extended type is Double. With
  `LEGACYPC24`, x86 Extended expression literals can also retain exponents
  outside the binary64 range. Keep that mode active when importing untyped
  constants outside this range on a Double-only host. Compilers
  with different real storage widths reject incompatible units on import.
  Keep their unit directories separate.

- `{$DELPHIORDER ON/OFF}` models Delphi 2007 source scheduling while allowing
  FPC to optimize the resulting code. Use compiler 11.0.2963.11001 for
  reference traces. Earlier builds such as 11.0.2627.5503 can evaluate
  arguments around an inlined Min in a different order, even with the same
  Math unit. The model covers real and integer operands, call arguments,
  ordinary scalar assignments and array indexing. Source scheduling information
  survives lowering, inlining and unit files; the target calling ABI is unchanged.
  Array scheduling uses the retained Delphi32 record layout, including packed
  and variant records, independently of the target's pointer size and alignment.
  Dynamic-array bounds retain Delphi's runtime-call demand, including hidden
  open-array bounds. String lengths are evaluated before a later inline
  argument even through integer casts. Real conversions retain their capture
  barriers when Extended and Double share a representation. Scalar Math.Min/Max
  retain inline preparation information on Wasm as well as native targets.
  It is not a complete Delphi 2007 scheduler: argument ties and some shifts still
  depend on temporary x86 register availability, and general saved-inline,
  managed-assignment and exception-only ordering need separate treatment.

- `{$DELPHIINTEGER32 ON/OFF}` independently selects Delphi's 32-bit minimum
  integer arithmetic width. Explicit wider operands retain their width;
  overflow checks, range checks and mixed signedness remain supported. All
  three compatibility directives default to off and can be used separately.

- Native class VMTs contain immutable ancestry tables for constant-time class
  tests. Runtime-created VMTs without a table retain parent-chain lookup.
  This changes the class ABI: rebuild the compiler, RTL, packages and Pascal
  shared libraries together. The unit-file version rejects older PPUs.

- RTL build switches `FPC_USE_SIMPLE_RANDOM` and `FPC_USE_PC24_RANDOM` select
  Delphi's generator and PC24 random-result behavior. `FPC_USE_PC24_MATH` selects
  the corresponding rounding and algorithms in `Math`. These switches are
  opt-in and do not change ordinary RTL builds. Rebuild the compiler and RTL
  together when updating this fork's unit-file format.

- [LLVM assembly references](compiler/rautils.pas): record references to assembler
  routines and external aliases in `llvm.compiler.used`. Assembler routines are
  now LLVM functions containing inline assembly; excluding them let LTO delete
  startup and memory-fill helpers. External aliases need the same treatment for
  functions and variables. `tests/test/tllvmasmrefs.pp` reproduces all three cases.

- [LLVM Sqr](compiler/llvm/nllvminl.pas): initialize the complete result location,
  including its size, so narrowing an extended square to a Double argument
  does not try to allocate an 80-bit SSE register (internal error 200301231).

- [x86 Include/Exclude](compiler/x86/nx86inl.pas): adjust nonzero set bases
  using the converted bit-index register type. Using the original ordinal type
  after widening the register caused internal error 200306031 in Delphi-mode
  small sets (for example `set of 8..39`).

- [LLVM assembler targets](compiler/llvm/agllvm.pas): enable Android ARM32 and ARM64.
  ARM32 preserves VFPv3-D16 settings across LTO.
- [ARM softfp calls](compiler/llvm/llvmpara.pas): retain scalar LLVM types for
  floating-point and 64-bit arguments and results.
- [Android target](compiler/systems/i_android.pas): select LLVM's exception
  unwinding convention.
- [Exception runtime](rtl/inc/psabieh.inc): link Android's NDK libunwind and
  handle ARM EHABI type pointers and handler frames.
- [ARM FPU initialization](rtl/arm/arm.inc): clear pending status before
  enabling exception traps.
- [Unwind tables](compiler/cfidwarf.pas): let LLVM generate frame information
  for its final machine code.
- [Android linker](compiler/systems/t_android.pas): use a section present in
  LLD's default linker script.

- iOS simulator LLVM triples include the version before `-simulator` on both
  ARM64 and Intel (`compiler/triplet.pas`). The Darwin linker reads the SDK version
  from `SDKSettings.json`, with a directory-name fallback for older SDKs, and uses
  `-platform_version` for modern iOS toolchains. Intel simulator libc imports use
  the unversioned 64-bit inode ABI; Intel macOS retains `$INODE64` aliases
  (`rtl/unix/oscdeclh.inc`).
- The Darwin linker also uses `-platform_version` for macOS SDKs 10.15 and newer
  and for LLD, recording the SDK version independently of the deployment target
  (`compiler/systems/t_darwin.pas`). Older Apple toolchains retain legacy flags.

## Win64 LLVM exception compatibility

Standard FPC's native Win64 backend uses Windows structured exception handling
(SEH) at Pascal stack frames. A called C++ library can throw and catch an
exception internally before the search reaches its Pascal caller. If an
otherwise unhandled Windows exception with an unrecognized code reaches a
matching Pascal handler, SysUtils translates it to `EExternalException` and `finally`
blocks run during unwinding. This behavior is correct for these cases; see
the [native SEH handler](rtl/win64/seh64.inc).

The Win64 LLVM port selected a different implementation in commit
`d7a1add5dd` (Win64 LLVM support): FPC's Itanium-style exception machinery,
adapted to Windows through LLVM-MinGW's `libunwind`. This matches the port's
LLVM-generated exception code. The recent logging and fault-record changes
did not switch exception models. See the [target flags](compiler/systems/i_win.pas)
and [libunwind adapter](rtl/inc/psabieh.inc).

That path reused FPC's older vectored fallback handler. Its catch-all converted
unrecognized error-severity Windows codes into runtime error 217 (`EControlC`).
Vectored handlers run before stack-based handlers, so this could intercept even
an MSVC C++ exception that a native library would catch itself. This premature
translation was incorrect and caused the game's native-library startup failure.
The pass-through fix removes that interception.

There is still a compatibility gap: libunwind's
[`_GCC_specific_handler`](https://github.com/llvm/llvm-project/blob/main/libunwind/src/Unwind-seh.cpp)
passes foreign Windows exceptions through without invoking Pascal handlers or
cleanup. For example, `Windows.RaiseException($E0000042, 0, 0, nil)` inside Pascal
`try/finally/except` is caught as `EExternalException` by native Win64 FPC with
SysUtils. In this LLVM port it bypasses those blocks and terminates the process
unless another native handler handles it. Ordinary Pascal exceptions and the
bridge's explicitly recognized hardware faults still run Pascal cleanup and
can be caught.

Passing unknown codes through fixes a real bug, but does not make the LLVM
port fully equivalent to native FPC. Matching native FPC requires support at
Pascal stack frames that preserves inner native handlers; restoring the global
vectored catch-all would reintroduce the startup bug. Recognized hardware faults
are still intercepted by the bridge even in native libraries, so native handlers
for those faults can still be preempted; that existing limitation is separate
from the unknown-code fix.

## Repository integration

[SpaceRangersHD_FPC](https://github.com/pakompom/SpaceRangersHD_FPC) pins this
repository at `vendor/fpc`. Its `tools/compiler.py` bootstraps the compiler and
stores the generated compiler and target runtimes in the game’s `.local/fpc/`.

The December 2026 sync advances this fork's PPU long version from 41 to 42.
The format now includes upstream's generic attributes and interface field
ownership information. Rebuild the compiler, RTL, packages and dependent
Pascal code together. Pre-sync and upstream PPUs are incompatible.

Upstream's new statement expressions and reordered operators are enabled by
Delphi mode. Record composition and type inquiry remain explicit mode switches.
The compatibility directives above remain independent. Ordinary `Math.Power`
uses upstream's new C99 boundary handling; `FPC_USE_PC24_MATH` retains the
Delphi 2007 behavior required by the game.

The fork also fixes upstream's LLVM handling of references typechecked before
a later anonymous function moves their variable into a nested frame. Such
references now use the final storage location. Coverage includes
[statement expressions](tests/test/tstatementexpr39.pp) and
[escaping closures with managed captures](tests/test/tllvmlatecapturer.pp).

The compiler uses the [GNU GPL v2](LICENSE). Runtime and package licenses are
included in their source directories, including the [runtime license](rtl/COPYING.txt)
and its [linking exception](rtl/COPYING.FPC), retained for the modified runtime.
