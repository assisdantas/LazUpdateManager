# Auditoria do LazUpdateManager

- **Data:** 29/12/2026
- **Commit auditado:** `6c58d8d`
- **Escopo:** units `.pas`, formulário `.lfm`, pacote `.lpk`, projeto de demonstração, README, licença e histórico de commits

## Resumo

O pacote compila em Windows 32 e 64 bits, mas **não está pronto para uso em produção**:

- Em 32 bits, `CheckForUpdates` devolveu `True` em todos os testes em que terminou, inclusive com versão igual, versão mais antiga e erro HTTP 404.
- Um download interrompido é anunciado como concluído.
- HTTPS aceita qualquer certificado, e não há verificação de integridade do arquivo.
- O programa falha com violação de acesso quando está em uma pasta com acentos.
- O projeto de demonstração não compila, porque falta um arquivo.

| Prioridade | Quantidade |
|---|---|
| CRÍTICO | 4 |
| ALTO | 8 |
| MÉDIO | 9 |
| BAIXO | 6 |
| MELHORIA | 4 |

### Andamento das correções

O restante do documento descreve o commit auditado, e os números de linha se referem a ele.

| Item | Situação |
|---|---|
| C1 | Corrigido: o resultado é sempre definido |
| A1 | Corrigido: leitura da versão pela API Unicode |
| A2 | Corrigido: sem informação de versão, `GetExeVersion` devolve texto vazio e vale o `CurrentVersion` definido pela aplicação |
| A3 | Corrigido: conteúdo inválido não gera exceção nem é tratado como atualização |
| A4 | Corrigido: `LastError` e o evento `OnVerifyVersionError` distinguem falha de "sem atualização" |
| C2 | Corrigido: transferência incompleta gera erro, inclusive em respostas `chunked` |
| C3 | Corrigido: WinHTTP no Windows e libcurl nas demais plataformas, com os certificados do sistema |
| C4 | Corrigido com `ManifestURL`: SHA-256 obrigatório e assinatura opcional; ver [MANIFEST.md](MANIFEST.md). O modo antigo continua sem verificação |
| A5 | Corrigido: `ReadTimeout`, com padrão de 30 segundos sem receber dados |
| A6 | Corrigido: o arquivo já está fechado quando `OnDownloadFinished` dispara |
| A7 | Corrigido: o download usa um arquivo `.part` e só substitui o destino no final |
| M1 | Corrigido: falha ao criar o arquivo chega a `OnDownloadError` com a mensagem real |
| M2 | Corrigido: o cliente HTTP é sempre liberado |
| M3 | Corrigido: a versão é lida em memória, sem o arquivo `version` |
| M4 | Corrigido: redirecionamento de HTTPS para HTTP é recusado |
| M5 | Corrigido: `CheckForUpdatesAsync` e `DownloadNewVersionAsync` executam em segundo plano; ver [ASYNC.md](ASYNC.md). O download síncrono continua disponível, só aceita uma operação por vez e tolera a destruição do componente |
| M6 | Corrigido: `MaxDownloadSizeMB`, com padrão de 2048 MB, e `Cancel` |
| M7 | Corrigido: a lógica está em `lazupdate.job.pas`, sem interface; `Silent` e `ShowProgressForm` controlam mensagens e formulário |
| A8 | Corrigido: o pacote e a ferramenta compilam no Linux, e os testes passam; ver [ASYNC.md](ASYNC.md#linux) |
| B1 | Corrigido: código morto removido |
| B2 | Corrigido: `LatestVersion` e `FileLength` são somente leitura, e o `CurrentVersion` atribuído é respeitado |
| B3 | Corrigido: tamanhos com uma casa decimal |
| B4 | Corrigido: a barra usa escala proporcional |
| B5 | Corrigido: caminho fixo removido do pacote |
| E1 | Concluído: eventos de início, progresso, cancelamento e resultado da verificação |
| E2 | Concluído: manifesto JSON |
| M8 | Corrigido: a pasta `demo` substitui o projeto que não compilava |
| M9 | Corrigido: README reescrito |
| B6 | Corrigido: autor, descrição e licença no pacote |
| E3 | Testes concluídos; ver [TESTING.md](TESTING.md). A integração contínua passou no GitHub em 29/12/2026, em Windows de 32 e 64 bits e em Ubuntu 26.04 |
| E4 | Concluído: [CHANGELOG.md](../CHANGELOG.md) e ícone na paleta |
| Etapa 5 | Concluída: `ApplyUpdate` troca os arquivos com backup, e a versão anterior volta em caso de falha; ver [INSTALL.md](INSTALL.md) |

Dos 122 testes, 120 passaram em Windows de 32 e 64 bits (FPC 3.2.2) e 117 em Ubuntu 26.04 x86_64 (FPC 3.2.2, LCL 4.4, GTK2), sem falhas nem vazamento de memória. Os demais foram ignorados, por tratarem de recursos exclusivos da outra plataforma. O teste `installflow`, que atualiza uma aplicação real em execução e a encerra à força em cada etapa da troca, passou nos 10 cenários das três configurações. Disco cheio, proxy, macOS e outras distribuições não foram testados.

A validação de certificados foi verificada manualmente, em Windows de 32 e 64 bits e no Linux:

| Servidor | Resultado |
|---|---|
| Certificado válido (GitHub, `sha256.badssl.com`) | Aceito |
| Autoassinado, inclusive em servidor local | Recusado |
| Expirado | Recusado |
| Emitido para outro host | Recusado |
| Raiz desconhecida | Recusado |
| Somente TLS 1.0 | Recusado |
| Redirecionamento de HTTPS para HTTP | Recusado |

**Mudanças de comportamento:**

- Versões com mais de quatro segmentos, sinal ou sufixo (como `1.0.1-beta`) são inválidas. Antes, uma versão inválida gerava `EConvertError`; agora, `CheckForUpdates` devolve `False`, preenche `LastError` e dispara `OnVerifyVersionError`.
- `DownloadNewVersion` recusa arquivo vazio e respostas sem `Content-Length` nem `chunked`, porque não há como confirmar que chegaram inteiras.
- `OnDownloadFinished` e `OnDownloadError` disparam depois que o formulário de progresso fecha. Uma exceção no código do evento chega à aplicação, em vez de ser tratada como erro de download.
- Falhas ao criar o arquivo de destino não geram mais exceção: chegam a `OnDownloadError` ou, no changelog, a `LastError` com resultado `False`.
- O arquivo `version` não é mais criado no diretório corrente.
- No Windows, o componente dispensa as DLLs do OpenSSL e usa os certificados e o proxy do sistema.
- No Linux, os downloads exigem a `libcurl`, e a assinatura exige a OpenSSL. O proxy vem das variáveis de ambiente.
- Servidores com certificado inválido ou sem TLS 1.2 ou superior, antes aceitos, são recusados.
- Endereços `http://` continuam aceitos, por compatibilidade, mas **não têm proteção contra adulteração**.
- `LatestVersion` e `FileLength` não podem mais ser alterados pela aplicação.
- Um `CurrentVersion` atribuído pela aplicação deixa de ser substituído pela versão do executável.
- `FileLength` passou de `2 MB` para `1,5 MB`, por exemplo.
- `OnDownloadError` e `OnVerifyVersionError` também disparam quando falta configuração.
- Fechar o formulário de progresso cancela o download. Antes, ele continuava sem indicação.

### Como as evidências foram obtidas

Cada problema indica a origem da evidência:

- **[Execução]**: reproduzido com o código original, sem modificação, por um programa de prova contra um servidor HTTP/HTTPS local.
- **[Compilação]**: observado na saída do compilador.
- **[Leitura]**: constatado no código-fonte, sem reprodução em execução.

| Ambiente | Lazarus | FPC | Pacote | Demonstração |
|---|---|---|---|---|
| Windows i386 (win32) | 4.8 | 3.2.2 | Compila | **Não compila** |
| Windows x86_64 (win64) | 5.0RC1 | 3.2.2 | Compila | **Não compila** |
| Linux | — | — | Não testado | Não testado |

"Compila" refere-se ao `lazbuild`. A instalação do pacote na IDE não foi testada. As compilações usaram cópias e configuração isoladas.

## 1. Arquitetura atual

| Arquivo | Papel |
|---|---|
| `lazupdatemanager.pas` (373 linhas) | Único componente, `TLazUpdateManager`: versão, HTTP, arquivos, diálogos e progresso |
| `uformupdate.pas` / `.lfm` | Formulário de progresso, `TfrmUpdates` |
| `lazautoupdate.lpk` / `.pas` | Pacote de execução e de projeto; depende de LCL, LCLBase e FCL |
| `uupdateform.lpi` / `.lpr` | Projeto de demonstração, incompleto |

Fluxo atual, todo síncrono e na thread principal:

1. `CheckForUpdates` lê a versão do executável (`GetExeVersion`).
2. `GetLatestVersion` baixa um texto para o arquivo `version`, no diretório corrente, e lê a primeira linha.
3. `CompareVersions` compara os segmentos numéricos.
4. `DownloadNewVersion` abre o formulário e baixa o arquivo para `DownloadFileName`.

**Dependências externas:** as DLLs do OpenSSL não acompanham o projeto nem são citadas pelo nome no README. O FPC 3.2.2 procura `ssleay32`, `libssl32` ou `libssl-1_1` (e as `libeay32`/`libcrypto-1_1` correspondentes).

## 2. Funcionalidades existentes

| Funcionalidade | Situação |
|---|---|
| Ler a versão do executável | Funciona só no Windows, com recurso de versão e caminho sem acentos |
| Consultar a versão disponível | Funciona no caminho feliz |
| Comparar versões | O algoritmo numérico acerta no caminho feliz; o resultado é perdido em 32 bits (C1) |
| Baixar a nova versão com progresso | Funciona no caminho feliz; não detecta truncamento |
| Baixar o changelog | Funciona no caminho feliz; não detecta truncamento |
| Mensagens configuráveis | Parcial; há textos fixos no código |
| Executar o instalador e encerrar a aplicação | **Não existe**, embora o README a anuncie |
| Confirmar antes de atualizar | **Não existe** no componente; o README a anuncia |

## 3. Problemas identificados

### CRÍTICO

#### C1. `CheckForUpdates` não inicializa o resultado — [Execução]

`lazupdatemanager.pas:218-227`: `Result` só recebe valor quando há versão nova. Nos demais casos, devolve lixo de memória. Com a versão atual em 1.0.0.0:

| Versão publicada | Esperado | Win64 | Win32 |
|---|---|---|---|
| 1.0.1 | `True` | `True` | `True` |
| 1.0.0 | `False` | `False` | **`True`** |
| 0.9.9 | `False` | `False` | **`True`** |
| HTTP 404 | `False` | `False` | **`True`** |

O acerto em 64 bits é casual, pois o valor também é indefinido. Em 32 bits, a aplicação pode oferecer atualização indefinidamente ou instalar uma versão mais antiga. A versão anterior do componente (`TUpdateManager`) tinha `Result := False`; a linha se perdeu na refatoração.

#### C2. Download truncado é tratado como sucesso — [Execução]

`lazupdatemanager.pas:268-275`: o servidor anunciou 1.000.000 de bytes, enviou 1.000 e fechou a conexão. O componente disparou `OnDownloadFinished` e deixou um arquivo de 1.000 bytes, sem erro. `GetChangeLogFile` (linhas 354-355) também devolveu `True` no mesmo cenário.

O `TFPHTTPClient` do FPC 3.2.2 não gera exceção nesse caso, então cabe ao componente comparar o recebido com o `Content-Length`.

#### C3. HTTPS sem validação de certificado — [Execução]

`lazupdatemanager.pas:174`, `262` e `348`: o componente nunca ativa `VerifyPeerCert`, e o padrão do FPC 3.2.2 é não verificar (`SSL_VERIFY_NONE`). Um certificado autoassinado, emitido para `outro-host.invalid`, foi aceito em conexão com `127.0.0.1`, em 32 e 64 bits.

Quem controlar a rede entre o cliente e o servidor pode fornecer uma versão e um pacote falsos.

#### C4. Nenhuma verificação de integridade ou autenticidade do pacote — [Leitura]

`lazupdatemanager.pas:244-293`: não há hash, assinatura, tamanho esperado nem checagem de tipo. Somado a C2 e C3, um arquivo corrompido ou adulterado chega à aplicação como atualização válida.

### ALTO

#### A1. `GetExeVersion` falha em pastas com acentos — [Execução]

`lazupdatemanager.pas:138-141`: usa a API ANSI do Windows com texto em UTF-8 e ignora os retornos. O mesmo executável funcionou em `Update\` e gerou `EAccessViolation` em `Atualização\`, em 32 e 64 bits. Isso também impede `CheckForUpdates`.

#### A2. `GetExeVersion` não trata executável sem informação de versão — [Execução]

Mesmo trecho: em 32 bits houve `EAccessViolation`; em 64 bits, o resultado foi `0.0.0.0`, obtido por um ponteiro não inicializado.

#### A3. Resposta inválida derruba a verificação — [Execução]

`lazupdatemanager.pas:104` e `109`: `StrToInt` sem tratamento. `1.0.1-beta` e uma página HTML geraram `EConvertError` para a aplicação. Páginas de login de Wi-Fi público produzem exatamente esse caso. Além disso:

- `1.-5` foi aceito como versão.
- `99999999999` gerou exceção em 32 bits e foi aceito como versão nova em 64 bits.

#### A4. Falha de rede se confunde com "sem atualização" — [Execução]

`lazupdatemanager.pas:181-195` e `199-216`: a exceção é absorvida, o arquivo vazio é lido e `ReadLatestVersion` devolve uma string não inicializada. Com 404, 500 e resposta vazia, `LatestVersion` ficou com `1.0.0.0`, que nunca foi publicada. Como `ShowMessageVerifyVersionError` começa em `False` e não há evento de erro na verificação, a aplicação não tem como saber da falha.

#### A5. Sem timeout de leitura — [Execução]

`IOTimeout` não é configurado e o padrão é 0 (sem limite). Com um servidor que parou de enviar dados, o processo continuava bloqueado quando o teste foi encerrado, após 20 segundos. A interface fica congelada nesse período.

#### A6. Arquivo ainda aberto em `OnDownloadFinished` — [Execução]

`lazupdatemanager.pas:269-270`: o evento dispara antes de o arquivo ser fechado (linha 289). Abri-lo dentro do evento falhou com "já está sendo usado por outro processo". O lugar natural para validar ou executar o instalador, portanto, não funciona.

#### A7. O destino é destruído antes de a transferência começar — [Execução]

`lazupdatemanager.pas:263`: `fmCreate` zera o arquivo antes da requisição. Um arquivo existente ficou com 0 byte após um 404. O mesmo padrão existe no changelog (linha 349). Faltam arquivo temporário e troca ao final.

#### A8. O componente só atende ao Windows — [Leitura]

`lazupdatemanager.pas:8`: a unit `Windows` é usada sem condicional, assim como a API de versão. O README (linha 80) declara suporte a Linux. Nenhuma compilação em Linux foi feita nesta auditoria.

### MÉDIO

#### M1. `finally` libera variáveis não inicializadas — [Execução]

`lazupdatemanager.pas:257-292`: se a criação do arquivo falha, `NewVersionFile.Free` age sobre lixo. Com diretório inexistente, em 32 bits, o erro real foi substituído por `EAccessViolation`. O erro também não passa por `OnDownloadError`, pois ocorre fora do `try..except`.

#### M2. Vazamento do cliente HTTP — [Leitura]

`lazupdatemanager.pas:174-177` e `348-351`: se `TFileStream.Create` falha, `HTTPCliente` não é liberado, porque o `try` começa depois.

#### M3. Arquivo `version` gravado no diretório corrente — [Leitura]

`lazupdatemanager.pas:175` e `195`: pode sobrescrever um arquivo alheio, falha onde não há permissão de escrita (como `Program Files`) e nunca é removido. O conteúdo poderia ficar só em memória.

#### M4. Redirecionamento de HTTPS para HTTP — [Execução]

`lazupdatemanager.pas:179`, `266` e `353`: `AllowRedirect := True` sem política. Um redirecionamento de HTTPS para HTTP foi seguido sem aviso.

#### M5. Operação síncrona com `Application.ProcessMessages` — [Leitura]

`lazupdatemanager.pas:329`: permite reentrância. O formulário não é modal, então o usuário pode iniciar outro download ou destruir o componente no meio da operação. Entre um bloco de dados e outro, a interface congela.

#### M6. Sem cancelamento nem limite de tamanho — [Leitura]

Não há API para cancelar. Um servidor pode enviar dados até encher o disco.

#### M7. Lógica acoplada à interface — [Leitura]

`lazupdatemanager.pas:166`, `251` e `341`: há diálogos fixos, que ignoram as propriedades `ShowMessage*`. O formulário é sempre criado (linha 257), e não há evento de progresso. Não existe modo silencioso.

#### M8. Projeto de demonstração não compila — [Compilação]

`uupdateform.lpr:13`: o projeto usa a unit `uupdateform`, mas `uupdateform.pas` e `.lfm` não estão na raiz. O programa também se chama `uupdateform`, o que causa `Duplicate identifier`. A cópia em `backup/` declara `TForm1`, e o projeto espera `TFormUpdate` (linha 24); restaurá-la não bastaria.

#### M9. README descreve um componente diferente — [Leitura]

| README | Código |
|---|---|
| `TUpdateManager` (linhas 1 e 3) | `TLazUpdateManager` |
| `DownloadURL` (linha 34) | `LatestFileURL` |
| Executa o instalador e encerra a aplicação (linhas 13 e 24) | Não existe |
| Exibe confirmação (linha 21) | Não existe |
| `GetChangeLogFile` "baixa e exibe" (linha 43) | Apenas baixa |
| Compatível com Linux (linha 80) | Ver A8 |
| Exemplo de código (linhas 50-68) | Falta o `end;` final |

O contato na linha 86 ainda é um texto de modelo.

### BAIXO

- **B1. Código morto — [Leitura].** `DownloadException` (linhas 295-305) nunca é usado e consulta as propriedades de fim de download em vez das de erro. A variável global `frmUpdates` (`uformupdate.pas:25`) e o construtor sem lógica (linhas 124-127) também são dispensáveis.
- **B2. Campos públicos graváveis — [Leitura].** `CurrentVersion`, `LatestVersion` e `FileLength` (linhas 39-41) podem ser alterados por fora. `CheckForUpdates` sobrescreve `CurrentVersion`, então definir a versão manualmente não tem efeito.
- **B3. Tamanhos sem casas decimais — [Execução].** O formato `%2.f MB` (linhas 324-327) mostrou `2 MB` para um arquivo de 1,5 MB.
- **B4. Progresso limitado a 32 bits — [Leitura].** `Max` e `Position` da barra (linhas 314-315) recebem `Int64`; arquivos acima de 2 GB excedem o limite.
- **B5. Caminho fixo no pacote — [Leitura].** `lazautoupdate.lpk:11` aponta para `lib\i386-win32`, o que pode misturar unidades compiladas de outra arquitetura.
- **B6. Metadados ausentes no pacote — [Leitura].** Faltam autor, descrição e licença no `.lpk`.

### MELHORIA

- **E1.** Eventos de progresso, início, cancelamento e disponibilidade de atualização.
- **E2.** Manifesto JSON com versão, URL, tamanho e hash.
- **E3.** Testes automatizados e integração contínua; hoje não há nenhum dos dois.
- **E4.** Changelog do projeto e ícone do componente na paleta.

## 4. Vulnerabilidades encontradas

| ID | Vulnerabilidade | Condição para exploração |
|---|---|---|
| C3 | Certificado TLS não validado | Controle da rede entre cliente e servidor |
| C4 | Pacote sem verificação de integridade ou autenticidade | Controle da rede ou do servidor de arquivos |
| M4 | Rebaixamento de HTTPS para HTTP | Redirecionamento emitido pelo servidor, ou por um atacante via C3 |
| M6 | Download sem limite de tamanho | Controle do servidor ou da rede |

C1 agrava o quadro em 32 bits: uma versão mais antiga também é oferecida como atualização.

### Avaliado e não caracterizado como vulnerabilidade

- **Path traversal:** o nome do arquivo de destino vem da aplicação (`DownloadFileName`), não do servidor. O risco surgirá se o nome passar a vir de um manifesto.
- **ZIP Slip:** o componente não extrai arquivos.
- **Execução de arquivo baixado:** o componente não executa nada, ao contrário do que diz o README.

## 5. Problemas de compatibilidade

- **Linux:** ver A8. A compilação precisa ser testada depois da remoção da dependência direta da unit `Windows`.
- **32 e 64 bits:** o comportamento difere em C1, A2, A3 e M1.
- **OpenSSL:** o FPC 3.2.2 não procura as DLLs do OpenSSL 3 ou superior. A série 1.1.1 já não recebe suporte público, o que pesa na escolha da camada TLS.
- **Versões testadas:** somente FPC 3.2.2, com Lazarus 4.8 e 5.0RC1. Não há base para declarar suporte a outras.

## 6. Dívidas técnicas

- Uma única classe concentra versão, rede, arquivos e interface.
- O código de download está triplicado: `GetLatestVersion`, `DownloadNewVersion` e `GetChangeLogFile`.
- Não há testes nem integração contínua.
- O nome do pacote (`LazAutoUpdate`) difere do nome do componente e do repositório.
- Já resolvido: binários em `lib/` e cópias em `backup/` saíram do versionamento no commit `6c58d8d`.

### Licença: decisão do mantenedor

No commit auditado, o projeto usa a GPLv3. Para componentes ligados ao executável, ela em geral exige que a aplicação distribuída também siga a GPL, o que conflita com o objetivo de uso em aplicações comerciais fechadas. Uma alternativa comum no ecossistema Lazarus é a LGPL com exceção de ligação estática. A mudança depende dos detentores dos direitos autorais e merece avaliação jurídica.

## 7. Melhorias recomendadas

1. Manter `TLazUpdateManager` como fachada compatível e extrair módulos apenas onde há ganho: versão, HTTP/download, integridade, manifesto e plataforma.
2. Unificar o download em uma rotina com arquivo temporário, timeout, limite de tamanho, conferência do tamanho e troca ao final.
3. Validar o certificado e o nome do host. **Atenção:** ativar `VerifyPeerCert` sozinho não basta. É preciso fornecer as autoridades confiáveis e conferir o nome do host.
4. Exigir SHA-256 a partir de um manifesto e avaliar a assinatura do manifesto com chave pública embutida no cliente.
5. Separar o resultado da verificação em três situações: há atualização, não há atualização e falha.
6. Tornar a interface opcional e expor eventos.
7. Tratar a aplicação da atualização como etapa separada, posterior à validação.

## 8. Prioridade de cada correção

| Ordem | Itens | Motivo |
|---|---|---|
| 1 | C1, A1, A2, A3 | O componente erra ou falha na função básica; correções pequenas |
| 2 | C2, A4, A5, A6, A7, M1, M2, M3 | Download e erros confiáveis |
| 3 | C3, C4, M4, M6 | Segurança; exige decisão sobre a camada TLS |
| 4 | A8, M5, M7, B1 a B5, E1 | Portabilidade, execução assíncrona e API |
| 5 | M8, M9, B6, E2 a E4 | Demonstração, documentação e distribuição |

A segurança vem em terceiro por dependência técnica, não por importância. **Nenhuma versão deve ser publicada antes de concluir as etapas 1 a 3.**

## 9. Plano de implementação

| Etapa | Entrega | Critério de conclusão |
|---|---|---|
| 1 | Projeto de testes e correção da ordem 1 | Tabela de C1 correta em 32 e 64 bits |
| 2 | Rotina única de download | Cenários de 404, 500, truncamento, timeout e disco testados |
| 3 | TLS validado, SHA-256 e manifesto JSON | Certificado inválido, hash incorreto e manifesto inválido recusados |
| 4 | Módulos, eventos, modo assíncrono e Linux | Compilação e testes executados em Windows e Linux |
| 5 | Aplicação da atualização com backup e recuperação | Falha simulada restaura a versão anterior |
| 6 | Demonstração, documentação e integração contínua | Exemplo compila e a CI executa os testes |

O mecanismo legado, baseado em arquivo de texto, e a API pública atual devem ser preservados. Mudanças inevitáveis vão para um guia de migração.

### Decisões do mantenedor

1. **Licença:** decidido em 29/12/2026: LGPL 3.0 ou posterior, com exceção de ligação; ver [LICENSING.md](LICENSING.md).
2. **Camada TLS:** decidido em 29/12/2026: API nativa no Windows. Nas demais plataformas, libcurl.
3. **Autenticidade:** decidido em 29/12/2026: SHA-256 obrigatório no manifesto e assinatura opcional, com a chave de cada desenvolvedor.
