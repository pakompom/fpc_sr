{ %OPT=-O4 -OoNOFASTMATH }
{ Source Integer array bounds retain their scheduling across target-sized
  results, while source casts and wider arguments keep conversion barriers. }
program tdelphiorderboundscapture;
{$IFDEF FPC}{$mode delphi}{$DELPHIORDER OFF}{$ENDIF}
{$APPTYPE CONSOLE}{$Q-}{$R-}{$INLINE ON}
uses Math;
var Values: array of Integer;
  Text: AnsiString;
  Trace: AnsiString;
  Seen: Int64;

procedure Reset;
begin SetLength(Values,2); Text:='ab'; Trace:=''; end;

function Mutate: Integer;
begin Trace:=Trace+'M'; SetLength(Values,3); Text:='abc'; Result:=0; end;

function One: Integer;
begin Trace:=Trace+'O'; Result:=1; end;

function Resize: Integer;
begin SetLength(Values,100); Result:=3; end;

function ResizeWithArgs(a,b,c: Integer): Integer;
begin SetLength(Values,100); Result:=3; end;

procedure Integers(a,b: Integer);
begin Seen:=a; end;

procedure Natives(a: NativeInt; b: Integer);
begin Seen:=a; end;

procedure Wides(a: Int64; b: Integer);
begin Seen:=a; end;

procedure Report(const Name: AnsiString);
begin WriteLn(Name,': ',Trace,' ',Seen); end;

{$IFDEF FPC}{$DELPHIORDER ON}{$ENDIF}
{$IFDEF FPC}{$DELPHIINTEGER32 ON}{$ENDIF}
procedure CheckWidths;
var Value: Int64;
begin
  Reset; Integers(Length(Text),Min(One,Mutate));
  if Seen<>2 then Halt(1);
  Reset; Wides(Length(Text),Min(One,Mutate));
  if Seen<>2 then Halt(2);
  Reset; Wides(Int64(Length(Text)),Min(One,Mutate));
  if Seen<>2 then Halt(10);
  Reset; Integers(Byte(Length(Text)),Min(One,Mutate));
  if Seen<>2 then Halt(11);
  Reset; Natives(One,Mutate);
  if (Trace<>'OM') or (Seen<>1) then Halt(3);
  SetLength(Values,10);
  Value:=Length(Values)-ResizeWithArgs(1,2,3);
  if Value<>97 then Halt(4);
  SetLength(Values,10);
  Value:=Length(Values)*Resize;
  if Value<>30 then Halt(5);
  SetLength(Values,10);
  Value:=Length(Values) div Resize;
  if Value<>3 then Halt(6);
  SetLength(Values,10);
  Value:=(Length(Values)+1)*Resize;
  if Value<>33 then Halt(7);
  SetLength(Values,10);
  Value:=Int64(Length(Values))*Resize;
  if Value<>300 then Halt(8);
  SetLength(Values,10);
  Value:=NativeInt(Length(Values))*Resize;
  if Value<>300 then Halt(9);
end;

{$IFDEF FPC}{$DELPHIINTEGER32 OFF}{$ENDIF}
procedure Run;
begin
  Reset; Integers(High(Values),Min(One,Mutate)); Report('integer-high');
  Reset; Integers(Length(Values),Min(One,Mutate)); Report('integer-length');
  Reset; Natives(High(Values),Min(One,Mutate)); Report('native-high');
  Reset; Wides(High(Values),Min(One,Mutate)); Report('wide-high');
  Reset; Integers(Integer(High(Values)),Min(One,Mutate)); Report('integer-cast');
  Reset; Natives(NativeInt(High(Values)),Min(One,Mutate)); Report('native-cast');
  Reset; Wides(Int64(High(Values)),Min(One,Mutate)); Report('wide-cast');
  Reset; Integers(Byte(High(Values)),Min(One,Mutate)); Report('byte-cast');
end;

begin Run; CheckWidths; end.
