{ LazUpdateManager
  Copyright (C) 2025-2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit LazUpdateManager;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LCLType, Dialogs, uformupdate, Forms,
  LazUpdate.Download, LazUpdate.Manifest, LazUpdate.Job, LazUpdate.Installer;

const
  { Versão do componente. Deve ser igual à do pacote, lazautoupdate.lpk. }
  LazUpdateManagerVersion = '1.0.0';

type
  TDownloadFinishedEvent = procedure(Sender: TObject; const FilePath: string) of object;
  TDownloadErrorEvent = procedure(Sender: TObject; const ErrorMessage: string) of object;

  { TLazUpdateManager

    Os eventos sempre são chamados na thread principal. O componente não deve
    ser liberado dentro dos próprios eventos. }

  TLazUpdateManager = class(TComponent)
  private
    FVersionFileUrl: string;
    FLatestFileUrl: string;
    FChangelogUrl: string;
    FChangeLogFileName: string;
    FDownloadFileName: string;
    FManifestURL: string;
    FPublicKey: string;
    FApplicationName: string;
    FReadTimeout: Integer;
    FMaxDownloadSizeMB: Integer;
    FSilent: Boolean;
    FShowProgressForm: Boolean;
    FMessageEndDownload: string;
    FShowMessageEndDownload: Boolean;
    FMessageErrorDownload: string;
    FShowMessageErrorDownload: Boolean;
    FMessageVerifyVersionError: string;
    FShowMessageVerifyVersionError: Boolean;
    FMessageGetChangeLogError: string;
    FShowMessageGetChangeLogError: Boolean;
    FOnDownloadFinished: TDownloadFinishedEvent;
    FOnDownloadError: TDownloadErrorEvent;
    FOnVerifyVersionError: TDownloadErrorEvent;
    FOnUpdateAvailable: TNotifyEvent;
    FOnUpdateNotAvailable: TNotifyEvent;
    FOnDownloadStarted: TNotifyEvent;
    FOnProgress: TDownloadProgressEvent;
    FOnCancelled: TNotifyEvent;
    FOnUpdateApplied: TNotifyEvent;
    FOnApplyError: TDownloadErrorEvent;
    FInstallFolder: string;

    FCurrentVersion: string;
    FCurrentVersionAssigned: Boolean;
    FLatestVersion: string;
    FFileLength: string;
    FLastError: string;
    FManifest: TUpdateManifest;
    FManifestLoaded: Boolean;

    FProgressForm: TfrmUpdates;
    FWorker: TUpdateWorker;     // operação assíncrona em andamento
    FSyncJob: TUpdateJob;       // operação síncrona em andamento
    FDestroyedFlag: PBoolean;   // avisa a operação síncrona da destruição

    procedure SetCurrentVersion(const AValue: string);
    procedure SetManifestURL(const AValue: string);
    procedure SetPublicKey(const AValue: string);
    procedure SetApplicationName(const AValue: string);
    procedure ClearManifest;
    function ChangeLogSource: string;
    function InstallPath: string;
    function CreateInstaller: TUpdateInstaller;
    function CreateJob(AKind: TUpdateJobKind): TUpdateJob;
    function Prepare(AKind: TUpdateJobKind): Boolean;
    function RunSync(AJob: TUpdateJob): Boolean;
    function StartAsync(AKind: TUpdateJobKind): Boolean;
    procedure DownloadStarted;
    procedure SyncWait;
    procedure SyncProgress(Sender: TObject; const ContentLength, CurrentPos: Int64);
    procedure WorkerFinished;
    procedure ShowProgress(const ASize, APosition: Int64);
    procedure ProgressFormCancel(Sender: TObject);
    procedure ApplyManifest(AJob: TUpdateJob);
    procedure CompleteJob(AJob: TUpdateJob);
    procedure ReportError(AKind: TUpdateJobKind; AForceMessage: Boolean);
    procedure ShowText(const AText: string; AType: TMsgDlgType);
  public
    constructor Create(AOwner: TComponent); override;
    { Cancela a operação em andamento, sem chamar mais nenhum evento. }
    destructor Destroy; override;

    { Vazio quando o executável não tem informação de versão. }
    function GetExeVersion: string;
    function GetCurrentVersion: string;

    { Operações síncronas: só retornam no final. }
    function GetLatestVersion: string;
    function CheckForUpdates: Boolean;
    procedure DownloadNewVersion;
    function GetChangeLogFile: Boolean;

    { Operações em segundo plano: o resultado chega pelos eventos. Devolvem
      False, com o motivo em LastError, se não puderem começar. }
    function CheckForUpdatesAsync: Boolean;
    function DownloadNewVersionAsync: Boolean;

    { Troca os arquivos da aplicação pelos do pacote ZIP baixado, com backup.
      Exige ManifestURL. A nova versão só passa a valer depois de reiniciar. }
    function ApplyUpdate: Boolean;
    function ApplyUpdateAsync: Boolean;
    { Inicia a versão instalada. Se devolver True, a aplicação deve se encerrar.
      Com AWait, em milissegundos, espera a nova versão chamar ConfirmUpdate; se
      ela terminar antes disso, restaura a anterior e devolve False. }
    function RestartApplication(AWait: Integer = 0): Boolean;
    { Deve ser chamado no início de toda execução. Restaura a versão anterior se
      a atualização foi interrompida ou se a nova versão não confirmou. }
    function CheckLastUpdate: TUpdateOutcome;
    { Informa que a nova versão funciona. Sem isto, ela é desfeita na próxima
      execução. Devolve False se não havia nada a confirmar. }
    function ConfirmUpdate: Boolean;
    { Restaura a versão anterior, enquanto a nova não foi confirmada. }
    function RollbackUpdate: Boolean;

    { Interrompe a operação em andamento, que termina com OnCancelled, a menos
      que já tenha sido concluída. }
    procedure Cancel;
    { Só uma operação é executada por vez. }
    function Busy: Boolean;

    { Versão instalada. Sem valor atribuído, é lida do executável. }
    property CurrentVersion: string read FCurrentVersion write SetCurrentVersion;
    property LatestVersion: string read FLatestVersion;
    { Tamanho do pacote em download, como texto. }
    property FileLength: string read FFileLength;
    { Erro da última operação; vazio quando ela terminou sem falhas. }
    property LastError: string read FLastError;
    { Manifesto aceito na última verificação. Só vale com ManifestLoaded. }
    property Manifest: TUpdateManifest read FManifest;
    property ManifestLoaded: Boolean read FManifestLoaded;
  published
    { Endereço do manifesto JSON. Quando definido, substitui VersionFileURL e
      LatestFileURL, e o arquivo baixado é conferido por SHA-256. }
    property ManifestURL: string read FManifestURL write SetManifestURL;
    { Opcional. Quando definida, só aceita manifestos com assinatura válida. }
    property PublicKey: string read FPublicKey write SetPublicKey;
    { Opcional. Quando definido, deve ser igual ao "application" do manifesto. }
    property ApplicationName: string read FApplicationName write SetApplicationName;
    property VersionFileURL: string read FVersionFileUrl write FVersionFileUrl;
    property LatestFileURL: string read FLatestFileUrl write FLatestFileUrl;
    property ChangeLogURL: string read FChangelogUrl write FChangelogUrl;
    property DownloadFileName: string read FDownloadFileName write FDownloadFileName;
    property ChangeLogFileName: string read FChangeLogFileName write FChangeLogFileName;
    property MessageEndDownload: string read FMessageEndDownload write FMessageEndDownload;
    property ShowMessageEndDownload: boolean read FShowMessageEndDownload write FShowMessageEndDownload;
    property MessageErrorDownload: string read FMessageErrorDownload write FMessageErrorDownload;
    property ShowMessageErrorDownload: boolean read FShowMessageErrorDownload write FShowMessageErrorDownload;
    property MessageVerifyVersionError: string read FMessageVerifyVersionError write FMessageVerifyVersionError;
    property ShowMessageVerifyVersionError: boolean read FShowMessageVerifyVersionError write FShowMessageVerifyVersionError;
    property MessageGetChangeLogError: string read FMessageGetChangeLogError write FMessageGetChangeLogError;
    property ShowMessageGetChangeLogError: boolean read FShowMessageGetChangeLogError write FShowMessageGetChangeLogError;
    property OnDownloadFinished: TDownloadFinishedEvent read FOnDownloadFinished write FOnDownloadFinished;
    property OnDownloadError: TDownloadErrorEvent read FOnDownloadError write FOnDownloadError;
    property OnVerifyVersionError: TDownloadErrorEvent read FOnVerifyVersionError write FOnVerifyVersionError;
    { Tempo máximo, em milissegundos, sem receber dados. Zero: sem limite. }
    property ReadTimeout: Integer read FReadTimeout write FReadTimeout default DefaultReadTimeout;
    { Tamanho máximo aceito, em MB. Zero: sem limite. }
    property MaxDownloadSizeMB: Integer read FMaxDownloadSizeMB write FMaxDownloadSizeMB default DefaultMaxSizeMB;
    { Pasta atualizada por ApplyUpdate. Vazio: a pasta do executável. }
    property InstallFolder: string read FInstallFolder write FInstallFolder;
    { Não mostra nenhuma mensagem nem o formulário de progresso. }
    property Silent: Boolean read FSilent write FSilent default False;
    property ShowProgressForm: Boolean read FShowProgressForm write FShowProgressForm default True;
    property OnUpdateAvailable: TNotifyEvent read FOnUpdateAvailable write FOnUpdateAvailable;
    property OnUpdateNotAvailable: TNotifyEvent read FOnUpdateNotAvailable write FOnUpdateNotAvailable;
    property OnDownloadStarted: TNotifyEvent read FOnDownloadStarted write FOnDownloadStarted;
    { ContentLength é zero quando o servidor não informa o tamanho. }
    property OnProgress: TDownloadProgressEvent read FOnProgress write FOnProgress;
    property OnCancelled: TNotifyEvent read FOnCancelled write FOnCancelled;
    property OnUpdateApplied: TNotifyEvent read FOnUpdateApplied write FOnUpdateApplied;
    property OnApplyError: TDownloadErrorEvent read FOnApplyError write FOnApplyError;
  end;

procedure Register;

implementation

uses
  LResources, LazUpdate.Version;

resourcestring
  SDialogTitle = 'Atualização';
  SBusy = 'Já existe uma operação em andamento.';
  SNoVersionSource = 'Defina a URL do manifesto ou do arquivo de versão.';
  SNoDownloadSource = 'Defina a URL de download e o nome do arquivo de atualização.';
  SNoPackage = 'Verifique e baixe a atualização, com ManifestURL, antes de aplicá-la.';
  SRequested = 'Restauração pedida pela aplicação.';
  SNoChangeLogSource = 'Defina a URL de download e o nome do arquivo de changelog.';

procedure Register;
begin
  RegisterComponents('LazUpdateManager', [TLazUpdateManager]);
end;

{ TLazUpdateManager }

constructor TLazUpdateManager.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FReadTimeout := DefaultReadTimeout;
  FMaxDownloadSizeMB := DefaultMaxSizeMB;
  FShowProgressForm := True;
end;

destructor TLazUpdateManager.Destroy;
begin
  if Assigned(FSyncJob) then
  begin
    // Destruído durante DownloadNewVersion, que ainda está na pilha
    FSyncJob.OnProgress := nil;
    FSyncJob.OnWait := nil;
    FSyncJob.Cancel;
    FDestroyedFlag^ := True;
  end;
  FreeAndNil(FWorker);
  FreeAndNil(FProgressForm);
  inherited Destroy;
end;

procedure TLazUpdateManager.SetCurrentVersion(const AValue: string);
begin
  FCurrentVersion := AValue;
  FCurrentVersionAssigned := AValue <> '';
end;

procedure TLazUpdateManager.SetManifestURL(const AValue: string);
begin
  FManifestURL := AValue;
  ClearManifest;
end;

procedure TLazUpdateManager.SetPublicKey(const AValue: string);
begin
  FPublicKey := AValue;
  ClearManifest;
end;

procedure TLazUpdateManager.SetApplicationName(const AValue: string);
begin
  FApplicationName := AValue;
  ClearManifest;
end;

procedure TLazUpdateManager.ClearManifest;
begin
  FManifest := Default(TUpdateManifest);
  FManifestLoaded := False;
end;

function TLazUpdateManager.GetExeVersion: string;
begin
  if not TryGetFileVersion(ExecutableFileName, Result) then
    Result := '';
end;

function TLazUpdateManager.GetCurrentVersion: string;
begin
  Result := GetExeVersion;
end;

function TLazUpdateManager.Busy: Boolean;
begin
  Result := Assigned(FWorker) or Assigned(FSyncJob);
end;

procedure TLazUpdateManager.Cancel;
begin
  if Assigned(FWorker) then
    FWorker.Job.Cancel
  else if Assigned(FSyncJob) then
    FSyncJob.Cancel;
end;

function TLazUpdateManager.ChangeLogSource: string;
begin
  Result := FChangelogUrl;
  if Result = '' then
    Result := FManifest.ChangeLogURL;
end;

{ Preparação }

function TLazUpdateManager.InstallPath: string;
begin
  Result := FInstallFolder;
  if Result = '' then
    Result := ExtractFilePath(string(ExecutableFileName));
end;

function TLazUpdateManager.Prepare(AKind: TUpdateJobKind): Boolean;
begin
  Result := False;
  if Busy then
  begin
    FLastError := SBusy;
    Exit;
  end;

  FLastError := '';
  case AKind of
    jkLatestVersion, jkCheck:
      if (FVersionFileUrl = '') and (FManifestURL = '') then
        FLastError := SNoVersionSource;
    jkDownload:
      if ((FLatestFileUrl = '') and (FManifestURL = '')) or (FDownloadFileName = '') then
        FLastError := SNoDownloadSource;
    jkChangeLog:
      if (ChangeLogSource = '') or (FChangeLogFileName = '') then
        FLastError := SNoChangeLogSource;
    jkApply:
      if (FManifestURL = '') or not FManifestLoaded or not FileExists(FDownloadFileName) then
        FLastError := SNoPackage;
  end;
  Result := FLastError = '';
  if not Result then
    ReportError(AKind, True);
end;

function TLazUpdateManager.CreateJob(AKind: TUpdateJobKind): TUpdateJob;
var
  Settings: TUpdateJobSettings;
begin
  if (AKind = jkCheck) and not FCurrentVersionAssigned then
    FCurrentVersion := GetExeVersion;

  Settings := Default(TUpdateJobSettings);
  Settings.CurrentVersion := FCurrentVersion;
  Settings.ManifestURL := FManifestURL;
  Settings.PublicKey := FPublicKey;
  Settings.ApplicationName := FApplicationName;
  Settings.VersionFileURL := FVersionFileUrl;
  Settings.LatestFileURL := FLatestFileUrl;
  Settings.ChangeLogURL := ChangeLogSource;
  if AKind = jkChangeLog then
    Settings.TargetFileName := FChangeLogFileName
  else
    Settings.TargetFileName := FDownloadFileName;
  Settings.InstallFolder := InstallPath;
  Settings.ExecutableName := ExtractFileName(string(ExecutableFileName));
  Settings.ReadTimeout := FReadTimeout;
  Settings.MaxSize := Int64(FMaxDownloadSizeMB) * BytesPerMB;

  Result := TUpdateJob.Create(AKind, Settings);
  if FManifestLoaded and (AKind in [jkDownload, jkApply]) then
    Result.UseManifest(FManifest);
end;

{ Execução }

{ Devolve False se o componente foi destruído durante a operação. Nesse caso,
  nenhum campo pode ser acessado. }
function TLazUpdateManager.RunSync(AJob: TUpdateJob): Boolean;
var
  WasDestroyed: Boolean;
begin
  WasDestroyed := False;
  FSyncJob := AJob;
  FDestroyedFlag := @WasDestroyed;
  try
    // Mantém a interface ativa nas operações demoradas
    if AJob.Kind in [jkDownload, jkApply] then
      AJob.OnWait := @SyncWait;
    if AJob.Kind = jkDownload then
    begin
      AJob.OnProgress := @SyncProgress;
      DownloadStarted;
    end;
    if not WasDestroyed then
      AJob.Execute;
  finally
    Result := not WasDestroyed;
    if Result then
    begin
      FSyncJob := nil;
      FDestroyedFlag := nil;
      FreeAndNil(FProgressForm);
    end;
  end;
end;

function TLazUpdateManager.StartAsync(AKind: TUpdateJobKind): Boolean;
begin
  Result := Prepare(AKind);
  if not Result then
    Exit;
  FWorker := TUpdateWorker.Create(CreateJob(AKind), @ShowProgress, @WorkerFinished);
  if AKind = jkDownload then
    DownloadStarted;
end;

procedure TLazUpdateManager.WorkerFinished;
var
  Worker: TUpdateWorker;
begin
  // Os eventos já podem iniciar outra operação
  Worker := FWorker;
  FWorker := nil;
  try
    CompleteJob(Worker.Job);
  finally
    Worker.Free;
  end;
end;

procedure TLazUpdateManager.SyncWait;
begin
  if Application.Terminated then
    Cancel;
  // Self pode ser destruído aqui: nada deve ser acessado depois
  Application.ProcessMessages;
end;

procedure TLazUpdateManager.SyncProgress(Sender: TObject;
  const ContentLength, CurrentPos: Int64);
begin
  ShowProgress(ContentLength, CurrentPos);
end;

function TLazUpdateManager.GetLatestVersion: string;
var
  Job: TUpdateJob;
begin
  Result := '';
  if not Prepare(jkLatestVersion) then
    Exit;
  Job := CreateJob(jkLatestVersion);
  try
    if RunSync(Job) then
    begin
      Result := Job.LatestVersion;
      CompleteJob(Job);
    end;
  finally
    Job.Free;
  end;
end;

function TLazUpdateManager.CheckForUpdates: Boolean;
var
  Job: TUpdateJob;
begin
  Result := False;
  if not Prepare(jkCheck) then
    Exit;
  Job := CreateJob(jkCheck);
  try
    if RunSync(Job) then
    begin
      Result := Job.UpdateAvailable;
      CompleteJob(Job);
    end;
  finally
    Job.Free;
  end;
end;

procedure TLazUpdateManager.DownloadNewVersion;
var
  Job: TUpdateJob;
begin
  if not Prepare(jkDownload) then
    Exit;
  Job := CreateJob(jkDownload);
  try
    if RunSync(Job) then
      CompleteJob(Job);
  finally
    Job.Free;
  end;
end;

function TLazUpdateManager.GetChangeLogFile: Boolean;
var
  Job: TUpdateJob;
begin
  Result := False;
  if not Prepare(jkChangeLog) then
    Exit;
  Job := CreateJob(jkChangeLog);
  try
    if RunSync(Job) then
    begin
      Result := (Job.ErrorMessage = '') and not Job.Cancelled;
      CompleteJob(Job);
    end;
  finally
    Job.Free;
  end;
end;

function TLazUpdateManager.CheckForUpdatesAsync: Boolean;
begin
  Result := StartAsync(jkCheck);
end;

function TLazUpdateManager.DownloadNewVersionAsync: Boolean;
begin
  Result := StartAsync(jkDownload);
end;

function TLazUpdateManager.ApplyUpdate: Boolean;
var
  Job: TUpdateJob;
begin
  Result := False;
  if not Prepare(jkApply) then
    Exit;
  Job := CreateJob(jkApply);
  try
    if RunSync(Job) then
    begin
      Result := (Job.ErrorMessage = '') and not Job.Cancelled;
      CompleteJob(Job);
    end;
  finally
    Job.Free;
  end;
end;

function TLazUpdateManager.ApplyUpdateAsync: Boolean;
begin
  Result := StartAsync(jkApply);
end;

{ Depois da atualização }

function TLazUpdateManager.CreateInstaller: TUpdateInstaller;
begin
  Result := TUpdateInstaller.Create(InstallPath, ExtractFileName(string(ExecutableFileName)));
end;

function TLazUpdateManager.RestartApplication(AWait: Integer): Boolean;
var
  Installer: TUpdateInstaller;
begin
  Result := False;
  if Busy then
  begin
    FLastError := SBusy;
    Exit;
  end;
  FLastError := '';
  Installer := CreateInstaller;
  try
    try
      Result := Installer.Restart(AWait);
      if not Result then
        FLastError := Installer.Reason;
    except
      on E: Exception do
        FLastError := E.Message;
    end;
  finally
    Installer.Free;
  end;
end;

function TLazUpdateManager.CheckLastUpdate: TUpdateOutcome;
var
  Installer: TUpdateInstaller;
begin
  FLastError := '';
  Installer := CreateInstaller;
  try
    try
      Result := Installer.CheckStartup;
      FLastError := Installer.Reason;
    except
      on E: Exception do
      begin
        FLastError := E.Message;
        Result := uoRollbackFailed;
      end;
    end;
  finally
    Installer.Free;
  end;
end;

function TLazUpdateManager.ConfirmUpdate: Boolean;
var
  Installer: TUpdateInstaller;
begin
  Result := False;
  FLastError := '';
  Installer := CreateInstaller;
  try
    try
      Result := Installer.Confirm;
    except
      on E: Exception do
        FLastError := E.Message;
    end;
  finally
    Installer.Free;
  end;
end;

function TLazUpdateManager.RollbackUpdate: Boolean;
var
  Installer: TUpdateInstaller;
begin
  Result := False;
  FLastError := '';
  Installer := CreateInstaller;
  try
    try
      Result := Installer.Rollback(SRequested);
    except
      on E: Exception do
        FLastError := E.Message;
    end;
  finally
    Installer.Free;
  end;
end;

{ Resultado }

procedure TLazUpdateManager.ApplyManifest(AJob: TUpdateJob);
begin
  if AJob.ManifestLoaded then
  begin
    // As configurações podem ter mudado durante uma operação assíncrona
    if (AJob.Settings.ManifestURL <> FManifestURL) or
      (AJob.Settings.PublicKey <> FPublicKey) or
      (AJob.Settings.ApplicationName <> FApplicationName) then
      Exit;
    FManifest := AJob.Manifest;
    FManifestLoaded := True;
  end
  else if AJob.Kind in [jkLatestVersion, jkCheck] then
    ClearManifest;
end;

procedure TLazUpdateManager.CompleteJob(AJob: TUpdateJob);
begin
  FreeAndNil(FProgressForm);
  if AJob.Cancelled then
  begin
    if Assigned(FOnCancelled) then
      FOnCancelled(Self);
    Exit;
  end;

  ApplyManifest(AJob);
  if AJob.Kind = jkCheck then
    FLatestVersion := AJob.LatestVersion;
  FLastError := AJob.ErrorMessage;
  if FLastError <> '' then
  begin
    ReportError(AJob.Kind, False);
    Exit;
  end;

  case AJob.Kind of
    jkCheck:
      if AJob.UpdateAvailable then
      begin
        if Assigned(FOnUpdateAvailable) then
          FOnUpdateAvailable(Self);
      end
      else if Assigned(FOnUpdateNotAvailable) then
        FOnUpdateNotAvailable(Self);
    jkDownload:
      begin
        // O arquivo já está fechado e pode ser usado no evento
        if Assigned(FOnDownloadFinished) then
          FOnDownloadFinished(Self, AJob.Settings.TargetFileName);
        if FShowMessageEndDownload then
          ShowText(FMessageEndDownload, mtInformation);
      end;
    jkApply:
      if Assigned(FOnUpdateApplied) then
        FOnUpdateApplied(Self);
  end;
end;

procedure TLazUpdateManager.ReportError(AKind: TUpdateJobKind; AForceMessage: Boolean);
var
  ErrorText, Prefix: string;
  Visible: Boolean;
begin
  ErrorText := FLastError; // o evento pode iniciar outra operação
  case AKind of
    jkDownload:
      begin
        if Assigned(FOnDownloadError) then
          FOnDownloadError(Self, ErrorText);
        Visible := FShowMessageErrorDownload;
        Prefix := FMessageErrorDownload;
      end;
    jkChangeLog:
      begin
        Visible := FShowMessageGetChangeLogError;
        Prefix := FMessageGetChangeLogError;
      end;
    jkApply:
      begin
        if Assigned(FOnApplyError) then
          FOnApplyError(Self, ErrorText);
        Visible := False;
        Prefix := '';
      end;
  else
    if Assigned(FOnVerifyVersionError) then
      FOnVerifyVersionError(Self, ErrorText);
    Visible := FShowMessageVerifyVersionError;
    Prefix := FMessageVerifyVersionError;
  end;

  if AForceMessage then
    ShowText(ErrorText, mtWarning)
  else if Visible then
    ShowText(Prefix + LineEnding + ErrorText, mtWarning);
end;

procedure TLazUpdateManager.ShowText(const AText: string; AType: TMsgDlgType);
begin
  if not FSilent then
    MessageDlg(SDialogTitle, AText, AType, [mbOK], 0, mbOK);
end;

{ Progresso }

procedure TLazUpdateManager.DownloadStarted;
begin
  if FShowProgressForm and not FSilent then
  begin
    FProgressForm := TfrmUpdates.Create(nil);
    FProgressForm.OnCancel := @ProgressFormCancel;
    FProgressForm.Show;
  end;
  if Assigned(FOnDownloadStarted) then
    FOnDownloadStarted(Self);
end;

procedure TLazUpdateManager.ProgressFormCancel(Sender: TObject);
begin
  Cancel;
end;

procedure TLazUpdateManager.ShowProgress(const ASize, APosition: Int64);
begin
  FFileLength := FormatMegabytes(ASize);
  if Assigned(FProgressForm) then
    FProgressForm.ShowProgress(ASize, APosition);
  if Assigned(FOnProgress) then
    FOnProgress(Self, ASize, APosition);
end;

initialization
  {$I lazupdatemanager.lrs}
end.
