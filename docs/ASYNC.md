# Verificação e download em segundo plano

As operações assíncronas não bloqueiam a interface. O resultado chega por eventos, sempre chamados na thread principal.

```pascal
procedure TForm1.FormCreate(Sender: TObject);
begin
  LazUpdateManager1.ManifestURL := 'https://exemplo.com/update.json';
  LazUpdateManager1.DownloadFileName := GetTempDir + 'instalador.exe';
  LazUpdateManager1.CheckForUpdatesAsync;
end;

procedure TForm1.LazUpdateManager1UpdateAvailable(Sender: TObject);
begin
  if MessageDlg('Baixar a versão ' + LazUpdateManager1.LatestVersion + '?',
    mtConfirmation, [mbYes, mbNo], 0) = mrYes then
    LazUpdateManager1.DownloadNewVersionAsync;
end;

procedure TForm1.LazUpdateManager1DownloadFinished(Sender: TObject;
  const FilePath: string);
begin
  // O arquivo está completo, fechado e, com ManifestURL, conferido por SHA-256
end;
```

O componente não executa o arquivo baixado. Para trocar os arquivos da aplicação pelos de um pacote ZIP, veja [INSTALL.md](INSTALL.md).

## Eventos

| Evento | Quando ocorre |
|---|---|
| `OnUpdateAvailable` | A verificação encontrou uma versão mais nova |
| `OnUpdateNotAvailable` | A verificação terminou e não há versão mais nova |
| `OnVerifyVersionError` | A verificação falhou |
| `OnDownloadStarted` | O download vai começar |
| `OnProgress` | Chegaram dados; `ContentLength` é zero se o tamanho for desconhecido |
| `OnDownloadFinished` | O arquivo está pronto |
| `OnDownloadError` | O download falhou |
| `OnUpdateApplied` | Os arquivos foram trocados; falta reiniciar |
| `OnApplyError` | A atualização não foi aplicada |
| `OnCancelled` | A operação foi cancelada |

As operações síncronas (`CheckForUpdates`, `DownloadNewVersion` e `ApplyUpdate`) chamam os mesmos eventos.

## Regras

- **Uma operação por vez.** `Busy` informa se há uma em andamento. Durante ela, as chamadas assíncronas devolvem `False`, e as síncronas não fazem nada.
- **`Cancel`** interrompe a operação e termina com `OnCancelled`, sem alterar o arquivo de destino. Se a operação já tiver terminado, o evento normal é chamado.
- **Destruir o componente** durante uma operação é seguro: ela é cancelada e nenhum evento é chamado depois. Não o libere dentro dos próprios eventos.
- **Trocar as configurações** durante uma operação só afeta a próxima.

## Interface

| Propriedade | Efeito |
|---|---|
| `ShowProgressForm` | `False` não mostra o formulário de progresso |
| `Silent` | `True` não mostra o formulário nem mensagens |

O botão Cancelar do formulário equivale a chamar `Cancel`.

## Versão instalada

`CurrentVersion` é lida do executável. Um valor atribuído pela aplicação passa a ter prioridade; uma string vazia volta à leitura automática.

## Linux

- Inclua a unit `cthreads` como primeira unit do programa. Sem ela, as operações em segundo plano não funcionam.
- A `libcurl` (`libcurl.so.4`) é necessária para qualquer download. O HTTPS usa as autoridades certificadoras da distribuição.
- A OpenSSL (`libcrypto`, 1.1 ou 3) só é necessária com `PublicKey`.
- As duas são carregadas em execução, sem pacotes `-dev`. Se faltarem, a operação falha com uma mensagem clara.
- A versão instalada é lida dos recursos do executável, como no Windows. Para isso, ative as informações de versão no projeto.

Testado em Ubuntu 26.04 (x86_64), com FPC 3.2.2, LCL 4.4 e GTK2.
