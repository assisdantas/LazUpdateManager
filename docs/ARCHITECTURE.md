# Arquitetura

O componente visual é uma fachada. A lógica fica em units que não dependem da LCL.

```
TLazUpdateManager          configuração, eventos e mensagens
  ├─ uformupdate           formulário de progresso
  ├─ LazUpdate.Job         executa uma operação, na thread atual ou em outra
  │    ├─ Manifest         lê e valida o manifesto
  │    ├─ Download         baixa, limita e confere o arquivo
  │    │    ├─ WinHttp     transporte no Windows
  │    │    └─ Curl        transporte nos demais sistemas
  │    └─ Installer        extrai, faz o backup, troca e restaura
  ├─ LazUpdate.Version     lê e compara versões
  └─ LazUpdate.Crypto      SHA-256 e assinatura (usada também pelas demais)
```

| Arquivo | Responsabilidade |
|---|---|
| `lazupdatemanager.pas` | API pública. Único arquivo que mostra mensagens |
| `lazupdate.job.pas` | `TUpdateJob` recebe uma cópia das configurações e guarda o resultado. `TUpdateWorker` é a thread |
| `lazupdate.installer.pas` | Atualização dos arquivos, com diário em disco |
| `tools/lazupdatetool.lpr` | Hash, chaves e assinatura, para quem publica |

## Fluxo de uma operação

1. O componente confere a configuração e cria um `TUpdateJob` com uma cópia dela.
2. O job roda na própria chamada ou em um `TUpdateWorker`.
3. O resultado volta à thread principal, que atualiza as propriedades e chama os eventos.

Por usar uma cópia, trocar propriedades durante uma operação não a afeta, e a thread nunca acessa o componente.

## Decisões

| Decisão | Motivo |
|---|---|
| WinHTTP no Windows | Usa os certificados e o proxy do sistema. O FPC 3.2.2 não carrega o OpenSSL 3, e a série 1.1.1 não recebe mais suporte público |
| `libcurl` nos demais sistemas | Presente nas distribuições comuns e valida certificados por padrão. É carregada em execução, para não exigir pacotes de desenvolvimento |
| SHA-256 próprio | O FPC 3.2.2 não inclui SHA-256. A implementação é testada com vetores conhecidos |
| Assinatura opcional | Cada desenvolvedor usa a própria chave; exigi-la dificultaria a adoção |
| Sem programa auxiliar para instalar | O Windows permite renomear um executável em uso. Um auxiliar seria mais um arquivo para distribuir e assinar |
| Diário e confirmação | A troca de vários arquivos não é atômica. O diário permite desfazê-la depois de uma interrupção |
| Só pacotes ZIP | Instaladores têm mecanismos próprios de elevação e recuperação |
| Modo antigo preservado | Aplicações existentes continuam funcionando com o arquivo de texto |

## Fora do escopo

Retomada de downloads, atualizações incrementais e versões de pré-lançamento foram avaliadas e deixadas de fora, para manter o componente simples.
