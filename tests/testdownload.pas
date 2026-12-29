{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit TestDownload;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, LazUpdate.Download, LazUpdateManager,
  RawServer;

type
  { Pasta temporária e servidor comuns aos testes. }
  TDownloadTestCase = class(TTestCase)
  protected
    FServer: TRawServer;
    FFolder, FTarget, FPreviousFolder: string;
    procedure SetUp; override;
    procedure TearDown; override;
    procedure WriteTarget(const AText: string);
    procedure CheckTarget(const AExpected: string);
    procedure CheckNoLeftovers(AFileCount: Integer);
  end;

  TTestDownloader = class(TDownloadTestCase)
  private
    FDownloader: TUpdateDownloader;
    FLastPos, FLastLength: Int64;
    procedure Progress(Sender: TObject; const ContentLength, CurrentPos: Int64);
    procedure CheckFails(const APath: string; AStrict: Boolean = True);
    procedure CheckURLFails(const AURL: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure DownloadsFile;
    procedure ReplacesExistingFile;
    procedure FollowsRedirect;
    procedure DecodesChunked;
    procedure TruncatedFails;
    procedure ChunkedTruncatedFails;
    procedure ChunkedMalformedFails;
    procedure StalledServerTimesOut;
    procedure HttpErrorFails;
    procedure NoResponseFails;
    procedure EmptyFailsOnlyInStrictMode;
    procedure UnknownSizeFailsOnlyInStrictMode;
    procedure TargetInUseIsPreserved;
    procedure MissingFolderFails;
    procedure SizeLimitIsEnforced;
    procedure InvalidUrlFails;
    procedure UnreachableServerFails;
  end;

  TTestManagerDownload = class(TDownloadTestCase)
  private
    FManager: TLazUpdateManager;
    FFinished, FErrors, FVerifyErrors: Integer;
    FReadInEvent, FErrorText: string;
    procedure DownloadFinished(Sender: TObject; const FilePath: string);
    procedure DownloadError(Sender: TObject; const ErrorMessage: string);
    procedure VerifyError(Sender: TObject; const ErrorMessage: string);
    procedure CheckDownloadFails(const APath: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure FileIsUsableInFinishedEvent;
    procedure FailuresCallErrorEvent;
    procedure MissingFolderCallsErrorEvent;
    procedure ErrorIsClearedOnSuccess;
    procedure VersionUsesFirstLineAndNoFile;
    procedure VerifyFailureIsReported;
    procedure InvalidVersionIsReportedOnce;
    procedure SameVersionIsNotAnError;
    procedure ChangeLogDetectsTruncation;
  end;

implementation

function ReadFile(const AFileName: string): string;
var
  S: TFileStream;
begin
  Result := '';
  S := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, S.Size);
    if Result <> '' then
      S.ReadBuffer(Result[1], Length(Result));
  finally
    S.Free;
  end;
end;

{ TDownloadTestCase }

procedure TDownloadTestCase.SetUp;
begin
  FPreviousFolder := GetCurrentDir;
  FFolder := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    Format('lazupdate-download-%d', [GetProcessID]);
  AssertTrue('criar pasta', ForceDirectories(FFolder));
  SetCurrentDir(FFolder);
  FTarget := FFolder + PathDelim + 'pacote.bin';
  FServer := TRawServer.Create;
end;

procedure TDownloadTestCase.TearDown;
begin
  FServer.Stop;
  FreeAndNil(FServer);
  DeleteFile(FTarget);
  SetCurrentDir(FPreviousFolder);
  RemoveDir(FFolder);
end;

procedure TDownloadTestCase.WriteTarget(const AText: string);
begin
  with TFileStream.Create(FTarget, fmCreate) do
  try
    WriteBuffer(AText[1], Length(AText));
  finally
    Free;
  end;
end;

procedure TDownloadTestCase.CheckTarget(const AExpected: string);
begin
  AssertEquals(AExpected, ReadFile(FTarget));
end;

procedure TDownloadTestCase.CheckNoLeftovers(AFileCount: Integer);
var
  Found: TSearchRec;
  Count: Integer;
begin
  Count := 0;
  if FindFirst(FFolder + PathDelim + '*', faAnyFile, Found) = 0 then
  repeat
    if (Found.Attr and faDirectory) = 0 then
      Inc(Count);
  until FindNext(Found) <> 0;
  FindClose(Found);
  AssertEquals('arquivos na pasta', AFileCount, Count);
end;

{ TTestDownloader }

procedure TTestDownloader.SetUp;
begin
  inherited SetUp;
  FDownloader := TUpdateDownloader.Create;
  FDownloader.OnProgress := @Progress;
  FLastPos := -1;
  FLastLength := -1;
end;

procedure TTestDownloader.TearDown;
begin
  FreeAndNil(FDownloader);
  inherited TearDown;
end;

procedure TTestDownloader.Progress(Sender: TObject; const ContentLength, CurrentPos: Int64);
begin
  FLastLength := ContentLength;
  FLastPos := CurrentPos;
end;

procedure TTestDownloader.CheckFails(const APath: string; AStrict: Boolean);
var
  Failed: Boolean;
begin
  WriteTarget('anterior');
  Failed := False;
  try
    FDownloader.GetToFile(FServer.URL(APath), FTarget, AStrict);
  except
    on E: Exception do
      Failed := True;
  end;
  AssertTrue(APath + ' deveria falhar', Failed);
  CheckTarget('anterior');
  CheckNoLeftovers(1);
end;

procedure TTestDownloader.DownloadsFile;
begin
  FDownloader.GetToFile(FServer.URL('ok'), FTarget, True);
  CheckTarget(FileContent);
  CheckNoLeftovers(1);
  AssertEquals(Length(FileContent), FLastPos);
  AssertEquals(Length(FileContent), FLastLength);
end;

procedure TTestDownloader.ReplacesExistingFile;
begin
  WriteTarget('um arquivo anterior, maior que o novo conteudo baixado');
  FDownloader.GetToFile(FServer.URL('ok'), FTarget, True);
  CheckTarget(FileContent);
end;

procedure TTestDownloader.FollowsRedirect;
begin
  FDownloader.GetToFile(FServer.URL('redirect'), FTarget, True);
  CheckTarget(FileContent);
end;

procedure TTestDownloader.DecodesChunked;
begin
  FDownloader.GetToFile(FServer.URL('chunked'), FTarget, True);
  CheckTarget(FileContent);
  AssertEquals(Length(FileContent), FLastPos);
  AssertEquals(0, FLastLength);
end;

procedure TTestDownloader.TruncatedFails;
begin
  CheckFails('truncated');
  CheckFails('truncated', False);
end;

procedure TTestDownloader.ChunkedTruncatedFails;
begin
  CheckFails('chunkedcut');
  CheckFails('chunkedcut', False);
end;

procedure TTestDownloader.ChunkedMalformedFails;
begin
  CheckFails('chunkedbad');
end;

procedure TTestDownloader.StalledServerTimesOut;
var
  Start: QWord;
begin
  FDownloader.ReadTimeout := 1000;
  Start := GetTickCount64;
  CheckFails('stall');
  CheckFails('hang');
  AssertTrue('cedo demais', GetTickCount64 - Start >= 1900);
  AssertTrue('tarde demais', GetTickCount64 - Start < 4000);
end;

procedure TTestDownloader.HttpErrorFails;
begin
  CheckFails('404');
end;

procedure TTestDownloader.NoResponseFails;
begin
  CheckFails('noresponse');
  CheckFails('noresponse', False);
end;

procedure TTestDownloader.EmptyFailsOnlyInStrictMode;
begin
  CheckFails('empty');
  FDownloader.GetToFile(FServer.URL('empty'), FTarget, False);
  CheckTarget('');
end;

procedure TTestDownloader.UnknownSizeFailsOnlyInStrictMode;
begin
  CheckFails('nolength');
  FDownloader.GetToFile(FServer.URL('nolength'), FTarget, False);
  CheckTarget(FileContent);
end;

procedure TTestDownloader.TargetInUseIsPreserved;
var
  Lock: TFileStream;
  Failed: Boolean;
begin
  {$IFNDEF WINDOWS}
  Ignore('Somente o Windows impede a troca de um arquivo aberto');
  {$ENDIF}
  WriteTarget('anterior');
  Failed := False;
  Lock := TFileStream.Create(FTarget, fmOpenRead or fmShareDenyWrite);
  try
    try
      FDownloader.GetToFile(FServer.URL('ok'), FTarget, True);
    except
      on E: Exception do
        Failed := True;
    end;
  finally
    Lock.Free;
  end;
  AssertTrue(Failed);
  CheckTarget('anterior');
  CheckNoLeftovers(1);
end;

procedure TTestDownloader.MissingFolderFails;
begin
  try
    FDownloader.GetToFile(FServer.URL('ok'), FFolder + '/nao/existe/a.bin', True);
  except
    on E: EFCreateError do
      Exit;
  end;
  Fail('Deveria gerar EFCreateError');
end;

procedure TTestDownloader.SizeLimitIsEnforced;
begin
  FDownloader.MaxSize := Length(FileContent) - 1;
  CheckFails('ok');       // tamanho informado
  CheckFails('chunked');  // tamanho descoberto durante a transferência
  CheckFails('nolength', False);
  FDownloader.MaxSize := Length(FileContent);
  FDownloader.GetToFile(FServer.URL('ok'), FTarget, True);
  CheckTarget(FileContent);
  FDownloader.MaxSize := 0;
  FDownloader.GetToFile(FServer.URL('chunked'), FTarget, True);
  CheckTarget(FileContent);
end;

procedure TTestDownloader.CheckURLFails(const AURL: string);
var
  Failed: Boolean;
begin
  WriteTarget('anterior');
  Failed := False;
  try
    FDownloader.GetToFile(AURL, FTarget, True);
  except
    on E: Exception do
      Failed := True;
  end;
  AssertTrue(AURL + ' deveria falhar', Failed);
  CheckTarget('anterior');
  CheckNoLeftovers(1);
end;

procedure TTestDownloader.InvalidUrlFails;
begin
  CheckURLFails('');
  CheckURLFails('sem-esquema');
  CheckURLFails('http://');
  CheckURLFails('ftp://127.0.0.1/a');
  CheckURLFails('file:///C:/Windows/win.ini');
end;

procedure TTestDownloader.UnreachableServerFails;
begin
  CheckURLFails('http://127.0.0.1:1/a');
end;

{ TTestManagerDownload }

procedure TTestManagerDownload.SetUp;
begin
  inherited SetUp;
  FFinished := 0;
  FErrors := 0;
  FVerifyErrors := 0;
  FReadInEvent := '';
  FErrorText := '';
  FManager := TLazUpdateManager.Create(nil);
  FManager.CurrentVersion := '1.0.0.0';
  FManager.DownloadFileName := FTarget;
  FManager.ChangeLogFileName := FTarget;
  FManager.OnDownloadFinished := @DownloadFinished;
  FManager.OnDownloadError := @DownloadError;
  FManager.OnVerifyVersionError := @VerifyError;
end;

procedure TTestManagerDownload.TearDown;
begin
  FreeAndNil(FManager);
  inherited TearDown;
end;

procedure TTestManagerDownload.DownloadFinished(Sender: TObject; const FilePath: string);
begin
  Inc(FFinished);
  FReadInEvent := ReadFile(FilePath);
end;

procedure TTestManagerDownload.DownloadError(Sender: TObject; const ErrorMessage: string);
begin
  Inc(FErrors);
  FErrorText := ErrorMessage;
end;

procedure TTestManagerDownload.VerifyError(Sender: TObject; const ErrorMessage: string);
begin
  Inc(FVerifyErrors);
  FErrorText := ErrorMessage;
end;

procedure TTestManagerDownload.CheckDownloadFails(const APath: string);
begin
  FFinished := 0;
  FErrors := 0;
  WriteTarget('anterior');
  FManager.LatestFileURL := FServer.URL(APath);
  FManager.DownloadNewVersion;
  AssertEquals(APath + ' OnDownloadFinished', 0, FFinished);
  AssertEquals(APath + ' OnDownloadError', 1, FErrors);
  AssertTrue(APath + ' LastError', FManager.LastError <> '');
  AssertEquals(FManager.LastError, FErrorText);
  CheckTarget('anterior');
end;

procedure TTestManagerDownload.FileIsUsableInFinishedEvent;
begin
  FManager.LatestFileURL := FServer.URL('ok');
  FManager.DownloadNewVersion;
  AssertEquals(1, FFinished);
  AssertEquals(0, FErrors);
  AssertEquals(FileContent, FReadInEvent);
  AssertEquals('', FManager.LastError);
end;

procedure TTestManagerDownload.FailuresCallErrorEvent;
begin
  FManager.ReadTimeout := 500;
  CheckDownloadFails('truncated');
  CheckDownloadFails('chunkedcut');
  CheckDownloadFails('404');
  CheckDownloadFails('empty');
  CheckDownloadFails('stall');
end;

procedure TTestManagerDownload.MissingFolderCallsErrorEvent;
begin
  FManager.LatestFileURL := FServer.URL('ok');
  FManager.DownloadFileName := FFolder + '/nao/existe/a.bin';
  FManager.DownloadNewVersion;
  AssertEquals(0, FFinished);
  AssertEquals(1, FErrors);
end;

procedure TTestManagerDownload.ErrorIsClearedOnSuccess;
begin
  CheckDownloadFails('404');
  FManager.LatestFileURL := FServer.URL('ok');
  FManager.DownloadNewVersion;
  AssertEquals('', FManager.LastError);
end;

procedure TTestManagerDownload.VersionUsesFirstLineAndNoFile;
begin
  FManager.VersionFileURL := FServer.URL('lines');
  AssertTrue(FManager.CheckForUpdates);
  AssertEquals('9.9.9', FManager.LatestVersion);
  AssertEquals(0, FVerifyErrors);
  CheckNoLeftovers(0);
end;

procedure TTestManagerDownload.VerifyFailureIsReported;
begin
  FManager.VersionFileURL := FServer.URL('404');
  AssertFalse(FManager.CheckForUpdates);
  AssertEquals(1, FVerifyErrors);
  AssertEquals(FManager.LastError, FErrorText);
  AssertTrue(FManager.LastError <> '');
end;

procedure TTestManagerDownload.InvalidVersionIsReportedOnce;
begin
  FManager.VersionFileURL := FServer.URL('ok');
  AssertFalse(FManager.CheckForUpdates);
  AssertEquals(1, FVerifyErrors);
  FManager.VersionFileURL := FServer.URL('empty');
  AssertFalse(FManager.CheckForUpdates);
  AssertEquals(2, FVerifyErrors);
end;

procedure TTestManagerDownload.SameVersionIsNotAnError;
begin
  FManager.VersionFileURL := FServer.URL('version');
  AssertFalse(FManager.CheckForUpdates);
  AssertEquals(0, FVerifyErrors);
  AssertEquals('', FManager.LastError);
end;

procedure TTestManagerDownload.ChangeLogDetectsTruncation;
begin
  FManager.ChangeLogURL := FServer.URL('ok');
  AssertTrue(FManager.GetChangeLogFile);
  CheckTarget(FileContent);
  FManager.ChangeLogURL := FServer.URL('truncated');
  AssertFalse(FManager.GetChangeLogFile);
  AssertTrue(FManager.LastError <> '');
  CheckTarget(FileContent);
end;

initialization
  RegisterTests([TTestDownloader, TTestManagerDownload]);
end.
