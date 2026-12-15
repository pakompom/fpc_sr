{
    This file is part of the Free Pascal run time library.
    Copyright (c) 2026 by the Free Pascal development team

    Entries of the exception object stack reserved for raises without memory.

    See the file COPYING.FPC, included in this distribution,
    for details about the copyright.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.

 **********************************************************************}

{ Win32 heap blocks can be only 8-byte aligned. Align both the reserve
  and individual entries for LLVM-MinGW, keeping the allocator's pointer
  immediately before the aligned storage. }
function AllocExceptStorage(aSize: PtrUInt; aTry: Boolean): Pointer; inline;
{$if defined(WIN32) and defined(CPULLVM)}
var
  lBase: Pointer;
{$endif}
begin
{$if defined(WIN32) and defined(CPULLVM)}
  Inc(aSize,SizeOf(Pointer)+15);
{$endif}
{$ifdef FPC_USE_EXCEPT_RESERVE}
  if aTry then
    Result:=TryGetMem(aSize)
  else
{$endif}
    Result:=AllocMem(aSize);
{$if defined(WIN32) and defined(CPULLVM)}
  if Result<>nil then
    begin
      lBase:=Result;
      Result:=Align(PByte(lBase)+SizeOf(Pointer),16);
      (PPointer(Result)-1)^:=lBase;
    end;
{$endif}
end;

procedure FreeExceptStorage(aEntry: Pointer); inline;
begin
{$if defined(WIN32) and defined(CPULLVM)}
  aEntry:=(PPointer(aEntry)-1)^;
{$endif}
  FreeMem(aEntry);
end;

{$ifdef FPC_USE_EXCEPT_RESERVE}
type
  PExceptReserveSlot = ^TExceptReserveSlot;
  TExceptReserveSlot = record
    Entry : TExceptObject;
    InUse : Longint;
  end;

  PExceptReserve = ^TExceptReserve;
  TExceptReserve = record
    Count : Longint;
    Slots : array[0..0] of TExceptReserveSlot;
  end;

var
  ExceptReserve : PExceptReserve;
  ExceptReserveClaimed : Longint;


function ReserveExceptionEntries(aCount: Longint): Longint;

var
  lRes : PExceptReserve;
  lSize : PtrUInt;

begin
  Result:=0;
  if InterlockedCompareExchange(ExceptReserveClaimed,1,0)<>0 then
    begin
      lRes:=ExceptReserve;
      if assigned(lRes) then
        begin
          ReadDependencyBarrier;
          Result:=lRes^.Count;
        end;
      exit;
    end;
  { Leave space for the header and any alignment padding. }
  if (aCount<=0) or
     (PtrUInt(aCount)>(High(PtrUInt)-SizeOf(TExceptReserve)) div SizeOf(TExceptReserveSlot)) then
    begin
      ExceptReserveClaimed:=0;
      exit;
    end;
  lSize:=SizeOf(TExceptReserve)+PtrUInt(aCount-1)*SizeOf(TExceptReserveSlot);
  lRes:=AllocExceptStorage(lSize,True);
  if lRes=nil then
    begin
      ExceptReserveClaimed:=0;
      exit;
    end;
  FillChar(lRes^,lSize,0);
  lRes^.Count:=aCount;
  WriteBarrier;
  ExceptReserve:=lRes;
  Result:=aCount;
end;


// Returns a free reserved entry, marked in use, or nil.
function TakeReservedExceptEntry: PExceptObject;

var
  lRes : PExceptReserve;
  lSlot : PExceptReserveSlot;
  i : Longint;

begin
  Result:=nil;
  lRes:=ExceptReserve;
  if lRes=nil then
    exit;
  ReadDependencyBarrier;
  lSlot:=@lRes^.Slots[0];
  for i:=1 to lRes^.Count do
    begin
      if InterlockedCompareExchange(lSlot^.InUse,1,0)=0 then
        begin
          Result:=@lSlot^.Entry;
          exit;
        end;
      inc(lSlot);
    end;
end;


// Ends the program with run time error 203 at aAddr, without calling ErrorProc.
procedure ExceptStorageExhausted(aAddr: CodePointer; aFrame: Pointer);

begin
  ExceptTryLevel:=0;
  errorcode:=203;
  erroraddr:=aAddr;
  errorbase:=aFrame;
  Halt(203);
end;


// Returns a cleared entry for the exception raised at aAddr in aFrame.
function AllocExceptEntry(aAddr: CodePointer; aFrame: Pointer): PExceptObject;

begin
  if ExceptReserve=nil then
    begin
      Result:=AllocExceptStorage(SizeOf(TExceptObject),False);
      exit;
    end;
  Result:=TakeReservedExceptEntry;
  if Result=nil then
    Result:=AllocExceptStorage(SizeOf(TExceptObject),True);
  if Result=nil then
    ExceptStorageExhausted(aAddr,aFrame);
  FillChar(Result^,SizeOf(TExceptObject),0);
end;


// Returns aEntry to the reserve it came from, or frees it.
procedure ReleaseExceptEntry(aEntry: PExceptObject);

var
  lRes : PExceptReserve;
  lFirst : PtrUInt;

begin
  lRes:=ExceptReserve;
  if assigned(lRes) then
    begin
      lFirst:=PtrUInt(@lRes^.Slots[0]);
      if (PtrUInt(aEntry)>=lFirst) and
         (PtrUInt(aEntry)-lFirst<PtrUInt(lRes^.Count)*SizeOf(TExceptReserveSlot)) then
        begin
          InterlockedExchange(PExceptReserveSlot(aEntry)^.InUse,0);
          exit;
        end;
    end;
  FreeExceptStorage(aEntry);
end;


// Returns a block for aCount frames holding the aUsed frames of aFrames, or nil with aFrames left as it is.
function GrowExceptFrames(aFrames: PCodePointer; aUsed, aCount: PtrInt): PCodePointer;

begin
  if ExceptReserve=nil then
    begin
      Result:=aFrames;
      ReAllocMem(Result,aCount*SizeOf(CodePointer));
      exit;
    end;
  Result:=TryGetMem(aCount*SizeOf(CodePointer));
  if (Result<>nil) and (aFrames<>nil) then
    begin
      Move(aFrames^,Result^,aUsed*SizeOf(CodePointer));
      FreeMem(aFrames);
    end;
end;

{$else FPC_USE_EXCEPT_RESERVE}

// Returns a cleared entry for an exception.
function AllocExceptEntry(aAddr: CodePointer; aFrame: Pointer): PExceptObject; inline;

begin
  Result:=AllocExceptStorage(SizeOf(TExceptObject),False);
end;


// Frees aEntry.
procedure ReleaseExceptEntry(aEntry: PExceptObject); inline;

begin
  FreeExceptStorage(aEntry);
end;


// Returns aFrames resized to aCount frames.
function GrowExceptFrames(aFrames: PCodePointer; aUsed, aCount: PtrInt): PCodePointer; inline;

begin
  Result:=aFrames;
  ReAllocMem(Result,aCount*SizeOf(CodePointer));
end;

{$endif FPC_USE_EXCEPT_RESERVE}
