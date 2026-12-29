program lazupdatetests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, consoletestrunner,
  TestVersion, TestUpdateManager, TestDownload, TestManifest, TestAsync, TestInstall;

{$R *.res}

var
  Runner: TTestRunner;
begin
  Application.Initialize;
  DefaultFormat := fPlain;
  DefaultRunAllTests := True;
  Runner := TTestRunner.Create(nil);
  try
    Runner.Initialize;
    Runner.Run;
  finally
    Runner.Free;
  end;
end.
