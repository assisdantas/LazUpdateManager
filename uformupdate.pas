{ LazUpdateManager
  Copyright (C) 2025-2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit uformupdate;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, ComCtrls, StdCtrls;

type

  { TfrmUpdates }

  TfrmUpdates = class(TForm)
    btnCancel: TButton;
    lblDownloadedSize: TLabel;
    lblDownloaded: TLabel;
    pbgProgress: TProgressBar;
    procedure btnCancelClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
  private
    FOnCancel: TNotifyEvent;
  public
    { ASize é zero quando o tamanho total é desconhecido. }
    procedure ShowProgress(const ASize, APosition: Int64);
    { Botão Cancelar ou fechamento da janela. }
    property OnCancel: TNotifyEvent read FOnCancel write FOnCancel;
  end;

function FormatMegabytes(const ABytes: Int64): string;

implementation

{$R *.lfm}

resourcestring
  SDownloading = 'Baixando nova versão';
  SDownloadingPercent = 'Baixando nova versão (%.1f%% concluído)';
  SReceived = 'Baixado: %s';
  SReceivedOf = 'Baixado: %s de %s';

function FormatMegabytes(const ABytes: Int64): string;
const
  BytesPerMegabyte = 1024 * 1024;
begin
  Result := Format('%.1f MB', [ABytes / BytesPerMegabyte]);
end;

{ TfrmUpdates }

procedure TfrmUpdates.btnCancelClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmUpdates.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  // Quem criou o formulário o libera quando a operação terminar
  CloseAction := caNone;
  btnCancel.Enabled := False;
  if Assigned(FOnCancel) then
    FOnCancel(Self);
end;

procedure TfrmUpdates.ShowProgress(const ASize, APosition: Int64);
const
  Steps = 1000; // a barra não comporta tamanhos de 64 bits
begin
  if ASize <= 0 then
  begin
    pbgProgress.Style := pbstMarquee;
    lblDownloaded.Caption := SDownloading;
    lblDownloadedSize.Caption := Format(SReceived, [FormatMegabytes(APosition)]);
    Exit;
  end;
  pbgProgress.Style := pbstNormal;
  pbgProgress.Max := Steps;
  pbgProgress.Position := Round(APosition / ASize * Steps);
  lblDownloaded.Caption := Format(SDownloadingPercent, [APosition / ASize * 100]);
  lblDownloadedSize.Caption := Format(SReceivedOf,
    [FormatMegabytes(APosition), FormatMegabytes(ASize)]);
end;

end.
