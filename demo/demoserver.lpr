{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

program demoserver;

{$mode objfpc}{$H+}

{ Servidor da demonstração. Publica a própria "demo" como se fosse a versão 2.0.0:
  um pacote ZIP, o manifesto e as novidades. Só atende este computador.

  Não o use em produção: qualquer servidor HTTPS de arquivos basta. }

uses
  LazUTF8, Classes, SysUtils, StrUtils, ssockets, zipper, fpjson, LazUpdate.Crypto;

{$R *.res}

const
  Port = 8765;
  NewVersion = '2.0.0';
  DemoName = {$IFDEF WINDOWS}'demo.exe'{$ELSE}'demo'{$ENDIF};
  Address = 'http://127.0.0.1:8765/';
  ChangeLog = 'Novidades da versão ' + NewVersion + LineEnding + LineEnding +
    '- Esta versão foi baixada, conferida e instalada pelo LazUpdateManager.' + LineEnding +
    '- Para repetir a demonstração, apague o arquivo versao.txt.' + LineEnding;

type
  TDemoServer = class
  private
    FPackage: TMemoryStream;
    FManifest: string;
    procedure Connected(Sender: TObject; Data: TSocketStream);
    procedure Send(AData: TSocketStream; const AStatus: string; AContent: TStream);
    procedure CreatePackage(const ADemo: string);
  public
    constructor Create(const ADemo: string);
    destructor Destroy; override;
    procedure Run;
  end;

constructor TDemoServer.Create(const ADemo: string);
var
  Manifest: TJSONObject;
begin
  inherited Create;
  FPackage := TMemoryStream.Create;
  CreatePackage(ADemo);
  FPackage.Position := 0;
  Manifest := TJSONObject.Create([
    'application', 'lazupdate-demo',
    'version', NewVersion,
    'download_url', Address + 'pacote.zip',
    'sha256', DigestToHex(SHA256Stream(FPackage)),
    'changelog_url', Address + 'novidades.txt']);
  try
    FManifest := Manifest.FormatJSON;
  finally
    Manifest.Free;
  end;
end;

destructor TDemoServer.Destroy;
begin
  FPackage.Free;
  inherited Destroy;
end;

procedure TDemoServer.CreatePackage(const ADemo: string);
var
  Zip: TZipper;
  Version: TStringStream;
begin
  Zip := TZipper.Create;
  Version := TStringStream.Create(NewVersion);
  try
    Zip.Entries.AddFileEntry(ADemo, DemoName); // o executável fica na raiz
    Zip.Entries.AddFileEntry(Version, 'versao.txt');
    Zip.SaveToStream(FPackage);
  finally
    Version.Free;
    Zip.Free;
  end;
end;

procedure TDemoServer.Send(AData: TSocketStream; const AStatus: string; AContent: TStream);
var
  Header: string;
begin
  Header := 'HTTP/1.1 ' + AStatus + #13#10 +
    'Content-Length: ' + IntToStr(AContent.Size) + #13#10 +
    'Connection: close'#13#10#13#10;
  AData.WriteBuffer(Header[1], Length(Header));
  AContent.Position := 0;
  AData.CopyFrom(AContent, AContent.Size);
end;

procedure TDemoServer.Connected(Sender: TObject; Data: TSocketStream);
var
  Request, Path: string;
  Text: TStringStream;
  C: Char;
begin
  Text := nil;
  try
    try
      Request := '';
      while (Pos(#13#10#13#10, Request) = 0) and (Length(Request) < 16384) and
        (Data.Read(C, 1) = 1) do
        Request := Request + C;
      Path := ExtractWord(2, Copy(Request, 1, Pos(#13, Request)), [' ']);
      WriteLn(TimeToStr(Now), ' ', Path);
      if Path = '/pacote.zip' then
        Send(Data, '200 OK', FPackage)
      else
      begin
        case Path of
          '/update.json': Text := TStringStream.Create(FManifest);
          '/novidades.txt': Text := TStringStream.Create(ChangeLog);
        else
          Text := TStringStream.Create('');
        end;
        if Text.Size > 0 then
          Send(Data, '200 OK', Text)
        else
          Send(Data, '404 Not Found', Text);
      end;
    except
      on E: EStreamError do
        WriteLn('  conexão encerrada pelo cliente'); // cancelamento, por exemplo
    end;
  finally
    Text.Free;
    Data.Free;
  end;
end;

procedure TDemoServer.Run;
var
  Server: TInetServer;
begin
  Server := TInetServer.Create('127.0.0.1', Port);
  try
    Server.ReuseAddress := True;
    Server.OnConnect := @Connected;
    Server.StartAccepting;
  finally
    Server.Free;
  end;
end;

var
  Server: TDemoServer;
  Demo: string;
begin
  Demo := ExtractFilePath(ParamStr(0)) + DemoName;
  if not FileExists(Demo) then
  begin
    WriteLn('Compile primeiro o projeto demo.lpi: falta ', Demo);
    Halt(1);
  end;
  Server := TDemoServer.Create(Demo);
  try
    WriteLn('Versão ', NewVersion, ' publicada em ', Address, 'update.json');
    WriteLn('Abra a demo e clique em Verificar. Para encerrar, use Ctrl+C.');
    Server.Run;
  finally
    Server.Free;
  end;
end.
