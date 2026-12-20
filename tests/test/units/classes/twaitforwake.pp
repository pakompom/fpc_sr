{ %target=linux,freebsd,darwin }
{ Worker completion must wake CheckSynchronize, including in a nested WaitFor. }
program twaitforwake;

{$mode objfpc}{$H+}

uses
  cthreads, Classes;

type
  TWorker = class(TThread)
    Outer: Boolean;
    procedure Execute; override;
    procedure NestedWait;
  end;

var
  OriginalManager, TestManager: TThreadManager;
  Gate: PRTLEvent;
  ReleaseWorker: Boolean;
  WakeCount: Integer;

function WaitForEvent(AEvent: PRTLEvent; Timeout: LongInt): Boolean;
begin
  if (GetCurrentThreadID<>MainThreadID) or not ReleaseWorker then
    Exit(OriginalManager.RTLEventWaitForTimeout(AEvent,Timeout));
  { Let the worker exit only once WaitFor has decided to block. Test the
    event result directly so the test needs no assumptions about latency. }
  ReleaseWorker:=False;
  RtlEventSetEvent(Gate);
  Result:=OriginalManager.RTLEventWaitForTimeout(AEvent,5000);
  if not Result then
    Halt(1);
  Inc(WakeCount);
end;

procedure RunWorker(Outer: Boolean);
var
  Worker: TWorker;
begin
  Worker:=TWorker.Create(True);
  Worker.Outer:=Outer;
  Worker.Start;
  Worker.WaitFor;
  Worker.Free;
end;

procedure TWorker.NestedWait;
begin
  ReleaseWorker:=True;
  RunWorker(False);
  { The outer worker can finish once this callback returns. }
  ReleaseWorker:=True;
end;

procedure TWorker.Execute;
begin
  if Outer then
    Synchronize(@NestedWait);
  RtlEventWaitFor(Gate);
end;

begin
  GetThreadManager(OriginalManager);
  TestManager:=OriginalManager;
  TestManager.RTLEventWaitForTimeout:=@WaitForEvent;
  if not SetThreadManager(TestManager) then
    Halt(2);
  Gate:=RtlEventCreate;
  RunWorker(True);
  RtlEventDestroy(Gate);
  if not SetThreadManager(OriginalManager) then
    Halt(3);
  if WakeCount<>2 then
    Halt(4);
  WriteLn('ok');
end.
