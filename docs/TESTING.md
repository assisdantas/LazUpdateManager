# Testes

## Executar

```powershell
bash tests/run.sh
```

O script compila o pacote, os testes, a ferramenta e a demonstração, e executa os testes. Os resultados ficam em `test-results`.

- **Windows:** use o Git Bash. Se o `lazbuild` não estiver no PATH, indique-o: `LAZBUILD=/c/lazarus/lazbuild.exe bash tests/run.sh`.
- **Linux:** instale `fpc lcl lcl-gtk2 lcl-utils libgtk2.0-dev xvfb` e execute `bash tests/run.sh --lazarusdir=/usr/lib/lazarus/default`.

Os testes usam servidores locais e não acessam a internet.

## O que é testado

| Conjunto | Testes | Cobertura |
|---|---|---|
| `testversion` | 10 | Comparação de versões, versões inválidas, leitura do executável, versão do pacote igual à da constante |
| `testupdatemanager` | 7 | Verificação pelo modo antigo, erros de servidor e de configuração |
| `testdownload` | 26 | 404, 500, tempo limite, conexão interrompida, arquivo vazio, redirecionamentos, limite de tamanho, cancelamento, preservação do arquivo anterior |
| `testmanifest` | 28 | SHA-256, assinatura, manifesto inválido ou adulterado, hash incorreto, nomes e endereços |
| `testasync` | 21 | Eventos na thread principal, cancelamento, destruição durante uma operação |
| `testinstall` | 30 | Troca, restauração em cada etapa, pacotes maliciosos, permissões, segunda instância |
| `installflow` | 10 cenários | Atualização de uma aplicação real em execução, inclusive com o processo encerrado à força em cada etapa |

Os testes também falham se houver vazamento de memória.

## Resultados

Execução de 29/12/2026:

| Ambiente | Passaram | Ignorados | Falhas | `installflow` |
|---|---|---|---|---|
| Windows 11, 32 bits (Lazarus 4.8, FPC 3.2.2) | 120 | 2 | 0 | 10 de 10 |
| Windows 11, 64 bits (Lazarus 5.0RC1, FPC 3.2.2) | 120 | 2 | 0 | 10 de 10 |
| Ubuntu 26.04 x86_64 (LCL 4.4, GTK2, FPC 3.2.2) | 117 | 5 | 0 | 10 de 10 |

Os ignorados tratam de recursos exclusivos da outra plataforma.

No GitHub Actions, os 121 testes que existiam no commit `e8f2188` passaram ou foram ignorados pelo mesmo motivo, em Windows de 32 e 64 bits (Lazarus 4.8) e em Ubuntu 26.04. As mudanças posteriores a esse commit ainda não foram executadas lá.

### Verificações manuais

| Verificação | Ambiente | Resultado |
|---|---|---|
| Demonstração: verificar, baixar, instalar, reiniciar e confirmar | Windows 32 e 64 bits, Ubuntu | Funcionou |
| Instalação do pacote na IDE, ícone na paleta e abertura do formulário da demonstração | Lazarus 5.0RC1 de 64 bits | Funcionou |
| Instalação do pacote na IDE e abertura do formulário da demonstração | Lazarus 4.8 de 32 bits | Funcionou |
| Validação de certificados em servidores reais | Windows 32 e 64 bits, Ubuntu | [Tabela na auditoria](AUDIT.md#andamento-das-correções) |
| Assinatura criada em um sistema e conferida no outro | Windows e Ubuntu | Funcionou |

### Não testado

- macOS, Linux de 32 bits ou ARM, outras distribuições e outros conjuntos gráficos
- Outras versões do FPC e do Lazarus
- Servidor proxy, disco cheio, pastas de rede e queda de energia real
- OpenSSL 1.1 no Linux

## Integração contínua

O arquivo `.github/workflows/ci.yml` executa o mesmo script no GitHub Actions, em Windows de 32 e 64 bits (Lazarus 4.8) e em Ubuntu 26.04, a cada push na `main` e a cada pull request. O instalador do Lazarus é conferido pelo SHA-256 oficial.

Não há análise estática: não existe uma ferramenta consolidada para Free Pascal. O script mostra os erros de compilação; os avisos ficam nos arquivos de `test-results`.
