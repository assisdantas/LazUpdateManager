# Guia de migração

Da versão 0.0.0.2, anterior ao manifesto, para a 1.0.0.

## O que continua igual

Todas as propriedades e todos os métodos antigos existem com o mesmo nome. `VersionFileURL` e `LatestFileURL` funcionam como antes, e os formulários existentes abrem sem alteração.

## O que pode exigir ajuste

| Antes | Agora | O que fazer |
|---|---|---|
| Qualquer certificado HTTPS era aceito | Certificado inválido é recusado | Corrija o certificado do servidor |
| Eram necessárias as DLLs do OpenSSL | O Windows usa os recursos do sistema | Pare de distribuí-las, se nada mais as usar |
| Uma falha parecia "sem atualização" | `LastError` e `OnVerifyVersionError` informam o motivo | Trate-os |
| Versão inválida gerava `EConvertError` | `CheckForUpdates` devolve `False`, com `LastError` | Remova o `try..except` específico |
| `CurrentVersion` atribuído era ignorado | O valor atribuído tem prioridade | Remova atribuições incorretas |
| `LatestVersion` e `FileLength` aceitavam atribuição | São somente leitura | Remova as atribuições |
| `FileLength` mostrava `2 MB` | Mostra `1,5 MB` | Nada, salvo se interpretar o texto |
| Falha ao criar o arquivo gerava exceção | Chega a `OnDownloadError` | Trate o evento |
| O arquivo `version` era criado na pasta atual | A versão é lida em memória | Nada |
| O download seguia após fechar o formulário | Fechar cancela | Trate `OnCancelled`, se precisar |
| Resposta sem tamanho conhecido era aceita | É recusada em `DownloadNewVersion` | Configure o servidor para enviar `Content-Length` |

A licença passou da GPL 3.0 para a LGPL 3.0 ou posterior, com exceção de ligação; ver [LICENSING.md](LICENSING.md).

O projeto `uupdateform`, que não compilava, foi substituído pela pasta `demo`.

## Passar a usar o manifesto

Antes:

```pascal
UpdateManager.VersionFileURL := 'https://exemplo.com/version.txt';
UpdateManager.LatestFileURL := 'https://exemplo.com/instalador.exe';
```

Depois, com o mesmo restante do código:

```pascal
UpdateManager.ManifestURL := 'https://exemplo.com/update.json';
```

1. Crie o `update.json` conforme [MANIFEST.md](MANIFEST.md).
2. Publique a nova versão da aplicação, já com `ManifestURL`.
3. Mantenha o arquivo de texto e o instalador no ar enquanto houver versões antigas em uso. Elas não conhecem o manifesto.

## Passar a instalar pelo componente

É opcional. Se você já executa um instalador em `OnDownloadFinished`, pode continuar assim.

A primeira versão publicada com `ApplyUpdate` ainda precisa chegar aos usuários pelo método antigo. A partir dela, siga [INSTALL.md](INSTALL.md).
