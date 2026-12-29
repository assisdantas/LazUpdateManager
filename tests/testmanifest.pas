{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit TestManifest;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, LazUpdate.Crypto, LazUpdate.Manifest,
  LazUpdateManager, RawServer, TestDownload;

type
  TTestCrypto = class(TTestCase)
  published
    procedure SHA256KnownValues;
    procedure VerifiesOpenSSLSignature;
    procedure SignsAndVerifies;
    procedure InvalidKeyRaises;
  end;

  TTestManifestParser = class(TTestCase)
  private
    procedure CheckInvalid(const AText: string);
  published
    procedure ReadsAllFields;
    procedure IgnoresUnknownFields;
    procedure RejectsInvalidContent;
    procedure RejectsInvalidFields;
    procedure RejectsDeepNesting;
    procedure FileNames;
    procedure TrustedURLs;
    procedure SignatureURLs;
  end;

  TTestManagerManifest = class(TDownloadTestCase)
  private
    FManager: TLazUpdateManager;
    FPublicKey, FPrivateKey: string;
    procedure PublishManifest(const AVersion, AHash: string; ASign: Boolean);
    procedure CheckRejected(const AReason: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure DownloadsVerifiedPackage;
    procedure WrongHashIsRejected;
    procedure OlderVersionIsNotUpdate;
    procedure InvalidManifestIsRejected;
    procedure DownloadLoadsManifestIfNeeded;
    procedure ApplicationMustMatch;
    procedure SignedManifestIsAccepted;
    procedure TamperedManifestIsRejected;
    procedure MissingSignatureIsRejected;
    procedure OtherKeyIsRejected;
    procedure InvalidPublicKeyIsRejected;
    procedure RejectionDiscardsPreviousManifest;
    procedure PublicKeyRequiresManifest;
    procedure ChangingKeyDiscardsManifest;
    procedure InsecureURLRequiresKey;
    procedure ChangeLogComesFromManifest;
  end;

implementation

const
  Hash = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
  Required = '"version":"2.5.0","download_url":"https://servidor/a.zip","sha256":"' + Hash + '"';

{ TTestCrypto }

procedure TTestCrypto.SHA256KnownValues;
begin
  // Vetores do FIPS 180-4
  AssertEquals('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    DigestToHex(SHA256Text('')));
  AssertEquals(Hash, DigestToHex(SHA256Text('abc')));
  AssertEquals('248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    DigestToHex(SHA256Text('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq')));
  AssertEquals('cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
    DigestToHex(SHA256Text(StringOfChar('a', 1000000))));
end;

procedure TTestCrypto.VerifiesOpenSSLSignature;
const
  Content = 'manifesto de teste'#10;
  Key = 'pb78LRfcKDeqtZ4f/WILAQQzrf0ElCft5Ly5zJGEdhIUytDVnDqTySq8r/pfGlQ2bbP4GKm2OnvHSfc19LtiPQ==';
  Signature = 'uAKXEFChSFelX6xvg6RP1rCBV0egVVsOg+rRfuSinMZlB+SPLyBewd4NGIuCddoteRB//mHDd8bN5tPdmvqBFw==';
begin
  AssertTrue(VerifySignature(Content, Signature, Key));
  AssertTrue('quebra de linha no fim', VerifySignature(Content, Signature + LineEnding, Key));
  AssertFalse(VerifySignature(Content + ' ', Signature, Key));
end;

procedure TTestCrypto.SignsAndVerifies;
var
  PublicKey, PrivateKey, OtherPublic, OtherPrivate, Signature: string;
begin
  GenerateKeyPair(PublicKey, PrivateKey);
  GenerateKeyPair(OtherPublic, OtherPrivate);
  AssertEquals(PublicKey, PublicKeyOf(PrivateKey));
  Signature := SignContent('conteudo', PrivateKey);
  AssertTrue(VerifySignature('conteudo', Signature, PublicKey));
  AssertFalse(VerifySignature('Conteudo', Signature, PublicKey));
  AssertFalse(VerifySignature('conteudo', Signature, OtherPublic));
  AssertFalse(VerifySignature('conteudo', '', PublicKey));
  AssertFalse(VerifySignature('conteudo', 'lixo!', PublicKey));
  AssertFalse(VerifySignature('conteudo', PrivateKey, PublicKey));
end;

procedure TTestCrypto.InvalidKeyRaises;

  procedure CheckKey(const AKey: string);
  begin
    try
      VerifySignature('a', '', AKey);
    except
      on E: EUpdateCrypto do
        Exit;
    end;
    Fail('Chave aceita: ' + AKey);
  end;

begin
  CheckKey('');
  CheckKey(' ');
  CheckKey('lixo');
  CheckKey('AAAA');
end;

{ TTestManifestParser }

procedure TTestManifestParser.CheckInvalid(const AText: string);
begin
  try
    ParseManifest(AText);
  except
    on E: EUpdateManifest do
      Exit;
  end;
  Fail('Manifesto aceito: ' + Copy(AText, 1, 200));
end;

procedure TTestManifestParser.ReadsAllFields;
var
  M: TUpdateManifest;
begin
  M := ParseManifest('{"manifest_version":1,"application":"Aplicação","version":"2.5.0",' +
    '"release_date":"2026-12-01","minimum_version":"1.0.0",' +
    '"download_url":"https://servidor/a.zip","file_name":"a.zip",' +
    '"sha256":"' + UpperCase(Hash) + '","changelog_url":"https://servidor/c.txt",' +
    '"mandatory":true}');
  AssertEquals('Aplicação', M.Application);
  AssertEquals('2.5.0', M.Version);
  AssertEquals('2026-12-01', M.ReleaseDate);
  AssertEquals('1.0.0', M.MinimumVersion);
  AssertEquals('https://servidor/a.zip', M.DownloadURL);
  AssertEquals('a.zip', M.FileName);
  AssertEquals(Hash, M.SHA256);
  AssertEquals('https://servidor/c.txt', M.ChangeLogURL);
  AssertTrue(M.Mandatory);
end;

procedure TTestManifestParser.IgnoresUnknownFields;
var
  M: TUpdateManifest;
begin
  M := ParseManifest('{' + Required + ',"futuro":{"a":[1,2]}}');
  AssertEquals('2.5.0', M.Version);
  AssertFalse(M.Mandatory);
end;

procedure TTestManifestParser.RejectsInvalidContent;
begin
  CheckInvalid('');
  CheckInvalid('texto');
  CheckInvalid('<html></html>');
  CheckInvalid('[]');
  CheckInvalid('null');
  CheckInvalid('"a"');
  CheckInvalid('{');
  CheckInvalid('{' + Required);
end;

procedure TTestManifestParser.RejectsInvalidFields;
const
  Version = '"version":"1.0"';
  URL = '"download_url":"https://s/a"';
  Digest = '"sha256":"' + Hash + '"';
begin
  CheckInvalid('{}');
  CheckInvalid('{' + URL + ',' + Digest + '}');
  CheckInvalid('{' + Version + ',' + Digest + '}');
  CheckInvalid('{' + Version + ',' + URL + '}');
  CheckInvalid('{"version":1,' + URL + ',' + Digest + '}');
  CheckInvalid('{"version":"1.x",' + URL + ',' + Digest + '}');
  CheckInvalid('{' + Version + ',"download_url":"file:///c:/a.exe",' + Digest + '}');
  CheckInvalid('{' + Version + ',"download_url":"a.zip",' + Digest + '}');
  CheckInvalid('{' + Version + ',' + URL + ',"sha256":""}');
  CheckInvalid('{' + Version + ',' + URL + ',"sha256":"abc"}');
  CheckInvalid('{' + Version + ',' + URL + ',"sha256":"' + Copy(Hash, 1, 63) + 'g"}');
  CheckInvalid('{' + Required + ',"mandatory":"sim"}');
  CheckInvalid('{' + Required + ',"minimum_version":"x"}');
  CheckInvalid('{' + Required + ',"file_name":"..\\a.exe"}');
  CheckInvalid('{' + Required + ',"file_name":"/etc/passwd"}');
  CheckInvalid('{' + Required + ',"changelog_url":"javascript:1"}');
  CheckInvalid('{' + Required + ',"manifest_version":2}');
  CheckInvalid('{' + Required + ',"manifest_version":"1"}');
end;

procedure TTestManifestParser.RejectsDeepNesting;
begin
  CheckInvalid(StringOfChar('[', MaxManifestSize));
  CheckInvalid('{' + Required + ',"a":' + StringOfChar('[', 30000) + StringOfChar(']', 30000) + '}');
end;

procedure TTestManifestParser.FileNames;
const
  Bad: array[0..13] of string = ('', '.', '..', '../a', 'a/b', 'a\b', 'C:a', 'a:b', 'CON',
    'nul.txt', 'com1.exe', 'a.', 'a ', 'a'#0'b');
var
  I: Integer;
begin
  AssertTrue(IsSafeFileName('update.zip'));
  AssertTrue(IsSafeFileName('Atualização 2.5.exe'));
  AssertTrue(IsSafeFileName('console.exe'));
  for I := Low(Bad) to High(Bad) do
    AssertFalse('"' + Bad[I] + '"', IsSafeFileName(Bad[I]));
end;

procedure TTestManifestParser.TrustedURLs;
begin
  AssertTrue(IsTrustedManifestURL('https://servidor/a.json'));
  AssertTrue(IsTrustedManifestURL('HTTPS://servidor/a.json'));
  AssertTrue(IsTrustedManifestURL('http://127.0.0.1:8080/a.json'));
  AssertTrue(IsTrustedManifestURL('http://localhost/a.json'));
  AssertFalse(IsTrustedManifestURL('http://servidor/a.json'));
  AssertFalse(IsTrustedManifestURL('http://localhost.outro.com/a.json'));
  AssertFalse(IsTrustedManifestURL('http://localhost:x@outro.com/a.json'));
  AssertFalse(IsTrustedManifestURL('http://localhost'));
  AssertFalse(IsTrustedManifestURL(''));
end;

procedure TTestManifestParser.SignatureURLs;
begin
  AssertEquals('https://s/a.json.sig', SignatureURL('https://s/a.json'));
  AssertEquals('https://s/a.json.sig?v=1', SignatureURL('https://s/a.json?v=1'));
end;

{ TTestManagerManifest }

procedure TTestManagerManifest.SetUp;
begin
  inherited SetUp;
  FManager := TLazUpdateManager.Create(nil);
  FManager.CurrentVersion := '1.0.0.0';
  FManager.DownloadFileName := FTarget;
  FManager.ChangeLogFileName := FTarget;
  FManager.ManifestURL := FServer.URL('update.json');
  GenerateKeyPair(FPublicKey, FPrivateKey);
end;

procedure TTestManagerManifest.TearDown;
begin
  FreeAndNil(FManager);
  inherited TearDown;
end;

procedure TTestManagerManifest.PublishManifest(const AVersion, AHash: string; ASign: Boolean);
var
  Content: string;
begin
  Content := Format('{"application":"App","version":"%s","download_url":"%s",' +
    '"sha256":"%s","changelog_url":"%s"}',
    [AVersion, FServer.URL('ok'), AHash, FServer.URL('ok')]);
  FServer.Publish('update.json', Content);
  if ASign then
    FServer.Publish('update.json.sig', SignContent(Content, FPrivateKey));
end;

function RightHash: string;
begin
  Result := DigestToHex(SHA256Text(FileContent));
end;

{ Nem a verificação nem o download direto podem aceitar a publicação. }
procedure TTestManagerManifest.CheckRejected(const AReason: string);
begin
  WriteTarget('anterior');
  AssertFalse(AReason, FManager.CheckForUpdates);
  AssertTrue(AReason + ': LastError', FManager.LastError <> '');
  AssertFalse(AReason + ': ManifestLoaded', FManager.ManifestLoaded);
  FManager.DownloadNewVersion;
  AssertTrue(AReason + ': download', FManager.LastError <> '');
  CheckTarget('anterior');
  CheckNoLeftovers(1);
end;

procedure TTestManagerManifest.DownloadsVerifiedPackage;
begin
  PublishManifest('2.5.0', RightHash, False);
  AssertTrue(FManager.CheckForUpdates);
  AssertEquals('2.5.0', FManager.LatestVersion);
  FManager.DownloadNewVersion;
  AssertEquals('', FManager.LastError);
  CheckTarget(FileContent);
end;

procedure TTestManagerManifest.WrongHashIsRejected;
begin
  PublishManifest('2.5.0', Hash, False);
  AssertTrue(FManager.CheckForUpdates);
  WriteTarget('anterior');
  FManager.DownloadNewVersion;
  AssertTrue(FManager.LastError <> '');
  CheckTarget('anterior');
  CheckNoLeftovers(1);
end;

procedure TTestManagerManifest.OlderVersionIsNotUpdate;
begin
  PublishManifest('0.9', RightHash, False);
  AssertFalse(FManager.CheckForUpdates);
  AssertEquals('', FManager.LastError);
  AssertTrue(FManager.ManifestLoaded);
end;

procedure TTestManagerManifest.InvalidManifestIsRejected;
begin
  CheckRejected('404');
  FServer.Publish('update.json', '9.9.9');
  CheckRejected('texto simples');
  PublishManifest('9.9.9', 'abc', False);
  CheckRejected('hash inválido');
end;

procedure TTestManagerManifest.DownloadLoadsManifestIfNeeded;
begin
  PublishManifest('2.5.0', RightHash, False);
  FManager.DownloadNewVersion;
  AssertEquals('', FManager.LastError);
  CheckTarget(FileContent);
end;

procedure TTestManagerManifest.ApplicationMustMatch;
begin
  PublishManifest('2.5.0', RightHash, False);
  FManager.ApplicationName := 'App';
  AssertTrue(FManager.CheckForUpdates);
  FManager.ApplicationName := 'Outra';
  CheckRejected('outra aplicação');
end;

procedure TTestManagerManifest.SignedManifestIsAccepted;
begin
  PublishManifest('2.5.0', RightHash, True);
  FManager.PublicKey := FPublicKey;
  AssertTrue(FManager.LastError, FManager.CheckForUpdates);
  FManager.DownloadNewVersion;
  AssertEquals('', FManager.LastError);
  CheckTarget(FileContent);
end;

procedure TTestManagerManifest.TamperedManifestIsRejected;
begin
  PublishManifest('2.5.0', RightHash, True);
  PublishManifest('2.5.1', RightHash, False); // mantém a assinatura anterior
  FManager.PublicKey := FPublicKey;
  CheckRejected('manifesto alterado');
end;

procedure TTestManagerManifest.MissingSignatureIsRejected;
begin
  PublishManifest('2.5.0', RightHash, False);
  FManager.PublicKey := FPublicKey;
  CheckRejected('sem assinatura');
end;

procedure TTestManagerManifest.OtherKeyIsRejected;
var
  OtherPublic, OtherPrivate: string;
begin
  PublishManifest('2.5.0', RightHash, True);
  GenerateKeyPair(OtherPublic, OtherPrivate);
  FManager.PublicKey := OtherPublic;
  CheckRejected('outra chave');
end;

procedure TTestManagerManifest.InvalidPublicKeyIsRejected;
begin
  PublishManifest('2.5.0', RightHash, True);
  FManager.PublicKey := ' ';
  CheckRejected('chave em branco');
  FManager.PublicKey := 'lixo';
  CheckRejected('chave inválida');
end;

procedure TTestManagerManifest.RejectionDiscardsPreviousManifest;
begin
  PublishManifest('2.5.0', RightHash, False);
  AssertTrue(FManager.CheckForUpdates);
  FServer.Publish('update.json', 'lixo');
  CheckRejected('manifesto trocado');
end;

procedure TTestManagerManifest.PublicKeyRequiresManifest;
begin
  FManager.ManifestURL := '';
  FManager.VersionFileURL := FServer.URL('lines');
  FManager.LatestFileURL := FServer.URL('ok');
  AssertTrue('modo antigo', FManager.CheckForUpdates);
  FManager.PublicKey := FPublicKey;
  CheckRejected('chave sem manifesto');
end;

procedure TTestManagerManifest.ChangingKeyDiscardsManifest;
begin
  PublishManifest('2.5.0', RightHash, False);
  AssertTrue(FManager.CheckForUpdates);
  FManager.PublicKey := FPublicKey;
  AssertFalse(FManager.ManifestLoaded);
end;

procedure TTestManagerManifest.InsecureURLRequiresKey;
begin
  FManager.ManifestURL := 'http://servidor.invalid/update.json';
  CheckRejected('http sem chave');
  AssertTrue(Pos('https://', FManager.LastError) > 0);
end;

procedure TTestManagerManifest.ChangeLogComesFromManifest;
begin
  PublishManifest('2.5.0', RightHash, False);
  AssertTrue(FManager.CheckForUpdates);
  AssertTrue(FManager.GetChangeLogFile);
  CheckTarget(FileContent);
end;

initialization
  RegisterTests([TTestCrypto, TTestManifestParser, TTestManagerManifest]);
end.
