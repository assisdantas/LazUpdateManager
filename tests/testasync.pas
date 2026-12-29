{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit TestAsync;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, fpcunit, testregistry, LazUpdate.Crypto,
  LazUpdateManager, RawServer, TestDownload;

type
  TTestManagerAsync = class(TDownloadTestCase)
  private
    FManager: TLazUpdateManager;
    FEvents: string;       // iniciais dos eventos, na ordem em que ocorreram
    FWrongThread: Boolean;
    FLastPosition: Int64;
    FDownloadAfterCheck, FCancelOnProgress: Boolean;
    procedure Log(const AEvent: string);
    procedure Available(Sender: TObject);
    procedure NotAvailable(Sender: TObject);
    procedure Started(Sender: TObject);
    procedure StartedRaises(Sender: TObject);
    procedure Progress(Sender: TObject; const ContentLength, CurrentPos: Int64);
    procedure Cancelled(Sender: TObject);
    procedure Finished(Sender: TObject; const FilePath: string);
    procedure Error(Sender: TObject; const ErrorMessage: string);
    procedure CancelLater(Data: PtrInt);
    procedure DestroyLater(Data: PtrInt);
    procedure ClickCancelLater(Data: PtrInt);
    procedure Pump(AMilliseconds: Integer);
    procedure WaitFinish;
    procedure CheckQuick(AStart: QWord);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure CheckReportsUpdate;
    procedure CheckReportsNoUpdate;
    procedure CheckReportsError;
    procedure DownloadFinishes;
    procedure DownloadReportsError;
    procedure DownloadStartedFromEvent;
    procedure CancelStalledDownload;
    procedure CancelStalledCheck;
    procedure OnlyOneOperationAtATime;
    procedure DestroyDuringOperation;
    procedure DestroyBeforeEventsArrive;
    procedure RepeatedStartAndCancel;
    procedure SettingsChangedDuringCheck;
    procedure MissingConfigurationIsReported;
    procedure SyncCancelStalledDownload;
    procedure SyncCancelFromProgress;
    procedure SyncDestroyDuringDownload;
    procedure SyncCallsEvents;
    procedure ExceptionInStartedEvent;
    procedure FormCancelButton;
    procedure AssignedCurrentVersionIsUsed;
  end;

implementation

const
  StallTimeout = 6000;

procedure TTestManagerAsync.SetUp;
begin
  inherited SetUp;
  FEvents := '';
  FWrongThread := False;
  FLastPosition := -1;
  FDownloadAfterCheck := False;
  FCancelOnProgress := False;
  FManager := TLazUpdateManager.Create(nil);
  FManager.Silent := True;
  FManager.CurrentVersion := '1.0.0';
  FManager.ReadTimeout := StallTimeout;
  FManager.DownloadFileName := FTarget;
  FManager.VersionFileURL := FServer.URL('lines');
  FManager.LatestFileURL := FServer.URL('ok');
  FManager.OnUpdateAvailable := @Available;
  FManager.OnUpdateNotAvailable := @NotAvailable;
  FManager.OnDownloadStarted := @Started;
  FManager.OnProgress := @Progress;
  FManager.OnCancelled := @Cancelled;
  FManager.OnDownloadFinished := @Finished;
  FManager.OnDownloadError := @Error;
  FManager.OnVerifyVersionError := @Error;
end;

procedure TTestManagerAsync.TearDown;
begin
  FreeAndNil(FManager);
  inherited TearDown;
  AssertFalse('evento fora da thread principal', FWrongThread);
end;

procedure TTestManagerAsync.Log(const AEvent: string);
begin
  FEvents := FEvents + AEvent;
  if GetCurrentThreadId <> MainThreadID then
    FWrongThread := True;
end;

procedure TTestManagerAsync.Available(Sender: TObject);
begin
  Log('A');
  if FDownloadAfterCheck then
    AssertTrue(FManager.DownloadNewVersionAsync);
end;

procedure TTestManagerAsync.NotAvailable(Sender: TObject);
begin
  Log('N');
end;

procedure TTestManagerAsync.Started(Sender: TObject);
begin
  Log('S');
end;

procedure TTestManagerAsync.Progress(Sender: TObject; const ContentLength, CurrentPos: Int64);
begin
  if GetCurrentThreadId <> MainThreadID then
    FWrongThread := True;
  FLastPosition := CurrentPos;
  if FCancelOnProgress then
    FManager.Cancel;
end;

procedure TTestManagerAsync.Cancelled(Sender: TObject);
begin
  Log('C');
end;

procedure TTestManagerAsync.Finished(Sender: TObject; const FilePath: string);
begin
  Log('F');
end;

procedure TTestManagerAsync.Error(Sender: TObject; const ErrorMessage: string);
begin
  Log('E');
end;

procedure TTestManagerAsync.CancelLater(Data: PtrInt);
begin
  FManager.Cancel;
end;

procedure TTestManagerAsync.DestroyLater(Data: PtrInt);
begin
  FreeAndNil(FManager);
end;

procedure TTestManagerAsync.ClickCancelLater(Data: PtrInt);
var
  I: Integer;
begin
  for I := 0 to Screen.FormCount - 1 do
    if Screen.Forms[I].Name = 'frmUpdates' then
      Screen.Forms[I].Close;
end;

procedure TTestManagerAsync.Pump(AMilliseconds: Integer);
var
  Start: QWord;
begin
  Start := GetTickCount64;
  repeat
    Application.ProcessMessages;
    CheckSynchronize(5);
  until GetTickCount64 - Start >= QWord(AMilliseconds);
end;

procedure TTestManagerAsync.WaitFinish;
var
  Start: QWord;
begin
  Start := GetTickCount64;
  while FManager.Busy do
  begin
    AssertTrue('a operação não terminou', GetTickCount64 - Start < 15000);
    Pump(5);
  end;
end;

procedure TTestManagerAsync.CheckQuick(AStart: QWord);
begin
  AssertTrue('cancelamento demorado', GetTickCount64 - AStart < 1500);
end;

procedure TTestManagerAsync.CheckReportsUpdate;
begin
  AssertTrue(FManager.CheckForUpdatesAsync);
  AssertTrue(FManager.Busy);
  AssertEquals('nenhum evento antes de processar mensagens', '', FEvents);
  WaitFinish;
  AssertEquals('A', FEvents);
  AssertEquals('9.9.9', FManager.LatestVersion);
end;

procedure TTestManagerAsync.CheckReportsNoUpdate;
begin
  FManager.VersionFileURL := FServer.URL('version');
  AssertTrue(FManager.CheckForUpdatesAsync);
  WaitFinish;
  AssertEquals('N', FEvents);
  AssertEquals('', FManager.LastError);
end;

procedure TTestManagerAsync.CheckReportsError;
begin
  FManager.VersionFileURL := FServer.URL('404');
  AssertTrue(FManager.CheckForUpdatesAsync);
  WaitFinish;
  AssertEquals('E', FEvents);
  AssertTrue(FManager.LastError <> '');
end;

procedure TTestManagerAsync.DownloadFinishes;
begin
  AssertTrue(FManager.DownloadNewVersionAsync);
  WaitFinish;
  AssertEquals('SF', FEvents);
  AssertEquals(Length(FileContent), FLastPosition);
  CheckTarget(FileContent);
end;

procedure TTestManagerAsync.DownloadReportsError;
begin
  WriteTarget('anterior');
  FManager.LatestFileURL := FServer.URL('truncated');
  AssertTrue(FManager.DownloadNewVersionAsync);
  WaitFinish;
  AssertEquals('SE', FEvents);
  CheckTarget('anterior');
  CheckNoLeftovers(1);
end;

procedure TTestManagerAsync.DownloadStartedFromEvent;
begin
  FDownloadAfterCheck := True;
  AssertTrue(FManager.CheckForUpdatesAsync);
  WaitFinish;
  AssertEquals('ASF', FEvents);
  CheckTarget(FileContent);
end;

procedure TTestManagerAsync.CancelStalledDownload;
var
  Start: QWord;
begin
  WriteTarget('anterior');
  FManager.LatestFileURL := FServer.URL('stall');
  AssertTrue(FManager.DownloadNewVersionAsync);
  Pump(200);
  AssertTrue(FManager.Busy);
  Start := GetTickCount64;
  FManager.Cancel;
  WaitFinish;
  CheckQuick(Start);
  AssertEquals('SC', FEvents);
  AssertEquals('', FManager.LastError);
  CheckTarget('anterior');
  CheckNoLeftovers(1);
end;

procedure TTestManagerAsync.CancelStalledCheck;
begin
  FManager.VersionFileURL := FServer.URL('hang');
  AssertTrue(FManager.CheckForUpdatesAsync);
  Pump(100);
  FManager.Cancel;
  WaitFinish;
  AssertEquals('C', FEvents);
end;

procedure TTestManagerAsync.OnlyOneOperationAtATime;
begin
  FManager.LatestFileURL := FServer.URL('stall');
  AssertTrue(FManager.DownloadNewVersionAsync);
  AssertFalse(FManager.DownloadNewVersionAsync);
  AssertFalse(FManager.CheckForUpdatesAsync);
  AssertFalse(FManager.CheckForUpdates);
  AssertTrue(FManager.LastError <> '');
  FManager.Cancel;
  WaitFinish;
  AssertEquals('SC', FEvents);
end;

procedure TTestManagerAsync.DestroyDuringOperation;
var
  Start: QWord;
begin
  FManager.LatestFileURL := FServer.URL('stall');
  AssertTrue(FManager.DownloadNewVersionAsync);
  Pump(100);
  Start := GetTickCount64;
  FreeAndNil(FManager);
  CheckQuick(Start);
  Pump(100);
  AssertEquals('S', FEvents);
  CheckNoLeftovers(0);
end;

procedure TTestManagerAsync.DestroyBeforeEventsArrive;
begin
  AssertTrue(FManager.DownloadNewVersionAsync);
  Sleep(300); // termina, mas os avisos ficam na fila
  FreeAndNil(FManager);
  Pump(50);
  AssertEquals('S', FEvents);
end;

procedure TTestManagerAsync.RepeatedStartAndCancel;
var
  I: Integer;
begin
  for I := 1 to 60 do
  begin
    AssertTrue(FManager.DownloadNewVersionAsync);
    Sleep(I mod 7);
    if I mod 3 <> 0 then
      FManager.Cancel;
    WaitFinish;
    AssertTrue('eventos: ' + FEvents, (FEvents = 'SC') or (FEvents = 'SF'));
    FEvents := '';
  end;
end;

procedure TTestManagerAsync.SettingsChangedDuringCheck;
begin
  FServer.Publish('update.json', Format(
    '{"version":"2.0","download_url":"%s","sha256":"%s"}',
    [FServer.URL('ok'), DigestToHex(SHA256Text(FileContent))]));
  FManager.ManifestURL := FServer.URL('update.json');
  AssertTrue(FManager.CheckForUpdatesAsync);
  FManager.PublicKey := 'nova chave';
  WaitFinish;
  AssertFalse('manifesto validado sem a chave', FManager.ManifestLoaded);
end;

procedure TTestManagerAsync.MissingConfigurationIsReported;
begin
  FManager.VersionFileURL := '';
  AssertFalse(FManager.CheckForUpdatesAsync);
  AssertEquals('E', FEvents);
  FManager.DownloadFileName := '';
  AssertFalse(FManager.DownloadNewVersionAsync);
  AssertEquals('EE', FEvents);
  AssertFalse(FManager.Busy);
end;

procedure TTestManagerAsync.SyncCancelStalledDownload;
var
  Start: QWord;
begin
  FManager.LatestFileURL := FServer.URL('stall');
  Start := GetTickCount64;
  Application.QueueAsyncCall(@CancelLater, 0);
  FManager.DownloadNewVersion;
  CheckQuick(Start);
  AssertEquals('SC', FEvents);
  CheckNoLeftovers(0);
end;

procedure TTestManagerAsync.SyncCancelFromProgress;
begin
  FCancelOnProgress := True;
  FManager.LatestFileURL := FServer.URL('stall');
  FManager.DownloadNewVersion;
  AssertEquals('SC', FEvents);
  CheckNoLeftovers(0);
end;

procedure TTestManagerAsync.SyncDestroyDuringDownload;
begin
  FManager.LatestFileURL := FServer.URL('stall');
  Application.QueueAsyncCall(@DestroyLater, 0);
  FManager.DownloadNewVersion;
  AssertNull(FManager);
  AssertEquals('S', FEvents);
  CheckNoLeftovers(0);
end;

procedure TTestManagerAsync.SyncCallsEvents;
begin
  AssertTrue(FManager.CheckForUpdates);
  FManager.DownloadNewVersion;
  AssertEquals('ASF', FEvents);
end;

procedure TTestManagerAsync.StartedRaises(Sender: TObject);
begin
  raise EConvertError.Create('erro da aplicação');
end;

procedure TTestManagerAsync.ExceptionInStartedEvent;
begin
  FManager.Silent := False;
  FManager.OnDownloadStarted := @StartedRaises;
  try
    FManager.DownloadNewVersion;
    Fail('a exceção da aplicação deveria chegar a quem chamou');
  except
    on EConvertError do;
  end;
  AssertFalse(FManager.Busy);
  AssertEquals('formulário liberado', 0, Screen.FormCount);
end;

procedure TTestManagerAsync.FormCancelButton;
begin
  FManager.Silent := False;
  FManager.LatestFileURL := FServer.URL('stall');
  Application.QueueAsyncCall(@ClickCancelLater, 0);
  FManager.DownloadNewVersion;
  AssertEquals('SC', FEvents);
  FEvents := '';
  AssertTrue(FManager.DownloadNewVersionAsync);
  Pump(100);
  ClickCancelLater(0);
  WaitFinish;
  AssertEquals('SC', FEvents);
  AssertEquals('formulário liberado', 0, Screen.FormCount);
end;

procedure TTestManagerAsync.AssignedCurrentVersionIsUsed;
begin
  // O executável de testes é 1.0.0.0
  FManager.CurrentVersion := '10.0';
  AssertFalse(FManager.CheckForUpdates);
  AssertEquals('', FManager.LastError);
  FManager.CurrentVersion := '';
  AssertTrue(FManager.CheckForUpdates);
  AssertEquals('1.0.0.0', FManager.CurrentVersion);
end;

initialization
  RegisterTest(TTestManagerAsync);
end.
