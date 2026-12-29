{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit RawServer;

{$mode objfpc}{$H+}

{ Servidor que devolve respostas HTTP literais, inclusive defeituosas. }

interface

uses
  Classes, SysUtils, ssockets;

const
  FileContent = 'conteudo da nova versao';

type
  TRawServer = class(TThread)
  private
    FServer: TInetServer;
    FPort: Word;
    FFiles: TStringList;
    procedure HandleConnect(Sender: TObject; Data: TSocketStream);
    procedure Respond(const APath: string; AStream: TSocketStream);
  protected
    procedure Execute; override;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Stop;
    { Publica um conteúdo. Deve ser chamado entre requisições. }
    procedure Publish(const APath, AContent: string);
    function URL(const APath: string): string;
  end;

{ Porta de 127.0.0.1 em que é possível escutar. O Windows reserva faixas
  inteiras, e execuções simultâneas não podem disputar a mesma porta. }
function FindFreePort: Word;

implementation

uses
  base64;

var
  PortsTried: Integer = 0;

{ Continua de onde a busca anterior parou: no Linux, uma porta já usada fica em
  espera por um minuto. }
function FindFreePort: Word;
const
  FirstPort = 20000;
  PortCount = 25000;
var
  Attempt: Integer;
  Probe: TInetServer;
begin
  for Attempt := 0 to 99 do
  begin
    Result := FirstPort + (GetProcessID * 7 + PortsTried * 251) mod PortCount;
    Inc(PortsTried);
    Probe := TInetServer.Create('127.0.0.1', Result);
    try
      try
        Probe.Bind;
        Exit;
      except
        on E: ESocketError do ; // ocupada ou reservada: tenta a próxima
      end;
    finally
      Probe.Free;
    end;
  end;
  raise Exception.Create('Nenhuma porta livre para os testes');
end;

constructor TRawServer.Create;
begin
  FFiles := TStringList.Create;
  FPort := FindFreePort;
  FServer := TInetServer.Create('127.0.0.1', FPort);
  FServer.OnConnect := @HandleConnect;
  FServer.Bind;
  FServer.Listen;
  inherited Create(False);
end;

destructor TRawServer.Destroy;
begin
  inherited Destroy;
  FServer.Free;
  FFiles.Free;
end;

procedure TRawServer.Publish(const APath, AContent: string);
begin
  FFiles.Values[APath] := EncodeStringBase64(AContent);
end;

procedure TRawServer.Execute;
begin
  FServer.StartAccepting;
end;

function TRawServer.URL(const APath: string): string;
begin
  Result := Format('http://127.0.0.1:%d/%s', [FPort, APath]);
end;

procedure TRawServer.Stop;
var
  Socket: TInetSocket;
const
  Request: string = 'GET /stop HTTP/1.1'#13#10#13#10;
begin
  Socket := TInetSocket.Create('127.0.0.1', FPort);
  try
    Socket.Write(Request[1], Length(Request));
    WaitFor;
  finally
    Socket.Free;
  end;
end;

procedure TRawServer.HandleConnect(Sender: TObject; Data: TSocketStream);
var
  Request, Path: string;
  C: Char;
begin
  try
    Request := '';
    C := #0;
    while (Pos(#13#10#13#10, Request) = 0) and (Data.Read(C, 1) = 1) do
      Request := Request + C;
    Path := Copy(Request, Pos('/', Request) + 1, MaxInt);
    Path := Copy(Path, 1, Pos(' ', Path) - 1);
    if Path = 'stop' then
      FServer.StopAccepting(False)
    else
      Respond(Path, Data);
  finally
    Data.Free;
  end;
end;

procedure TRawServer.Respond(const APath: string; AStream: TSocketStream);

  procedure Send(const AText: string);
  begin
    if AText <> '' then
      AStream.Write(AText[1], Length(AText));
  end;

  procedure SendHeader(const AFields: string);
  begin
    Send('HTTP/1.1 200 OK'#13#10'Connection: close'#13#10 + AFields + #13#10);
  end;

  procedure SendWithLength(const AContent: string; ALength: Integer);
  begin
    SendHeader(Format('Content-Length: %d'#13#10, [ALength]));
    Send(AContent);
  end;

  procedure WaitClientClose;
  var
    B: Byte;
  begin
    B := 0;
    while AStream.Read(B, 1) > 0 do ;
  end;

const
  Chunked = 'Transfer-Encoding: chunked'#13#10;
begin
  case APath of
    'ok': SendWithLength(FileContent, Length(FileContent));
    'version': SendWithLength('1.0.0', 5);
    'empty': SendWithLength('', 0);
    'truncated': SendWithLength(FileContent, 1000000);
    'stall':
      begin
        SendWithLength(FileContent, 1000000);
        WaitClientClose;
      end;
    'nolength':
      begin
        SendHeader('');
        Send(FileContent);
      end;
    'noresponse': ;
    'hang': WaitClientClose;
    '404': Send('HTTP/1.1 404 Not Found'#13#10'Content-Length: 4'#13#10#13#10'erro');
    'redirect': Send('HTTP/1.1 302 Found'#13#10'Location: ' + URL('ok') +
      #13#10'Content-Length: 3'#13#10#13#10'ir!');
    'chunked':
      begin
        // "conteudo da nova versao" = 0x0C + 0x0B bytes, com extensão e trailer
        SendHeader(Chunked);
        Send('0');
        Sleep(30);
        Send('C;ext=1'#13#10 + Copy(FileContent, 1, 5));
        Sleep(30);
        Send(Copy(FileContent, 6, 7) + #13);
        Sleep(30);
        Send(#10'b'#13#10 + Copy(FileContent, 13, 11) + #13#10'0'#13#10'X-Fim: 1'#13#10#13#10);
        WaitClientClose; // o cliente não deve esperar o fechamento
      end;
    'chunkedcut':
      begin
        SendHeader(Chunked);
        Send('C'#13#10 + Copy(FileContent, 1, 12) + #13#10);
      end;
    'chunkedbad':
      begin
        SendHeader(Chunked);
        Send('zz'#13#10'lixo');
      end;
    'lines': SendWithLength('9.9.9'#13#10'segunda linha', 20);
  else
    if FFiles.IndexOfName(APath) >= 0 then
      SendWithLength(DecodeStringBase64(FFiles.Values[APath]),
        Length(DecodeStringBase64(FFiles.Values[APath])))
    else
      Send('HTTP/1.1 404 Not Found'#13#10'Content-Length: 0'#13#10#13#10);
  end;
end;

end.
