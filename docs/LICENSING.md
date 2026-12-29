# Licença

O LazUpdateManager usa a **GNU LGPL, versão 3 ou posterior**, com uma exceção que permite ligá-lo, de forma estática ou dinâmica, a aplicações independentes, inclusive proprietárias e comerciais.

```
SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception
```

| Arquivo | Conteúdo |
|---|---|
| [LICENSE](../LICENSE) | Texto integral da LGPL 3.0 |
| [LICENSE-EXCEPTION](../LICENSE-EXCEPTION) | Exceção de ligação |
| [LICENSE-GPL](../LICENSE-GPL) | GPL 3.0, que a LGPL incorpora e manda acompanhar |

A exceção é a [LGPL-3.0 Linking Exception](https://spdx.org/licenses/LGPL-3.0-linking-exception.html), padronizada pela SPDX e reproduzida sem alterações. Por isso, o projeto não usa um identificador `LicenseRef`.

Este documento é um resumo, não orientação jurídica. Em caso de divergência, valem os textos das licenças.

## Por que uma exceção

Um componente Lazarus normalmente é ligado de forma estática ao executável. Nesse caso, a LGPL exige que o usuário possa religar a aplicação a uma versão modificada da biblioteca, o que obriga a fornecer os objetos ou o código da aplicação. A exceção dispensa isso.

## O que a exceção permite

Quem distribui uma aplicação que usa o componente **não precisa**:

- publicar o código-fonte ou os objetos da aplicação (seção 4d da LGPL);
- fornecer informações de instalação de versões modificadas (seção 4e);
- adotar a LGPL ou a GPL na aplicação.

## O que continua obrigatório

Ao distribuir a aplicação, mesmo fechada:

1. **Avise**, em cada cópia, que ela usa o LazUpdateManager e que ele é regido pela LGPL.
2. **Inclua** os arquivos `LICENSE`, `LICENSE-GPL` e `LICENSE-EXCEPTION`.
3. Se a aplicação mostra avisos de copyright, como em uma janela "Sobre", **inclua o do componente** e indique onde estão as licenças.
4. **Não proíba** a modificação do componente nem a engenharia reversa necessária para depurar essas modificações.

Exemplo de aviso:

```
Este programa usa o LazUpdateManager, Copyright (C) 2025-2026 Assis Dantas,
licenciado sob a GNU LGPL versão 3 ou posterior, com exceção de ligação.
Consulte os arquivos LICENSE, LICENSE-GPL e LICENSE-EXCEPTION.
https://github.com/assisdantas/LazUpdateManager
```

## Limites da exceção

- **Vale para a aplicação, não para o componente.** Quem distribui o próprio componente, modificado ou não, segue a LGPL, com o código-fonte e os avisos preservados.
- **Versões modificadas:** quem altera o componente pode manter a exceção na sua versão ou retirá-la. Sem ela, vale a LGPL pura.
- **Código copiado:** trechos do componente copiados para dentro da aplicação não são ligação e não estão cobertos.
- **Outras dependências:** a exceção não altera a licença das demais bibliotecas da aplicação.
- **Versões futuras da LGPL:** o texto da exceção cita a versão 3.
- **Sem garantia**, nos termos das licenças.

## Versões anteriores

O código publicado até o commit `e8f2188` foi distribuído sob a GPL 3.0. Quem o recebeu mantém os direitos que essa licença concedeu sobre aquelas cópias. A LGPL com a exceção vale a partir do commit que a adotou.

## Autoria

Todos os commits do repositório são de Assis Dantas, e não houve contribuições de terceiros por pull request.

Alguns arquivos não têm aviso próprio, porque são gerados por ferramentas ou não aceitam comentários: `lazautoupdate.pas`, `.lpk`, `.lpi`, `.lfm`, `.lrs`, `demo.ico` e a documentação. A mesma licença vale para eles.

### Material de terceiros

| Item | Situação |
|---|---|
| Textos da LGPL, da GPL e da exceção | Reproduzidos sem alterações. O copyright da LGPL e da GPL é da Free Software Foundation |
| RTL e FCL (Free Pascal), LCL e LazUtils (Lazarus) | Não acompanham o projeto. São ligadas à aplicação pelo compilador, com licença própria: LGPL com exceção de ligação |
| WinHTTP e BCrypt | Partes do Windows |
| libcurl e OpenSSL | Carregadas do sistema em execução, fora do Windows. Não acompanham o projeto |

Se a sua aplicação distribuir cópias da libcurl ou da OpenSSL, observe as licenças delas.

## Contribuições

Ao enviar uma contribuição, você declara que pode licenciá-la e a oferece nos termos acima, com a exceção. Os direitos autorais continuam seus. Uma mudança futura de licença dependerá da autorização de cada autor.

Não envie código de terceiros sem indicar a origem e a licença.
