{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

program installflow;

{$mode objfpc}{$H+}

{ Teste de ponta a ponta da aplicação de atualizações.

  Copia a si mesmo para uma pasta temporária, com o nome "app", e o executa. Essa
  cópia faz o papel da aplicação: atualiza os próprios arquivos em execução,
  reinicia e confirma, ou falha, conforme os arquivos ao lado dela.

  Sem parâmetros, executa todos os cenários; com um número, só o indicado. }

uses
  {$IFDEF UNIX}cthreads, BaseUnix,{$ENDIF}
  {$IFDEF WINDOWS}Windows,{$ENDIF}
  Classes, SysUtils, process, zipper, LazUTF8, LazUpdate.Crypto, LazUpdate.Version,
  LazUpdate.Installer;

{$R *.res}

const
  AppName = {$IFDEF WINDOWS}'app.exe'{$ELSE}'app'{$ENDIF};
  Timeout = 20000;

type
  { Mata o próprio processo na etapa indicada, sem executar nenhum "finally". }
  TDyingInstaller = class(TUpdateInstaller)
  public
    DieAt, Step: Integer;
  protected
    procedure BeforeReplace(const AName: string); override;
  end;

var
  Folder: string;
  Failures: Integer = 0;
  ScenarioCount: Integer = 0;

procedure TDyingInstaller.BeforeReplace(const AName: string);
begin
  Inc(Step);
  if Step = DieAt then
    {$IFDEF WINDOWS}
    TerminateProcess(GetCurrentProcess, 9);
    {$ELSE}
    fpKill(fpGetPid, SIGKILL);
    {$ENDIF}
end;

{ O teste e a aplicação leem e gravam os mesmos arquivos ao mesmo tempo. }
procedure Access(AStream: TStringStream; const AName: string; ASave: Boolean);
var
  Attempt: Integer;
begin
  for Attempt := 1 to 200 do
    try
      if ASave then
        AStream.SaveToFile(Folder + AName)
      else
        AStream.LoadFromFile(Folder + AName);
      Exit;
    except
      on EStreamError do
        if Attempt = 200 then
          raise
        else
          Sleep(10);
    end;
end;

function Load(const AName: string): string;
var
  Input: TStringStream;
begin
  if not FileExists(Folder + AName) then
    Exit('');
  Input := TStringStream.Create('');
  try
    Access(Input, AName, False);
    Result := Input.DataString;
  finally
    Input.Free;
  end;
end;

procedure Save(const AName, AText: string);
var
  Output: TStringStream;
begin
  Output := TStringStream.Create(AText);
  try
    Access(Output, AName, True);
  finally
    Output.Free;
  end;
end;

{ Aplicação }

procedure Note(const AText: string);
begin
  Save('registro', Load('registro') + Load('versao') + ':' + AText + ' ');
end;

procedure RunAsApplication;
var
  Installer: TDyingInstaller;
begin
  Folder := ExtractFilePath(string(ExecutableFileName));
  Installer := TDyingInstaller.Create(Folder, AppName);
  try
    case Installer.CheckStartup of
      uoFirstRun:
        if Load('modo') = 'ok' then
        begin
          Installer.Confirm;
          Note('confirmou');
          Note('fim');
        end
        else
          Note('morreu');
      uoRolledBack:
        begin
          Note('restaurou');
          // O executável em memória pode ser o da versão desfeita
          Installer.Restart(0);
        end;
      uoRollbackFailed:
        Note('falhou:' + Installer.Reason + ' fim');
    else
      if not FileExists(Folder + 'atualizar') then
      begin
        Note('normal');
        Note('fim');
        Exit;
      end;
      Installer.DieAt := StrToIntDef(Load('queda'), 0);
      SysUtils.DeleteFile(Folder + 'atualizar');
      Installer.Apply(Folder + 'pacote.zip', Load('hash'), '2.0');
      // O componente volta a consultar o caminho para reiniciar
      if ExtractFilePath(string(ExecutableFileName)) + '|' +
        ExtractFileName(string(ExecutableFileName)) <> Folder + '|' + AppName then
        Note('caminho mudou:' + string(ExecutableFileName));
      if not Installer.Restart(StrToInt(Load('espera'))) then
      begin
        Note('recuperou');
        Note('fim');
      end;
    end;
  finally
    Installer.Free;
  end;
end;

{ Teste }

function Size(const AFileName: string): Int64;
var
  Input: TFileStream;
begin
  Input := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    Result := Input.Size;
  finally
    Input.Free;
  end;
end;

procedure CopyTo(const ATarget, ASuffix: string);
var
  Source, Target: TFileStream;
begin
  Source := TFileStream.Create(string(ExecutableFileName), fmOpenRead or fmShareDenyNone);
  Target := TFileStream.Create(ATarget, fmCreate);
  try
    Target.CopyFrom(Source, Source.Size);
    if ASuffix <> '' then
      Target.WriteBuffer(ASuffix[1], Length(ASuffix));
  finally
    Target.Free;
    Source.Free;
  end;
  {$IFDEF UNIX}
  fpChmod(ATarget, &755);
  {$ENDIF}
end;

procedure StartApplication;
var
  Child: TProcess;
begin
  Child := TProcess.Create(nil);
  try
    Child.Executable := Folder + AppName;
    Child.InheritHandles := False;
    Child.Options := [poWaitOnExit];
    Child.Execute;
  finally
    Child.Free;
  end;
end;

function WaitFor(const AText: string): Boolean;
var
  Start: QWord;
begin
  Start := GetTickCount64;
  repeat
    Sleep(50);
    Result := Pos(AText, Load('registro')) > 0;
  until Result or (GetTickCount64 - Start > Timeout);
end;

procedure Check(const AWhat: string; AOk: Boolean);
begin
  if AOk then
    Exit;
  Inc(Failures);
  WriteLn('  FALHOU: ', AWhat);
end;

{ ADieAt: etapa em que o processo é morto durante a troca; zero para nenhuma.
  AStory: sequência exata de acontecimentos, para que uma falha por outro motivo
  não pareça uma recuperação. }
procedure Scenario(const ATitle, AMode: string; AWait, ADieAt: Integer;
  AGarbage: Boolean; const AExpected, AStory: string);
var
  Zip: TZipper;
  Version, Data, Mode, Garbage: TStringStream;
  Input: TFileStream;
  Original: Int64;
  NewVersion: Boolean;
begin
  WriteLn(ATitle);
  Folder := GetTempDir + Format('lazupdate-fluxo-ção-%d-%d', [GetProcessID, GetTickCount64]) +
    DirectorySeparator;
  ForceDirectories(Folder);
  CopyTo(Folder + AppName, '');
  Original := Size(Folder + AppName);
  Save('versao', '1');
  Save('espera', IntToStr(AWait));
  Save('queda', IntToStr(ADieAt));
  Save('atualizar', '');

  CopyTo(Folder + 'novo.tmp', 'versão 2');
  Zip := TZipper.Create;
  Version := TStringStream.Create('2');
  Data := TStringStream.Create('novo');
  Mode := TStringStream.Create(AMode);
  Garbage := TStringStream.Create('isto não é um executável');
  try
    Zip.FileName := Folder + 'pacote.zip';
    if AGarbage then
      Zip.Entries.AddFileEntry(Garbage, AppName)
    else
      Zip.Entries.AddFileEntry(Folder + 'novo.tmp', AppName);
    Zip.Entries.AddFileEntry(Version, 'versao');
    Zip.Entries.AddFileEntry(Data, 'sub/novo.txt');
    Zip.Entries.AddFileEntry(Mode, 'modo');
    Zip.ZipAllFiles;
  finally
    Zip.Free;
    Garbage.Free;
    Mode.Free;
    Data.Free;
    Version.Free;
  end;
  Input := TFileStream.Create(Folder + 'pacote.zip', fmOpenRead);
  try
    Save('hash', DigestToHex(SHA256Stream(Input)));
  finally
    Input.Free;
  end;

  StartApplication;
  if (ADieAt > 0) or ((AWait = 0) and (AMode <> 'ok')) then
  begin
    if ADieAt = 0 then
    begin
      Check('a nova versão não iniciou', WaitFor('2:morreu '));
      Sleep(1000); // até o processo terminar de fato
    end;
    Check('a aplicação deveria ter sido interrompida', Pos(':fim ', Load('registro')) = 0);
    StartApplication; // o usuário abre de novo
  end;
  Check('não terminou', WaitFor(':fim '));
  WriteLn('  ', Load('registro'));

  Check('sequência esperada: ' + AStory, Load('registro') = AStory);
  NewVersion := AExpected = '2';
  Check('versão', Load('versao') = AExpected);
  Check('executável', (Size(Folder + AppName) > Original) = NewVersion);
  Check('arquivo novo', FileExists(Folder + 'sub/novo.txt') = NewVersion);
  Check('diário', not FileExists(Folder + '.lazupdate/state.json'));

  // Outra execução deve ser normal e remover os restos
  Sleep(300);
  Save('registro', '');
  StartApplication;
  Check('execução seguinte', Load('registro') = AExpected + ':normal ' + AExpected + ':fim ');
  Check('restos', not DirectoryExists(Folder + '.lazupdate/old') and
    not DirectoryExists(Folder + '.lazupdate/backup'));
end;

procedure DeleteAll(const APath: string);
var
  Search: TSearchRec;
begin
  if FindFirst(APath + '*', faAnyFile, Search) = 0 then
  begin
    repeat
      if (Search.Name <> '.') and (Search.Name <> '..') then
        if Search.Attr and faDirectory <> 0 then
          DeleteAll(APath + Search.Name + DirectorySeparator)
        else
          SysUtils.DeleteFile(APath + Search.Name);
    until FindNext(Search) <> 0;
    SysUtils.FindClose(Search);
  end;
  RemoveDir(APath);
end;

procedure Run(const ATitle, AMode: string; AWait, ADieAt: Integer; AGarbage: Boolean;
  const AExpected, AStory: string);
var
  Before: Integer;
begin
  Inc(ScenarioCount);
  if (ParamCount > 0) and (ParamStr(1) <> IntToStr(ScenarioCount)) then
    Exit;
  Before := Failures;
  try
    Scenario(ATitle, AMode, AWait, ADieAt, AGarbage, AExpected, AStory);
  except
    on E: Exception do
      Check(E.ClassName + ': ' + E.Message, False);
  end;
  if Failures = Before then
    DeleteAll(Folder)
  else
    WriteLn('  pasta mantida: ', Folder);
end;

var
  I: Integer;
begin
  if ExtractFileName(string(ExecutableFileName)) = AppName then
  begin
    RunAsApplication;
    Exit;
  end;

  Run('Nova versão confirma, observada', 'ok', 20000, 0, False, '2',
    '2:confirmou 2:fim ');
  Run('Nova versão confirma, sem observação', 'ok', 0, 0, False, '2',
    '2:confirmou 2:fim ');
  Run('Nova versão morre, observada', 'defeito', 20000, 0, False, '1',
    '2:morreu 1:recuperou 1:fim ');
  Run('Nova versão morre, sem observação', 'defeito', 0, 0, False, '1',
    '2:morreu 1:restaurou 1:normal 1:fim ');
  Run('Executável novo inválido', 'ok', 20000, 0, True, '1',
    '1:recuperou 1:fim ');
  for I := 1 to 5 do
    Run(Format('Processo morto na etapa %d da troca', [I]), 'ok', 0, I, False, '1',
      '1:restaurou 1:normal 1:fim ');

  if Failures > 0 then
  begin
    WriteLn(Failures, ' verificações falharam');
    Halt(1);
  end;
  WriteLn('Tudo certo');
end.
