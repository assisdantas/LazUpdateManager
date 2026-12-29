{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit LazUpdate.WinHttp;

{$mode objfpc}{$H+}

{ Requisição GET pela API nativa do Windows (WinHTTP). O sistema valida o
  certificado (cadeia, validade e nome do host) e fornece o proxy do usuário.

  As chamadas são assíncronas por dentro, para que seja possível cancelar: a
  documentação proíbe interromper uma requisição síncrona de outra thread. }

interface

{$IFDEF WINDOWS}
uses
  SysUtils;

type
  EWinHttpError = class(Exception);

  { Chamado várias vezes por segundo durante a espera, na thread que fez a
    requisição. Para cancelar, deve gerar uma exceção. }
  TWaitMethod = procedure of object;

  TOperationState = record
    Done, Closed: THandle; // eventos do Windows
    RequestSent: LongInt;
    Error: LongWord;
    Count: LongWord; // bytes disponíveis ou lidos
  end;

  { TWinHttpRequest }

  TWinHttpRequest = class
  private
    FSession, FConnection, FRequest: Pointer;
    FStatusCode: Integer;
    FContentLength: Int64;
    FChunked: Boolean;
    FState: TOperationState;
    FReadTimeout: Integer;
    FOnWait: TWaitMethod;
    FBuffer: array[0..65535] of Byte;
    procedure BeginOperation;
    procedure WaitOperation(AStarted: Boolean; ASending: Boolean = False);
    procedure OpenSession(AReadTimeout: Integer);
    procedure SetOption(AHandle: Pointer; AOption, AValue: LongWord);
    function QueryHeader(AInfo: LongWord): string;
  public
    { Envia a requisição e recebe os cabeçalhos. }
    constructor Create(const AURL: string; AReadTimeout: Integer; AOnWait: TWaitMethod);
    destructor Destroy; override;
    { Devolve zero no fim do conteúdo. Gera exceção se a conexão cair. }
    function Read(out ABuffer; ACount: LongInt): LongInt;
    property StatusCode: Integer read FStatusCode;
    { -1 quando o servidor não informa o tamanho. }
    property ContentLength: Int64 read FContentLength;
    property Chunked: Boolean read FChunked;
  end;
{$ENDIF}

implementation

{$IFDEF WINDOWS}
uses
  Windows;

const
  WinHttpDll = 'winhttp.dll';
  UserAgent = 'LazUpdateManager';
  ConnectTimeout = 10000;

  WINHTTP_ACCESS_TYPE_DEFAULT_PROXY = 0;
  WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY = 4; // Windows 8.1 ou superior
  WINHTTP_FLAG_SECURE = $00800000;
  WINHTTP_FLAG_REFRESH = $00000100;
  WINHTTP_FLAG_ASYNC = $10000000;
  WINHTTP_CALLBACK_STATUS_REQUEST_SENT = $00000020;
  WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING = $00000800;
  WINHTTP_CALLBACK_STATUS_HEADERS_AVAILABLE = $00020000;
  WINHTTP_CALLBACK_STATUS_DATA_AVAILABLE = $00040000;
  WINHTTP_CALLBACK_STATUS_READ_COMPLETE = $00080000;
  WINHTTP_CALLBACK_STATUS_REQUEST_ERROR = $00200000;
  WINHTTP_CALLBACK_STATUS_SENDREQUEST_COMPLETE = $00400000;
  WINHTTP_OPTION_CONTEXT_VALUE = 45;
  CallbackFlags = WINHTTP_CALLBACK_STATUS_REQUEST_SENT or
    WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING or
    WINHTTP_CALLBACK_STATUS_HEADERS_AVAILABLE or WINHTTP_CALLBACK_STATUS_DATA_AVAILABLE or
    WINHTTP_CALLBACK_STATUS_READ_COMPLETE or
    WINHTTP_CALLBACK_STATUS_REQUEST_ERROR or WINHTTP_CALLBACK_STATUS_SENDREQUEST_COMPLETE;
  WINHTTP_INVALID_STATUS_CALLBACK = Pointer(-1);
  INTERNET_SCHEME_HTTP = 1;
  INTERNET_SCHEME_HTTPS = 2;

  WINHTTP_OPTION_RECEIVE_RESPONSE_TIMEOUT = 7;
  WINHTTP_OPTION_CLIENT_CERT_CONTEXT = 47;
  WINHTTP_OPTION_SECURE_PROTOCOLS = 84;
  WINHTTP_OPTION_REDIRECT_POLICY = 88;
  WINHTTP_OPTION_REDIRECT_POLICY_DISALLOW_HTTPS_TO_HTTP = 1;
  WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2 = $00000800;
  WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3 = $00002000;

  WINHTTP_QUERY_CONTENT_LENGTH = 5;
  WINHTTP_QUERY_STATUS_CODE = 19;
  WINHTTP_QUERY_TRANSFER_ENCODING = 63;

  ERROR_WINHTTP_TIMEOUT = 12002;
  ERROR_WINHTTP_INVALID_URL = 12005;
  ERROR_WINHTTP_UNRECOGNIZED_SCHEME = 12006;
  ERROR_WINHTTP_NAME_NOT_RESOLVED = 12007;
  ERROR_WINHTTP_CANNOT_CONNECT = 12029;
  ERROR_WINHTTP_CONNECTION_ERROR = 12030;
  ERROR_WINHTTP_SECURE_CHANNEL_ERROR = 12157;
  ERROR_WINHTTP_SECURE_FAILURE = 12175;

type
  POperationState = ^TOperationState;

  PAsyncResult = ^TAsyncResult;
  TAsyncResult = record
    FailedCall: PtrUInt;
    Error: DWORD;
  end;

  TUrlComponents = record
    StructSize: DWORD;
    Scheme: PWideChar;
    SchemeLength: DWORD;
    SchemeKind: LongInt;
    HostName: PWideChar;
    HostNameLength: DWORD;
    Port: Word;
    UserName: PWideChar;
    UserNameLength: DWORD;
    Password: PWideChar;
    PasswordLength: DWORD;
    UrlPath: PWideChar;
    UrlPathLength: DWORD;
    ExtraInfo: PWideChar;
    ExtraInfoLength: DWORD;
  end;

function WinHttpOpen(Agent: PWideChar; AccessType: DWORD; Proxy, ProxyBypass: PWideChar;
  Flags: DWORD): Pointer; stdcall; external WinHttpDll;
function WinHttpConnect(Session: Pointer; ServerName: PWideChar; Port: Word;
  Reserved: DWORD): Pointer; stdcall; external WinHttpDll;
function WinHttpOpenRequest(Connect: Pointer; Verb, ObjectName, Version, Referrer: PWideChar;
  AcceptTypes: Pointer; Flags: DWORD): Pointer; stdcall; external WinHttpDll;
function WinHttpSendRequest(Request: Pointer; Headers: PWideChar; HeadersLength: DWORD;
  Optional: Pointer; OptionalLength, TotalLength: DWORD; Context: PtrUInt): BOOL;
  stdcall; external WinHttpDll;
function WinHttpReceiveResponse(Request, Reserved: Pointer): BOOL; stdcall; external WinHttpDll;
function WinHttpQueryHeaders(Request: Pointer; InfoLevel: DWORD; Name: PWideChar;
  Buffer: Pointer; var BufferLength: DWORD; Index: PDWORD): BOOL; stdcall; external WinHttpDll;
function WinHttpReadData(Request, Buffer: Pointer; BytesToRead: DWORD;
  BytesRead: PDWORD): BOOL; stdcall; external WinHttpDll;
function WinHttpSetOption(Handle: Pointer; Option: DWORD; Buffer: Pointer;
  BufferLength: DWORD): BOOL; stdcall; external WinHttpDll;
function WinHttpSetTimeouts(Handle: Pointer; Resolve, Connect, Send, Receive: LongInt): BOOL;
  stdcall; external WinHttpDll;
function WinHttpCrackUrl(Url: PWideChar; UrlLength, Flags: DWORD;
  var Components: TUrlComponents): BOOL; stdcall; external WinHttpDll;
function WinHttpQueryDataAvailable(Request: Pointer; Available: PDWORD): BOOL; stdcall;
  external WinHttpDll;
function WinHttpSetStatusCallback(Handle, Callback: Pointer; Flags: DWORD;
  Reserved: PtrUInt): Pointer; stdcall; external WinHttpDll;
function WinHttpCloseHandle(Handle: Pointer): BOOL; stdcall; external WinHttpDll;

resourcestring
  STimeout = 'O servidor demorou demais para responder.';
  SInvalidUrl = 'Endereço inválido. Use uma URL http:// ou https:// completa.';
  SNotResolved = 'Servidor não encontrado. Verifique o endereço e a conexão.';
  SCannotConnect = 'Não foi possível conectar ao servidor.';
  SConnectionLost = 'A conexão foi encerrada antes do fim.';
  SInsecure = 'Conexão segura recusada: o certificado do servidor é inválido ou o ' +
    'protocolo não é aceito.';
  SOther = 'Falha de comunicação com o servidor (erro %d).';

{ Executada em threads do sistema, que o FPC não conhece: não pode alocar
  memória, usar strings nem gerar exceções. }
procedure StatusCallback(Handle: Pointer; Context: PtrUInt; Status: DWORD;
  Info: Pointer; InfoLength: DWORD); stdcall;
var
  State: POperationState;
begin
  State := POperationState(Context);
  if State = nil then
    Exit;
  case Status of
    WINHTTP_CALLBACK_STATUS_REQUEST_SENT:
      InterlockedExchange(State^.RequestSent, 1);
    WINHTTP_CALLBACK_STATUS_SENDREQUEST_COMPLETE,
    WINHTTP_CALLBACK_STATUS_HEADERS_AVAILABLE:
      SetEvent(State^.Done);
    WINHTTP_CALLBACK_STATUS_DATA_AVAILABLE:
      begin
        State^.Count := PDWORD(Info)^;
        SetEvent(State^.Done);
      end;
    WINHTTP_CALLBACK_STATUS_READ_COMPLETE:
      begin
        State^.Count := InfoLength;
        SetEvent(State^.Done);
      end;
    WINHTTP_CALLBACK_STATUS_REQUEST_ERROR:
      begin
        State^.Error := PAsyncResult(Info)^.Error;
        SetEvent(State^.Done);
      end;
    WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING:
      SetEvent(State^.Closed); // último aviso: State pode ser liberado
  end;
end;

procedure RaiseError(Code: DWORD);
begin
  case Code of
    ERROR_WINHTTP_TIMEOUT: raise EWinHttpError.Create(STimeout);
    ERROR_WINHTTP_INVALID_URL,
    ERROR_WINHTTP_UNRECOGNIZED_SCHEME: raise EWinHttpError.Create(SInvalidUrl);
    ERROR_WINHTTP_NAME_NOT_RESOLVED: raise EWinHttpError.Create(SNotResolved);
    ERROR_WINHTTP_CANNOT_CONNECT: raise EWinHttpError.Create(SCannotConnect);
    ERROR_WINHTTP_CONNECTION_ERROR: raise EWinHttpError.Create(SConnectionLost);
    ERROR_WINHTTP_SECURE_CHANNEL_ERROR,
    ERROR_WINHTTP_SECURE_FAILURE: raise EWinHttpError.Create(SInsecure);
  else
    raise EWinHttpError.CreateFmt(SOther, [Code]);
  end;
end;

procedure RaiseWinHttpError;
begin
  RaiseError(GetLastError);
end;

{ TWinHttpRequest }

procedure TWinHttpRequest.BeginOperation;
begin
  FState.Error := 0;
  FState.Count := 0;
  ResetEvent(FState.Done);
end;

{ O WinHTTP pode esperar a resposta ainda na fase de envio e repetir o pedido,
  o que dobraria o tempo limite. Por isso, ele é controlado aqui, a partir do
  momento em que o pedido foi enviado. Antes disso valem os limites de conexão
  definidos em WinHttpSetTimeouts. }
procedure TWinHttpRequest.WaitOperation(AStarted: Boolean; ASending: Boolean);
const
  WaitSlice = 50;
var
  Start: QWord;
  WaitingServer: Boolean;
begin
  if not AStarted then
    RaiseWinHttpError;
  Start := GetTickCount64;
  WaitingServer := not ASending;
  while WaitForSingleObject(FState.Done, WaitSlice) = WAIT_TIMEOUT do
  begin
    if Assigned(FOnWait) then
      FOnWait();
    if not WaitingServer and (FState.RequestSent <> 0) then
    begin
      WaitingServer := True;
      Start := GetTickCount64;
    end;
    if WaitingServer and (FReadTimeout > 0) and
      (GetTickCount64 - Start >= QWord(FReadTimeout)) then
      raise EWinHttpError.Create(STimeout);
  end;
  if FState.Error <> 0 then
    RaiseError(FState.Error);
end;

procedure TWinHttpRequest.SetOption(AHandle: Pointer; AOption, AValue: LongWord);
begin
  if not WinHttpSetOption(AHandle, AOption, @AValue, SizeOf(AValue)) then
    RaiseWinHttpError;
end;

procedure TWinHttpRequest.OpenSession(AReadTimeout: Integer);
var
  Protocols: DWORD;
begin
  FSession := WinHttpOpen(UserAgent, WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, nil, nil,
    WINHTTP_FLAG_ASYNC);
  if FSession = nil then
    FSession := WinHttpOpen(UserAgent, WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, nil, nil,
      WINHTTP_FLAG_ASYNC);
  if FSession = nil then
    RaiseWinHttpError;

  // Versões do Windows sem TLS 1.3 recusam a combinação
  Protocols := WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2 or WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3;
  if not WinHttpSetOption(FSession, WINHTTP_OPTION_SECURE_PROTOCOLS,
    @Protocols, SizeOf(Protocols)) then
    SetOption(FSession, WINHTTP_OPTION_SECURE_PROTOCOLS, WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2);

  if AReadTimeout < 0 then
    AReadTimeout := 0; // zero: sem limite
  if not WinHttpSetTimeouts(FSession, ConnectTimeout, ConnectTimeout,
    AReadTimeout, AReadTimeout) then
    RaiseWinHttpError;
  if AReadTimeout > 0 then
    SetOption(FSession, WINHTTP_OPTION_RECEIVE_RESPONSE_TIMEOUT, AReadTimeout)
  else
    SetOption(FSession, WINHTTP_OPTION_RECEIVE_RESPONSE_TIMEOUT, High(LongWord));
end;

constructor TWinHttpRequest.Create(const AURL: string; AReadTimeout: Integer;
  AOnWait: TWaitMethod);
var
  Url, Host, Path: UnicodeString;
  Parts: TUrlComponents;
  Flags: DWORD;
  Context: PtrUInt;
begin
  inherited Create;
  FReadTimeout := AReadTimeout;
  FOnWait := AOnWait;
  FState.Done := CreateEventW(nil, True, False, nil);
  FState.Closed := CreateEventW(nil, True, False, nil);
  if (FState.Done = 0) or (FState.Closed = 0) then
    RaiseLastOSError;
  Url := UnicodeString(Trim(AURL));
  if Pos('#', Url) > 0 then
    SetLength(Url, Pos('#', Url) - 1);

  Parts := Default(TUrlComponents);
  Parts.StructSize := SizeOf(Parts);
  // Tamanho não nulo pede um ponteiro para o trecho dentro de Url
  Parts.HostNameLength := High(DWORD);
  Parts.UrlPathLength := High(DWORD);
  Parts.ExtraInfoLength := High(DWORD);
  if (Url = '') or not WinHttpCrackUrl(PWideChar(Url), Length(Url), 0, Parts) then
    raise EWinHttpError.Create(SInvalidUrl);
  if (Parts.HostNameLength = 0) or
    not (Parts.SchemeKind in [INTERNET_SCHEME_HTTP, INTERNET_SCHEME_HTTPS]) then
    raise EWinHttpError.Create(SInvalidUrl);
  SetString(Host, Parts.HostName, Parts.HostNameLength);
  // O caminho e os parâmetros são contíguos
  SetString(Path, Parts.UrlPath, Parts.UrlPathLength + Parts.ExtraInfoLength);

  OpenSession(AReadTimeout);
  FConnection := WinHttpConnect(FSession, PWideChar(Host), Parts.Port, 0);
  if FConnection = nil then
    RaiseWinHttpError;

  Flags := WINHTTP_FLAG_REFRESH; // evita cópia antiga em proxies
  if Parts.SchemeKind = INTERNET_SCHEME_HTTPS then
    Flags := Flags or WINHTTP_FLAG_SECURE;
  FRequest := WinHttpOpenRequest(FConnection, 'GET', PWideChar(Path), nil, nil, nil, Flags);
  if FRequest = nil then
    RaiseWinHttpError;

  // A partir daqui, o destrutor espera o aviso de fechamento
  Context := PtrUInt(@FState);
  if (WinHttpSetStatusCallback(FRequest, @StatusCallback, CallbackFlags, 0) =
    WINHTTP_INVALID_STATUS_CALLBACK) or not WinHttpSetOption(FRequest,
    WINHTTP_OPTION_CONTEXT_VALUE, @Context, SizeOf(Context)) then
  begin
    WinHttpCloseHandle(FRequest);
    FRequest := nil;
    RaiseWinHttpError;
  end;

  SetOption(FRequest, WINHTTP_OPTION_REDIRECT_POLICY,
    WINHTTP_OPTION_REDIRECT_POLICY_DISALLOW_HTTPS_TO_HTTP);
  // Sem certificado de cliente, para servidores que o pedem como opcional
  if Parts.SchemeKind = INTERNET_SCHEME_HTTPS then
    if not WinHttpSetOption(FRequest, WINHTTP_OPTION_CLIENT_CERT_CONTEXT, nil, 0) then
      RaiseWinHttpError;

  BeginOperation;
  WaitOperation(WinHttpSendRequest(FRequest, nil, 0, nil, 0, 0, Context), True);
  BeginOperation;
  WaitOperation(WinHttpReceiveResponse(FRequest, nil));

  FStatusCode := StrToIntDef(QueryHeader(WINHTTP_QUERY_STATUS_CODE), 0);
  FContentLength := StrToInt64Def(QueryHeader(WINHTTP_QUERY_CONTENT_LENGTH), -1);
  FChunked := Pos('chunked', LowerCase(QueryHeader(WINHTTP_QUERY_TRANSFER_ENCODING))) > 0;
end;

destructor TWinHttpRequest.Destroy;
begin
  if FRequest <> nil then
  begin
    // Interrompe a operação em andamento. FState e FBuffer pertencem ao WinHTTP
    // até o aviso de fechamento
    WinHttpCloseHandle(FRequest);
    WaitForSingleObject(FState.Closed, INFINITE);
  end;
  if FConnection <> nil then
    WinHttpCloseHandle(FConnection);
  if FSession <> nil then
    WinHttpCloseHandle(FSession);
  if FState.Done <> 0 then
    CloseHandle(FState.Done);
  if FState.Closed <> 0 then
    CloseHandle(FState.Closed);
  inherited Destroy;
end;

function TWinHttpRequest.QueryHeader(AInfo: LongWord): string;
var
  Buffer: array[0..127] of WideChar;
  Size: DWORD;
begin
  Buffer[0] := #0;
  Size := SizeOf(Buffer);
  if WinHttpQueryHeaders(FRequest, AInfo, nil, @Buffer, Size, nil) then
    Result := Trim(string(UnicodeString(PWideChar(@Buffer))))
  else
    Result := '';
end;

function TWinHttpRequest.Read(out ABuffer; ACount: LongInt): LongInt;
begin
  // WinHttpReadData espera encher o buffer. Pedir só o que já chegou mantém o
  // progresso em dia e faz o tempo limite medir a inatividade
  BeginOperation;
  WaitOperation(WinHttpQueryDataAvailable(FRequest, nil));
  if FState.Count = 0 then
    Exit(0);
  if ACount > SizeOf(FBuffer) then
    ACount := SizeOf(FBuffer);
  if FState.Count < LongWord(ACount) then
    ACount := FState.Count;
  BeginOperation;
  WaitOperation(WinHttpReadData(FRequest, @FBuffer, ACount, nil));
  Result := FState.Count;
  Move(FBuffer, ABuffer, Result);
end;
{$ENDIF}

end.
