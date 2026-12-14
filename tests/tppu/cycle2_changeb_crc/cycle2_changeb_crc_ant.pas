unit cycle2_changeb_crc_ant;

{$mode objfpc}
{ Bird finishes while Crawl is suspended. Its debug pass must leave the
  DISubprogram for Crawl to this unit. }
{$ifdef CPULLVM}{$D+}{$endif}

interface

uses cycle2_changeb_crc_bird, cycle2_changeb_crc_cat;

function Crawl(w : word): word;

implementation

function Crawl(w : word): word;
begin
  Result := specialize Fly<word>(w*2);
end;

end.
