{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit LazUpdate.Job;

{$mode objfpc}{$H+}

{ Operações de atualização, sem interface. Uma TUpdateJob guarda uma cópia das
  configurações e pode ser executada em qualquer thread. }

interface

uses
  Classes, SysUtils, LazUpdate.Download, LazUpdate.Manifest;

type
  TUpdateJobKind = (
    jkLatestVersion, // apenas lê a versão publicada
    jkCheck,         // lê e compara com a versão atual
    jkDownload,
    jkChangeLog,
    jkApply);        // aplica o pacote já baixado

  TUpdateJobSettings = record
    CurrentVersion: string;
    ManifestURL, PublicKey, ApplicationName: string;
    VersionFileURL, LatestFileURL, ChangeLogURL: string;
    TargetFileName: string;
    InstallFolder, ExecutableName: string;
    ReadTimeout: Integer;
    MaxSize: Int64;
  end;

  { TUpdateJob }

  TUpdateJob = class
  private
    FKind: TUpdateJobKind;
    FSettings: TUpdateJobSettings;
    FDownloader: TUpdateDownloader;
    FOnProgress: TDownloadProgressEvent;
    FManifest: TUpdateManifest;
    FManifestLoaded: Boolean;
    FLatestVersion: string;
    FUpdateAvailable: Boolean;
    FCancelled: Boolean;
    FErrorMessage: string;
    function DownloadText(const AURL: string; AMaxSize: Int64): RawByteString;
    function DownloadFirstLine(const AURL: string): string;
    procedure CheckSource;
    procedure LoadManifest;
    procedure ReadLatestVersion;
    procedure CompareVersions;
    procedure FileProgress(Sender: TObject; const ContentLength, CurrentPos: Int64);
    procedure DownloadFile(const AURL: string; AStrict: Boolean; const ASHA256: string);
    procedure DownloadPackage;
    procedure DownloadChangeLog;
    procedure ApplyPackage;
    procedure SetOnWait(AValue: TThreadMethod);
  public
    constructor Create(AKind: TUpdateJobKind; const ASettings: TUpdateJobSettings);
    destructor Destroy; override;
    { Reaproveita um manifesto já validado com as mesmas configurações. }
    procedure UseManifest(const AManifest: TUpdateManifest);
    { Não gera exceção: o resultado fica em Cancelled e ErrorMessage. }
    procedure Execute;
    { Pode ser chamado de outra thread. }
    procedure Cancel;

    property Kind: TUpdateJobKind read FKind;
    property Settings: TUpdateJobSettings read FSettings;
    property Manifest: TUpdateManifest read FManifest;
    property ManifestLoaded: Boolean read FManifestLoaded;
    property LatestVersion: string read FLatestVersion;
    property UpdateAvailable: Boolean read FUpdateAvailable;
    property Cancelled: Boolean read FCancelled;
    { Vazio quando a operação terminou com sucesso ou foi cancelada. }
    property ErrorMessage: string read FErrorMessage;
    { Chamados na thread que executa a operação. }
    property OnProgress: TDownloadProgressEvent write FOnProgress;
    property OnWait: TThreadMethod write SetOnWait;
  end;

  TUpdateWorker = class;
  TWorkerProgressEvent = procedure(const ASize, APosition: Int64) of object;

  { Executa uma TUpdateJob em segundo plano e avisa a thread principal.

    Deve ser liberado na thread principal, inclusive dentro de OnFinished. }

  TUpdateWorker = class(TThread)
  private
    FJob: TUpdateJob;
    FOnProgress: TWorkerProgressEvent;
    FOnFinished: TThreadMethod;
    FLock: TRTLCriticalSection;
    FSize, FPosition: Int64;
    FProgressQueued: Boolean;
    procedure JobProgress(Sender: TObject; const ContentLength, CurrentPos: Int64);
    procedure NotifyProgress;
    procedure NotifyFinished;
  protected
    procedure Execute; override;
  public
    { Assume a posse de AJob. }
    constructor Create(AJob: TUpdateJob; AOnProgress: TWorkerProgressEvent;
      AOnFinished: TThreadMethod);
    { Cancela, espera a thread terminar e descarta os avisos pendentes. }
    destructor Destroy; override;
    property Job: TUpdateJob read FJob;
  end;

implementation

uses
  LazUpdate.Version, LazUpdate.Crypto, LazUpdate.Installer;

resourcestring
  SKeyNeedsManifest = 'PublicKey e ApplicationName exigem ManifestURL.';
  SManifestNeedsHttps = 'Sem PublicKey, ManifestURL precisa usar https://.';
  SBadSignature = 'A assinatura do manifesto é inválida.';
  SOtherApplication = 'O manifesto pertence a outra aplicação.';
  SApplyNeedsManifest = 'Só um pacote conferido pelo manifesto pode ser aplicado.';
  SInvalidVersion = 'Versão inválida: "%s"';

{ TUpdateJob }

constructor TUpdateJob.Create(AKind: TUpdateJobKind; const ASettings: TUpdateJobSettings);
begin
  inherited Create;
  FKind := AKind;
  FSettings := ASettings;
  FDownloader := TUpdateDownloader.Create;
  FDownloader.ReadTimeout := ASettings.ReadTimeout;
end;

destructor TUpdateJob.Destroy;
begin
  FDownloader.Free;
  inherited Destroy;
end;

{ Repassa o progresso do arquivo, mas não o do manifesto e da assinatura. }
procedure TUpdateJob.FileProgress(Sender: TObject; const ContentLength, CurrentPos: Int64);
begin
  if Assigned(FOnProgress) then
    FOnProgress(Self, ContentLength, CurrentPos);
end;

procedure TUpdateJob.DownloadFile(const AURL: string; AStrict: Boolean; const ASHA256: string);
begin
  FDownloader.MaxSize := FSettings.MaxSize;
  FDownloader.OnProgress := @FileProgress;
  FDownloader.GetToFile(AURL, FSettings.TargetFileName, AStrict, ASHA256);
end;

procedure TUpdateJob.SetOnWait(AValue: TThreadMethod);
begin
  FDownloader.OnWait := AValue;
end;

procedure TUpdateJob.UseManifest(const AManifest: TUpdateManifest);
begin
  FManifest := AManifest;
  FManifestLoaded := True;
end;

procedure TUpdateJob.Cancel;
begin
  FDownloader.Cancel;
end;

procedure TUpdateJob.Execute;
begin
  try
    case FKind of
      jkLatestVersion: ReadLatestVersion;
      jkCheck:
        begin
          ReadLatestVersion;
          CompareVersions;
        end;
      jkDownload: DownloadPackage;
      jkChangeLog: DownloadChangeLog;
      jkApply: ApplyPackage;
    end;
  except
    on E: Exception do
    begin
      // Depois de Cancel, qualquer falha de rede é consequência do cancelamento.
      // A troca de arquivos não é cancelável, e a falha dela deve ser informada
      FCancelled := (E is EUpdateCancelled) or
        (FDownloader.Cancelled and (FKind <> jkApply));
      if FCancelled then
        Exit;
      FErrorMessage := E.Message;
      if FErrorMessage = '' then
        FErrorMessage := E.ClassName;
    end;
  end;
end;

function TUpdateJob.DownloadText(const AURL: string; AMaxSize: Int64): RawByteString;
var
  Content: TMemoryStream;
begin
  Result := '';
  Content := TMemoryStream.Create;
  try
    FDownloader.MaxSize := AMaxSize;
    FDownloader.Get(AURL, Content, False);
    SetString(Result, PAnsiChar(Content.Memory), Content.Size);
  finally
    Content.Free;
  end;
end;

function TUpdateJob.DownloadFirstLine(const AURL: string): string;
const
  MaxVersionFileSize = 65536;
var
  LineEnd: Integer;
begin
  Result := DownloadText(AURL, MaxVersionFileSize);
  LineEnd := 1;
  while (LineEnd <= Length(Result)) and not (Result[LineEnd] in [#10, #13]) do
    Inc(LineEnd);
  SetLength(Result, LineEnd - 1);
end;

{ Impede que uma proteção configurada seja ignorada em silêncio. }
procedure TUpdateJob.CheckSource;
begin
  if (FSettings.ManifestURL = '') and
    ((FSettings.PublicKey <> '') or (FSettings.ApplicationName <> '')) then
    raise EUpdateManifest.Create(SKeyNeedsManifest);
end;

{ Só preenche FManifest depois de todas as validações. }
procedure TUpdateJob.LoadManifest;
const
  MaxSignatureSize = 1024;
var
  Content: RawByteString;
  NewManifest: TUpdateManifest;
begin
  if (FSettings.PublicKey = '') and not IsTrustedManifestURL(FSettings.ManifestURL) then
    raise EUpdateManifest.Create(SManifestNeedsHttps);

  Content := DownloadText(FSettings.ManifestURL, MaxManifestSize);
  if FSettings.PublicKey <> '' then
    if not VerifySignature(Content, DownloadText(SignatureURL(FSettings.ManifestURL),
      MaxSignatureSize), FSettings.PublicKey) then
      raise EUpdateManifest.Create(SBadSignature);

  NewManifest := ParseManifest(Content);
  if (FSettings.ApplicationName <> '') and
    (NewManifest.Application <> FSettings.ApplicationName) then
    raise EUpdateManifest.Create(SOtherApplication);
  UseManifest(NewManifest);
end;

procedure TUpdateJob.ReadLatestVersion;
begin
  CheckSource;
  if FSettings.ManifestURL <> '' then
  begin
    LoadManifest;
    FLatestVersion := FManifest.Version;
  end
  else
    FLatestVersion := DownloadFirstLine(FSettings.VersionFileURL);
end;

procedure TUpdateJob.CompareVersions;

  function Parse(const AText: string): TVersionNumber;
  const
    MaxShown = 60;
  begin
    if not TryParseVersion(AText, Result) then
      raise Exception.CreateFmt(SInvalidVersion, [Copy(AText, 1, MaxShown)]);
  end;

begin
  FUpdateAvailable := CompareVersionNumbers(Parse(FLatestVersion),
    Parse(FSettings.CurrentVersion)) > 0;
end;

procedure TUpdateJob.DownloadPackage;
begin
  CheckSource;
  if FSettings.ManifestURL = '' then
  begin
    DownloadFile(FSettings.LatestFileURL, True, '');
    Exit;
  end;

  if not FManifestLoaded then
    LoadManifest;
  DownloadFile(FManifest.DownloadURL, True, FManifest.SHA256);
end;

procedure TUpdateJob.DownloadChangeLog;
begin
  DownloadFile(FSettings.ChangeLogURL, False, '');
end;

procedure TUpdateJob.ApplyPackage;
var
  Installer: TUpdateInstaller;
begin
  if not FManifestLoaded then
    raise EUpdateManifest.Create(SApplyNeedsManifest);
  Installer := TUpdateInstaller.Create(FSettings.InstallFolder, FSettings.ExecutableName);
  try
    Installer.MaxSize := FSettings.MaxSize;
    Installer.OnWait := @FDownloader.CheckCancelled;
    Installer.Apply(FSettings.TargetFileName, FManifest.SHA256, FManifest.Version);
  finally
    Installer.Free;
  end;
end;

{ TUpdateWorker }

constructor TUpdateWorker.Create(AJob: TUpdateJob; AOnProgress: TWorkerProgressEvent;
  AOnFinished: TThreadMethod);
begin
  InitCriticalSection(FLock);
  FJob := AJob;
  FJob.OnProgress := @JobProgress;
  FOnProgress := AOnProgress;
  FOnFinished := AOnFinished;
  inherited Create(False);
end;

destructor TUpdateWorker.Destroy;
begin
  // WaitFor executa avisos pendentes: sem os eventos, eles não têm efeito
  FOnProgress := nil;
  FOnFinished := nil;
  FJob.Cancel;
  WaitFor;
  RemoveQueuedEvents(Self);
  inherited Destroy;
  FJob.Free;
  DoneCriticalSection(FLock);
end;

procedure TUpdateWorker.Execute;
begin
  FJob.Execute;
  Queue(@NotifyFinished);
end;

procedure TUpdateWorker.JobProgress(Sender: TObject; const ContentLength, CurrentPos: Int64);
var
  MustQueue: Boolean;
begin
  // No máximo um aviso na fila, para não sobrecarregar a interface
  EnterCriticalSection(FLock);
  FSize := ContentLength;
  FPosition := CurrentPos;
  MustQueue := not FProgressQueued;
  FProgressQueued := True;
  LeaveCriticalSection(FLock);
  if MustQueue then
    Queue(@NotifyProgress);
end;

procedure TUpdateWorker.NotifyProgress;
var
  Size, Position: Int64;
begin
  EnterCriticalSection(FLock);
  Size := FSize;
  Position := FPosition;
  FProgressQueued := False;
  LeaveCriticalSection(FLock);
  if Assigned(FOnProgress) then
    FOnProgress(Size, Position);
end;

procedure TUpdateWorker.NotifyFinished;
begin
  if Assigned(FOnFinished) then
    FOnFinished(); // pode liberar Self
end;

end.
