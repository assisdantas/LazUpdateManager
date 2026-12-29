# Histórico de versões

A partir da 1.0.0, o projeto segue o [Semantic Versioning 2.0.0](https://semver.org/lang/pt-BR/). Ver a [política de versões](docs/RELEASE.md#versionamento).

## 1.0.0 (não publicada)

Quem já usa o componente deve ler o [guia de migração](docs/MIGRATION.md).

### Adicionado

- Manifesto JSON (`ManifestURL`) com SHA-256 obrigatório e assinatura digital opcional (`PublicKey`)
- `CheckForUpdatesAsync`, `DownloadNewVersionAsync` e `ApplyUpdateAsync`, que não bloqueiam a interface
- `ApplyUpdate`, `RestartApplication`, `CheckLastUpdate`, `ConfirmUpdate` e `RollbackUpdate`, para trocar os arquivos da aplicação com backup e recuperação
- `Cancel`, `Busy`, `LastError`, `ReadTimeout`, `MaxDownloadSizeMB`, `Silent` e `ShowProgressForm`
- Eventos de disponibilidade, início, progresso, cancelamento, instalação e erro
- Suporte a Linux, com `libcurl`
- Ferramenta `lazupdatetool`, para calcular hashes e assinar manifestos
- Nova demonstração, com servidor local
- Testes automatizados, integração contínua e documentação
- Constante `LazUpdateManagerVersion`, com a versão do componente

### Corrigido

- `CheckForUpdates` indicava atualização mesmo sem versão nova ou com erro no servidor, em 32 bits
- Falha com violação de acesso em pastas com acentos e em executáveis sem informação de versão
- Um download interrompido era anunciado como concluído
- O arquivo ainda estava aberto quando `OnDownloadFinished` era chamado
- O download não tinha tempo limite e apagava o arquivo anterior ao falhar
- Tamanhos eram mostrados sem casas decimais, e a barra de progresso falhava acima de 2 GB

### Segurança

- Certificados TLS passaram a ser validados; antes, qualquer certificado era aceito
- Redirecionamentos de HTTPS para HTTP são recusados

### Alterado

- **Licença:** de GPL 3.0 para LGPL 3.0 ou posterior, com exceção de ligação; ver [LICENSING.md](docs/LICENSING.md)
- No Windows, as DLLs do OpenSSL deixaram de ser necessárias
- `LatestVersion` e `FileLength` são somente leitura

## 0.0.0.2

Primeira versão no repositório, sem release publicado e anterior à adoção do versionamento semântico: verificação por arquivo de texto e download com formulário de progresso.
