# Manifesto de atualização

O manifesto é um arquivo JSON que informa a versão disponível, o endereço do pacote e o SHA-256 dele. O componente só entrega o pacote à aplicação se o arquivo recebido conferir com esse hash.

## Uso básico

Publique o pacote e o manifesto no seu servidor:

```json
{
  "version": "2.5.0",
  "download_url": "https://servidor.com/instalador-2.5.0.exe",
  "sha256": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
}
```

Para obter o hash, use a ferramenta do projeto ou o PowerShell:

```powershell
lazupdatetool hash instalador-2.5.0.exe
```

```powershell
(Get-FileHash instalador-2.5.0.exe -Algorithm SHA256).Hash
```

Configure o componente:

```pascal
UpdateManager.ManifestURL := 'https://servidor.com/update.json';
UpdateManager.DownloadFileName := 'C:\Pasta\instalador.exe';

if UpdateManager.CheckForUpdates then
  UpdateManager.DownloadNewVersion
else if UpdateManager.LastError <> '' then
  ShowMessage('Falha ao verificar: ' + UpdateManager.LastError);
```

Trate o resultado do download em `OnDownloadFinished` e `OnDownloadError`. Se o pacote for um ZIP, o componente também pode instalá-lo; ver [INSTALL.md](INSTALL.md).

## Campos

| Campo | Obrigatório | Descrição |
|---|---|---|
| `version` | Sim | De um a quatro segmentos numéricos |
| `download_url` | Sim | Endereço `http://` ou `https://` do pacote |
| `sha256` | Sim | Hash do pacote, com 64 dígitos hexadecimais |
| `manifest_version` | Não | Versão do formato; a atual é `1` |
| `application` | Não | Identifica a aplicação; ver `ApplicationName` |
| `changelog_url` | Não | Usado por `GetChangeLogFile` quando `ChangeLogURL` está vazio |
| `mandatory` | Não | `true` ou `false` |
| `minimum_version` | Não | Menor versão que pode ser atualizada diretamente |
| `release_date` | Não | Data de publicação, em texto livre |
| `file_name` | Não | Nome sugerido para o arquivo, sem caminho |

Campos desconhecidos são ignorados. Um campo conhecido com valor inválido invalida o manifesto inteiro, que pode ter até 64 KB.

O componente **não aplica** `mandatory`, `minimum_version`, `release_date` nem `file_name`. Eles ficam em `UpdateManager.Manifest`, e a aplicação decide o que fazer. Consulte essa propriedade somente quando `ManifestLoaded` for `True`.

Se `ApplicationName` for definido, o manifesto precisa ter o mesmo valor em `application`. Isso evita que uma aplicação aceite o manifesto de outra.

## Assinatura digital (opcional)

HTTPS e SHA-256 protegem contra adulteração no caminho e contra arquivos corrompidos. Não protegem se alguém invadir o servidor e trocar o pacote e o manifesto juntos. A assinatura cobre esse caso. Ela funciona no Windows e no Linux, com as mesmas chaves.

1. Compile `tools/lazupdatetool.lpi` e gere as chaves uma única vez:

   ```powershell
   lazupdatetool keygen minha-aplicacao.key
   ```

2. Copie a chave pública exibida para a aplicação:

   ```pascal
   UpdateManager.PublicKey := 'valor exibido pela ferramenta';
   ```

3. A cada versão, assine o manifesto pronto:

   ```powershell
   lazupdatetool sign minha-aplicacao.key update.json
   ```

4. Publique `update.json` e `update.json.sig` na mesma pasta. Qualquer alteração no manifesto, até de um espaço, exige nova assinatura.

**Cuidados com a chave privada:**

- Nunca a coloque no servidor de atualizações nem no repositório. O arquivo não é cifrado.
- Guarde uma cópia segura. Sem ela, as aplicações já instaladas não aceitarão novas atualizações.

Com `PublicKey` definida, um manifesto sem assinatura ou com assinatura inválida é sempre recusado.

A assinatura não impede que um invasor volte a publicar um manifesto antigo, assinado por você. Nesse caso, a aplicação deixa de ver versões novas, mas `CheckForUpdates` não indica uma versão mais antiga que a instalada.

## Regras de segurança

- Sem `PublicKey`, `ManifestURL` precisa usar `https://`. A exceção é o próprio computador (`localhost` e `127.0.0.1`), para desenvolvimento.
- Com `PublicKey`, `http://` é aceito, pois a assinatura protege o conteúdo.
- `PublicKey` e `ApplicationName` só funcionam com `ManifestURL`. Sem ele, a verificação falha, em vez de ignorar a proteção.
- O changelog não é verificado por hash. Trate-o como texto simples.

## Compatibilidade

O modo antigo, com `VersionFileURL` e `LatestFileURL`, continua funcionando quando `ManifestURL` está vazio, mas **sem verificação de integridade**. Prefira o manifesto em aplicações novas.
