# Versões e lançamento

## Versionamento

A partir da 1.0.0, o projeto segue o [Semantic Versioning 2.0.0](https://semver.org/lang/pt-BR/), no formato `MAJOR.MINOR.PATCH`:

| Número | Aumenta quando |
|---|---|
| `MAJOR` | Uma mudança pode exigir ajuste em quem usa o componente |
| `MINOR` | Há funcionalidade nova, compatível |
| `PATCH` | Há apenas correções compatíveis |

A API pública, à qual essas regras se aplicam, é formada por:

- a unit `LazUpdateManager` e os tipos citados em [API.md](API.md);
- o formato do [manifesto](MANIFEST.md), das chaves e da assinatura;
- os comandos de `lazupdatetool`;
- o registro em `.lazupdate`: uma versão nova precisa ler o que a anterior gravou, pois é ela que confirma ou desfaz a atualização.

As demais units `LazUpdate.*` e os textos das mensagens são internos e podem mudar em qualquer versão.

O SemVer vale para o componente. As versões da **sua aplicação** continuam numéricas, com até quatro segmentos e sem sufixos como `-beta`.

### Onde fica a versão

| Local | Valor na 1.0.0 |
|---|---|
| `lazautoupdate.lpk` | `Major="1"`; os números iguais a zero são omitidos |
| `LazUpdateManagerVersion`, em `lazupdatemanager.pas` | `'1.0.0'` |
| `tools/lazupdatetool.lpi` | `MajorVersionNr="1"` |
| `CHANGELOG.md` e `README.md` | `1.0.0` |
| Tag do Git | `v1.0.0`, criada só no lançamento |

Um teste falha se o pacote e a constante divergirem. A versão em `demo/demo.lpi` faz parte da demonstração e não acompanha a do componente.

## Critérios para a 1.0.0

Avaliação de 29/12/2026.

| Critério | Situação | Evidência |
|---|---|---|
| Problemas críticos (4) e altos (8) da auditoria resolvidos | Atendido, com ressalva | [Tabela da auditoria](AUDIT.md#andamento-das-correções). O modo antigo continua sem conferir o pacote, por compatibilidade |
| Arquitetura e API pública documentadas | Atendido | [ARCHITECTURE.md](ARCHITECTURE.md) e [API.md](API.md) |
| Compila e passa nos testes nas plataformas declaradas | Atendido | [Resultados](TESTING.md#resultados) |
| Pacote instalável na IDE | Atendido | [Verificações manuais](TESTING.md#verificações-manuais) |
| Falhas de download tratadas e integridade conferida | Atendido | Conjuntos `testdownload` e `testmanifest` |
| Recuperação após falha na instalação | Atendido | `testinstall` e `installflow` |
| Operações assíncronas seguras | Atendido | `testasync` |
| Demonstração funcional | Atendido | [Verificações manuais](TESTING.md#verificações-manuais) |
| Nenhuma falha crítica conhecida | Atendido | [Limites conhecidos](SECURITY.md#limites-conhecidos) |

### Pendências antes de publicar

- [ ] A integração contínua passa no commit que será lançado
- [ ] O canal privado para relatar vulnerabilidades está ativo em **Settings > Advanced Security > Private vulnerability reporting**
- [ ] O proprietário do projeto autoriza expressamente a tag e o release

### O que a 1.0.0 não garante

Os ambientes e as situações listados em [Não testado](TESTING.md#não-testado) e a ausência de auditoria externa de segurança devem constar das notas de lançamento.

## Publicar uma versão

Só com autorização expressa do proprietário do projeto.

1. Atualize a versão nos locais acima e troque "não publicada" pela data em `CHANGELOG.md`. Ajuste também a frase do `README.md`.
2. Execute `bash tests/run.sh` nas plataformas declaradas e registre o resultado em [TESTING.md](TESTING.md).
3. Envie o commit e espere a integração contínua passar.
4. Crie a tag anotada `vMAJOR.MINOR.PATCH` nesse commit.
5. Crie o release no GitHub a partir da tag, com o texto do `CHANGELOG.md` e as limitações.

Uma versão publicada nunca é alterada. Qualquer correção exige um número novo.
