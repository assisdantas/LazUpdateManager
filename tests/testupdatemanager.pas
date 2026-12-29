unit TestUpdateManager;

{$mode objfpc}{$H+}

{ Exercita o componente contra um servidor HTTP real, em 127.0.0.1. }

interface

uses
  Classes, SysUtils, fpcunit, testregistry, fphttpclient, fphttpserver,
  LazUpdateManager;

type
  // Expõe Address, para escutar somente em 127.0.0.1
  TLocalHttpServer = class(TFPHttpServer)
  public
    property Address;
  end;

  TServerThread = class(TThread)
  private
    FServer: TLocalHttpServer;
    procedure HandleRequest(Sender: TObject;
      var ARequest: TFPHTTPConnectionRequest;
      var AResponse: TFPHTTPConnectionResponse);
  protected
    procedure Execute; override;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Stop;
  end;

  TTestUpdateManager = class(TTestCase)
  private
    FServer: TServerThread;
    FManager: TLazUpdateManager;
    FFolder, FPreviousFolder: string;
    procedure CheckUpdate(const APath: string; AExpected: Boolean);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ReadsOwnVersion;
    procedure NewerVersionIsUpdate;
    procedure SameOrOlderVersionIsNotUpdate;
    procedure ResultDoesNotLeakBetweenCalls;
    procedure InvalidContentIsNotUpdate;
    procedure HttpErrorIsNotUpdate;
    procedure HttpErrorClearsLatestVersion;
  end;

implementation

// Porta por processo, para que execuções simultâneas não disputem a mesma
function ServerPort: Word;
begin
  Result := 20000 + GetProcessID mod 20000;
end;

function BaseURL: string;
begin
  Result := Format('http://127.0.0.1:%d/', [ServerPort]);
end;

constructor TServerThread.Create;
begin
  FServer := TLocalHttpServer.Create(nil);
  FServer.Address := '127.0.0.1';
  FServer.Port := ServerPort;
  FServer.OnRequest := @HandleRequest;
  inherited Create(False);
end;

destructor TServerThread.Destroy;
begin
  inherited Destroy;
  FServer.Free;
end;

procedure TServerThread.Execute;
begin
  FServer.Active := True;
end;

procedure TServerThread.Stop;
begin
  // /stop desativa o servidor na própria thread que atende as requisições
  try
    TFPHTTPClient.SimpleGet(BaseURL + 'stop');
  except
    on E: Exception do ; // a conexão pode cair durante o encerramento
  end;
  WaitFor;
end;

procedure TServerThread.HandleRequest(Sender: TObject;
  var ARequest: TFPHTTPConnectionRequest;
  var AResponse: TFPHTTPConnectionResponse);
const
  VersionPrefix = '/v/';
begin
  if Copy(ARequest.PathInfo, 1, Length(VersionPrefix)) = VersionPrefix then
    AResponse.Content := Copy(ARequest.PathInfo, Length(VersionPrefix) + 1, MaxInt)
  else if ARequest.PathInfo = '/html' then
    AResponse.Content := '<html>login</html>'
  else if ARequest.PathInfo = '/empty' then
    AResponse.Content := ''
  else if ARequest.PathInfo = '/500' then
    AResponse.Code := 500
  else if ARequest.PathInfo = '/stop' then
    FServer.Active := False
  else
    AResponse.Code := 404;
end;

procedure TTestUpdateManager.SetUp;
var
  Attempt: Integer;
begin
  FPreviousFolder := GetCurrentDir;
  FFolder := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    Format('lazupdate-check-%d', [GetProcessID]);
  ForceDirectories(FFolder);
  SetCurrentDir(FFolder); // o componente grava "version" no diretório corrente
  FManager := TLazUpdateManager.Create(nil);
  FServer := TServerThread.Create;
  for Attempt := 1 to 50 do
    try
      TFPHTTPClient.SimpleGet(BaseURL + 'v/pronto');
      Exit;
    except
      on E: Exception do
        Sleep(20);
    end;
  Fail('O servidor de testes não respondeu');
end;

procedure TTestUpdateManager.TearDown;
begin
  FServer.Stop;
  FreeAndNil(FServer);
  FreeAndNil(FManager);
  DeleteFile('version');
  SetCurrentDir(FPreviousFolder);
  RemoveDir(FFolder);
end;

procedure TTestUpdateManager.CheckUpdate(const APath: string; AExpected: Boolean);
begin
  // Fora do Windows não há versão no executável e vale este valor
  FManager.CurrentVersion := '1.0.0.0';
  FManager.VersionFileURL := BaseURL + APath;
  AssertEquals(APath, AExpected, FManager.CheckForUpdates);
end;

procedure TTestUpdateManager.ReadsOwnVersion;
begin
  {$IFNDEF WINDOWS}
  Ignore('Leitura de versão disponível apenas no Windows');
  {$ENDIF}
  AssertEquals('1.0.0.0', FManager.GetExeVersion);
  AssertEquals('1.0.0.0', FManager.GetCurrentVersion);
end;

procedure TTestUpdateManager.NewerVersionIsUpdate;
begin
  CheckUpdate('v/1.0.1', True);
  AssertEquals('1.0.1', FManager.LatestVersion);
  CheckUpdate('v/1.10', True);
  CheckUpdate('v/9.9.9', True);
end;

procedure TTestUpdateManager.SameOrOlderVersionIsNotUpdate;
begin
  CheckUpdate('v/1.0.0', False);
  CheckUpdate('v/1.0.0.0', False);
  CheckUpdate('v/1.0', False);
  CheckUpdate('v/0.9.9', False);
end;

procedure TTestUpdateManager.ResultDoesNotLeakBetweenCalls;
begin
  CheckUpdate('v/9.9.9', True);
  CheckUpdate('v/1.0.0', False);
  CheckUpdate('v/9.9.9', True);
  CheckUpdate('404', False);
end;

procedure TTestUpdateManager.InvalidContentIsNotUpdate;
begin
  CheckUpdate('v/1.0.1-beta', False);
  CheckUpdate('v/9.-5', False);
  CheckUpdate('v/99999999999', False);
  CheckUpdate('html', False);
  CheckUpdate('empty', False);
end;

procedure TTestUpdateManager.HttpErrorIsNotUpdate;
begin
  CheckUpdate('404', False);
  CheckUpdate('500', False);
end;

procedure TTestUpdateManager.HttpErrorClearsLatestVersion;
begin
  CheckUpdate('v/9.9.9', True);
  CheckUpdate('404', False);
  AssertEquals('', FManager.LatestVersion);
end;

initialization
  RegisterTest(TTestUpdateManager);
end.
