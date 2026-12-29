program demo;

{$mode objfpc}{$H+}

uses
  // cthreads vem primeiro: sem ela, as operações em segundo plano falham no Linux
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, MainForm;

{$R *.res}

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
