{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

program lazupdatetool;

{$mode objfpc}{$H+}

{ Ferramenta de quem publica atualizações: calcula o SHA-256 do pacote e, para
  quem adota a assinatura opcional, gera chaves e assina o manifesto. }

uses
  // LazUTF8: acentos corretos nos argumentos e no console
  LazUTF8, Classes, SysUtils, LazUpdate.Crypto, LazUpdate.Manifest;

{$R *.res}

procedure ShowUsage;
begin
  WriteLn('Uso:');
  WriteLn('  lazupdatetool hash <pacote>');
  WriteLn('  lazupdatetool keygen <chave-privada>');
  WriteLn('  lazupdatetool sign <chave-privada> <manifesto.json>');
end;

function ReadWhole(const AFileName: string): RawByteString;
var
  Stream: TFileStream;
begin
  Result := '';
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, Stream.Size);
    if Result <> '' then
      Stream.ReadBuffer(Result[1], Length(Result));
  finally
    Stream.Free;
  end;
end;

procedure WriteWhole(const AFileName, AText: string);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmCreate);
  try
    Stream.WriteBuffer(AText[1], Length(AText));
  finally
    Stream.Free;
  end;
end;

procedure ShowHash(const AFileName: string);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    WriteLn(DigestToHex(SHA256Stream(Stream)));
  finally
    Stream.Free;
  end;
end;

procedure GenerateKeys(const AFileName: string);
var
  PublicKey, PrivateKey: string;
begin
  // Perder a chave impede novas atualizações nas aplicações já instaladas
  if FileExists(AFileName) then
    raise Exception.CreateFmt('O arquivo "%s" já existe e não será substituído.', [AFileName]);
  GenerateKeyPair(PublicKey, PrivateKey);
  WriteWhole(AFileName, PrivateKey);
  WriteLn('Chave privada gravada em ', AFileName, '. Guarde uma cópia segura e não a publique.');
  WriteLn('Valor para a propriedade PublicKey:');
  WriteLn(PublicKey);
end;

procedure SignManifest(const AKeyFile, AManifestFile: string);
var
  Content: RawByteString;
  PrivateKey, Signature: string;
begin
  Content := ReadWhole(AManifestFile);
  if Length(Content) > MaxManifestSize then
    raise Exception.Create('O manifesto é grande demais.');
  ParseManifest(Content); // não assina um manifesto que o componente recusaria
  PrivateKey := ReadWhole(AKeyFile);
  Signature := SignContent(Content, PrivateKey);
  if not VerifySignature(Content, Signature, PublicKeyOf(PrivateKey)) then
    raise Exception.Create('A assinatura gerada não confere com a chave pública.');
  WriteWhole(AManifestFile + SignatureSuffix, Signature);
  WriteLn('Assinatura gravada em ', AManifestFile + SignatureSuffix);
end;

begin
  try
    if (ParamCount = 2) and (ParamStrUTF8(1) = 'hash') then
      ShowHash(ParamStrUTF8(2))
    else if (ParamCount = 2) and (ParamStrUTF8(1) = 'keygen') then
      GenerateKeys(ParamStrUTF8(2))
    else if (ParamCount = 3) and (ParamStrUTF8(1) = 'sign') then
      SignManifest(ParamStrUTF8(2), ParamStrUTF8(3))
    else
    begin
      ShowUsage;
      ExitCode := 2;
    end;
  except
    on E: Exception do
    begin
      WriteLn(StdErr, 'Erro: ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
