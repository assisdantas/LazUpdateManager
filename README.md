# LazUpdateManager

Componente para Lazarus/Free Pascal que verifica, baixa, confere e instala atualizações de aplicações desktop. Funciona com qualquer servidor que entregue arquivos por HTTPS; não depende de um serviço específico.

## Funcionalidades

- Verificação de versão por [manifesto JSON](docs/MANIFEST.md) ou por arquivo de texto
- Download com progresso, cancelamento, tempo limite e tamanho máximo
- Conferência do pacote por SHA-256 e, opcionalmente, por assinatura digital
- [Troca dos arquivos da aplicação](docs/INSTALL.md) com backup e restauração automática em caso de falha
- Operações [em segundo plano](docs/ASYNC.md) ou síncronas
- Formulário de progresso pronto, ou a sua própria interface por eventos

O componente nunca instala nem executa um arquivo baixado sem que a aplicação peça.

Versão em preparação: **1.0.0**, ainda não publicada. Veja o [histórico](CHANGELOG.md) e a [política de versões](docs/RELEASE.md#versionamento).

## Requisitos

Testado em:

| Sistema | Lazarus | FPC |
|---|---|---|
| Windows 11, aplicação de 32 bits | 4.8 | 3.2.2 |
| Windows, aplicação de 64 bits | 4.8 e 5.0RC1 | 3.2.2 |
| Ubuntu 26.04 x86_64, GTK2 | LCL 4.4 | 3.2.2 |

Outras versões e sistemas podem funcionar, mas não foram testados. O macOS nunca foi testado.

- **Windows:** nenhuma DLL adicional.
- **Linux:** `libcurl` para os downloads e OpenSSL para a assinatura opcional. O programa precisa da unit `cthreads`; ver [detalhes](docs/ASYNC.md#linux).

## Instalação no Lazarus

1. Baixe ou clone este repositório.
2. No Lazarus, abra **Pacote > Abrir arquivo de pacote (.lpk)** e escolha `lazautoupdate.lpk`.
3. Clique em **Usar > Instalar** e confirme a recompilação da IDE.
4. O componente `TLazUpdateManager` aparece na aba **LazUpdateManager** da paleta.

## Primeiros passos

**1. Publique dois arquivos no seu servidor:** o pacote da nova versão e o manifesto `update.json`.

```json
{
  "version": "2.5.0",
  "download_url": "https://exemplo.com/minha-aplicacao-2.5.0.zip",
  "sha256": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
}
```

**2. Coloque o componente no formulário** e configure:

```pascal
UpdateManager.ManifestURL := 'https://exemplo.com/update.json';
UpdateManager.DownloadFileName := GetTempDir + 'minha-aplicacao.zip';
```

A versão instalada é lida das informações de versão do executável. Ative-as em **Projeto > Opções do Projeto > Informação de versão**, ou atribua `CurrentVersion`.

**3. Verifique e baixe.** Em segundo plano, com o resultado nos eventos:

```pascal
procedure TForm1.FormShow(Sender: TObject);
begin
  UpdateManager.CheckForUpdatesAsync;
end;

procedure TForm1.UpdateManagerUpdateAvailable(Sender: TObject);
begin
  if MessageDlg('Baixar a versão ' + UpdateManager.LatestVersion + '?',
    mtConfirmation, [mbYes, mbNo], 0) = mrYes then
    UpdateManager.DownloadNewVersionAsync;
end;

procedure TForm1.UpdateManagerDownloadFinished(Sender: TObject;
  const FilePath: string);
begin
  // O pacote já foi conferido por SHA-256
end;
```

Ou de forma síncrona:

```pascal
if UpdateManager.CheckForUpdates then
  UpdateManager.DownloadNewVersion
else if UpdateManager.LastError <> '' then
  ShowMessage('Falha ao verificar: ' + UpdateManager.LastError);
```

**4. Instale.** Siga [docs/INSTALL.md](docs/INSTALL.md). A aplicação precisa chamar `CheckLastUpdate` e `ConfirmUpdate` ao iniciar; sem isso, a atualização é desfeita.

### Tratar erros

As falhas chegam aos eventos `OnVerifyVersionError`, `OnDownloadError` e `OnApplyError`, com a mensagem pronta para exibição. Um único método pode atender aos três:

```pascal
procedure TForm1.UpdateManagerError(Sender: TObject; const ErrorMessage: string);
begin
  StatusBar1.SimpleText := ErrorMessage;
end;
```

Se o SHA-256 não conferir, `OnDownloadError` é chamado e o arquivo recebido é descartado.

### Mostrar as novidades

Informe `changelog_url` no manifesto, ou atribua `ChangeLogURL`:

```pascal
UpdateManager.ChangeLogFileName := GetTempDir + 'novidades.txt';
if UpdateManager.GetChangeLogFile then
  Memo1.Lines.LoadFromFile(UpdateManager.ChangeLogFileName);
```

## Demonstração

A pasta `demo` tem uma aplicação completa e um servidor local, para experimentar sem internet:

1. Compile `demo/demo.lpi` e depois `demo/demoserver.lpi`.
2. Execute o `demoserver` e deixe-o aberto.
3. Execute a `demo` e clique em **Verificar**, **Baixar** e **Instalar e reiniciar**.

Para abrir o formulário da demonstração na IDE, instale o pacote antes.

## Limitações

- A instalação aceita só pacotes ZIP, em pastas nas quais a aplicação possa gravar. Não há pedido de elevação.
- As versões da sua aplicação precisam ser numéricas, com até quatro segmentos. Sufixos como `-beta` são recusados.
- Um download interrompido recomeça do zero.
- Sem `ManifestURL`, no modo antigo, o arquivo baixado **não é conferido**.
- As mensagens estão em português. As dos componentes visuais podem ser trocadas; as demais são `resourcestring` e aceitam tradução.

## Documentação

| Documento | Conteúdo |
|---|---|
| [API.md](docs/API.md) | Propriedades, métodos e eventos |
| [MANIFEST.md](docs/MANIFEST.md) | Formato do manifesto e assinatura |
| [ASYNC.md](docs/ASYNC.md) | Operações em segundo plano e Linux |
| [INSTALL.md](docs/INSTALL.md) | Instalação da atualização e recuperação |
| [SECURITY.md](docs/SECURITY.md) | Proteções e responsabilidades |
| [MIGRATION.md](docs/MIGRATION.md) | Mudanças para quem já usava o componente |
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | Organização do código e decisões |
| [LICENSING.md](docs/LICENSING.md) | Alcance da licença e da exceção |
| [RELEASE.md](docs/RELEASE.md) | Versionamento e critérios de lançamento |
| [TESTING.md](docs/TESTING.md) | Como testar e o que foi testado |
| [CHANGELOG.md](CHANGELOG.md) | Histórico de versões |

## Contribuições

Relate problemas e sugestões nas [issues](https://github.com/assisdantas/LazUpdateManager/issues). Pull requests são bem-vindos; execute `bash tests/run.sh` antes de enviar e leia as [condições de licença](docs/LICENSING.md#contribuições).

## Licença

Copyright (C) 2025-2026 Assis Dantas

[LGPL 3.0 ou posterior](LICENSE), com uma [exceção](LICENSE-EXCEPTION) que permite a ligação estática e dinâmica em aplicações independentes, inclusive proprietárias e comerciais. Identificador: `LGPL-3.0-or-later WITH LGPL-3.0-linking-exception`.

Você não precisa publicar o código da sua aplicação, mas precisa avisar que ela usa o componente e incluir os textos das licenças. Mudanças no próprio componente, quando distribuídas, seguem a LGPL. Veja [o alcance e os limites](docs/LICENSING.md).
