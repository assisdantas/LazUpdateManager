unit LazUpdate.Download;

{$mode objfpc}{$H+}

{ Download por HTTP/HTTPS com detecção de transferência incompleta.
  Não depende da LCL. }

interface

uses
  Classes, SysUtils;

const
  DefaultReadTimeout = 30000;

type
  EUpdateDownload = class(Exception);

  { ContentLength é zero quando o servidor não informa o tamanho. }
  TDownloadProgressEvent = procedure(Sender: TObject;
    const ContentLength, CurrentPos: Int64) of object;

  { TUpdateDownloader }

  TUpdateDownloader = class
  private
    FReadTimeout: Integer;
    FOnProgress: TDownloadProgressEvent;
  public
    constructor Create;

    { Grava o conteúdo em ATarget. Gera exceção se a transferência falhar ou
      ficar incompleta. AStrict também recusa conteúdo vazio e respostas que
      não permitem confirmar se tudo foi recebido. }
    procedure Get(const AURL: string; ATarget: TStream; AStrict: Boolean);

    { Baixa para um arquivo temporário e só substitui AFileName no final. Em
      caso de falha, um AFileName já existente é preservado. }
    procedure GetToFile(const AURL, AFileName: string; AStrict: Boolean);

    { Tempo máximo, em milissegundos, sem receber dados. Zero: sem limite. }
    property ReadTimeout: Integer read FReadTimeout write FReadTimeout;
    property OnProgress: TDownloadProgressEvent read FOnProgress write FOnProgress;
  end;

implementation

uses
  {$IFDEF WINDOWS}Windows,{$ENDIF} fphttpclient, opensslsockets;

const
  PartialSuffix = '.part';

resourcestring
  SIncomplete = 'Download incompleto: a conexão foi encerrada antes do fim.';
  SIncompleteSize = 'Download incompleto: recebidos %d de %d bytes.';
  SUnknownSize = 'O servidor não informou o tamanho do arquivo.';
  SEmpty = 'O servidor enviou um arquivo vazio.';
  SBadChunk = 'Resposta inválida do servidor (bloco malformado).';
  SBadStatus = 'Resposta inesperada do servidor (código %d).';

type
  TDownloadClient = class;

  TChunkState = (csSize, csExtension, csData, csDataEnd, csDone);

  { Recebe o corpo da resposta, desfaz a codificação "chunked" e repassa o
    conteúdo. O TFPHTTPClient não avisa quando a conexão cai no meio. }
  TBodyStream = class(TStream)
  private
    FTarget: TStream;
    FClient: TDownloadClient;
    FOwner: TUpdateDownloader;
    FExpected: Int64;
    FReceived: Int64;
    FChunked: Boolean;
    FState: TChunkState;
    FChunkLeft: Int64;
    FSizeDigits: Integer;
    procedure Deliver(const ABuffer; ACount: LongInt);
    procedure Decode(ABuffer: PByte; ACount: LongInt);
  public
    procedure Start(AExpected: Int64; AChunked: Boolean);
    procedure CheckComplete(AStrict: Boolean);
    function Write(const Buffer; Count: LongInt): LongInt; override;
  end;

  TDownloadClient = class(TFPHTTPClient)
  private
    FBody: TBodyStream;
  protected
    function ReadResponseHeaders: Integer; override;
  end;

{ TBodyStream }

procedure TBodyStream.Start(AExpected: Int64; AChunked: Boolean);
begin
  FExpected := AExpected;
  FChunked := AChunked;
  FReceived := 0;
  FState := csSize;
  FChunkLeft := 0;
  FSizeDigits := 0;
end;

procedure TBodyStream.Deliver(const ABuffer; ACount: LongInt);
begin
  FTarget.WriteBuffer(ABuffer, ACount); // gera exceção se o disco encher
  Inc(FReceived, ACount);
  if Assigned(FOwner.OnProgress) then
    if FExpected > 0 then
      FOwner.OnProgress(FOwner, FExpected, FReceived)
    else
      FOwner.OnProgress(FOwner, 0, FReceived);
end;

procedure TBodyStream.Decode(ABuffer: PByte; ACount: LongInt);
const
  MaxSizeDigits = 15; // cabe em Int64
var
  Part: LongInt;
  Digit: Integer;
begin
  while (ACount > 0) and (FState <> csDone) do
  begin
    if FState = csData then
    begin
      Part := ACount;
      if Part > FChunkLeft then
        Part := FChunkLeft;
      Deliver(ABuffer^, Part);
      Inc(ABuffer, Part);
      Dec(ACount, Part);
      Dec(FChunkLeft, Part);
      if FChunkLeft = 0 then
        FState := csDataEnd;
      Continue;
    end;

    case FState of
      csSize, csExtension:
        if ABuffer^ = 10 then
        begin
          if FSizeDigits = 0 then
            raise EUpdateDownload.Create(SBadChunk);
          if FChunkLeft = 0 then
            FState := csDone
          else
            FState := csData;
          FSizeDigits := 0;
        end
        else if FState = csSize then
        begin
          case Chr(ABuffer^) of
            '0'..'9': Digit := ABuffer^ - Ord('0');
            'a'..'f': Digit := ABuffer^ - Ord('a') + 10;
            'A'..'F': Digit := ABuffer^ - Ord('A') + 10;
            ';', ' ', #9, #13: Digit := -1;
          else
            raise EUpdateDownload.Create(SBadChunk);
          end;
          if Digit < 0 then
            FState := csExtension
          else
          begin
            Inc(FSizeDigits);
            if FSizeDigits > MaxSizeDigits then
              raise EUpdateDownload.Create(SBadChunk);
            FChunkLeft := FChunkLeft * 16 + Digit;
          end;
        end;
      csDataEnd:
        if ABuffer^ = 10 then
          FState := csSize
        else if ABuffer^ <> 13 then
          raise EUpdateDownload.Create(SBadChunk);
    end;
    Inc(ABuffer);
    Dec(ACount);
  end;

  // O bloco final chegou: não é preciso esperar o servidor fechar a conexão
  if FState = csDone then
    FClient.Terminate;
end;

function TBodyStream.Write(const Buffer; Count: LongInt): LongInt;
begin
  Result := Count;
  if Count <= 0 then
    Exit;
  if FChunked then
    Decode(@Buffer, Count)
  else
    Deliver(Buffer, Count);
end;

procedure TBodyStream.CheckComplete(AStrict: Boolean);
begin
  if FChunked then
  begin
    if FState <> csDone then
      raise EUpdateDownload.Create(SIncomplete);
  end
  else if FExpected >= 0 then
  begin
    if FReceived <> FExpected then
      raise EUpdateDownload.CreateFmt(SIncompleteSize, [FReceived, FExpected]);
  end
  else if AStrict then
    raise EUpdateDownload.Create(SUnknownSize);

  if AStrict and (FReceived = 0) then
    raise EUpdateDownload.Create(SEmpty);
end;

{ TDownloadClient }

function TDownloadClient.ReadResponseHeaders: Integer;
const
  TransferEncoding = 'Transfer-Encoding';
  ContentLength = 'Content-Length';
var
  Chunked: Boolean;
  I: Integer;
begin
  Result := inherited ReadResponseHeaders;
  Chunked := Pos('chunked', LowerCase(GetHeader(ResponseHeaders, TransferEncoding))) > 0;
  if Chunked then
  begin
    // Sem estes cabeçalhos, o cliente entrega o corpo sem decodificar
    I := IndexOfHeader(ResponseHeaders, TransferEncoding);
    if I >= 0 then
      ResponseHeaders.Delete(I);
    I := IndexOfHeader(ResponseHeaders, ContentLength);
    if I >= 0 then
      ResponseHeaders.Delete(I);
  end;
  FBody.Start(StrToInt64Def(Trim(GetHeader(ResponseHeaders, ContentLength)), -1), Chunked);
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
end;

procedure TUpdateDownloader.Get(const AURL: string; ATarget: TStream; AStrict: Boolean);
const
  StatusOK = 200;
var
  Client: TDownloadClient;
  Body: TBodyStream;
begin
  Body := nil;
  Client := TDownloadClient.Create(nil);
  try
    Body := TBodyStream.Create;
    Body.FTarget := ATarget;
    Body.FClient := Client;
    Body.FOwner := Self;
    Body.Start(-1, False);
    Client.FBody := Body;
    Client.AllowRedirect := True;
    Client.IOTimeout := FReadTimeout;
    Client.Get(AURL, Body);
    // O cliente não gera exceção se o servidor fechar sem responder
    if Client.ResponseStatusCode <> StatusOK then
      raise EUpdateDownload.CreateFmt(SBadStatus, [Client.ResponseStatusCode]);
    Body.CheckComplete(AStrict);
  finally
    Client.Free;
    Body.Free;
  end;
end;

procedure TUpdateDownloader.GetToFile(const AURL, AFileName: string; AStrict: Boolean);
var
  PartialName: string;
  Partial: TFileStream;
begin
  PartialName := AFileName + PartialSuffix;
  Partial := TFileStream.Create(PartialName, fmCreate);
  try
    try
      Get(AURL, Partial, AStrict);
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
