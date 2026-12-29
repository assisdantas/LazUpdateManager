{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit MainForm;

{$mode objfpc}{$H+}

{ Demonstração do ciclo completo: verificar, baixar, instalar, reiniciar e
  confirmar. As configurações do componente estão no formulário. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ComCtrls, LazUpdateManager,
  LazUpdate.Installer;

type

  { TfrmMain }

  TfrmMain = class(TForm)
    btnCheck: TButton;
    btnDownload: TButton;
    btnInstall: TButton;
    btnCancel: TButton;
    lblVersion: TLabel;
    lblStatus: TLabel;
    memChangeLog: TMemo;
    pbrDownload: TProgressBar;
    UpdateManager: TLazUpdateManager;
    procedure FormCreate(Sender: TObject);
    procedure btnCheckClick(Sender: TObject);
    procedure btnDownloadClick(Sender: TObject);
    procedure btnInstallClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
    procedure UpdateManagerUpdateAvailable(Sender: TObject);
    procedure UpdateManagerUpdateNotAvailable(Sender: TObject);
    procedure UpdateManagerProgress(Sender: TObject; const ContentLength,
      CurrentPos: Int64);
    procedure UpdateManagerDownloadFinished(Sender: TObject; const FilePath: string);
    procedure UpdateManagerUpdateApplied(Sender: TObject);
    procedure UpdateManagerCancelled(Sender: TObject);
    procedure UpdateManagerError(Sender: TObject; const ErrorMessage: string);
  private
    procedure FinishLastUpdate;
    procedure ShowState(const AText: string; ACanDownload, ACanInstall: Boolean);
    procedure ShowWorking(const AText: string);
  end;

var
  frmMain: TfrmMain;

implementation

{$R *.lfm}

{ TfrmMain }

procedure TfrmMain.FormCreate(Sender: TObject);
var
  VersionFile: string;
  Version: TStringList;
begin
  UpdateManager.DownloadFileName := GetTempDir + 'lazupdate-demo.zip';
  UpdateManager.ChangeLogFileName := GetTempDir + 'lazupdate-demo.txt';

  // Só para a demonstração: o demoserver entrega este mesmo executável com um
  // versao.txt que o faz parecer mais novo. Na sua aplicação, dispense este
  // bloco: a versão é lida das informações do executável.
  VersionFile := ExtractFilePath(Application.ExeName) + 'versao.txt';
  if FileExists(VersionFile) then
  begin
    Version := TStringList.Create;
    try
      Version.LoadFromFile(VersionFile);
      UpdateManager.CurrentVersion := Trim(Version.Text);
    finally
      Version.Free;
    end;
  end
  else
    UpdateManager.CurrentVersion := UpdateManager.GetExeVersion;

  lblVersion.Caption := 'Versão instalada: ' + UpdateManager.CurrentVersion;
  ShowState('Clique em Verificar.', False, False);
  FinishLastUpdate;
end;

{ Obrigatório no início de toda aplicação que usa ApplyUpdate. }
procedure TfrmMain.FinishLastUpdate;
begin
  case UpdateManager.CheckLastUpdate of
    uoFirstRun:
      begin
        // Abra aqui o que precisa funcionar (configurações, banco de dados...).
        // Se algo falhar antes de ConfirmUpdate, a versão anterior volta.
        if UpdateManager.ConfirmUpdate then
          ShowState('Atualização concluída.', False, False)
        else
          ShowState(UpdateManager.LastError, False, False);
      end;
    uoRolledBack:
      // O programa em memória ainda pode ser o da versão desfeita
      if UpdateManager.RestartApplication then
      begin
        Application.ShowMainForm := False;
        Application.Terminate;
      end;
    uoRollbackFailed:
      ShowState(UpdateManager.LastError, False, False);
  end;
end;

{ Botões }

procedure TfrmMain.btnCheckClick(Sender: TObject);
begin
  memChangeLog.Clear;
  ShowWorking('Verificando...');
  UpdateManager.CheckForUpdatesAsync;
end;

procedure TfrmMain.btnDownloadClick(Sender: TObject);
begin
  ShowWorking('Baixando...');
  UpdateManager.DownloadNewVersionAsync;
end;

procedure TfrmMain.btnInstallClick(Sender: TObject);
begin
  ShowWorking('Instalando...');
  UpdateManager.ApplyUpdateAsync;
end;

procedure TfrmMain.btnCancelClick(Sender: TObject);
begin
  UpdateManager.Cancel;
end;

{ Eventos do componente, sempre chamados na thread principal }

procedure TfrmMain.UpdateManagerUpdateAvailable(Sender: TObject);
begin
  ShowState('Versão ' + UpdateManager.LatestVersion + ' disponível.', True, False);
  // O endereço vem do campo changelog_url do manifesto
  if UpdateManager.GetChangeLogFile then
    memChangeLog.Lines.LoadFromFile(UpdateManager.ChangeLogFileName);
end;

procedure TfrmMain.UpdateManagerUpdateNotAvailable(Sender: TObject);
begin
  ShowState('Você já tem a versão mais recente.', False, False);
end;

procedure TfrmMain.UpdateManagerProgress(Sender: TObject; const ContentLength,
  CurrentPos: Int64);
begin
  if ContentLength > 0 then
    pbrDownload.Position := Round(CurrentPos / ContentLength * pbrDownload.Max);
end;

procedure TfrmMain.UpdateManagerDownloadFinished(Sender: TObject; const FilePath: string);
begin
  ShowState('Pacote baixado e conferido.', True, True);
end;

procedure TfrmMain.UpdateManagerUpdateApplied(Sender: TObject);
begin
  if UpdateManager.RestartApplication then
    Application.Terminate
  else
    ShowState(UpdateManager.LastError, False, False);
end;

procedure TfrmMain.UpdateManagerCancelled(Sender: TObject);
begin
  ShowState('Cancelado.', UpdateManager.ManifestLoaded, False);
end;

{ Um único tratamento para falhas de verificação, download e instalação }
procedure TfrmMain.UpdateManagerError(Sender: TObject; const ErrorMessage: string);
begin
  ShowState(ErrorMessage, UpdateManager.ManifestLoaded, False);
end;

{ Interface }

procedure TfrmMain.ShowState(const AText: string; ACanDownload, ACanInstall: Boolean);
begin
  lblStatus.Caption := AText;
  btnCheck.Enabled := True;
  btnDownload.Enabled := ACanDownload;
  btnInstall.Enabled := ACanInstall;
  btnCancel.Enabled := False;
end;

procedure TfrmMain.ShowWorking(const AText: string);
begin
  ShowState(AText, False, False);
  pbrDownload.Position := 0;
  btnCheck.Enabled := False;
  btnCancel.Enabled := True;
end;

end.
