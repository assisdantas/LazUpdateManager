unit LazUpdateManager;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LCLType, Dialogs, uformupdate, Forms,
  LazUpdate.Version, LazUpdate.Download;

type
  TDownloadFinishedEvent = procedure(Sender: TObject; const FilePath: string) of object;
  TDownloadErrorEvent = procedure(Sender: TObject; const ErrorMessage: string) of object;
  { TLazUpdateManager }
  TLazUpdateManager = class(TComponent)
    private
      FVersionFileUrl: String;
      FLatestFileUrl: String;
      FChangelogUrl: String;
      FChangeLogFileName: String;
      FDownloadFileName: String;
      FMessageEndDownload: String;
      FShowMessageEndDownload: Boolean;
      FMessageErrorDownload: String;
      FShowMessageErrorDownload: Boolean;
      FMessageVerifyVersionError: String;
      FShowMessageVerifyVersionError: Boolean;
      FMessageGetChangeLogError: String;
      FShowMessageGetChangeLogError: Boolean;
      DownloadingForm: TfrmUpdates;
      FOnDownloadFinished: TDownloadFinishedEvent;
      FOnDownloadError: TDownloadErrorEvent;
      FOnVerifyVersionError: TDownloadErrorEvent;
      FLastError: string;
      FReadTimeout: Integer;
      function IsNewerVersion(const ANew, ACurrent: string): Boolean;
      procedure VerifyVersionFailed(const AMessage: string);
      procedure InvalidVersion(const AVersion: string);
      function CreateDownloader: TUpdateDownloader;
		  function ConvertToPercent(maxValue, curValue: real): string;
		  function ConvertToMegabyte(curValue: real): Double;
		  procedure DownloadException(Sender: TObject; E: Exception);
		  procedure ClientDataReceived(Sender: TObject; const ContentLength, CurrentPos: Int64);
	  public
	    CurrentVersion: string;
	    LatestVersion: string;
      FileLength: string;
      constructor Create(AOwner: TComponent); override;
      function GetExeVersion: string;
		  function GetCurrentVersion: string;
		  function GetLatestVersion: string;
      function CheckForUpdates: boolean;
      procedure DownloadNewVersion;
      function GetChangeLogFile: boolean;
      { Erro da última operação; vazio quando ela terminou sem falhas. }
      property LastError: string read FLastError;
    published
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
  end;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('LazUpdateManager', [TLazUpdateManager]);
end;

{ TLazUpdateManager }

function TLazUpdateManager.IsNewerVersion(const ANew, ACurrent: string): Boolean;
var
  NewNumber, CurrentNumber: TVersionNumber;
begin
  Result := False;
  if not TryParseVersion(ACurrent, CurrentNumber) then
    InvalidVersion(ACurrent)
  else if TryParseVersion(ANew, NewNumber) then
    Result := CompareVersionNumbers(NewNumber, CurrentNumber) > 0
  else
    InvalidVersion(ANew);
end;

procedure TLazUpdateManager.VerifyVersionFailed(const AMessage: string);
begin
  FLastError := AMessage;
  if Assigned(FOnVerifyVersionError) then
    FOnVerifyVersionError(Self, AMessage);
  if ShowMessageVerifyVersionError then
    MessageDlg('',
      MessageVerifyVersionError + #13 + AMessage,
      mtWarning, [mbOk], 0, mbOk);
end;

procedure TLazUpdateManager.InvalidVersion(const AVersion: string);
const
  MaxShown = 60;
begin
  VerifyVersionFailed('Versão inválida: "' + Copy(AVersion, 1, MaxShown) + '"');
end;

function TLazUpdateManager.CreateDownloader: TUpdateDownloader;
begin
  Result := TUpdateDownloader.Create;
  Result.ReadTimeout := FReadTimeout;
end;

constructor TLazUpdateManager.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FReadTimeout := DefaultReadTimeout;
end;

function TLazUpdateManager.GetExeVersion: string;
begin
  // Vazio quando o executável não tem informação de versão
  if not TryGetFileVersion(ExecutableFileName, Result) then
    Result := '';
end;

function TLazUpdateManager.GetCurrentVersion: string;
begin
  Result := GetExeVersion;
end;

function TLazUpdateManager.GetLatestVersion: string;
var
  Downloader: TUpdateDownloader;
  Content: TStringStream;
  LineEnd: Integer;
begin
  Result := '';
  FLastError := '';
  if (FVersionFileUrl = '') then
  begin
    FLastError := 'Defina a URL do arquivo de versão.';
    MessageDlg('Atualização', FLastError, mtWarning, [mbOk], 0, mbOk);
    Exit;
  end;

  Downloader := nil;
  Content := TStringStream.Create('');
  try
    Downloader := CreateDownloader;
    try
      Downloader.Get(VersionFileURL, Content, False);
    except
      on E: Exception do
      begin
        VerifyVersionFailed(E.Message);
        Exit;
      end;
    end;

    // A versão fica na primeira linha
    Result := Content.DataString;
    LineEnd := 1;
    while (LineEnd <= Length(Result)) and not (Result[LineEnd] in [#10, #13]) do
      Inc(LineEnd);
    SetLength(Result, LineEnd - 1);
  finally
    Downloader.Free;
    Content.Free;
  end;
end;

function TLazUpdateManager.CheckForUpdates: boolean;
var
  ExeVersion: string;
begin
  // Sem informação de versão no executável, vale o CurrentVersion da aplicação
  ExeVersion := GetExeVersion;
  if ExeVersion <> '' then
    CurrentVersion := ExeVersion;
  LatestVersion := GetLatestVersion;

  Result := (FLastError = '') and IsNewerVersion(LatestVersion, CurrentVersion);
end;

function TLazUpdateManager.ConvertToPercent(maxValue, curValue: real): string;
var
  percentValue: real;
begin
  percentValue := ((curValue * 100) / maxValue);
  Result := FormatFloat('#,##0.00%', percentValue);
end;

function TLazUpdateManager.ConvertToMegabyte(curValue: real): Double;
const
  BytesPorMegabyte = 1048576;
begin
  Result := curValue / BytesPorMegabyte;
end;

procedure TLazUpdateManager.DownloadNewVersion;
var
  Downloader: TUpdateDownloader;
  Finished: Boolean;
begin
  // O formulário de progresso não é modal e permite uma segunda chamada
  if Assigned(DownloadingForm) then
    Exit;

  FLastError := '';
  if (FLatestFileUrl = '') or (FDownloadFileName = '') then
  begin
    FLastError := 'Defina a URL de download e o nome do arquivo de atualização.';
    MessageDlg('Atualização', FLastError, mtWarning, [mbOk], 0, mbOk);
    Exit;
  end;

  Finished := False;
  Downloader := nil;
  DownloadingForm := TfrmUpdates.Create(nil);
  try
    DownloadingForm.Show;
    Downloader := CreateDownloader;
    Downloader.OnProgress := @ClientDataReceived;
    try
      Downloader.GetToFile(LatestFileURL, DownloadFileName, True);
      Finished := True;
    except
      on E: Exception do
        FLastError := E.Message;
    end;
  finally
    Downloader.Free;
    FreeAndNil(DownloadingForm);
  end;

  // Neste ponto o arquivo já está fechado e pode ser usado nos eventos
  if Finished then
  begin
    if Assigned(FOnDownloadFinished) then
      FOnDownloadFinished(Self, DownloadFileName);
    if ShowMessageEndDownload then
      MessageDlg('', MessageEndDownload, mtInformation, [mbOk], 0, mbOk);
  end
  else
  begin
    if Assigned(FOnDownloadError) then
      FOnDownloadError(Self, FLastError);
    if ShowMessageErrorDownload then
      MessageDlg('',
        MessageErrorDownload + #13 + FLastError,
        mtWarning, [mbOk], 0, mbOk);
  end;
end;

procedure TLazUpdateManager.DownloadException(Sender: TObject; E: Exception);
begin
  if Assigned(FOnDownloadError) then
    FOnDownloadError(Self, E.Message)
  else
  if ShowMessageEndDownload then
    MessageDlg('',
      MessageEndDownload + #13 + E.Message,
      mtWarning,
      [mbOk], 0, mbOk);
end;

procedure TLazUpdateManager.ClientDataReceived(Sender: TObject;
  const ContentLength, CurrentPos: Int64);
var
  mbAtual, mbTotal: Double;
begin
  if Assigned(DownloadingForm) then
  begin
    DownloadingForm.pbgProgress.Max := ContentLength;
    DownloadingForm.pbgProgress.Position := CurrentPos;

    if (CurrentPos > 0) and (ContentLength > 0) then
      DownloadingForm.lblDownloaded.Caption :=
        'Baixando nova versão [' + ConvertToPercent(ContentLength, CurrentPos) + ' concluídos.]';

    mbTotal := ConvertToMegabyte(ContentLength);
    mbAtual := ConvertToMegabyte(CurrentPos);

    FileLength := Format('%2.f MB', [mbTotal]);

    DownloadingForm.lblDownloadedSize.Caption :=
      'Baixado: ' + Format('%2.f MB', [mbAtual]) + ' de ' + Format('%2.f MB', [mbTotal]);

    Application.ProcessMessages;
  end;
end;

function TLazUpdateManager.GetChangeLogFile: boolean;
var
  Downloader: TUpdateDownloader;
begin
  Result := False;
  FLastError := '';
  if (FChangelogUrl = '') or (FChangeLogFilename = '') then
  begin
    FLastError := 'Defina a URL de download e o nome do arquivo de changelog.';
    MessageDlg('ChangeLog', FLastError, mtWarning, [mbOk], 0, mbOk);
    Exit;
  end;

  Downloader := CreateDownloader;
  try
    try
      Downloader.GetToFile(ChangeLogURL, ChangeLogFileName, False);
      Result := True;
    except
      on E: Exception do
      begin
        FLastError := E.Message;
        if ShowMessageGetChangeLogError then
          MessageDlg('',
            MessageGetChangeLogError + #13 + FLastError,
            mtWarning, [mbOk], 0, mbOk);
      end;
    end;
  finally
    Downloader.Free;
  end;
end;

end.

