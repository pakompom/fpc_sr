{ %TARGET=win32,win64 }
{ %CPU=i386,x86_64 }
{ %OPT=-O4 }
program tllvmwinalignment;
{$mode objfpc}
{$ifdef CPULLVM}
uses Windows, SysUtils;

{$ifdef CPU386}
{$optimization noorderfields}
type
  TCounts = class
    Padding: array[0..1] of LongInt;
    Values: array[0..15] of LongInt;
    Scale: Extended;
    procedure Clear;
  end;

procedure TCounts.Clear;
var
  I: Integer;
begin
  for I := Low(Values) to High(Values) do
    Values[I] := 0;
end;

procedure CheckFieldStores;
var
  Storage: Pointer;
  Counts: TCounts;
  I: Integer;
begin
  { The Extended field raises the preferred alignment to 16. Win32
    NewInstance may return storage aligned to only 8 bytes. }
  Storage := GetMem(TCounts.InstanceSize + 8);
  Counts := TCounts(TCounts.InitInstance(Pointer(PtrUInt(Storage) or 8)));
  FillChar(Counts.Values, SizeOf(Counts.Values), $FF);
  Counts.Clear;
  for I := Low(Counts.Values) to High(Counts.Values) do
    if Counts.Values[I] <> 0 then Halt(1);
  Counts.CleanupInstance;
  FreeMem(Storage);
end;
{$endif}

var
  StackCalls, Cleanups: Integer;

function CollectStack(Info: PExceptObject): Pointer;
begin
  Inc(StackCalls);
  Result := GetMem(1);
end;

procedure FreeStack(Data: Pointer);
begin
  Inc(Cleanups);
  FreeMem(Data);
end;

procedure CheckNativeRecord;
var
  Page: PByte;
begin
  { Fault in a Pascal frame so the Win32 DWARF unwinder can reach the
    handler without traversing the system DLL's RaiseException frame. }
  Page := VirtualAlloc(nil, 4096, MEM_RESERVE or MEM_COMMIT, PAGE_NOACCESS);
  if Page = nil then Halt(5);
  Exception.GetExceptionStackInfoProc := @CollectStack;
  Exception.CleanUpStackInfoProc := @FreeStack;
  try
    Page^ := 1;
    Halt(6);
  except
    on E: EAccessViolation do
      with E.ExceptionRecord^ do
        if (ExceptionCode <> $C0000005) or (NumberParameters < 2) or
           (PtrUInt(ExceptionInformation[0]) <> 1) or
           (PtrUInt(ExceptionInformation[1]) <> PtrUInt(Page)) then Halt(7);
  end;
  Exception.GetExceptionStackInfoProc := nil;
  Exception.CleanUpStackInfoProc := nil;
  VirtualFree(Page, 0, MEM_RELEASE);
  if (StackCalls <> 1) or (Cleanups <> 1) then
  begin
    WriteLn('Native exception stack callbacks: ', StackCalls, ' collections, ', Cleanups, ' cleanups');
    Halt(8);
  end;
end;

var
  Caught: Integer;

procedure CheckRaise(Depth: Integer);
begin
  try
    try
      raise Exception.Create('expected');
    except
      if PtrUInt(@RaiseList^.unwind_exception) mod 16 <> 0 then Halt(2);
      if Depth > 0 then CheckRaise(Depth - 1);
      raise;
    end;
  except
    on E: Exception do
      if E.Message = 'expected' then Inc(Caught) else raise;
  end;
end;

begin
{$ifdef CPU386}
  CheckFieldStores;
{$endif}
  CheckRaise(2);
  if ReserveExceptionEntries(3) <> 3 then Halt(3);
  { Fill the reserve, spill onto the heap and reuse the slots. }
  CheckRaise(4);
  CheckRaise(4);
  if Caught <> 13 then Halt(4);
  CheckNativeRecord;
{$else}
begin
{$endif}
  WriteLn('OK');
end.
