# Aplicação da atualização

Depois do download, o componente pode trocar os arquivos da aplicação pelos da nova versão. Ele faz um backup antes e restaura a versão anterior se algo falhar. Não é preciso um programa auxiliar.

Baixar não instala nada: a troca só acontece quando a aplicação chama `ApplyUpdate`.

## Preparar o pacote

- O pacote é um arquivo **ZIP** com a mesma estrutura da pasta da aplicação.
- O executável fica na **raiz** do ZIP, com o mesmo nome do que está instalado.
- Inclua só o que muda entre versões. Não inclua configurações nem dados do usuário: eles seriam substituídos.
- Publique o [manifesto](MANIFEST.md) com o SHA-256 do pacote. Sem `ManifestURL`, `ApplyUpdate` é recusado.

Para distribuir um instalador (`.exe`, `.msi`, `.deb`), não use `ApplyUpdate`. Execute-o a partir de `OnDownloadFinished`; o componente nunca o executa por conta própria.

## Usar na aplicação

**Toda versão publicada precisa chamar `CheckLastUpdate` ao iniciar e `ConfirmUpdate` quando estiver funcionando.** Sem a confirmação, a atualização é desfeita na execução seguinte.

```pascal
procedure TForm1.FormCreate(Sender: TObject);
begin
  LazUpdateManager1.ManifestURL := 'https://exemplo.com/update.json';
  LazUpdateManager1.DownloadFileName := GetTempDir + 'minha-aplicacao.zip';

  case LazUpdateManager1.CheckLastUpdate of
    uoRolledBack:
      begin
        ShowMessage(LazUpdateManager1.LastError);
        // O programa em memória ainda pode ser o da versão desfeita
        if LazUpdateManager1.RestartApplication then
          Application.Terminate;
        Exit;
      end;
    uoRollbackFailed:
      ShowMessage(LazUpdateManager1.LastError);
  end;

  AbrirBancoDeDados; // o que precisa funcionar para a versão ser considerada boa
  LazUpdateManager1.ConfirmUpdate;
end;

procedure TForm1.LazUpdateManager1DownloadFinished(Sender: TObject;
  const FilePath: string);
begin
  if MessageDlg('Instalar agora? A aplicação será reiniciada.', mtConfirmation,
    [mbYes, mbNo], 0) = mrYes then
    LazUpdateManager1.ApplyUpdateAsync;
end;

procedure TForm1.LazUpdateManager1UpdateApplied(Sender: TObject);
begin
  if LazUpdateManager1.RestartApplication then
    Application.Terminate
  else
    ShowMessage(LazUpdateManager1.LastError);
end;

procedure TForm1.LazUpdateManager1ApplyError(Sender: TObject;
  const ErrorMessage: string);
begin
  ShowMessage(ErrorMessage); // a mensagem diz se a versão anterior foi restaurada
end;
```

Os valores `uoRolledBack` e `uoRollbackFailed` ficam na unit `LazUpdate.Installer`, que deve estar no `uses`.

| Método | Efeito |
|---|---|
| `ApplyUpdate`, `ApplyUpdateAsync` | Confere o pacote, faz o backup e troca os arquivos |
| `RestartApplication` | Inicia a versão instalada, sem parâmetros de linha de comando. Se devolver `True`, encerre a aplicação |
| `CheckLastUpdate` | Trata o resultado da última atualização |
| `ConfirmUpdate` | Mantém a nova versão e apaga o backup |
| `RollbackUpdate` | Desfaz a atualização, enquanto não for confirmada |

`InstallFolder` define a pasta a atualizar. Vazio, vale a pasta do executável.

### Observar a nova versão

`RestartApplication(15000)` espera até 15 segundos pela confirmação. Se a nova versão terminar antes de confirmar, a anterior é restaurada na hora e o método devolve `False`. Nesse caso, a aplicação antiga continua aberta.

A espera bloqueia a interface. Não a use em aplicações que só permitem uma instância: a nova versão fecharia ao encontrar a antiga e seria desfeita.

## O que acontece em cada falha

| Situação | Resultado |
|---|---|
| Pacote adulterado, inválido ou com caminhos perigosos | Recusado; nada é alterado |
| Cancelamento durante a preparação | Nada é alterado. Depois que a troca começa, ela não pode ser cancelada |
| Arquivo bloqueado ou pasta sem permissão | O que já foi trocado é restaurado na hora |
| Processo encerrado durante a troca | Restaurado na próxima execução, por `CheckLastUpdate` |
| Nova versão não inicia | Restaurado por `RestartApplication` |
| Nova versão inicia e fecha sem confirmar | Restaurado por `CheckLastUpdate`, ou na hora, se estiver sendo observada |

Se a nova versão falhar **antes** de chamar `CheckLastUpdate`, por exemplo por falta de uma biblioteca, ela não consegue se restaurar sozinha. Para esse caso, observe a nova versão com `RestartApplication(15000)`.

## Recuperação manual

Durante a atualização, a pasta `.lazupdate`, dentro da pasta da aplicação, guarda:

| Item | Conteúdo |
|---|---|
| `backup` | Arquivos da versão anterior |
| `new` | Arquivos novos ainda não instalados |
| `old` | Arquivos em uso que foram afastados; são apagados depois |
| `state.json` | Andamento da atualização; só existe enquanto ela não termina |
| `update.log` | Histórico de atualizações |

Se a aplicação não abrir e `state.json` existir, feche-a, copie o conteúdo de `backup` de volta para a pasta da aplicação e apague a pasta `.lazupdate`.

## Verificações do pacote

O conteúdo só é extraído depois que o SHA-256 confere com o manifesto. O pacote inteiro é recusado se contiver:

- caminhos absolutos, com `..` ou que apontem para `.lazupdate`;
- links simbólicos;
- caminhos repetidos, mesmo que só difiram em maiúsculas;
- nomes com acentos que não estejam em UTF-8;
- conteúdo maior que `MaxDownloadSizeMB`, depois de extraído.

Destinos que sejam links simbólicos também são recusados.

## Limitações

- A aplicação precisa de permissão de escrita na própria pasta. O componente **não pede elevação**: em `C:\Program Files` ou `/usr/bin`, a atualização é recusada. Prefira uma pasta do usuário ou use um instalador.
- Arquivos que deixaram de existir na nova versão não são removidos.
- O espaço em disco necessário inclui os arquivos novos extraídos e a cópia dos antigos.
- No Windows, trocar um arquivo em uso exige duas renomeações. Se a energia cair exatamente entre elas, o arquivo só estará em `backup` e em `old`. Se for o executável, será preciso a recuperação manual.
- Feche as outras instâncias antes de atualizar. Elas continuam com a versão antiga na memória.

## Testes

`tests/lazupdatetests.lpi` contém os testes automatizados. `tests/installflow.lpi` faz o ciclo completo com processos reais: troca o próprio executável em uso, reinicia, confirma e é encerrado à força em cada etapa da troca.

Resultados e ambientes: [TESTING.md](TESTING.md).
