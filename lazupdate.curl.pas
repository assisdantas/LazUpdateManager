{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit LazUpdate.Curl;

{$mode objfpc}{$H+}

{ Requisições GET pela libcurl, para as plataformas sem o WinHTTP.

  A biblioteca do sistema valida o certificado (cadeia, validade e nome do host)
  com as autoridades instaladas e segue as variáveis de ambiente de proxy. Ela é
  carregada na primeira requisição; sem ela, a requisição falha.

  Tem a mesma interface de TWinHttpRequest. }

interface

{$IFNDEF WINDOWS}
uses
  Classes, SysUtils;

type
  ECurlError = class(Exception);

  { Chamado várias vezes por segundo durante a espera, na thread que fez a
    requisição. Para cancelar, deve gerar uma exceção. }
  TWaitMethod = procedure of object;

  { TCurlRequest }

  TCurlRequest = class
  private
    FEasy, FMulti: Pointer;
    FAdded: Boolean;
    FReadTimeout: Integer;
    FOnWait: TWaitMethod;
    FData: TMemoryStream; // recebido e ainda não lido
    FDone: Boolean;
    FRequestSent: Boolean;
    FLastActivity: QWord;
    FStatusCode: Integer;
    FContentLength: Int64;
    FChunked: Boolean;
    procedure Configure(const AURL: string);
    procedure SetLong(AOption, AValue: PtrInt);
    procedure SetPointer(AOption: PtrInt; AValue: Pointer);
    procedure Pump;
    procedure CheckTimeout;
    procedure HeaderReceived(const ALine: string);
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

{$IFNDEF WINDOWS}
uses
  ctypes, dynlibs;

const
  UserAgent = 'LazUpdateManager';
  ConnectTimeout = 10000;
  MaxRedirects = 10;

  {$IFDEF DARWIN}
  LibraryNames: array[0..0] of string = ('/usr/lib/libcurl.4.dylib');
  {$ELSE}
  LibraryNames: array[0..1] of string = ('libcurl.so.4', 'libcurl-gnutls.so.4');
  {$ENDIF}

  CURL_GLOBAL_ALL = 3;
  CURLE_OK = 0;
  CURLE_UNSUPPORTED_PROTOCOL = 1;
  CURLE_URL_MALFORMAT = 3;
  CURLE_COULDNT_RESOLVE_HOST = 6;
  CURLE_COULDNT_CONNECT = 7;
  CURLE_PARTIAL_FILE = 18;
  CURLE_OPERATION_TIMEDOUT = 28;
  CURLE_SSL_CONNECT_ERROR = 35;
  CURLE_GOT_NOTHING = 52;
  CURLE_RECV_ERROR = 56;
  CURLE_PEER_FAILED_VERIFICATION = 60; // 51 em versões antigas
  CURLE_PEER_FAILED_VERIFICATION_OLD = 51;
  CURLE_SSL_CACERT_BADFILE = 77;
  CURLMSG_DONE = 1;

  CURLOPT_SSLVERSION = 32;
  CURLOPT_FOLLOWLOCATION = 52;
  CURLOPT_SSL_VERIFYPEER = 64;
  CURLOPT_MAXREDIRS = 68;
  CURLOPT_SSL_VERIFYHOST = 81;
  CURLOPT_HTTP_VERSION = 84;
  CURLOPT_NOSIGNAL = 99;
  CURLOPT_CONNECTTIMEOUT_MS = 156;
  CURLOPT_PROTOCOLS = 181;
  CURLOPT_REDIR_PROTOCOLS = 182;
  CURLOPT_QUICK_EXIT = 322; // libcurl 7.87 ou superior
  CURLOPT_WRITEDATA = 10001;
  CURLOPT_URL = 10002;
  CURLOPT_USERAGENT = 10018;
  CURLOPT_HEADERDATA = 10029;
  CURLOPT_WRITEFUNCTION = 20011;
  CURLOPT_HEADERFUNCTION = 20079;

  CURL_SSLVERSION_TLSv1_2 = 6; // versão mínima
  CURL_HTTP_VERSION_1_1 = 2;
  CURLPROTO_HTTP = 1;
  CURLPROTO_HTTPS = 2;

  CURLINFO_RESPONSE_CODE = $200002;
  CURLINFO_REQUEST_SIZE = $20000C;
  CURLINFO_CONTENT_LENGTH_DOWNLOAD_T = $60000F;

resourcestring
  SNoLibrary = 'A biblioteca libcurl não foi encontrada.';
  SLibraryError = 'Falha ao preparar a libcurl.';
  SInvalidUrl = 'Endereço inválido.';
  STimeout = 'O servidor demorou demais para responder.';
  SNotFound = 'Servidor não encontrado. Verifique o endereço e a conexão.';
  SCannotConnect = 'Não foi possível conectar ao servidor.';
  SConnectionLost = 'A conexão foi encerrada antes do fim.';
  SInsecure = 'Conexão segura recusada: o certificado do servidor é inválido ou o protocolo não é aceito.';
  SBadRedirect = 'O servidor redirecionou para um endereço não permitido.';
  SNoAuthorities = 'Conexão segura recusada: a lista de autoridades certificadoras do sistema não foi encontrada.';
  SCurlError = 'Falha na comunicação: %s (erro %d).';

type
  PCurlMsg = ^TCurlMsg;
  TCurlMsg = record
    Msg: cint;
    Easy: Pointer;
    case Integer of
      0: (Whatever: Pointer);
      1: (Code: cint);
  end;

var
  LibraryLock: TRTLCriticalSection;
  LibraryReady: Boolean;

  curl_global_init: function(Flags: clong): cint; cdecl;
  curl_easy_init: function: Pointer; cdecl;
  curl_easy_cleanup: procedure(Easy: Pointer); cdecl;
  curl_easy_setopt: function(Easy: Pointer; Option: cint): cint; cdecl; varargs;
  curl_easy_getinfo: function(Easy: Pointer; Info: cint): cint; cdecl; varargs;
  curl_easy_strerror: function(Code: cint): PAnsiChar; cdecl;
  curl_multi_init: function: Pointer; cdecl;
  curl_multi_cleanup: function(Multi: Pointer): cint; cdecl;
  curl_multi_add_handle: function(Multi, Easy: Pointer): cint; cdecl;
  curl_multi_remove_handle: function(Multi, Easy: Pointer): cint; cdecl;
  curl_multi_perform: function(Multi: Pointer; Running: pcint): cint; cdecl;
  curl_multi_wait: function(Multi, ExtraFds: Pointer; ExtraCount: cuint;
    Timeout: cint; Ready: pcint): cint; cdecl;
  curl_multi_info_read: function(Multi: Pointer; Remaining: pcint): PCurlMsg; cdecl;

{ A biblioteca nunca é descarregada: outras partes da aplicação podem usá-la. }
procedure LoadCurl;
var
  Handle: TLibHandle;

  function Find(const AName: string): Pointer;
  begin
    Result := GetProcedureAddress(Handle, AName);
    if Result = nil then
      raise ECurlError.Create(SLibraryError);
  end;

var
  I: Integer;
begin
  EnterCriticalSection(LibraryLock);
  try
    if LibraryReady then
      Exit;
    Handle := NilHandle;
    for I := Low(LibraryNames) to High(LibraryNames) do
      if Handle = NilHandle then
        Handle := LoadLibrary(LibraryNames[I]);
    if Handle = NilHandle then
      raise ECurlError.Create(SNoLibrary);

    Pointer(curl_global_init) := Find('curl_global_init');
    Pointer(curl_easy_init) := Find('curl_easy_init');
    Pointer(curl_easy_cleanup) := Find('curl_easy_cleanup');
    Pointer(curl_easy_setopt) := Find('curl_easy_setopt');
    Pointer(curl_easy_getinfo) := Find('curl_easy_getinfo');
    Pointer(curl_easy_strerror) := Find('curl_easy_strerror');
    Pointer(curl_multi_init) := Find('curl_multi_init');
    Pointer(curl_multi_cleanup) := Find('curl_multi_cleanup');
    Pointer(curl_multi_add_handle) := Find('curl_multi_add_handle');
    Pointer(curl_multi_remove_handle) := Find('curl_multi_remove_handle');
    Pointer(curl_multi_perform) := Find('curl_multi_perform');
    Pointer(curl_multi_wait) := Find('curl_multi_wait');
    Pointer(curl_multi_info_read) := Find('curl_multi_info_read');
    if curl_global_init(CURL_GLOBAL_ALL) <> CURLE_OK then
      raise ECurlError.Create(SLibraryError);
    LibraryReady := True;
  finally
    LeaveCriticalSection(LibraryLock);
  end;
end;

procedure RaiseError(ACode: cint);
begin
  case ACode of
    CURLE_UNSUPPORTED_PROTOCOL: // o endereço inicial já foi verificado
      raise ECurlError.Create(SBadRedirect);
    CURLE_SSL_CACERT_BADFILE:
      raise ECurlError.Create(SNoAuthorities);
    CURLE_URL_MALFORMAT:
      raise ECurlError.Create(SInvalidUrl);
    CURLE_COULDNT_RESOLVE_HOST:
      raise ECurlError.Create(SNotFound);
    CURLE_COULDNT_CONNECT:
      raise ECurlError.Create(SCannotConnect);
    CURLE_OPERATION_TIMEDOUT:
      raise ECurlError.Create(STimeout);
    CURLE_PARTIAL_FILE, CURLE_GOT_NOTHING, CURLE_RECV_ERROR:
      raise ECurlError.Create(SConnectionLost);
    CURLE_SSL_CONNECT_ERROR, CURLE_PEER_FAILED_VERIFICATION,
    CURLE_PEER_FAILED_VERIFICATION_OLD:
      raise ECurlError.Create(SInsecure);
  else
    raise ECurlError.CreateFmt(SCurlError, [string(curl_easy_strerror(ACode)), ACode]);
  end;
end;

{ Os dois avisos abaixo são chamados pela libcurl, dentro de curl_multi_perform.
  Uma exceção não pode atravessá-la: devolver zero encerra a transferência. }

function WriteCallback(Data: PByte; Size, Count: csize_t; Request: Pointer): csize_t; cdecl;
begin
  Result := Size * Count;
  try
    with TCurlRequest(Request) do
    begin
      FLastActivity := GetTickCount64;
      FData.WriteBuffer(Data^, Result);
    end;
  except
    Result := 0;
  end;
end;

function HeaderCallback(Data: PAnsiChar; Size, Count: csize_t; Request: Pointer): csize_t; cdecl;
var
  Line: string;
begin
  Result := Size * Count;
  try
    SetString(Line, Data, Result);
    TCurlRequest(Request).HeaderReceived(Line);
  except
    Result := 0;
  end;
end;

{ TCurlRequest }

constructor TCurlRequest.Create(const AURL: string; AReadTimeout: Integer;
  AOnWait: TWaitMethod);
var
  Status: clong;
  Length: Int64;
begin
  inherited Create;
  FReadTimeout := AReadTimeout;
  FOnWait := AOnWait;
  FData := TMemoryStream.Create;
  LoadCurl;
  FEasy := curl_easy_init();
  FMulti := curl_multi_init();
  if (FEasy = nil) or (FMulti = nil) then
    raise ECurlError.Create(SLibraryError);
  Configure(Trim(AURL));
  if curl_multi_add_handle(FMulti, FEasy) <> CURLE_OK then
    raise ECurlError.Create(SLibraryError);
  FAdded := True;

  while not FDone and (FData.Size = 0) do
    Pump;
  FData.Position := 0;

  Status := 0;
  Length := -1;
  curl_easy_getinfo(FEasy, CURLINFO_RESPONSE_CODE, @Status);
  if curl_easy_getinfo(FEasy, CURLINFO_CONTENT_LENGTH_DOWNLOAD_T, @Length) <> CURLE_OK then
    Length := -1;
  FStatusCode := Status;
  FContentLength := Length;
end;

destructor TCurlRequest.Destroy;
begin
  // Sem isto, o cancelamento espera o fim da resolução do nome. Versões antigas
  // não têm a opção, e a recusa não traz risco
  if (FEasy <> nil) and not FDone then
    curl_easy_setopt(FEasy, CURLOPT_QUICK_EXIT, clong(1));
  if FAdded then
    curl_multi_remove_handle(FMulti, FEasy);
  if FEasy <> nil then
    curl_easy_cleanup(FEasy);
  if FMulti <> nil then
    curl_multi_cleanup(FMulti);
  FData.Free;
  inherited Destroy;
end;

{ Uma opção recusada nunca é ignorada, pois poderia ser uma proteção. }
procedure TCurlRequest.SetLong(AOption, AValue: PtrInt);
begin
  if curl_easy_setopt(FEasy, AOption, clong(AValue)) <> CURLE_OK then
    raise ECurlError.Create(SLibraryError);
end;

procedure TCurlRequest.SetPointer(AOption: PtrInt; AValue: Pointer);
begin
  if curl_easy_setopt(FEasy, AOption, AValue) <> CURLE_OK then
    raise ECurlError.Create(SLibraryError);
end;

procedure TCurlRequest.Configure(const AURL: string);
var
  Protocols: PtrInt;
begin
  if Pos('https://', LowerCase(AURL)) = 1 then
    Protocols := CURLPROTO_HTTPS // também impede o redirecionamento para HTTP
  else if Pos('http://', LowerCase(AURL)) = 1 then
    Protocols := CURLPROTO_HTTP or CURLPROTO_HTTPS
  else
    raise ECurlError.Create(SInvalidUrl);

  SetPointer(CURLOPT_URL, PAnsiChar(AURL)); // a libcurl copia o texto
  SetPointer(CURLOPT_USERAGENT, PAnsiChar(UserAgent));
  SetLong(CURLOPT_PROTOCOLS, Protocols);
  SetLong(CURLOPT_REDIR_PROTOCOLS, Protocols);
  SetLong(CURLOPT_FOLLOWLOCATION, 1);
  SetLong(CURLOPT_MAXREDIRS, MaxRedirects);
  SetLong(CURLOPT_SSL_VERIFYPEER, 1);
  SetLong(CURLOPT_SSL_VERIFYHOST, 2); // confere o nome do host
  SetLong(CURLOPT_SSLVERSION, CURL_SSLVERSION_TLSv1_2);
  // Mantém Content-Length ou "chunked", usados para confirmar o fim
  SetLong(CURLOPT_HTTP_VERSION, CURL_HTTP_VERSION_1_1);
  SetLong(CURLOPT_CONNECTTIMEOUT_MS, ConnectTimeout);
  SetLong(CURLOPT_NOSIGNAL, 1); // necessário fora da thread principal
  SetPointer(CURLOPT_WRITEFUNCTION, @WriteCallback);
  SetPointer(CURLOPT_WRITEDATA, Self);
  SetPointer(CURLOPT_HEADERFUNCTION, @HeaderCallback);
  SetPointer(CURLOPT_HEADERDATA, Self);
end;

procedure TCurlRequest.HeaderReceived(const ALine: string);
var
  Line: string;
begin
  FLastActivity := GetTickCount64;
  Line := LowerCase(ALine);
  if Pos('http/', Line) = 1 then
    FChunked := False // nova resposta, depois de um redirecionamento ou proxy
  else if (Pos('transfer-encoding:', Line) = 1) and (Pos('chunked', Line) > 0) then
    FChunked := True;
end;

{ Até o pedido ser enviado, vale o limite de conexão da libcurl. }
procedure TCurlRequest.CheckTimeout;
var
  Sent: clong;
begin
  if not FRequestSent then
  begin
    Sent := 0;
    curl_easy_getinfo(FEasy, CURLINFO_REQUEST_SIZE, @Sent);
    FRequestSent := Sent > 0;
    FLastActivity := GetTickCount64;
  end;
  if FRequestSent and (FReadTimeout > 0) and
    (GetTickCount64 - FLastActivity >= QWord(FReadTimeout)) then
    raise ECurlError.Create(STimeout);
end;

{ Avança a transferência, esperando no máximo uma fração de segundo. }
procedure TCurlRequest.Pump;
const
  WaitSlice = 50;
  IdleSlice = 10;
var
  Running, Remaining, Ready: cint;
  Msg: PCurlMsg;
begin
  if Assigned(FOnWait) then
    FOnWait();
  Running := 0;
  if curl_multi_perform(FMulti, @Running) <> CURLE_OK then
    raise ECurlError.Create(SLibraryError);

  if Running = 0 then
  begin
    FDone := True;
    Remaining := 0;
    Msg := curl_multi_info_read(FMulti, @Remaining);
    if (Msg = nil) or (Msg^.Msg <> CURLMSG_DONE) then
      raise ECurlError.Create(SLibraryError);
    if Msg^.Code <> CURLE_OK then
      RaiseError(Msg^.Code);
    Exit;
  end;

  if FData.Size > 0 then
    Exit;
  CheckTimeout;
  Ready := 0;
  if curl_multi_wait(FMulti, nil, 0, WaitSlice, @Ready) <> CURLE_OK then
    raise ECurlError.Create(SLibraryError);
  // Durante a resolução do nome, a espera pode retornar na hora
  if Ready = 0 then
    Sleep(IdleSlice);
end;

function TCurlRequest.Read(out ABuffer; ACount: LongInt): LongInt;
begin
  if FData.Position >= FData.Size then
  begin
    FData.Clear;
    while not FDone and (FData.Size = 0) do
      Pump;
    FData.Position := 0;
  end;
  Result := FData.Read(ABuffer, ACount);
end;

initialization
  InitCriticalSection(LibraryLock);

finalization
  DoneCriticalSection(LibraryLock);
{$ENDIF}

end.
