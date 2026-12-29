{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit LazUpdate.Installer;

{$mode objfpc}{$H+}

{ Aplica um pacote ZIP sobre a pasta da aplicação, com backup e recuperação.

  Não há programa auxiliar: o Windows permite renomear um executável em uso, e
  os demais sistemas permitem substituí-lo. Tudo ocorre dentro da pasta da
  aplicação, em WorkFolderName, para que cada troca seja só uma renomeação:

    new\        conteúdo do pacote, extraído e conferido
    backup\     cópia dos arquivos que serão substituídos
    old\        arquivos em uso, tirados do caminho
    state.json  diário; enquanto existir, a atualização não foi confirmada
    lock        impede duas operações ao mesmo tempo
    update.log  histórico

  Estados do diário:

    applying    a troca começou; se for interrompida, é desfeita
    applied     a troca terminou; falta iniciar a nova versão
    started     a nova versão iniciou, mas ainda não confirmou

  Se a nova versão terminar sem chamar Confirm, a anterior é restaurada.
  Não depende da LCL. }

interface

uses
  Classes, SysUtils, zipper;

const
  WorkFolderName = '.lazupdate';

type
  EUpdateInstall = class(Exception);

  TUpdateOutcome = (
    uoNone,             // nada a tratar
    uoFirstRun,         // primeira execução da nova versão: falta confirmar
    uoRolledBack,       // a versão anterior foi restaurada
    uoRollbackFailed);  // não foi possível restaurar; haverá nova tentativa

  { TUpdateInstaller }

  TUpdateInstaller = class
  private
    FFolder, FWorkFolder, FExecutable: string;
    FMaxSize: Int64;
    FOnWait: TThreadMethod;
    FReason: string;
    FLock: TFileStream;
    FAsideCount: Integer;

    // Diário
    FState, FVersion: string;
    FProcessID: Int64;
    FFiles: TStringList;     // caminhos relativos; Objects <> nil: já existia
    FFolders: TStringList;   // pastas criadas pela atualização

    // Extração
    FPackage: TStream;
    FSizes: array of Int64;
    FNames: TStringList;     // na ordem do índice; vazio para pastas

    procedure Lock;
    function TryLock: Boolean;
    procedure Unlock;
    function StateFile: string;
    procedure SaveState(const AState: string; AProcessID: Int64);
    function LoadState: Boolean;
    procedure Log(const AText: string);
    procedure Clean;

    procedure OpenPackage(Sender: TObject; var AStream: TStream);
    procedure ClosePackage(Sender: TObject; var AStream: TStream);
    procedure CreateOutput(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    procedure CheckPackage(AZip: TUnZipper);
    procedure CheckTargets;
    procedure Extract;
    procedure BackUp;
    procedure ReplaceAll;
    procedure Replace(const ASource, ATarget: string);
    procedure Remove(const ATarget: string);
    function AsideName: string;
    procedure Restore(const AReason: string);
  protected
    { Chamado antes da troca de cada arquivo e, com AName vazio, depois da
      última. Serve para simular falhas. }
    procedure BeforeReplace(const AName: string); virtual;
  public
    { AExecutable é o nome do executável, sem caminho. }
    constructor Create(const AFolder, AExecutable: string);
    destructor Destroy; override;

    { Confere o pacote, faz o backup e troca os arquivos. Em caso de falha, a
      versão anterior é restaurada antes de a exceção chegar a quem chamou. }
    procedure Apply(const APackage, ASHA256, AVersion: string);
    { Deve ser chamado no início de toda execução da aplicação. }
    function CheckStartup: TUpdateOutcome;
    { Encerra a atualização e apaga o backup. Devolve False se não havia uma. }
    function Confirm: Boolean;
    { Restaura a versão anterior. Devolve False se não havia atualização. }
    function Rollback(const AReason: string): Boolean;
    { Inicia o executável. Com AWait, em milissegundos, observa a nova versão:
      se ela terminar sem confirmar, restaura a anterior e devolve False. }
    function Restart(AWait: Integer): Boolean;

    { Motivo da última restauração. }
    property Reason: string read FReason;
    { Tamanho máximo do conteúdo extraído, em bytes. Zero: sem limite. }
    property MaxSize: Int64 read FMaxSize write FMaxSize;
    { Chamado durante a preparação. Para cancelar, deve gerar uma exceção. Depois
      que a troca começa, não é mais chamado. }
    property OnWait: TThreadMethod read FOnWait write FOnWait;
  end;

implementation

uses
  {$IFDEF WINDOWS}Windows,{$ELSE}BaseUnix,{$ENDIF}
  process, fpjson, jsonparser, LazUpdate.Crypto, LazUpdate.Manifest;

const
  NewFolder = 'new';
  BackupFolder = 'backup';
  AsideFolder = 'old';
  StateApplying = 'applying';
  StateApplied = 'applied';
  StateStarted = 'started';
  MaxEntries = 100000;

resourcestring
  SBusy = 'Outra atualização está em andamento.';
  SPending = 'A atualização anterior ainda não foi confirmada.';
  SNoAccess = 'Sem permissão para gravar na pasta da aplicação: %s';
  SBadHash = 'O pacote não confere com o SHA-256 do manifesto.';
  SBadZip = 'O pacote não é um arquivo ZIP válido: %s';
  SBadName = 'O pacote contém um caminho não permitido: "%s"';
  SDuplicate = 'O pacote contém um caminho repetido: "%s"';
  SLink = 'O pacote contém um link simbólico: "%s"';
  SNoExecutable = 'O pacote não contém o executável "%s" na raiz.';
  STooLarge = 'O conteúdo do pacote excede o tamanho máximo permitido.';
  SBadSize = 'O arquivo "%s" do pacote está corrompido.';
  SNotRegular = 'O destino não é um arquivo ou pasta comum: %s';
  SCannotReplace = 'Não foi possível substituir "%s": %s';
  SBadState = 'O registro da atualização está corrompido: %s';
  SRestored = '%s A versão anterior foi restaurada.';
  SNotRestored = '%s A versão anterior NÃO foi restaurada: %s';
  SInterrupted = 'A atualização foi interrompida.';
  SNotConfirmed = 'A nova versão terminou sem confirmar que iniciou.';
  SCannotStart = 'Não foi possível iniciar a nova versão: %s';

type
  { Grava um arquivo extraído, com limite de tamanho e gravação em disco. }
  TOutputStream = class(TStream)
  private
    FOwner: TUpdateInstaller;
    FFile: TFileStream; // nil para pastas
    FName: string;
    FLeft, FWritten: Int64;
  protected
    function GetSize: Int64; override; // consultado pela unit de ZIP
  public
    destructor Destroy; override;
    function Write(const Buffer; Count: LongInt): LongInt; override;
  end;

  { Leitura cancelável, para o cálculo do hash. }
  TInputStream = class(TStream)
  private
    FOwner: TUpdateInstaller;
  public
    function Read(var Buffer; Count: LongInt): LongInt; override;
  end;

{ Arquivos }

function NativePath(const AName: string): string;
begin
  Result := StringReplace(AName, '/', DirectorySeparator, [rfReplaceAll]);
end;

{ Um link nunca é seguido: poderia levar para fora da pasta da aplicação. }
function IsLink(const APath: string): Boolean;
{$IFDEF WINDOWS}
var
  Attributes: DWORD;
begin
  Attributes := GetFileAttributesW(PWideChar(UnicodeString(APath)));
  Result := (Attributes <> INVALID_FILE_ATTRIBUTES) and
    (Attributes and FILE_ATTRIBUTE_REPARSE_POINT <> 0);
end;
{$ELSE}
var
  Info: stat;
begin
  Result := (fpLstat(APath, Info) = 0) and fpS_ISLNK(Info.st_mode);
end;
{$ENDIF}

{$IFDEF UNIX}
{ Garante que as renomeações da pasta cheguem ao disco. }
procedure FlushFolder(const APath: string);
var
  Handle: cint;
begin
  Handle := fpOpen(APath, O_RDONLY);
  if Handle >= 0 then
  begin
    FileFlush(Handle);
    fpClose(Handle);
  end;
end;
{$ENDIF}

procedure CopyFile(const ASource, ATarget: string);
var
  Source, Target: TFileStream;
  {$IFDEF UNIX}
  Info: stat;
  {$ENDIF}
begin
  Source := TFileStream.Create(ASource, fmOpenRead or fmShareDenyNone);
  try
    Target := TFileStream.Create(ATarget, fmCreate);
    try
      if Source.Size > 0 then
        Target.CopyFrom(Source, Source.Size);
      if not FileFlush(Target.Handle) then
        RaiseLastOSError;
      FileSetDate(Target.Handle, FileGetDate(Source.Handle));
    finally
      Target.Free;
    end;
  finally
    Source.Free;
  end;
  {$IFDEF UNIX}
  if (fpStat(ASource, Info) <> 0) or (fpChmod(ATarget, Info.st_mode and &7777) <> 0) then
    RaiseLastOSError;
  {$ENDIF}
end;

{ Usado somente dentro de WorkFolderName. O que não puder ser apagado, como um
  executável em uso, fica para a próxima vez. }
procedure DeleteTree(const APath: string);
var
  Search: TSearchRec;
  Item: string;
begin
  if SysUtils.FindFirst(APath + DirectorySeparator + '*', faAnyFile, Search) = 0 then
    try
      repeat
        if (Search.Name = '.') or (Search.Name = '..') then
          Continue;
        Item := APath + DirectorySeparator + Search.Name;
        if (Search.Attr and faDirectory <> 0) and not IsLink(Item) then
          DeleteTree(Item)
        else
        begin
          {$IFDEF WINDOWS}
          FileSetAttr(Item, faNormal);
          {$ENDIF}
          SysUtils.DeleteFile(Item);
        end;
      until SysUtils.FindNext(Search) <> 0;
    finally
      SysUtils.FindClose(Search);
    end;
  SysUtils.RemoveDir(APath);
end;

procedure MakeFolder(const APath: string);
begin
  if not ForceDirectories(APath) then
    raise EUpdateInstall.CreateFmt(SNoAccess, [APath]);
end;

function IsProcessRunning(AProcessID: Int64): Boolean;
{$IFDEF WINDOWS}
const
  SYNCHRONIZE_ACCESS = $00100000;
var
  Handle: THandle;
begin
  Handle := OpenProcess(SYNCHRONIZE_ACCESS, False, DWORD(AProcessID));
  if Handle = 0 then
    Exit(GetLastError = ERROR_ACCESS_DENIED); // existe, mas é de outro usuário
  Result := WaitForSingleObject(Handle, 0) = WAIT_TIMEOUT;
  CloseHandle(Handle);
end;
{$ELSE}
begin
  Result := (AProcessID > 0) and
    ((fpKill(TPid(AProcessID), 0) = 0) or (fpGetErrno = ESysEPERM));
end;
{$ENDIF}

{ TOutputStream }

destructor TOutputStream.Destroy;
begin
  FFile.Free;
  inherited Destroy;
end;

function TOutputStream.GetSize: Int64;
begin
  Result := FWritten;
end;

function TOutputStream.Write(const Buffer; Count: LongInt): LongInt;
begin
  Result := Count;
  if Count <= 0 then
    Exit;
  if Assigned(FOwner.OnWait) then
    FOwner.OnWait();
  // O tamanho declarado no índice já foi somado e limitado
  if Count > FLeft then
    raise EUpdateInstall.CreateFmt(SBadSize, [FName]);
  FFile.WriteBuffer(Buffer, Count);
  Dec(FLeft, Count);
  Inc(FWritten, Count);
end;

{ TInputStream }

function TInputStream.Read(var Buffer; Count: LongInt): LongInt;
begin
  if Assigned(FOwner.OnWait) then
    FOwner.OnWait();
  Result := FOwner.FPackage.Read(Buffer, Count);
end;

{ TUpdateInstaller }

constructor TUpdateInstaller.Create(const AFolder, AExecutable: string);
begin
  inherited Create;
  FFolder := IncludeTrailingPathDelimiter(ExpandFileName(AFolder));
  FWorkFolder := FFolder + WorkFolderName + DirectorySeparator;
  FExecutable := AExecutable;
  FFiles := TStringList.Create;
  FFolders := TStringList.Create;
  FNames := TStringList.Create;
end;

destructor TUpdateInstaller.Destroy;
begin
  Unlock;
  FNames.Free;
  FFolders.Free;
  FFiles.Free;
  inherited Destroy;
end;

procedure TUpdateInstaller.BeforeReplace(const AName: string);
begin
end;

{ Trava e diário }

function TUpdateInstaller.TryLock: Boolean;
begin
  try
    FLock := TFileStream.Create(FWorkFolder + 'lock', fmCreate or fmShareExclusive);
    Result := True;
  except
    on EStreamError do // EFOpenError ou EFCreateError, conforme a plataforma
      Result := False;
  end;
end;

procedure TUpdateInstaller.Lock;
begin
  if not TryLock then
    if FileExists(FWorkFolder + 'lock') then
      raise EUpdateInstall.Create(SBusy)
    else
      raise EUpdateInstall.CreateFmt(SNoAccess, [FFolder]);
end;

procedure TUpdateInstaller.Unlock;
begin
  FreeAndNil(FLock);
end;

function TUpdateInstaller.StateFile: string;
begin
  Result := FWorkFolder + 'state.json';
end;

procedure TUpdateInstaller.SaveState(const AState: string; AProcessID: Int64);
var
  Root, Item: TJSONObject;
  Files, Folders: TJSONArray;
  Output: TFileStream;
  Content: RawByteString;
  I: Integer;
begin
  Root := TJSONObject.Create;
  try
    Root.Add('state', AState);
    Root.Add('version', FVersion);
    Root.Add('process', AProcessID);
    Files := TJSONArray.Create;
    Root.Add('files', Files);
    for I := 0 to FFiles.Count - 1 do
    begin
      Item := TJSONObject.Create;
      Files.Add(Item);
      Item.Add('path', FFiles[I]);
      Item.Add('existed', FFiles.Objects[I] <> nil);
    end;
    Folders := TJSONArray.Create;
    Root.Add('folders', Folders);
    for I := 0 to FFolders.Count - 1 do
      Folders.Add(FFolders[I]);
    Content := Root.AsJSON;
  finally
    Root.Free;
  end;

  // Gravado à parte e renomeado: nunca fica pela metade
  Output := TFileStream.Create(StateFile + '.tmp', fmCreate);
  try
    Output.WriteBuffer(Content[1], Length(Content));
    if not FileFlush(Output.Handle) then
      RaiseLastOSError;
  finally
    Output.Free;
  end;
  Replace(StateFile + '.tmp', StateFile);
  {$IFDEF UNIX}
  FlushFolder(FWorkFolder);
  {$ENDIF}
  FState := AState;
  FProcessID := AProcessID;
end;

{ Aceita apenas caminhos relativos, sem "..", formados por nomes simples. }
function IsSafePath(const AName: string): Boolean;
var
  Rest: string;
  Separator: Integer;
begin
  Result := False;
  Rest := AName;
  repeat
    Separator := Pos('/', Rest);
    if Separator = 0 then
      Separator := Length(Rest) + 1;
    if not IsSafeFileName(Copy(Rest, 1, Separator - 1)) then
      Exit;
    Delete(Rest, 1, Separator);
  until Rest = '';
  Result := (AName[Length(AName)] <> '/') and
    (Pos(WorkFolderName + '/', LowerCase(AName) + '/') <> 1);
end;

function TUpdateInstaller.LoadState: Boolean;
var
  Input: TFileStream;
  Data: TJSONData;
  Root, Item: TJSONObject;
  List: TJSONArray;
  I: Integer;
begin
  FFiles.Clear;
  FFolders.Clear;
  Result := FileExists(StateFile);
  if not Result then
    Exit;
  Data := nil;
  try
    try
      Input := TFileStream.Create(StateFile, fmOpenRead or fmShareDenyWrite);
      try
        Data := GetJSON(Input, True);
      finally
        Input.Free;
      end;
      Root := Data as TJSONObject;
      FState := Root.Strings['state'];
      FVersion := Root.Strings['version'];
      FProcessID := Root.Int64s['process'];
      List := Root.Arrays['files'];
      for I := 0 to List.Count - 1 do
      begin
        Item := List.Objects[I];
        if not IsSafePath(Item.Strings['path']) then
          raise EUpdateInstall.CreateFmt(SBadName, [Item.Strings['path']]);
        if Item.Booleans['existed'] then
          FFiles.AddObject(Item.Strings['path'], Self)
        else
          FFiles.Add(Item.Strings['path']);
      end;
      List := Root.Arrays['folders'];
      for I := 0 to List.Count - 1 do
        if IsSafePath(List.Strings[I]) then
          FFolders.Add(List.Strings[I]);
    except
      on E: Exception do
        raise EUpdateInstall.CreateFmt(SBadState, [E.Message]);
    end;
  finally
    Data.Free;
  end;
end;

{ O histórico é só informativo: uma falha nele não afeta a atualização. }
procedure TUpdateInstaller.Log(const AText: string);
var
  Output: TFileStream;
  Line: string;
  FileName: string;
begin
  FileName := FWorkFolder + 'update.log';
  Line := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + ' ' + FVersion + ' ' + AText + LineEnding;
  try
    if FileExists(FileName) then
      Output := TFileStream.Create(FileName, fmOpenReadWrite or fmShareDenyWrite)
    else
      Output := TFileStream.Create(FileName, fmCreate);
    try
      Output.Seek(0, soEnd);
      Output.WriteBuffer(Line[1], Length(Line));
    finally
      Output.Free;
    end;
  except
    on EStreamError do ;
  end;
end;

procedure TUpdateInstaller.Clean;
begin
  DeleteTree(FWorkFolder + NewFolder);
  DeleteTree(FWorkFolder + BackupFolder);
  DeleteTree(FWorkFolder + AsideFolder);
end;

{ Extração }

procedure TUpdateInstaller.OpenPackage(Sender: TObject; var AStream: TStream);
begin
  AStream := FPackage;
end;

procedure TUpdateInstaller.ClosePackage(Sender: TObject; var AStream: TStream);
begin
  AStream := nil; // o pacote continua aberto, e protegido contra troca
end;

{ Valida o índice inteiro antes de extrair qualquer arquivo. }
procedure TUpdateInstaller.CheckPackage(AZip: TUnZipper);
const
  UnixTypeMask = $F000;
  UnixFolder = $4000;
  UnixFile = $8000;
  MadeByUnix = 3;
var
  Seen: TStringList;
  Entry: TFullZipFileEntry;
  RawName: UTF8String;
  Name, Shown: string;
  Total: Int64;
  FileType: LongWord;
  IsFolder: Boolean;
  I: Integer;
begin
  FNames.Clear;
  FFiles.Clear;
  SetLength(FSizes, AZip.Entries.Count);
  if AZip.Entries.Count > MaxEntries then
    raise EUpdateInstall.Create(STooLarge);
  Total := 0;
  Seen := TStringList.Create;
  try
    Seen.CaseSensitive := False; // "A" e "a" são o mesmo arquivo no Windows
    Seen.Sorted := True;
    for I := 0 to AZip.Entries.Count - 1 do
    begin
      Entry := AZip.Entries[I];
      RawName := Entry.UTF8ArchiveFileName;
      Shown := Copy(RawName, 1, 100);
      if UTF8Encode(UTF8Decode(RawName)) <> RawName then
        raise EUpdateInstall.CreateFmt(SBadName, [Shown]); // acentos sem UTF-8
      // Alguns compactadores do Windows usam a barra invertida
      Name := StringReplace(string(RawName), '\', '/', [rfReplaceAll]);
      IsFolder := (Name <> '') and (Name[Length(Name)] = '/');
      if IsFolder then
        SetLength(Name, Length(Name) - 1);
      if (Name = '') or not IsSafePath(Name) then
        raise EUpdateInstall.CreateFmt(SBadName, [Shown]);

      if Entry.IsLink then
        raise EUpdateInstall.CreateFmt(SLink, [Shown]);
      if Entry.OS = MadeByUnix then
      begin
        FileType := Entry.Attributes and UnixTypeMask; // zero: não informado
        if (FileType <> 0) and ((IsFolder and (FileType <> UnixFolder)) or
          (not IsFolder and (FileType <> UnixFile))) then
          raise EUpdateInstall.CreateFmt(SBadName, [Shown]);
      end;

      if Seen.IndexOf(Name) >= 0 then
        raise EUpdateInstall.CreateFmt(SDuplicate, [Shown]);
      Seen.Add(Name);

      if IsFolder then
      begin
        FNames.Add('');
        FSizes[I] := 0;
        Continue;
      end;
      FNames.Add(Name);
      FFiles.Add(Name);
      FSizes[I] := Entry.Size;
      if (Entry.Size < 0) or ((FMaxSize > 0) and (Entry.Size > FMaxSize - Total)) then
        raise EUpdateInstall.Create(STooLarge);
      Total := Total + Entry.Size;
    end;
  finally
    Seen.Free;
  end;

  FFiles.CaseSensitive := {$IFDEF WINDOWS}False{$ELSE}True{$ENDIF};
  I := FFiles.IndexOf(FExecutable);
  if I < 0 then
    raise EUpdateInstall.CreateFmt(SNoExecutable, [FExecutable]);
  FFiles.Move(I, FFiles.Count - 1); // por último: até lá, a versão antiga inicia
end;

{ O item já foi reescrito com o nome do cabeçalho local, que não é confiável:
  vale o nome validado no índice. }
procedure TUpdateInstaller.CreateOutput(Sender: TObject; var AStream: TStream;
  AItem: TFullZipFileEntry);
var
  Output: TOutputStream;
  Target: string;
begin
  Output := TOutputStream.Create;
  AStream := Output;
  Output.FOwner := Self;
  Output.FName := FNames[AItem.Index];
  Output.FLeft := FSizes[AItem.Index];
  if Output.FName = '' then
    Exit;
  Target := FWorkFolder + NewFolder + DirectorySeparator + NativePath(Output.FName);
  MakeFolder(ExtractFileDir(Target));
  Output.FFile := TFileStream.Create(Target, fmCreate);
end;

procedure TUpdateInstaller.Extract;
var
  Zip: TUnZipper;
  Staged: TFileStream;
  {$IFDEF UNIX}
  Info: stat;
  {$ENDIF}
  Path: string;
  I: Integer;
begin
  Zip := TUnZipper.Create;
  try
    Zip.OnOpenInputStream := @OpenPackage;
    Zip.OnCloseInputStream := @ClosePackage;
    Zip.OnCreateStream := @CreateOutput;
    try
      Zip.Examine;
      CheckPackage(Zip);
      CheckTargets;
      Zip.UnZipAllFiles;
    except
      on E: EZipError do
        raise EUpdateInstall.CreateFmt(SBadZip, [E.Message]);
      on E: EReadError do
        raise EUpdateInstall.CreateFmt(SBadZip, [E.Message]);
    end;

    for I := 0 to FNames.Count - 1 do
    begin
      if FNames[I] = '' then
        Continue;
      Path := FWorkFolder + NewFolder + DirectorySeparator + NativePath(FNames[I]);
      // A unit de ZIP não confere arquivos armazenados sem compressão
      Staged := TFileStream.Create(Path, fmOpenReadWrite or fmShareDenyWrite);
      try
        if Staged.Size <> FSizes[I] then
          raise EUpdateInstall.CreateFmt(SBadSize, [FNames[I]]);
        if not FileFlush(Staged.Handle) then
          RaiseLastOSError;
      finally
        Staged.Free;
      end;
      {$IFDEF UNIX}
      // Mantém as permissões do arquivo substituído. Em arquivos novos, aceita só
      // a de execução
      if fpStat(FFolder + NativePath(FNames[I]), Info) = 0 then
        fpChmod(Path, Info.st_mode and &777)
      else if (Zip.Entries[I].OS = 3) and (Zip.Entries[I].Attributes and &111 <> 0) then
        fpChmod(Path, &755)
      else
        fpChmod(Path, &644);
      {$ENDIF}
    end;
  finally
    Zip.Free;
  end;
end;

{ Preenche o diário com o que já existe e recusa destinos inesperados. }
procedure TUpdateInstaller.CheckTargets;
var
  Name, Parent, Path: string;
  I, J: Integer;
begin
  FFolders.Clear;
  for I := 0 to FFiles.Count - 1 do
  begin
    Name := FFiles[I];
    for J := 1 to Length(Name) do
      if Name[J] = '/' then
      begin
        Parent := Copy(Name, 1, J - 1);
        Path := FFolder + NativePath(Parent);
        if IsLink(Path) or FileExists(Path) and not DirectoryExists(Path) then
          raise EUpdateInstall.CreateFmt(SNotRegular, [Path]);
        if not DirectoryExists(Path) and (FFolders.IndexOf(Parent) < 0) then
          FFolders.Add(Parent);
      end;
    Path := FFolder + NativePath(Name);
    if IsLink(Path) or DirectoryExists(Path) then
      raise EUpdateInstall.CreateFmt(SNotRegular, [Path]);
    if FileExists(Path) then
      FFiles.Objects[I] := Self
    else
      FFiles.Objects[I] := nil;
  end;
end;

procedure TUpdateInstaller.BackUp;
var
  Target: string;
  I: Integer;
begin
  for I := 0 to FFiles.Count - 1 do
    if FFiles.Objects[I] <> nil then
    begin
      if Assigned(FOnWait) then
        FOnWait();
      Target := FWorkFolder + BackupFolder + DirectorySeparator + NativePath(FFiles[I]);
      MakeFolder(ExtractFileDir(Target));
      CopyFile(FFolder + NativePath(FFiles[I]), Target);
    end;
end;

{ Troca }

function TUpdateInstaller.AsideName: string;
begin
  MakeFolder(FWorkFolder + AsideFolder);
  repeat
    Inc(FAsideCount);
    Result := FWorkFolder + AsideFolder + DirectorySeparator + IntToStr(FAsideCount);
  until not FileExists(Result);
end;

{$IFDEF WINDOWS}
const
  MOVEFILE_WRITE_THROUGH = $8;    // ausente na unit Windows do FPC 3.2.2
  Attempts = 20;                  // um antivírus pode reter o arquivo por instantes
  RetryDelay = 100;

function MoveTo(const ASource, ATarget: string; AFlags: DWORD): Boolean;
begin
  Result := MoveFileExW(PWideChar(UnicodeString(ASource)),
    PWideChar(UnicodeString(ATarget)), AFlags or MOVEFILE_WRITE_THROUGH);
end;

{ A troca direta é atômica, mas o Windows a recusa se o arquivo estiver em uso.
  Um executável em uso, porém, pode ser renomeado. }
procedure TUpdateInstaller.Replace(const ASource, ATarget: string);
var
  Aside: string;
  Code: DWORD;
  I: Integer;
begin
  for I := 1 to Attempts do
  begin
    if MoveTo(ASource, ATarget, MOVEFILE_REPLACE_EXISTING) then
      Exit;
    Code := GetLastError;
    if FileExists(ATarget) then
    begin
      Aside := AsideName;
      if MoveTo(ATarget, Aside, 0) then
      begin
        if MoveTo(ASource, ATarget, 0) then
          Exit;
        Code := GetLastError;
        MoveTo(Aside, ATarget, 0);
      end;
    end;
    Sleep(RetryDelay);
  end;
  raise EUpdateInstall.CreateFmt(SCannotReplace, [ATarget, SysErrorMessage(Code)]);
end;

procedure TUpdateInstaller.Remove(const ATarget: string);
var
  Code: DWORD;
  I: Integer;
begin
  for I := 1 to Attempts do
  begin
    if SysUtils.DeleteFile(ATarget) or MoveTo(ATarget, AsideName, 0) then
      Exit;
    Code := GetLastError;
    Sleep(RetryDelay);
  end;
  raise EUpdateInstall.CreateFmt(SCannotReplace, [ATarget, SysErrorMessage(Code)]);
end;
{$ELSE}
procedure TUpdateInstaller.Replace(const ASource, ATarget: string);
begin
  if fpRename(ASource, ATarget) <> 0 then
    raise EUpdateInstall.CreateFmt(SCannotReplace, [ATarget, SysErrorMessage(fpGetErrno)]);
end;

procedure TUpdateInstaller.Remove(const ATarget: string);
begin
  if fpUnlink(ATarget) <> 0 then
    raise EUpdateInstall.CreateFmt(SCannotReplace, [ATarget, SysErrorMessage(fpGetErrno)]);
end;
{$ENDIF}

procedure TUpdateInstaller.ReplaceAll;
var
  Target: string;
  I: Integer;
begin
  for I := 0 to FFolders.Count - 1 do
    MakeFolder(FFolder + NativePath(FFolders[I]));
  for I := 0 to FFiles.Count - 1 do
  begin
    BeforeReplace(FFiles[I]);
    Target := FFolder + NativePath(FFiles[I]);
    Replace(FWorkFolder + NewFolder + DirectorySeparator + NativePath(FFiles[I]), Target);
    {$IFDEF UNIX}
    FlushFolder(ExtractFileDir(Target));
    {$ENDIF}
  end;
  BeforeReplace('');
  // Um antivírus pode retirar um arquivo logo depois da troca
  for I := 0 to FFiles.Count - 1 do
    if not FileExists(FFolder + NativePath(FFiles[I])) then
      raise EUpdateInstall.CreateFmt(SBadSize, [FFiles[I]]);
end;

{ Pode ser repetido se for interrompido. O que ainda está em "new" não chegou a
  ser trocado; o que já saiu de "backup" já foi restaurado. }
procedure TUpdateInstaller.Restore(const AReason: string);
var
  Target, Staged, Saved, FirstError: string;
  I: Integer;
begin
  FReason := AReason;
  FirstError := '';
  for I := FFiles.Count - 1 downto 0 do
    try
      Target := FFolder + NativePath(FFiles[I]);
      Staged := FWorkFolder + NewFolder + DirectorySeparator + NativePath(FFiles[I]);
      Saved := FWorkFolder + BackupFolder + DirectorySeparator + NativePath(FFiles[I]);
      if FileExists(Staged) and (FileExists(Target) or (FFiles.Objects[I] = nil)) then
        Continue;
      if FFiles.Objects[I] = nil then
      begin
        if FileExists(Target) then
          Remove(Target);
      end
      else if FileExists(Saved) then
        Replace(Saved, Target)
      else if not FileExists(Target) then
        raise EUpdateInstall.CreateFmt(SCannotReplace, [Target, SysErrorMessage(2)]);
    except
      on E: Exception do
        if FirstError = '' then
          FirstError := E.Message;
    end;
  if FirstError <> '' then
  begin
    FReason := Format(SNotRestored, [AReason, FirstError]);
    Log(FReason);
    raise EUpdateInstall.Create(FReason);
  end;

  for I := FFolders.Count - 1 downto 0 do
    SysUtils.RemoveDir(FFolder + NativePath(FFolders[I])); // só remove se estiver vazia
  {$IFDEF UNIX}
  FlushFolder(FFolder);
  {$ENDIF}
  SysUtils.DeleteFile(StateFile);
  FReason := Format(SRestored, [AReason]);
  Log(FReason);
  Clean;
end;

{ Operações }

procedure TUpdateInstaller.Apply(const APackage, ASHA256, AVersion: string);
var
  Input: TInputStream;
begin
  if not DirectoryExists(FWorkFolder) and not CreateDir(FWorkFolder) then
    raise EUpdateInstall.CreateFmt(SNoAccess, [FFolder]);
  Lock;
  try
    if FileExists(StateFile) then
      raise EUpdateInstall.Create(SPending);
    Clean;
    try
      // Aberto uma única vez: o que é conferido é o que será extraído
      FPackage := TFileStream.Create(APackage, fmOpenRead or fmShareDenyWrite);
      try
        Input := TInputStream.Create;
        try
          Input.FOwner := Self;
          if not IsSHA256Hex(ASHA256) or
            (DigestToHex(SHA256Stream(Input)) <> LowerCase(ASHA256)) then
            raise EUpdateInstall.Create(SBadHash);
        finally
          Input.Free;
        end;
        Extract;
      finally
        FreeAndNil(FPackage);
      end;
      BackUp;
    except
      Clean; // nada foi trocado
      raise;
    end;

    FVersion := AVersion;
    SaveState(StateApplying, GetProcessID);
    try
      ReplaceAll;
      SaveState(StateApplied, GetProcessID);
    except
      on E: Exception do
      begin
        Restore(E.Message);
        raise EUpdateInstall.Create(FReason);
      end;
    end;
    Log('applied');
  finally
    Unlock;
  end;
end;

function TUpdateInstaller.CheckStartup: TUpdateOutcome;
begin
  Result := uoNone;
  FReason := '';
  // Com a trava de outro processo, uma atualização está em andamento
  if not DirectoryExists(FWorkFolder) or not TryLock then
    Exit;
  try
    if not LoadState then
    begin
      Clean;
      Exit;
    end;
    if FProcessID = GetProcessID then
    begin
      if FState = StateStarted then
        Result := uoFirstRun;
      Exit;
    end;
    if FState = StateApplied then
    begin
      SaveState(StateStarted, GetProcessID);
      Exit(uoFirstRun);
    end;
    if (FState = StateStarted) and IsProcessRunning(FProcessID) then
      Exit; // segunda instância, com a primeira ainda por confirmar
    try
      if FState = StateApplying then
        Restore(SInterrupted)
      else
        Restore(SNotConfirmed);
      Result := uoRolledBack;
    except
      on EUpdateInstall do
        Result := uoRollbackFailed;
    end;
  finally
    Unlock;
  end;
end;

function TUpdateInstaller.Confirm: Boolean;
begin
  Result := False;
  if not FileExists(StateFile) then
    Exit;
  Lock;
  try
    if not LoadState or (FState <> StateStarted) then
      Exit;
    // A partir daqui, a versão anterior não será mais restaurada
    if not SysUtils.DeleteFile(StateFile) then
      raise EUpdateInstall.CreateFmt(SNoAccess, [FFolder]);
    Log('confirmed');
    Clean;
    Result := True;
  finally
    Unlock;
  end;
end;

function TUpdateInstaller.Rollback(const AReason: string): Boolean;
begin
  Result := False;
  if not FileExists(StateFile) then
    Exit;
  Lock;
  try
    if not LoadState then
      Exit;
    Restore(AReason);
    Result := True;
  finally
    Unlock;
  end;
end;

function TUpdateInstaller.Restart(AWait: Integer): Boolean;
const
  WaitSlice = 50;
var
  Child: TProcess;
  Start: QWord;
begin
  Result := True;
  Child := TProcess.Create(nil);
  try
    Child.Executable := FFolder + FExecutable;
    Child.CurrentDirectory := FFolder;
    Child.InheritHandles := False;
    try
      Child.Execute;
    except
      on E: EProcess do
      begin
        FReason := Format(SCannotStart, [E.Message]);
        Rollback(FReason);
        Exit(False);
      end;
    end;

    Start := GetTickCount64;
    while (AWait > 0) and FileExists(StateFile) and
      (GetTickCount64 - Start < QWord(AWait)) do
    begin
      if not Child.Running then
      begin
        // Pode ter confirmado e terminado entre as duas verificações
        Result := not Rollback(SNotConfirmed);
        Exit;
      end;
      Sleep(WaitSlice);
    end;
  finally
    Child.Free;
  end;
end;

end.
