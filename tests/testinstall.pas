{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit TestInstall;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, zipper, fpcunit, testregistry, LazUpdate.Crypto, LazUpdate.Version,
  LazUpdate.Installer, LazUpdateManager, TestDownload;

type
  { Falha ao chegar ao arquivo indicado. }
  TFailingInstaller = class(TUpdateInstaller)
  public
    FailAt: string;
    Fail: Boolean;
  protected
    procedure BeforeReplace(const AName: string); override;
  end;

  { Uma aplicação falsa em FFolder/app: "app.exe", "dados/a.txt" e "extra.txt". }
  TInstallTestCase = class(TDownloadTestCase)
  protected
    FApp, FPackage: string;
    FContents: TFPList;
    FZip: TZipper;
    procedure SetUp; override;
    procedure TearDown; override;
    procedure Put(const AName, AText: string);
    function Get(const AName: string): string;
    procedure Pack(const AName, AText: string);
    procedure SavePackage;
    procedure PatchPackage(const AOld, ANew: RawByteString);
    procedure StandardPackage(const AExecutable: string = 'app.exe');
    function Hash: string;
    procedure CheckOldVersion;
    procedure CheckNewVersion;
    procedure CheckNoPending;
    procedure PretendOtherProcess;
  end;

  TTestInstaller = class(TInstallTestCase)
  private
    FInstaller: TFailingInstaller;
    FWaitCount: Integer;
    procedure Apply;
    procedure CheckRejected(const AReason: string);
    procedure CancelOnWait;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AppliesPackage;
    procedure WrongHashIsRejected;
    procedure InvalidZipIsRejected;
    procedure UnsafePathsAreRejected;
    procedure LocalHeaderNameIsIgnored;
    procedure SymbolicLinkIsRejected;
    procedure DuplicateIsRejected;
    procedure MissingExecutableIsRejected;
    procedure SizeLimitIsEnforced;
    procedure WrongDeclaredSizeIsRejected;
    procedure AcceptsBackslashAndAccents;
    procedure FolderInPlaceOfFileIsRejected;
    procedure FailureAtEachStepRestores;
    procedure InterruptionAtEachStepRestores;
    procedure CancelChangesNothing;
    procedure SecondUpdateNeedsConfirmation;
    procedure ConfirmedVersionStays;
    procedure UnconfirmedVersionIsUndone;
    procedure RunningInstanceIsRespected;
    procedure ConcurrentOperationIsRefused;
    procedure RollbackOnRequest;
    procedure CorruptStateIsReported;
    procedure FileInUse;
    procedure ReadOnlyFolder;
    procedure KeepsPermissions;
  end;

  TTestManagerInstall = class(TInstallTestCase)
  private
    FManager: TLazUpdateManager;
    FApplied, FErrors: Integer;
    procedure Applied(Sender: TObject);
    procedure ApplyError(Sender: TObject; const ErrorMessage: string);
    procedure PublishUpdate;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure CompleteCycle;
    procedure AppliesInBackground;
    procedure RequiresManifest;
    procedure ChangedPackageIsRejected;
    procedure RollbackUpdate;
  end;

implementation

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF} Forms;

{ TFailingInstaller }

procedure TFailingInstaller.BeforeReplace(const AName: string);
begin
  if Fail and (AName = FailAt) then
    raise EUpdateInstall.Create('falha simulada');
end;

{ TInstallTestCase }

procedure DeleteAll(const APath: string);
var
  Search: TSearchRec;
begin
  {$IFDEF UNIX}
  fpChmod(APath, &755);
  {$ENDIF}
  if FindFirst(APath + '/*', faAnyFile, Search) = 0 then
  begin
    repeat
      if (Search.Name <> '.') and (Search.Name <> '..') then
        if Search.Attr and faDirectory <> 0 then
          DeleteAll(APath + '/' + Search.Name)
        else
          DeleteFile(APath + '/' + Search.Name);
    until FindNext(Search) <> 0;
    FindClose(Search);
  end;
  RemoveDir(APath);
end;

procedure TInstallTestCase.SetUp;
begin
  inherited SetUp;
  FApp := FFolder + '/app';
  FPackage := FFolder + '/pacote.zip';
  FContents := TFPList.Create;
  FZip := TZipper.Create;
  Put('app.exe', 'exe 1');
  Put('dados/a.txt', 'a 1');
  Put('extra.txt', 'da aplicação');
end;

procedure TInstallTestCase.TearDown;
var
  I: Integer;
begin
  FZip.Free;
  for I := 0 to FContents.Count - 1 do
    TObject(FContents[I]).Free;
  FContents.Free;
  DeleteAll(FApp);
  DeleteFile(FPackage);
  inherited TearDown;
end;

procedure TInstallTestCase.Put(const AName, AText: string);
var
  Output: TFileStream;
begin
  ForceDirectories(ExtractFileDir(FApp + '/' + AName));
  Output := TFileStream.Create(FApp + '/' + AName, fmCreate);
  try
    if AText <> '' then
      Output.WriteBuffer(AText[1], Length(AText));
  finally
    Output.Free;
  end;
end;

function TInstallTestCase.Get(const AName: string): string;
var
  Input: TStringStream;
begin
  if not FileExists(FApp + '/' + AName) then
    Exit('(não existe)');
  Input := TStringStream.Create('');
  try
    Input.LoadFromFile(FApp + '/' + AName);
    Result := Input.DataString;
  finally
    Input.Free;
  end;
end;

procedure TInstallTestCase.Pack(const AName, AText: string);
var
  Content: TStringStream;
begin
  Content := TStringStream.Create(AText);
  FContents.Add(Content);
  FZip.Entries.AddFileEntry(Content, AName);
end;

procedure TInstallTestCase.SavePackage;
begin
  FZip.FileName := FPackage;
  FZip.UseLanguageEncoding := True;
  FZip.ZipAllFiles;
  FZip.Clear;
end;

{ Troca todas as ocorrências, para criar pacotes que a TZipper não criaria. }
procedure TInstallTestCase.PatchPackage(const AOld, ANew: RawByteString);
var
  Content: TMemoryStream;
  I, Count: Integer;
begin
  AssertEquals(Length(AOld), Length(ANew));
  Count := 0;
  Content := TMemoryStream.Create;
  try
    Content.LoadFromFile(FPackage);
    for I := 0 to Content.Size - Length(AOld) do
      if CompareByte((Content.Memory + I)^, AOld[1], Length(AOld)) = 0 then
      begin
        Move(ANew[1], (Content.Memory + I)^, Length(ANew));
        Inc(Count);
      end;
    Content.SaveToFile(FPackage);
  finally
    Content.Free;
  end;
  AssertTrue('nada alterado no pacote', Count > 0);
end;

procedure TInstallTestCase.StandardPackage(const AExecutable: string);
begin
  Pack(AExecutable, 'exe 2');
  Pack('dados/a.txt', 'a 2');
  Pack('dados/novo/b.txt', 'b 2');
  Pack('vazio.txt', '');
  SavePackage;
end;

function TInstallTestCase.Hash: string;
var
  Input: TFileStream;
begin
  Input := TFileStream.Create(FPackage, fmOpenRead);
  try
    Result := DigestToHex(SHA256Stream(Input));
  finally
    Input.Free;
  end;
end;

procedure TInstallTestCase.CheckOldVersion;
begin
  AssertEquals('exe 1', Get('app.exe'));
  AssertEquals('a 1', Get('dados/a.txt'));
  AssertEquals('da aplicação', Get('extra.txt'));
  AssertEquals('(não existe)', Get('dados/novo/b.txt'));
  AssertEquals('(não existe)', Get('vazio.txt'));
  AssertFalse('pasta nova', DirectoryExists(FApp + '/dados/novo'));
end;

procedure TInstallTestCase.CheckNewVersion;
begin
  AssertEquals('exe 2', Get('app.exe'));
  AssertEquals('a 2', Get('dados/a.txt'));
  AssertEquals('da aplicação', Get('extra.txt'));
  AssertEquals('b 2', Get('dados/novo/b.txt'));
  AssertEquals('', Get('vazio.txt'));
end;

procedure TInstallTestCase.CheckNoPending;
begin
  AssertFalse('diário', FileExists(FApp + '/.lazupdate/state.json'));
  AssertFalse('new', DirectoryExists(FApp + '/.lazupdate/new'));
  AssertFalse('backup', DirectoryExists(FApp + '/.lazupdate/backup'));
  AssertFalse('old', DirectoryExists(FApp + '/.lazupdate/old'));
end;

{ O diário passa a pertencer a um processo que não existe mais. }
procedure TInstallTestCase.PretendOtherProcess;
var
  Text, Changed: string;
begin
  Text := Get('.lazupdate/state.json');
  Changed := StringReplace(Text, '"process" : ' + IntToStr(GetProcessID),
    '"process" : 2000000000', []);
  AssertTrue('processo no diário: ' + Text, Changed <> Text);
  Put('.lazupdate/state.json', Changed);
end;

{ TTestInstaller }

procedure TTestInstaller.SetUp;
begin
  inherited SetUp;
  FInstaller := TFailingInstaller.Create(FApp, 'app.exe');
  FWaitCount := 0;
end;

procedure TTestInstaller.TearDown;
begin
  FreeAndNil(FInstaller);
  inherited TearDown;
end;

procedure TTestInstaller.Apply;
begin
  FInstaller.Apply(FPackage, Hash, '2.0');
end;

procedure TTestInstaller.CheckRejected(const AReason: string);
begin
  try
    Apply;
  except
    on E: EUpdateInstall do
    begin
      CheckOldVersion;
      CheckNoPending;
      Exit;
    end;
  end;
  Fail('pacote aceito: ' + AReason);
end;

procedure TTestInstaller.CancelOnWait;
begin
  Inc(FWaitCount);
  if FWaitCount >= 5 then
    Abort;
end;

procedure TTestInstaller.AppliesPackage;
begin
  StandardPackage;
  Apply;
  CheckNewVersion;
  AssertTrue(FileExists(FApp + '/.lazupdate/state.json'));
  AssertEquals('exe 1', Get('.lazupdate/backup/app.exe'));
end;

procedure TTestInstaller.WrongHashIsRejected;
var
  Bad: string;

  procedure Check(const AHash: string);
  begin
    try
      FInstaller.Apply(FPackage, AHash, '2.0');
    except
      on EUpdateInstall do
      begin
        CheckOldVersion;
        Exit;
      end;
    end;
    Fail('hash aceito: ' + AHash);
  end;

begin
  StandardPackage;
  Bad := Hash;
  if Bad[1] = '0' then
    Bad[1] := '1'
  else
    Bad[1] := '0';
  Check(Bad);
  Check('');
end;

procedure TTestInstaller.InvalidZipIsRejected;
var
  Output: TStringStream;
begin
  Output := TStringStream.Create('isto não é um zip');
  try
    Output.SaveToFile(FPackage);
  finally
    Output.Free;
  end;
  CheckRejected('não é zip');
end;

procedure TTestInstaller.UnsafePathsAreRejected;

  procedure Check(const AName: string);
  begin
    Pack('app.exe', 'exe 2');
    Pack(StringOfChar('x', Length(AName)), 'invasor');
    SavePackage;
    PatchPackage(StringOfChar('x', Length(AName)), AName);
    CheckRejected(AName);
    AssertFalse(AName, FileExists(FFolder + '/fora.txt'));
  end;

begin
  Check('../fora.txt');
  Check('..\fora.txt');
  Check('dados/../../fora.txt');
  Check('dados/..\../fora.txt');
  Check('/fora.txt');
  Check('\\servidor\x');
  Check('C:\fora.txt');
  Check('C:fora.txt');
  Check('./fora.txt');
  Check('dados//fora.txt');
  Check('dados/con.txt');
  Check('fora.txt:fluxo');
  Check('fora.txt.');
  Check('a'#0'b.txt');
  Check('.lazupdate/state.json');
  Check('.LazUpdate\state.json');
  Check('caf'#$E9'.txt'); // acento sem UTF-8
end;

{ O índice tem um nome inofensivo, e o cabeçalho do arquivo, um malicioso. }
procedure TTestInstaller.LocalHeaderNameIsIgnored;
var
  Content: TMemoryStream;
  I: Integer;
const
  Good: string = 'vazio.txt!!';
  Evil: string = '../fora.txt';
begin
  Pack('app.exe', 'exe 2');
  Pack(Good, 'conteudo');
  SavePackage;
  Content := TMemoryStream.Create;
  try
    Content.LoadFromFile(FPackage);
    for I := 0 to Content.Size - Length(Good) do
      if CompareByte((Content.Memory + I)^, Good[1], Length(Good)) = 0 then
      begin
        Move(Evil[1], (Content.Memory + I)^, Length(Evil));
        Break; // só a primeira ocorrência, no cabeçalho local
      end;
    Content.SaveToFile(FPackage);
  finally
    Content.Free;
  end;
  Apply;
  AssertFalse(FileExists(FFolder + '/fora.txt'));
  AssertEquals('conteudo', Get(Good));
end;

procedure TTestInstaller.SymbolicLinkIsRejected;
var
  Content: TMemoryStream;
  Header: PByte;
  I: Integer;
begin
  Pack('app.exe', 'exe 2');
  Pack('link', '/etc/passwd');
  SavePackage;
  Content := TMemoryStream.Create;
  try
    Content.LoadFromFile(FPackage);
    for I := 0 to Content.Size - 46 do
    begin
      Header := Content.Memory + I;
      if PLongWord(Header)^ = NtoLE(LongWord($02014B50)) then
      begin
        Header[5] := 3; // criado no Unix
        PLongWord(Header + 38)^ := NtoLE(LongWord($A1FF0000)); // link, 0777
      end;
    end;
    Content.SaveToFile(FPackage);
  finally
    Content.Free;
  end;
  CheckRejected('link');
end;

procedure TTestInstaller.DuplicateIsRejected;
begin
  Pack('app.exe', 'exe 2');
  Pack('b.txt', '1');
  Pack('B.txt', '2');
  SavePackage;
  CheckRejected('repetido');
end;

procedure TTestInstaller.MissingExecutableIsRejected;
begin
  Pack('app-2.0/app.exe', 'exe 2');
  SavePackage;
  CheckRejected('sem executável na raiz');
end;

procedure TTestInstaller.SizeLimitIsEnforced;
begin
  Pack('app.exe', 'exe 2');
  Pack('grande.txt', StringOfChar('0', 100000));
  SavePackage;
  FInstaller.MaxSize := 100004;
  CheckRejected('limite');
  FInstaller.MaxSize := 100005;
  Apply;
end;

{ O índice declara menos do que o arquivo contém. }
procedure TTestInstaller.WrongDeclaredSizeIsRejected;
begin
  Pack('app.exe', 'exe 2');
  Pack('grande.txt', StringOfChar('0', 100000));
  SavePackage;
  PatchPackage(#$A0#$86#$01#$00, #$10#$00#$00#$00);
  CheckRejected('tamanho');
end;

procedure TTestInstaller.AcceptsBackslashAndAccents;
begin
  Pack('app.exe', 'exe 2');
  Pack('dados/a.txt', 'a 2');
  Pack('ação/日本.txt', 'unicode');
  SavePackage;
  PatchPackage('dados/a.txt', 'dados\a.txt');
  Apply;
  AssertEquals('a 2', Get('dados/a.txt'));
  AssertEquals('unicode', Get('ação/日本.txt'));
end;

procedure TTestInstaller.FolderInPlaceOfFileIsRejected;
begin
  Pack('app.exe', 'exe 2');
  Pack('dados', 'arquivo');
  SavePackage;
  CheckRejected('pasta no destino');
  Pack('app.exe', 'exe 2');
  Pack('extra.txt/b.txt', 'arquivo');
  SavePackage;
  CheckRejected('arquivo no lugar da pasta');
end;

const
  Steps: array[0..4] of string = ('dados/a.txt', 'dados/novo/b.txt', 'vazio.txt',
    'app.exe', '');

procedure TTestInstaller.FailureAtEachStepRestores;
var
  Step: string;
begin
  StandardPackage;
  FInstaller.Fail := True;
  for Step in Steps do
  begin
    FInstaller.FailAt := Step;
    CheckRejected(Step);
    AssertTrue(FInstaller.Reason, Pos('falha simulada', FInstaller.Reason) = 1);
  end;
  FInstaller.Fail := False;
  Apply;
  CheckNewVersion;
end;

{ Reconstrói o que uma queda de energia deixaria em cada etapa. }
procedure TTestInstaller.InterruptionAtEachStepRestores;
var
  Step, I: Integer;
  Other: TUpdateInstaller;
begin
  for Step := 0 to High(Steps) do
  begin
    StandardPackage;
    Apply;
    // Devolve a "new" o que ainda não teria sido trocado
    for I := High(Steps) - 1 downto Step do
    begin
      ForceDirectories(ExtractFileDir(FApp + '/.lazupdate/new/' + Steps[I]));
      AssertTrue(RenameFile(FApp + '/' + Steps[I], FApp + '/.lazupdate/new/' + Steps[I]));
      if Steps[I] = 'app.exe' then
        Put('app.exe', 'exe 1');
      if Steps[I] = 'dados/a.txt' then
        Put('dados/a.txt', 'a 1');
    end;
    // Na última etapa, o original já tinha saído, e o novo ainda não entrara
    if Steps[Step] = 'app.exe' then
      DeleteFile(FApp + '/app.exe');
    PretendOtherProcess;
    Put('.lazupdate/state.json', StringReplace(Get('.lazupdate/state.json'),
      'applied', 'applying', []));

    Other := TUpdateInstaller.Create(FApp, 'app.exe');
    try
      AssertTrue('etapa ' + IntToStr(Step), Other.CheckStartup = uoRolledBack);
      CheckOldVersion;
      CheckNoPending;
      AssertTrue(Other.CheckStartup = uoNone);
    finally
      Other.Free;
    end;
  end;
end;

procedure TTestInstaller.CancelChangesNothing;
begin
  StandardPackage;
  FInstaller.OnWait := @CancelOnWait;
  try
    Apply;
    Fail('não foi cancelado');
  except
    on EAbort do ;
  end;
  CheckOldVersion;
  CheckNoPending;
end;

procedure TTestInstaller.SecondUpdateNeedsConfirmation;
begin
  StandardPackage;
  Apply;
  try
    Apply;
  except
    on EUpdateInstall do
    begin
      CheckNewVersion;
      AssertEquals('backup preservado', 'exe 1', Get('.lazupdate/backup/app.exe'));
      Exit;
    end;
  end;
  Fail('segunda atualização aceita');
end;

procedure TTestInstaller.ConfirmedVersionStays;
begin
  StandardPackage;
  Apply;
  AssertTrue('a versão antiga não é a primeira execução', FInstaller.CheckStartup = uoNone);
  AssertFalse('a versão antiga não confirma', FInstaller.Confirm);
  PretendOtherProcess;
  AssertTrue(FInstaller.CheckStartup = uoFirstRun);
  AssertTrue('repetido no mesmo processo', FInstaller.CheckStartup = uoFirstRun);
  AssertTrue(FInstaller.Confirm);
  AssertFalse(FInstaller.Confirm);
  CheckNoPending;
  AssertTrue(FInstaller.CheckStartup = uoNone);
  CheckNewVersion;
end;

procedure TTestInstaller.UnconfirmedVersionIsUndone;
begin
  StandardPackage;
  Apply;
  PretendOtherProcess;
  AssertTrue(FInstaller.CheckStartup = uoFirstRun);
  PretendOtherProcess; // terminou sem confirmar
  AssertTrue(FInstaller.CheckStartup = uoRolledBack);
  AssertTrue(FInstaller.Reason <> '');
  CheckOldVersion;
  CheckNoPending;
end;

{ Uma segunda instância não desfaz a atualização que a primeira avalia. }
procedure TTestInstaller.RunningInstanceIsRespected;
var
  Text: string;
begin
  StandardPackage;
  Apply;
  PretendOtherProcess;
  AssertTrue(FInstaller.CheckStartup = uoFirstRun);
  Text := Get('.lazupdate/state.json');
  // Um processo vivo que não é este: o de sistema do Windows ou o init
  Put('.lazupdate/state.json', StringReplace(Text, IntToStr(GetProcessID),
    {$IFDEF WINDOWS}'4'{$ELSE}'1'{$ENDIF}, []));
  AssertTrue(FInstaller.CheckStartup = uoNone);
  CheckNewVersion;
end;

procedure TTestInstaller.ConcurrentOperationIsRefused;
var
  Lock: TFileStream;
begin
  StandardPackage;
  Apply;
  PretendOtherProcess;
  Lock := TFileStream.Create(FApp + '/.lazupdate/lock', fmCreate or fmShareExclusive);
  try
    AssertTrue(FInstaller.CheckStartup = uoNone);
    try
      Apply;
      Fail('operação simultânea aceita');
    except
      on EUpdateInstall do ;
    end;
  finally
    Lock.Free;
  end;
  AssertTrue(FInstaller.CheckStartup = uoFirstRun);
end;

procedure TTestInstaller.RollbackOnRequest;
begin
  AssertFalse(FInstaller.Rollback('nada'));
  StandardPackage;
  Apply;
  AssertTrue(FInstaller.Rollback('teste'));
  CheckOldVersion;
  CheckNoPending;
end;

procedure TTestInstaller.CorruptStateIsReported;
begin
  StandardPackage;
  Apply;
  Put('.lazupdate/state.json', '{"state":"started"');
  try
    FInstaller.CheckStartup;
  except
    on EUpdateInstall do
    begin
      AssertEquals('backup preservado', 'exe 1', Get('.lazupdate/backup/app.exe'));
      Exit;
    end;
  end;
  Fail('diário corrompido aceito');
end;

{ Aberto sem permitir exclusão, o arquivo não pode ser trocado no Windows. }
procedure TTestInstaller.FileInUse;
var
  Input: TFileStream;
begin
  {$IFNDEF WINDOWS}
  Ignore('Somente o Windows impede a troca de um arquivo aberto');
  {$ENDIF}
  StandardPackage;
  Input := TFileStream.Create(FApp + '/app.exe', fmOpenRead or fmShareDenyNone);
  try
    CheckRejected('arquivo em uso');
  finally
    Input.Free;
  end;
  Apply;
  CheckNewVersion;
end;

procedure TTestInstaller.ReadOnlyFolder;
begin
  {$IFDEF UNIX}
  if fpGetEUid = 0 then
    Ignore('O root ignora permissões');
  StandardPackage;
  fpChmod(FApp + '/dados', &555);
  CheckRejected('subpasta sem permissão');
  fpChmod(FApp + '/dados', &755);
  DeleteAll(FApp + '/.lazupdate');
  fpChmod(FApp, &555);
  CheckRejected('pasta sem permissão');
  AssertFalse(DirectoryExists(FApp + '/.lazupdate'));
  {$ELSE}
  Ignore('Permissões do Unix');
  {$ENDIF}
end;

procedure TTestInstaller.KeepsPermissions;
{$IFDEF UNIX}
var
  Info: stat;
begin
  Pack('programa', 'novo');
  FZip.Entries[0].OS := 3; // Unix
  FZip.Entries[0].Attributes := &100775;
  Pack('dados/novo/b.txt', 'novo');
  FZip.Entries[1].OS := 3;
  FZip.Entries[1].Attributes := &100666;
  Pack('app.exe', 'exe 2');
  SavePackage;
  fpChmod(FApp + '/app.exe', &751);
  Apply;
  AssertEquals(0, fpStat(FApp + '/app.exe', Info));
  AssertEquals(&751, Info.st_mode and &777);
  AssertEquals(0, fpStat(FApp + '/dados/novo/b.txt', Info));
  AssertEquals(&644, Info.st_mode and &777);
  AssertEquals(0, fpStat(FApp + '/programa', Info));
  AssertEquals(&755, Info.st_mode and &777);
  FInstaller.Rollback('teste');
  AssertEquals(0, fpStat(FApp + '/app.exe', Info));
  AssertEquals(&751, Info.st_mode and &777);
end;
{$ELSE}
begin
  Ignore('Permissões do Unix');
end;
{$ENDIF}

{ TTestManagerInstall }

procedure TTestManagerInstall.SetUp;
begin
  inherited SetUp;
  FApplied := 0;
  FErrors := 0;
  FManager := TLazUpdateManager.Create(nil);
  FManager.Silent := True;
  FManager.CurrentVersion := '1.0';
  FManager.InstallFolder := FApp;
  FManager.DownloadFileName := FPackage;
  FManager.OnUpdateApplied := @Applied;
  FManager.OnApplyError := @ApplyError;
end;

procedure TTestManagerInstall.TearDown;
begin
  FreeAndNil(FManager);
  inherited TearDown;
end;

procedure TTestManagerInstall.Applied(Sender: TObject);
begin
  Inc(FApplied);
end;

procedure TTestManagerInstall.ApplyError(Sender: TObject; const ErrorMessage: string);
begin
  Inc(FErrors);
end;

procedure TTestManagerInstall.PublishUpdate;
var
  Content: TStringStream;
begin
  StandardPackage(ExtractFileName(string(ExecutableFileName)));
  Content := TStringStream.Create('');
  try
    Content.LoadFromFile(FPackage);
    FServer.Publish('pacote.zip', Content.DataString);
  finally
    Content.Free;
  end;
  FServer.Publish('update.json', Format(
    '{"version":"2.0","download_url":"%s","sha256":"%s"}',
    [FServer.URL('pacote.zip'), Hash]));
  DeleteFile(FPackage);
  FManager.ManifestURL := FServer.URL('update.json');
end;

procedure TTestManagerInstall.CompleteCycle;
begin
  PublishUpdate;
  AssertTrue(FManager.LastError, FManager.CheckForUpdates);
  FManager.DownloadNewVersion;
  AssertEquals('', FManager.LastError);
  AssertEquals('baixar não instala', 'a 1', Get('dados/a.txt'));
  AssertTrue(FManager.LastError, FManager.ApplyUpdate);
  AssertEquals(1, FApplied);
  AssertEquals('a 2', Get('dados/a.txt'));
  AssertEquals('exe 2', Get(ExtractFileName(string(ExecutableFileName))));
  PretendOtherProcess;
  AssertTrue(FManager.CheckLastUpdate = uoFirstRun);
  AssertTrue(FManager.ConfirmUpdate);
  AssertTrue(FManager.CheckLastUpdate = uoNone);
  CheckNoPending;
end;

procedure TTestManagerInstall.AppliesInBackground;
var
  Start: QWord;
begin
  PublishUpdate;
  AssertTrue(FManager.CheckForUpdates);
  FManager.DownloadNewVersion;
  AssertTrue(FManager.ApplyUpdateAsync);
  Start := GetTickCount64;
  while FManager.Busy and (GetTickCount64 - Start < 20000) do
  begin
    Application.ProcessMessages;
    CheckSynchronize(5);
  end;
  AssertEquals(1, FApplied);
  AssertEquals(0, FErrors);
  AssertEquals('a 2', Get('dados/a.txt'));
end;

procedure TTestManagerInstall.RequiresManifest;
begin
  StandardPackage;
  AssertFalse('sem ManifestURL', FManager.ApplyUpdate);
  FManager.LatestFileURL := FServer.URL('ok');
  FManager.DownloadNewVersion;
  AssertFalse('modo antigo', FManager.ApplyUpdate);
  AssertEquals(2, FErrors);
  CheckOldVersion;
end;

{ O arquivo é trocado entre o download e a aplicação. }
procedure TTestManagerInstall.ChangedPackageIsRejected;
begin
  PublishUpdate;
  AssertTrue(FManager.CheckForUpdates);
  FManager.DownloadNewVersion;
  Pack(ExtractFileName(string(ExecutableFileName)), 'invasor');
  SavePackage;
  AssertFalse(FManager.ApplyUpdate);
  AssertEquals(1, FErrors);
  CheckOldVersion;
end;

procedure TTestManagerInstall.RollbackUpdate;
begin
  PublishUpdate;
  AssertTrue(FManager.CheckForUpdates);
  FManager.DownloadNewVersion;
  AssertTrue(FManager.ApplyUpdate);
  AssertTrue(FManager.RollbackUpdate);
  CheckOldVersion;
end;

initialization
  RegisterTest(TTestInstaller);
  RegisterTest(TTestManagerInstall);
end.
