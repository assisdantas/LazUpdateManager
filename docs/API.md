# Referência da API

O componente é `TLazUpdateManager`, da unit `LazUpdateManager`. A constante `LazUpdateManagerVersion`, da mesma unit, informa a versão do componente. Não a confunda com `CurrentVersion`, que é a versão da sua aplicação.

## Propriedades

### Origem da atualização

| Propriedade | Descrição |
|---|---|
| `ManifestURL` | Endereço do [manifesto JSON](MANIFEST.md). Quando definido, substitui `VersionFileURL` e `LatestFileURL` |
| `PublicKey` | Opcional. Só aceita manifestos assinados com a chave correspondente |
| `ApplicationName` | Opcional. Precisa ser igual ao campo `application` do manifesto |
| `VersionFileURL` | Modo antigo: arquivo de texto com a versão na primeira linha |
| `LatestFileURL` | Modo antigo: endereço do arquivo a baixar |
| `ChangeLogURL` | Endereço das novidades. Vazio, vale o `changelog_url` do manifesto |

### Arquivos e limites

| Propriedade | Padrão | Descrição |
|---|---|---|
| `DownloadFileName` | — | Onde salvar o pacote |
| `ChangeLogFileName` | — | Onde salvar as novidades |
| `InstallFolder` | pasta do executável | Pasta atualizada por `ApplyUpdate` |
| `ReadTimeout` | 30000 | Tempo máximo sem receber dados, em milissegundos. Zero: sem limite |
| `MaxDownloadSizeMB` | 2048 | Tamanho máximo do download e do conteúdo extraído. Zero: sem limite |

### Interface

| Propriedade | Padrão | Descrição |
|---|---|---|
| `ShowProgressForm` | `True` | Mostra o formulário de progresso |
| `Silent` | `False` | `True` esconde o formulário e todas as mensagens |
| `ShowMessageEndDownload`, `MessageEndDownload` | `False` | Mensagem ao concluir o download |
| `ShowMessageErrorDownload`, `MessageErrorDownload` | `False` | Mensagem de falha no download; o motivo é acrescentado |
| `ShowMessageVerifyVersionError`, `MessageVerifyVersionError` | `False` | Idem, na verificação |
| `ShowMessageGetChangeLogError`, `MessageGetChangeLogError` | `False` | Idem, nas novidades |

Uma configuração incompleta mostra uma mensagem mesmo com essas opções desligadas. Para não mostrar nenhuma, use `Silent`.

### Estado

Disponíveis só em código:

| Propriedade | Descrição |
|---|---|
| `CurrentVersion` | Versão instalada, lida do executável ou atribuída pela aplicação |
| `LatestVersion` | Versão encontrada pela última verificação |
| `LastError` | Motivo da última falha; vazio se não houve |
| `FileLength` | Tamanho do pacote em download, como texto |
| `Manifest`, `ManifestLoaded` | Manifesto aceito. Só use `Manifest` com `ManifestLoaded` em `True` |

## Métodos

| Método | Descrição |
|---|---|
| `CheckForUpdates` | `True` se há versão mais nova. Com `False`, consulte `LastError` para distinguir uma falha |
| `DownloadNewVersion` | Baixa o pacote; o resultado chega pelos eventos |
| `GetLatestVersion` | Devolve a versão publicada, sem comparar |
| `GetChangeLogFile` | Baixa as novidades para `ChangeLogFileName`; `True` se conseguiu |
| `GetExeVersion`, `GetCurrentVersion` | Versão lida do executável; vazio se não houver |
| `CheckForUpdatesAsync`, `DownloadNewVersionAsync`, `ApplyUpdateAsync` | Versões em [segundo plano](ASYNC.md). `False` se não puderem começar |
| `ApplyUpdate` | [Troca os arquivos](INSTALL.md) da aplicação pelos do pacote |
| `RestartApplication` | Inicia a versão instalada |
| `CheckLastUpdate` | Trata o resultado da última atualização, ao iniciar |
| `ConfirmUpdate` | Confirma que a nova versão funciona |
| `RollbackUpdate` | Restaura a versão anterior, antes da confirmação |
| `Cancel` | Interrompe a operação em andamento |
| `Busy` | `True` durante uma operação |

`CheckLastUpdate` devolve um `TUpdateOutcome`, da unit `LazUpdate.Installer`:

| Valor | Significado |
|---|---|
| `uoNone` | Nada a tratar |
| `uoFirstRun` | Primeira execução da nova versão; falta `ConfirmUpdate` |
| `uoRolledBack` | A versão anterior foi restaurada |
| `uoRollbackFailed` | Não foi possível restaurar; haverá nova tentativa na próxima execução |

## Eventos

Todos são chamados na thread principal.

| Evento | Parâmetros além de `Sender` |
|---|---|
| `OnUpdateAvailable`, `OnUpdateNotAvailable` | — |
| `OnVerifyVersionError` | `const ErrorMessage: string` |
| `OnDownloadStarted` | — |
| `OnProgress` | `const ContentLength, CurrentPos: Int64`; o primeiro é zero se o tamanho for desconhecido |
| `OnDownloadFinished` | `const FilePath: string` |
| `OnDownloadError` | `const ErrorMessage: string` |
| `OnUpdateApplied` | — |
| `OnApplyError` | `const ErrorMessage: string` |
| `OnCancelled` | — |

Quando cada um ocorre: ver [ASYNC.md](ASYNC.md#eventos).

## Outras units

As units `LazUpdate.*` podem ser usadas sem o componente, por exemplo em programas de console, mas a API delas pode mudar entre versões. O exemplo mais completo é `tests/installflow.lpr`, que usa `TUpdateInstaller`.
