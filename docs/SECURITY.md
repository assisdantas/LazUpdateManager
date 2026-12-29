# Segurança

Um atualizador instala programas na máquina do usuário. Este documento descreve o que o componente protege e o que depende de você.

## Proteções

| Ameaça | Proteção |
|---|---|
| Interceptação da conexão | O certificado e o nome do servidor são sempre validados. Não há opção para desligar |
| Redirecionamento de HTTPS para HTTP | Recusado |
| Manifesto por HTTP sem assinatura | Recusado, exceto no próprio computador |
| Pacote corrompido ou trocado | O SHA-256 é conferido após o download e de novo antes da instalação |
| Servidor invadido | Só com `PublicKey`: o manifesto precisa ter assinatura válida |
| Manifesto de outra aplicação | Recusado, se `ApplicationName` estiver definido |
| Oferta de versão antiga | Só versões maiores que a instalada são indicadas por `CheckForUpdates`. Os outros métodos não comparam versões |
| Download infinito ou conexão parada | `MaxDownloadSizeMB` e `ReadTimeout` |
| ZIP malicioso | Caminhos externos, links simbólicos, repetições e conteúdo grande demais são recusados antes da extração; ver [INSTALL.md](INSTALL.md#verificações-do-pacote) |
| Execução indevida | O componente não executa o arquivo baixado. `RestartApplication` só inicia o executável da própria aplicação |

## O que cada configuração garante

| Configuração | Contra adulteração na rede | Contra servidor invadido |
|---|---|---|
| Modo antigo com `http://` | Não | Não |
| Modo antigo com `https://` | Sim | Não |
| `ManifestURL` com `https://` | Sim | Não |
| `ManifestURL` com `PublicKey` | Sim | Sim |

O SHA-256 sozinho não prova a origem do pacote: quem controla o servidor troca os dois. Para isso existe a [assinatura](MANIFEST.md#assinatura-digital-opcional).

## Sua parte

- Use `ManifestURL`, e não o modo antigo.
- Só chame `DownloadNewVersion` e `ApplyUpdate` depois que a verificação indicar uma versão nova. Eles não recusam uma versão igual ou mais antiga.
- Guarde a chave privada fora do servidor e do repositório, com cópia de segurança.
- Escolha um `DownloadFileName` em uma pasta do próprio usuário, principalmente se for executar o arquivo como instalador.
- Assine o executável com um certificado de código, para que o sistema operacional reconheça a origem.
- Trate o changelog como texto. Ele não é conferido por hash.

## Limites conhecidos

- Quem já controla a conta do usuário pode alterar a aplicação e o diário da atualização. O componente não protege contra isso.
- Quem controla o servidor pode ocultar versões novas, mesmo com assinatura.
- Não há troca automática de `PublicKey`. Para mudar de chave, publique antes uma versão, assinada com a chave antiga, que já contenha a nova.
- O código não passou por auditoria externa.

## Relatar uma vulnerabilidade

Não publique detalhes em uma issue. Use **Security > Report a vulnerability** no repositório, se disponível, ou abra uma issue sem detalhes pedindo um contato privado.
