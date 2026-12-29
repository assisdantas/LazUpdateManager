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
    procedure HandleConnect(Sender: TObject; Data: TSocketStream);
    procedure Respond(const APath: string; AStream: TSocketStream);
  protected
    procedure Execute; override;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Stop;
    function URL(const APath: string): string;
  end;

implementation

constructor TRawServer.Create;
begin
  // Porta por processo, fora da faixa usada em TestUpdateManager
  FPort := 40000 + GetProcessID mod 9000;
  FServer := TInetServer.Create('127.0.0.1', FPort);
  FServer.ReuseAddress := True;
  FServer.OnConnect := @HandleConnect;
  FServer.Bind;
  FServer.Listen;
  inherited Create(False);
end;

destructor TRawServer.Destroy;
begin
  inherited Destroy;
  FServer.Free;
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
  end;
end;

end.
