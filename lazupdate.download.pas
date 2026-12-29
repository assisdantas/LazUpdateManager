{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit LazUpdate.Download;

{$mode objfpc}{$H+}

{ Download por HTTP/HTTPS com detecção de transferência incompleta.
  Não depende da LCL.

  Usa o WinHTTP no Windows e a libcurl nas demais plataformas. }

interface

uses
  Classes, SysUtils;

const
  DefaultReadTimeout = 30000;
  BytesPerMB = Int64(1024) * 1024;
  DefaultMaxSizeMB = 2048;

type
  EUpdateDownload = class(Exception);
  EUpdateCancelled = class(EUpdateDownload);

  { ContentLength é zero quando o servidor não informa o tamanho. }
  TDownloadProgressEvent = procedure(Sender: TObject;
    const ContentLength, CurrentPos: Int64) of object;

  { TUpdateDownloader }

  TUpdateDownloader = class
  private
    FReadTimeout: Integer;
    FMaxSize: Int64;
    FOnProgress: TDownloadProgressEvent;
    FOnWait: TThreadMethod;
    FCancelled: LongInt;
    function GetCancelled: Boolean;
    procedure Fetch(const AURL: string; ABody: TStream);
  public
    constructor Create;

    { Interrompe a operação em andamento, que gera EUpdateCancelled. Pode ser
      chamado de outra thread. O objeto não deve ser usado depois disso. }
    procedure Cancel;
    property Cancelled: Boolean read GetCancelled;
    { Chama OnWait e gera EUpdateCancelled depois de Cancel. }
    procedure CheckCancelled;

    { Grava o conteúdo em ATarget. Gera exceção se a transferência falhar ou
      ficar incompleta. AStrict também recusa conteúdo vazio e respostas que
      não permitem confirmar se tudo foi recebido. }
    procedure Get(const AURL: string; ATarget: TStream; AStrict: Boolean);

    { Baixa para um arquivo temporário e só substitui AFileName no final. Em
      caso de falha, um AFileName já existente é preservado. Com ASHA256, em
      hexadecimal, a substituição só ocorre se o conteúdo gravado conferir. }
    procedure GetToFile(const AURL, AFileName: string; AStrict: Boolean;
      const ASHA256: string = '');

    { Tempo máximo, em milissegundos, sem receber dados. Zero: sem limite. }
    property ReadTimeout: Integer read FReadTimeout write FReadTimeout;
    { Tamanho máximo aceito, em bytes. Zero: sem limite. }
    property MaxSize: Int64 read FMaxSize write FMaxSize;
    property OnProgress: TDownloadProgressEvent read FOnProgress write FOnProgress;
    { Chamado durante as esperas, na mesma thread da operação. }
    property OnWait: TThreadMethod read FOnWait write FOnWait;
  end;

implementation

uses
  {$IFDEF WINDOWS}Windows,{$ENDIF}
  LazUpdate.Crypto, {$IFDEF WINDOWS}LazUpdate.WinHttp{$ELSE}LazUpdate.Curl{$ENDIF};

const
  PartialSuffix = '.part';
  StatusOK = 200;

resourcestring
  SIncompleteSize = 'Download incompleto: recebidos %d de %d bytes.';
  SUnknownSize = 'O servidor não informou o tamanho do arquivo.';
  SEmpty = 'O servidor enviou um arquivo vazio.';
  SCancelled = 'Operação cancelada.';
  SBadHash = 'O arquivo recebido não confere com o SHA-256 do manifesto.';
  STooLarge = 'O arquivo excede o tamanho máximo permitido (%d bytes).';
  SBadStatus = 'Resposta inesperada do servidor (código %d).';

type
  THttpRequest = {$IFDEF WINDOWS}TWinHttpRequest{$ELSE}TCurlRequest{$ENDIF};

  { Recebe o corpo da resposta, aplica o limite de tamanho e confere o total. }
  TBodyStream = class(TStream)
  private
    FTarget: TStream;
    FOwner: TUpdateDownloader;
    FExpected: Int64;
    FReceived: Int64;
    FEndConfirmed: Boolean;
  public
    { AExpected é -1 quando o servidor não informa o tamanho. }
    procedure Start(AExpected: Int64);
    procedure ConfirmEnd;
    procedure CheckComplete(AStrict: Boolean);
    function Write(const Buffer; Count: LongInt): LongInt; override;
  end;

  { Leitura cancelável, para o cálculo do hash de arquivos grandes. }
  TCheckedReader = class(TStream)
  private
    FSource: TStream;
    FOwner: TUpdateDownloader;
  public
    function Read(var Buffer; Count: LongInt): LongInt; override;
  end;

{ TCheckedReader }

function TCheckedReader.Read(var Buffer; Count: LongInt): LongInt;
begin
  FOwner.CheckCancelled;
  Result := FSource.Read(Buffer, Count);
end;

{ TBodyStream }

procedure TBodyStream.Start(AExpected: Int64);
begin
  FExpected := AExpected;
  if (FOwner.MaxSize > 0) and (FExpected > FOwner.MaxSize) then
    raise EUpdateDownload.CreateFmt(STooLarge, [FOwner.MaxSize]);
end;

procedure TBodyStream.ConfirmEnd;
begin
  FEndConfirmed := True;
end;

function TBodyStream.Write(const Buffer; Count: LongInt): LongInt;
begin
  Result := Count;
  if Count <= 0 then
    Exit;
  FOwner.CheckCancelled;
  if (FOwner.MaxSize > 0) and (FReceived + Count > FOwner.MaxSize) then
    raise EUpdateDownload.CreateFmt(STooLarge, [FOwner.MaxSize]);
  FTarget.WriteBuffer(Buffer, Count); // gera exceção se o disco encher
  Inc(FReceived, Count);
  if Assigned(FOwner.OnProgress) then
    if FExpected > 0 then
      FOwner.OnProgress(FOwner, FExpected, FReceived)
    else
      FOwner.OnProgress(FOwner, 0, FReceived);
end;

procedure TBodyStream.CheckComplete(AStrict: Boolean);
begin
  if FExpected >= 0 then
  begin
    if FReceived <> FExpected then
      raise EUpdateDownload.CreateFmt(SIncompleteSize, [FReceived, FExpected]);
  end
  else if AStrict and not FEndConfirmed then
    raise EUpdateDownload.Create(SUnknownSize);

  if AStrict and (FReceived = 0) then
    raise EUpdateDownload.Create(SEmpty);
end;

{ Substitui ATarget por ASource em uma única operação. }
procedure ReplaceFile(const ASource, ATarget: string);
{$IFDEF WINDOWS}
const
  MOVEFILE_WRITE_THROUGH = $8; // ausente na unit Windows do FPC 3.2.2
{$ENDIF}
begin
  {$IFDEF WINDOWS}
  if not MoveFileExW(PWideChar(UnicodeString(ASource)), PWideChar(UnicodeString(ATarget)),
    MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
    RaiseLastOSError;
  {$ELSE}
  if not RenameFile(ASource, ATarget) then
    RaiseLastOSError;
  {$ENDIF}
end;

{ TUpdateDownloader }

constructor TUpdateDownloader.Create;
begin
  inherited Create;
  FReadTimeout := DefaultReadTimeout;
  FMaxSize := DefaultMaxSizeMB * BytesPerMB;
end;

procedure TUpdateDownloader.Cancel;
begin
  InterlockedExchange(FCancelled, 1);
end;

function TUpdateDownloader.GetCancelled: Boolean;
begin
  Result := FCancelled <> 0;
end;

procedure TUpdateDownloader.CheckCancelled;
begin
  if Assigned(FOnWait) then
    FOnWait();
  if Cancelled then
    raise EUpdateCancelled.Create(SCancelled);
end;

procedure TUpdateDownloader.Get(const AURL: string; ATarget: TStream; AStrict: Boolean);
var
  Body: TBodyStream;
begin
  Body := TBodyStream.Create;
  try
    Body.FTarget := ATarget;
    Body.FOwner := Self;
    CheckCancelled;
    Fetch(AURL, Body);
    Body.CheckComplete(AStrict);
  finally
    Body.Free;
  end;
end;

procedure TUpdateDownloader.Fetch(const AURL: string; ABody: TStream);
const
  BufferSize = 65536;
var
  Body: TBodyStream;
  Request: THttpRequest;
  Buffer: array of Byte;
  Count: LongInt;
begin
  Body := ABody as TBodyStream;
  Buffer := nil;
  SetLength(Buffer, BufferSize);
  Request := THttpRequest.Create(AURL, FReadTimeout, @CheckCancelled);
  try
    if Request.StatusCode <> StatusOK then
      raise EUpdateDownload.CreateFmt(SBadStatus, [Request.StatusCode]);
    Body.Start(Request.ContentLength);
    repeat
      Count := Request.Read(Buffer[0], BufferSize);
      Body.Write(Buffer[0], Count);
    until Count = 0;
    // O transporte só chega ao fim sem erro se o bloco final foi recebido
    if Request.Chunked then
      Body.ConfirmEnd;
  finally
    Request.Free;
  end;
end;
procedure TUpdateDownloader.GetToFile(const AURL, AFileName: string; AStrict: Boolean;
  const ASHA256: string);
var
  PartialName: string;
  Partial: TFileStream;
  Reader: TCheckedReader;
  Digest: TSHA256Digest;
begin
  PartialName := AFileName + PartialSuffix;
  Partial := TFileStream.Create(PartialName, fmCreate);
  try
    try
      Get(AURL, Partial, AStrict);
      if ASHA256 <> '' then
      begin
        // Relê o arquivo, para conferir o que foi de fato gravado
        Partial.Position := 0;
        Reader := TCheckedReader.Create;
        try
          Reader.FSource := Partial;
          Reader.FOwner := Self;
          Digest := SHA256Stream(Reader);
        finally
          Reader.Free;
        end;
        if DigestToHex(Digest) <> LowerCase(ASHA256) then
          raise EUpdateDownload.Create(SBadHash);
      end;
    finally
      Partial.Free;
    end;
    ReplaceFile(PartialName, AFileName);
  except
    SysUtils.DeleteFile(PartialName);
    raise;
  end;
end;

end.
